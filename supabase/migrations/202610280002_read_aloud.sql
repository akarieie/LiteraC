-- Additive: existing object ids, counters, receipts, expiry and leases survive.
begin;
create table public.read_aloud_assignments (
 assignment_id text primary key check(length(assignment_id) between 1 and 1500),
 student_id text not null check(length(student_id) between 1 and 128),
 teacher_id text not null check(length(teacher_id) between 1 and 128),
 mode text not null check(mode in ('assessed','practice')),
 allowance integer not null default 1 check(allowance between 1 and 100),
 required_take_id uuid, current_final_take_id uuid
);
create table public.read_aloud_takes (
 id uuid primary key default gen_random_uuid(), assignment_id text not null references public.read_aloud_assignments,
 ordinal integer not null check(ordinal between 1 and 100), request_id uuid,
 origin text not null check(origin in ('online','offline')),
 state text not null default 'authorized', sequence integer not null default 0 check(sequence between 0 and 64),
 started_at timestamptz, device_started_at timestamptz,
 superseded boolean not null default false,
 feedback text, reviewed_at timestamptz,
 unique(assignment_id,ordinal), unique(assignment_id,request_id)
);
create table public.read_aloud_events (
 take_id uuid not null references public.read_aloud_takes, sequence integer not null check(sequence between 1 and 64),
 state text not null check(state in ('started','stopped','interrupted','failed','discarded','selected')),
 device_at timestamptz, observed_at timestamptz not null default now(), primary key(take_id,sequence)
);
create table public.read_aloud_grants (
 assignment_id text not null references public.read_aloud_assignments, request_id uuid not null,
 created_at timestamptz not null default now(), primary key(assignment_id,request_id)
);
alter table public.recording_files add column take_id uuid references public.read_aloud_takes unique;
alter table public.recording_files drop constraint recording_files_assignment_id_key;
create unique index recording_legacy_assignment on public.recording_files(assignment_id) where take_id is null;
alter table public.read_aloud_assignments add foreign key(required_take_id) references public.read_aloud_takes;
alter table public.read_aloud_assignments add foreign key(current_final_take_id) references public.read_aloud_takes;

create function public.ensure_read_aloud(p_assignment text,p_student text,p_teacher text,p_mode text)
returns public.read_aloud_assignments language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments;
begin
 if p_mode is null or p_mode not in ('assessed','practice') then raise exception 'read-aloud-disabled'; end if;
 insert into public.read_aloud_assignments(assignment_id,student_id,teacher_id,mode,allowance)
 values(p_assignment,p_student,p_teacher,p_mode,case when p_mode='practice' then 3 else 1 end) on conflict do nothing;
 select * into strict a from public.read_aloud_assignments where assignment_id=p_assignment for update;
 if a.student_id<>p_student or a.teacher_id<>p_teacher or a.mode<>p_mode then raise exception 'forbidden'; end if;
 return a;
end $$;
create function public.start_read_aloud(p_assignment text,p_student text,p_teacher text,p_mode text,p_request uuid,p_device timestamptz)
returns setof public.read_aloud_takes language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments; t public.read_aloud_takes; n integer;
begin
 a:=public.ensure_read_aloud(p_assignment,p_student,p_teacher,p_mode);
 select * into t from public.read_aloud_takes where assignment_id=p_assignment and request_id=p_request;
 if found then return next t; return; end if;
 select count(*) into n from public.read_aloud_takes where assignment_id=p_assignment;
 if n>=a.allowance or a.current_final_take_id is not null and a.mode='practice' then raise exception 'take-limit'; end if;
 insert into public.read_aloud_takes(assignment_id,ordinal,request_id,origin,started_at,device_started_at)
 values(p_assignment,n+1,p_request,'online',now(),p_device) returning * into t;
 update public.read_aloud_assignments set required_take_id=t.id where assignment_id=p_assignment;
 return next t;
