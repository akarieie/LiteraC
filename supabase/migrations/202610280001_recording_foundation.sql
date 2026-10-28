-- Run once against the new, empty recording bucket. Never delete Storage rows
-- with SQL: the gateway deletes through the Storage API before freeing bytes.
begin;
do $$ begin
  if exists(select 1 from storage.objects where bucket_id='reading-recordings') then
    raise exception 'recording bucket must be empty before initial migration';
  end if;
end $$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('reading-recordings','reading-recordings',false,2000000,array['audio/mp4'])
on conflict(id) do update set public=false,file_size_limit=2000000,allowed_mime_types=array['audio/mp4'];
create policy recording_gateway_only on storage.objects as restrictive for all
  to anon,authenticated using(bucket_id <> 'reading-recordings') with check(bucket_id <> 'reading-recordings');

create table public.recording_budget (
  id boolean primary key default true check(id),
  capacity_bytes bigint not null default 1000000000 check(capacity_bytes>0),
  stored_bytes bigint not null default 0 check(stored_bytes>=0),
  egress_capacity_bytes bigint not null default 1000000000 check(egress_capacity_bytes>0),
  egress_bytes bigint not null default 0 check(egress_bytes>=0),
  egress_month date not null default date_trunc('month',now() at time zone 'UTC')::date
);
insert into public.recording_budget(id) values(true);
create table public.recording_files (
  id uuid primary key default gen_random_uuid(), assignment_id text not null unique,
  student_id text not null, teacher_id text not null,
  bytes integer not null check(bytes>0 and bytes<=2000000),
  duration_ms integer not null check(duration_ms>0 and duration_ms<=180000),
  sha256 text not null check(sha256 ~ '^[a-f0-9]{64}$'),
  state text not null default 'pending' check(state in ('pending','uploading','accepted','deleting','deleted')),
  created_at timestamptz not null default now(), accepted_at timestamptz, expires_at timestamptz,
  lease uuid, lease_until timestamptz, deleted_at timestamptz
);
create index recording_cleanup on public.recording_files(state,expires_at,created_at);
alter table public.recording_budget enable row level security;
alter table public.recording_files enable row level security;
revoke all on public.recording_budget,public.recording_files from public,anon,authenticated;
grant all on public.recording_budget,public.recording_files to service_role;

create function public.reserve_recording(p_assignment text,p_student text,p_teacher text,p_bytes integer,p_duration integer,p_sha text)
returns setof public.recording_files language plpgsql set search_path = '' as $$
declare r public.recording_files; b public.recording_budget;
begin
  select * into b from public.recording_budget where id for update;
  select * into r from public.recording_files where assignment_id=p_assignment;
  if found then
    if r.student_id<>p_student or r.teacher_id<>p_teacher or r.sha256<>p_sha or r.bytes<>p_bytes or r.duration_ms<>p_duration then
      raise exception 'recording-conflict';
    end if;
    return next r; return;
  end if;
  if length(p_assignment) not between 1 and 1500 or length(p_student) not between 1 and 128 or length(p_teacher) not between 1 and 128 then
    raise exception 'invalid-recording';
  end if;
  if b.stored_bytes+p_bytes > b.capacity_bytes*9/10 then raise exception 'storage-limit'; end if;
  insert into public.recording_files(assignment_id,student_id,teacher_id,bytes,duration_ms,sha256)
    values(p_assignment,p_student,p_teacher,p_bytes,p_duration,p_sha) returning * into r;
  update public.recording_budget set stored_bytes=stored_bytes+p_bytes where id;
  return next r;
end $$;

create function public.begin_recording(p_id uuid) returns setof public.recording_files
language plpgsql set search_path = '' as $$
declare r public.recording_files;
begin
  select * into strict r from public.recording_files where id=p_id for update;
  if r.state='accepted' then return next r; return; end if;
  if r.state not in ('pending','uploading') then raise exception 'recording-unavailable'; end if;
  if r.lease_until>now() then raise exception 'recording-busy'; end if;
  update public.recording_files set state='uploading',lease=gen_random_uuid(),lease_until=now()+interval '5 minutes'
    where id=p_id returning * into r;
  return next r;
end $$;

create function public.finish_recording(p_id uuid,p_lease uuid) returns setof public.recording_files
language plpgsql set search_path = '' as $$
declare r public.recording_files;
begin
  select * into strict r from public.recording_files where id=p_id for update;
  if r.state='accepted' then return next r; return; end if;
  if r.state<>'uploading' or r.lease is distinct from p_lease then raise exception 'lease-mismatch'; end if;
  update public.recording_files set state='accepted',accepted_at=now(),expires_at=now()+interval '30 days',lease=null,lease_until=null
    where id=p_id returning * into r;
  return next r;
end $$;

create function public.meter_recording_download(p_bytes integer) returns void
language plpgsql set search_path = '' as $$
declare b public.recording_budget; m date := date_trunc('month',now() at time zone 'UTC')::date;
begin
  select * into b from public.recording_budget where id for update;
  if p_bytes<=0 or p_bytes>2000000 then raise exception 'invalid-recording'; end if;
  if b.egress_month<>m then b.egress_bytes:=0; end if;
  if b.egress_bytes+2::bigint*p_bytes>b.egress_capacity_bytes*9/10 then raise exception 'egress-limit'; end if;
  update public.recording_budget set egress_bytes=b.egress_bytes+2::bigint*p_bytes,egress_month=m where id;
end $$;

create function public.claim_recording_cleanup() returns setof public.recording_files
language plpgsql set search_path = '' as $$
begin
  return query update public.recording_files set state='deleting',lease=gen_random_uuid(),lease_until=now()+interval '5 minutes'
    where id in(select id from public.recording_files
      where (lease_until is null or lease_until<=now()) and (
        (state='accepted' and expires_at<=now()) or
        (state in ('pending','uploading') and created_at<now()-interval '24 hours') or state='deleting')
      order by coalesce(lease_until,created_at),created_at limit 20 for update skip locked)
    returning *;
end $$;

create function public.complete_recording_delete(p_id uuid,p_lease uuid) returns void
language plpgsql set search_path = '' as $$
declare r public.recording_files;
begin
  -- All multi-table updates lock budget before file, matching reservation order.
  perform 1 from public.recording_budget where id for update;
  select * into strict r from public.recording_files where id=p_id for update;
  if r.state='deleted' then return; end if;
  if r.state<>'deleting' or r.lease is distinct from p_lease then raise exception 'lease-mismatch'; end if;
  update public.recording_files set state='deleted',deleted_at=now(),lease=null,lease_until=null where id=p_id;
  update public.recording_budget set stored_bytes=stored_bytes-r.bytes where id;
end $$;

revoke all on function public.reserve_recording(text,text,text,integer,integer,text),public.begin_recording(uuid),
  public.finish_recording(uuid,uuid),public.meter_recording_download(integer),public.claim_recording_cleanup(),public.complete_recording_delete(uuid,uuid)
  from public,anon,authenticated;
grant execute on function public.reserve_recording(text,text,text,integer,integer,text),public.begin_recording(uuid),
  public.finish_recording(uuid,uuid),public.meter_recording_download(integer),public.claim_recording_cleanup(),public.complete_recording_delete(uuid,uuid)
  to service_role;
commit;
