import { readFile } from "node:fs/promises";
import { PGlite } from "@electric-sql/pglite";
export async function database() {
  const db = new PGlite();
  await db.exec(
    `create role anon; create role authenticated; create role service_role bypassrls;
    create schema storage; create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(id uuid primary key,bucket_id text); alter table storage.objects enable row level security;
    grant usage on schema public,storage to anon,authenticated,service_role;
    grant all on storage.objects to anon,authenticated,service_role;`,
  );
  await db.exec(
    await readFile(
      new URL(
        "../migrations/202610280001_recording_foundation.sql",
        import.meta.url,
      ),
      "utf8",
    ),
  );
  return db;
}