end $$;
create function public.grant_read_aloud_retry(p_assignment text,p_student text,p_teacher text,p_request uuid)
returns void language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments; n integer;
begin
 select * into a from public.read_aloud_assignments where assignment_id=p_assignment for update;
 if not found or a.teacher_id<>p_teacher or a.student_id<>p_student then raise exception 'forbidden'; end if;
 if a.mode<>'assessed' then raise exception 'assessed-only'; end if;
 if exists(select 1 from public.read_aloud_grants where assignment_id=p_assignment and request_id=p_request) then return; end if;
 select count(*) into n from public.read_aloud_takes where assignment_id=p_assignment;
 if n<a.allowance then raise exception 'retry-already-available'; end if;
 if n>=100 then raise exception 'history-limit'; end if;
 insert into public.read_aloud_grants values(p_assignment,p_request,now());
 update public.read_aloud_takes set superseded=true where assignment_id=p_assignment and id=a.required_take_id;
 update public.read_aloud_assignments set allowance=allowance+1 where assignment_id=p_assignment;
end $$;
create function public.transition_read_aloud(p_assignment text,p_student text,p_take uuid,p_sequence integer,p_state text,p_device timestamptz)
returns void language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments; t public.read_aloud_takes; e public.read_aloud_events;
begin
 select * into a from public.read_aloud_assignments where assignment_id=p_assignment for update;
 if not found or a.student_id<>p_student then raise exception 'forbidden'; end if;
 select * into t from public.read_aloud_takes where id=p_take and assignment_id=p_assignment for update;
 if not found then raise exception 'take-not-found'; end if;
 if p_sequence is null or p_sequence<1 or p_sequence>64 then raise exception 'history-limit'; end if;
 if p_state is null or p_state not in ('started','stopped','interrupted','failed','discarded','selected') then raise exception 'invalid-transition'; end if;
 select * into e from public.read_aloud_events where take_id=p_take and sequence=p_sequence;
 if found then
  if e.state<>p_state or e.device_at is distinct from p_device then raise exception 'transition-conflict'; end if;
  return;
 end if;
 if p_sequence<>t.sequence+1 then raise exception 'sequence-conflict'; end if;
 insert into public.read_aloud_events(take_id,sequence,state,device_at) values(p_take,p_sequence,p_state,p_device);
 update public.read_aloud_takes set sequence=p_sequence,state=case when state='received' then state else p_state end where id=p_take;
end $$;
create function public.sync_read_aloud_takes(p_assignment text,p_student text,p_teacher text,p_mode text,p_takes jsonb)
returns void language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments; v jsonb; ev jsonb; t public.read_aloud_takes; n integer; dev timestamptz;
begin
 if p_mode<>'practice' then raise exception 'practice-only'; end if;
 a:=public.ensure_read_aloud(p_assignment,p_student,p_teacher,p_mode);
 if jsonb_typeof(p_takes)<>'array' or jsonb_array_length(p_takes)>20 then raise exception 'history-limit'; end if;
 for v in select value from jsonb_array_elements(p_takes) loop
  dev:=(v->>'deviceStartedAt')::timestamptz;
  select * into t from public.read_aloud_takes where id=(v->>'id')::uuid;
  if found then
   if t.assignment_id<>p_assignment or t.origin<>'offline' or t.device_started_at is distinct from dev then raise exception 'take-conflict'; end if;
  else
   select count(*) into n from public.read_aloud_takes where assignment_id=p_assignment;
   if n>=100 then raise exception 'history-limit'; end if;
   insert into public.read_aloud_takes(id,assignment_id,ordinal,origin,state,device_started_at)
    values((v->>'id')::uuid,p_assignment,n+1,'offline','started',dev) returning * into t;
  end if;
  if jsonb_typeof(v->'events')<>'array' or jsonb_array_length(v->'events')>64 then raise exception 'history-limit'; end if;
  for ev in select value from jsonb_array_elements(v->'events') loop
   perform public.transition_read_aloud(p_assignment,p_student,t.id,(ev->>'sequence')::integer,ev->>'state',(ev->>'deviceAt')::timestamptz);
  end loop;
 end loop;
end $$;
create function public.review_read_aloud(p_assignment text,p_teacher text,p_take uuid,p_feedback text)
returns void language plpgsql set search_path='' as $$
begin
 perform 1 from public.read_aloud_assignments where assignment_id=p_assignment and teacher_id=p_teacher for update;
 if not found then raise exception 'forbidden'; end if;
 if p_feedback is null or length(p_feedback)>4000 then raise exception 'invalid-feedback'; end if;
 update public.read_aloud_takes set feedback=p_feedback,reviewed_at=now() where id=p_take and assignment_id=p_assignment;
 if not found then raise exception 'take-not-found'; end if;
