-- 🎵 Built-in songs for the dreidel game (CerviniaLive project)
-- The files live in a PRIVATE storage bucket: only players the manager approved can play them
-- (each gets a short-lived signed link and the player streams it), only the manager can add or remove.
-- Safe to run more than once.

-- 1) the bucket (private, audio only, up to 30 MB a song)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('dreidel-songs', 'dreidel-songs', false, 31457280,
        array['audio/mpeg','audio/mp3','audio/mp4','audio/x-m4a','audio/m4a','audio/aac','audio/wav','audio/x-wav',
              'audio/ogg','audio/webm','audio/flac','audio/x-flac','audio/opus'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                               allowed_mime_types = excluded.allowed_mime_types;

-- 2) who may do what with the files
drop policy if exists "dreidel songs read"   on storage.objects;
drop policy if exists "dreidel songs upload" on storage.objects;
drop policy if exists "dreidel songs update" on storage.objects;
drop policy if exists "dreidel songs delete" on storage.objects;
create policy "dreidel songs read" on storage.objects for select to authenticated
  using (bucket_id = 'dreidel-songs' and public.dreidel_allowed());
create policy "dreidel songs upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'dreidel-songs' and coalesce(public.cl_is_admin(), false));
create policy "dreidel songs update" on storage.objects for update to authenticated
  using (bucket_id = 'dreidel-songs' and coalesce(public.cl_is_admin(), false));
create policy "dreidel songs delete" on storage.objects for delete to authenticated
  using (bucket_id = 'dreidel-songs' and coalesce(public.cl_is_admin(), false));

-- 3) the list of songs (titles in Hebrew; the file names in storage are plain)
create table if not exists public.dreidel_songs (
  id bigint generated always as identity primary key,
  path text not null unique,
  title text not null,
  size bigint,
  ord int not null default 0,
  created_at timestamptz not null default now()
);
alter table public.dreidel_songs enable row level security;   -- (no direct access — only through the functions below)

create or replace function public.dreidel_song_list()
returns table (id bigint, path text, title text, size bigint)
language plpgsql security definer set search_path = public as $$
begin
  if not public.dreidel_allowed() then return; end if;
  return query select s.id, s.path, s.title, s.size from public.dreidel_songs s order by s.ord, s.id;
end $$;

create or replace function public.dreidel_song_add(p_path text, p_title text, p_size bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  if not coalesce(public.cl_is_admin(), false) then raise exception 'not allowed'; end if;
  insert into public.dreidel_songs(path, title, size, ord)
  values (p_path, left(coalesce(nullif(trim(p_title), ''), 'שיר'), 120), p_size,
          coalesce((select max(ord) + 1 from public.dreidel_songs), 0))
  on conflict (path) do update set title = excluded.title, size = excluded.size
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.dreidel_song_del(p_id bigint)
returns text language plpgsql security definer set search_path = public as $$
declare v_path text;
begin
  if not coalesce(public.cl_is_admin(), false) then raise exception 'not allowed'; end if;
  delete from public.dreidel_songs where id = p_id returning path into v_path;
  return v_path;
end $$;

revoke all on function public.dreidel_song_list() from public;
revoke all on function public.dreidel_song_add(text, text, bigint) from public;
revoke all on function public.dreidel_song_del(bigint) from public;
grant execute on function public.dreidel_song_list() to authenticated;
grant execute on function public.dreidel_song_add(text, text, bigint) to authenticated;
grant execute on function public.dreidel_song_del(bigint) to authenticated;
