-- 🕎 Dreidel — push notifications for invitations (the phone / computer shows "X invites you" even when the game is closed).
-- Run once in the CerviniaLive Supabase project → SQL Editor. Needs dreidel_invites.sql first.

create table if not exists public.dreidel_push_subs(
  endpoint text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  p256dh text not null,
  auth text not null,
  updated_at timestamptz not null default now()
);
create index if not exists dreidel_push_subs_user on public.dreidel_push_subs(user_id);
alter table public.dreidel_push_subs enable row level security;
revoke all on public.dreidel_push_subs from anon, authenticated;

-- this device wants notifications (one row per device; a device that changed hands moves to the new user)
create or replace function public.dreidel_push_save(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not dreidel_allowed() then raise exception 'not allowed'; end if;
  if p_endpoint !~ '^https://' or length(p_endpoint) > 1000 or length(p_p256dh) > 200 or length(p_auth) > 100 then raise exception 'bad request'; end if;
  insert into dreidel_push_subs(endpoint, user_id, p256dh, auth) values (p_endpoint, auth.uid(), p_p256dh, p_auth)
  on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth, updated_at = now();
end $$;

-- this device no longer wants them
create or replace function public.dreidel_push_off(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from dreidel_push_subs where endpoint = p_endpoint and user_id = auth.uid();
$$;

-- the notification keys: made by the edge function on its first run, readable only by the server (service role)
create table if not exists public.dreidel_push_keys(id int primary key default 1 check (id = 1), pub text not null, priv text not null);
alter table public.dreidel_push_keys enable row level security;
revoke all on public.dreidel_push_keys from anon, authenticated;

grant execute on function public.dreidel_push_save(text, text, text) to authenticated;
grant execute on function public.dreidel_push_off(text) to authenticated;