end $$;
create function public.reserve_take_recording(p_assignment text,p_student text,p_teacher text,p_take uuid,p_bytes integer,p_duration integer,p_sha text)
returns setof public.recording_files language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments; t public.read_aloud_takes; r public.recording_files; b public.recording_budget;
begin
 -- budget -> assignment -> file: same order in finish and legacy reservation.
 select * into b from public.recording_budget where id for update;
 select * into a from public.read_aloud_assignments where assignment_id=p_assignment for update;
 if not found or a.student_id<>p_student or a.teacher_id<>p_teacher then raise exception 'forbidden'; end if;
 select * into t from public.read_aloud_takes where id=p_take and assignment_id=p_assignment;
 if not found then raise exception 'take-not-found'; end if;
 select * into r from public.recording_files where take_id=p_take for update;
 if found then
  if r.sha256<>p_sha or r.bytes<>p_bytes or r.duration_ms<>p_duration then raise exception 'recording-conflict'; end if;
  if r.state='deleted' and r.accepted_at is null and r.deleted_at is not null then
   -- Cleanup confirmed removal and released these bytes. Restore only the same
   -- never-received payload; accepted/expired tombstones must never revive.
   if b.stored_bytes+p_bytes>b.capacity_bytes*9/10 then raise exception 'storage-limit'; end if;
   -- A fresh object path isolates revived bytes from stale Storage DELETEs or
   -- uploads still holding the old reservation id. The durable take is unchanged.
   update public.recording_files set id=gen_random_uuid(),state='pending',
    created_at=now(),deleted_at=null,lease=null,lease_until=null
    where id=r.id returning * into r;
   update public.recording_budget set stored_bytes=stored_bytes+p_bytes where id;
  end if;
  return next r; return;
 end if;
 if a.mode='practice' and exists(select 1 from public.recording_files where assignment_id=p_assignment) then raise exception 'practice-final-exists'; end if;
 if b.stored_bytes+p_bytes>b.capacity_bytes*9/10 then raise exception 'storage-limit'; end if;
 insert into public.recording_files(assignment_id,student_id,teacher_id,take_id,bytes,duration_ms,sha256)
 values(p_assignment,p_student,p_teacher,p_take,p_bytes,p_duration,p_sha) returning * into r;
 update public.recording_budget set stored_bytes=stored_bytes+p_bytes where id;
 return next r;
end $$;
-- Legacy reservations deliberately filter take_id: existing paths stay immutable.
create or replace function public.reserve_recording(p_assignment text,p_student text,p_teacher text,p_bytes integer,p_duration integer,p_sha text)
returns setof public.recording_files language plpgsql set search_path='' as $$
declare r public.recording_files; b public.recording_budget;
begin
 select * into b from public.recording_budget where id for update;
 select * into r from public.recording_files where assignment_id=p_assignment and take_id is null;
 if found then
  if r.student_id<>p_student or r.teacher_id<>p_teacher or r.sha256<>p_sha or r.bytes<>p_bytes or r.duration_ms<>p_duration then raise exception 'recording-conflict'; end if;
  return next r; return;
 end if;
 if exists(select 1 from public.read_aloud_assignments where assignment_id=p_assignment) then raise exception 'take-required'; end if;
 if length(p_assignment) not between 1 and 1500 or length(p_student) not between 1 and 128 or length(p_teacher) not between 1 and 128 then raise exception 'invalid-recording'; end if;
 if b.stored_bytes+p_bytes>b.capacity_bytes*9/10 then raise exception 'storage-limit'; end if;
 insert into public.recording_files(assignment_id,student_id,teacher_id,bytes,duration_ms,sha256) values(p_assignment,p_student,p_teacher,p_bytes,p_duration,p_sha) returning * into r;
 update public.recording_budget set stored_bytes=stored_bytes+p_bytes where id;
 return next r;
end $$;
create or replace function public.finish_recording(p_id uuid,p_lease uuid)
returns setof public.recording_files language plpgsql set search_path='' as $$
declare r public.recording_files; a public.read_aloud_assignments; t public.read_aloud_takes; old_ordinal integer;
begin
 perform 1 from public.recording_budget where id for update;
 select * into strict r from public.recording_files where id=p_id;
 if r.take_id is not null then
  select * into a from public.read_aloud_assignments where assignment_id=r.assignment_id for update;
 end if;
 select * into strict r from public.recording_files where id=p_id for update;
 if r.state='accepted' then return next r; return; end if;
 if r.state<>'uploading' or r.lease is distinct from p_lease then raise exception 'lease-mismatch'; end if;
 update public.recording_files set state='accepted',accepted_at=now(),expires_at=now()+interval '30 days',lease=null,lease_until=null where id=p_id returning * into r;
 if r.take_id is not null then
  update public.read_aloud_takes set state='received' where id=r.take_id returning * into t;
  select ordinal into old_ordinal from public.read_aloud_takes where id=a.current_final_take_id;
  if old_ordinal is null or t.ordinal>old_ordinal then
   update public.read_aloud_assignments set current_final_take_id=t.id,
    required_take_id=case when mode='practice' then t.id else required_take_id end where assignment_id=r.assignment_id;
  end if;
 end if;
 return next r;
end $$;
create function public.read_aloud_take_json(p_take public.read_aloud_takes)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',p_take.id,'ordinal',p_take.ordinal,'origin',p_take.origin,
 'state',case when p_take.superseded and p_take.state<>'received' then 'superseded' else p_take.state end,
 'superseded',p_take.superseded,'sequence',p_take.sequence,'startedAt',p_take.started_at,
 'deviceStartedAt',p_take.device_started_at,'feedback',p_take.feedback,'reviewedAt',p_take.reviewed_at,
 'receipt',(select to_jsonb(f) from public.recording_files f where f.take_id=p_take.id),
 'events',coalesce((select jsonb_agg(jsonb_build_object('sequence',e.sequence,'state',e.state,'deviceAt',e.device_at,'observedAt',e.observed_at) order by e.sequence) from public.read_aloud_events e where e.take_id=p_take.id),'[]'::jsonb))
$$;
create function public.read_aloud_history(p_assignment text,p_student text,p_teacher text,p_mode text)
returns jsonb language plpgsql set search_path='' as $$
declare a public.read_aloud_assignments; n integer;
begin
 a:=public.ensure_read_aloud(p_assignment,p_student,p_teacher,p_mode);
 select count(*) into n from public.read_aloud_takes where assignment_id=p_assignment;
 return jsonb_build_object('assignmentId',a.assignment_id,'mode',a.mode,'requiredTakeId',a.required_take_id,
 'currentFinalTakeId',a.current_final_take_id,'remainingStarts',case when a.mode='practice' and a.current_final_take_id is not null then 0 else greatest(0,a.allowance-n) end,
 'takes',coalesce((select jsonb_agg(public.read_aloud_take_json(t) order by t.ordinal) from public.read_aloud_takes t where t.assignment_id=p_assignment),'[]'::jsonb),
 'legacyReceipt',(select to_jsonb(f) from public.recording_files f where f.assignment_id=p_assignment and f.take_id is null));
end $$;
-- Metadata is private and only trusted service functions may mutate it.
alter table public.read_aloud_assignments enable row level security;
alter table public.read_aloud_takes enable row level security;
alter table public.read_aloud_events enable row level security;
alter table public.read_aloud_grants enable row level security;
revoke all on public.read_aloud_assignments,public.read_aloud_takes,public.read_aloud_events,public.read_aloud_grants from public,anon,authenticated;
grant all on public.read_aloud_assignments,public.read_aloud_takes,public.read_aloud_events,public.read_aloud_grants to service_role;
do $$ declare f regprocedure; begin
 for f in select oid::regprocedure from pg_proc where pronamespace='public'::regnamespace and proname in ('ensure_read_aloud','start_read_aloud','grant_read_aloud_retry','transition_read_aloud','sync_read_aloud_takes','review_read_aloud','reserve_take_recording','read_aloud_history','read_aloud_take_json') loop
  execute format('revoke all on function %s from public,anon,authenticated',f);
  execute format('grant execute on function %s to service_role',f);
 end loop;
end $$;
commit;
