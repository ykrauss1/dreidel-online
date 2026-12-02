-- 👥 For the manager: every CerviniaLive user, with whether they may play the dreidel game
-- (lets you approve people in advance, before they ever open the game). Safe to run more than once.
create or replace function public.dreidel_user_all()
returns table(id uuid, username text, email text, approved boolean, waiting boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(cl_is_admin(), false) then raise exception 'not allowed'; end if;
  return query
    select p.id, p.username, p.email,
           exists(select 1 from dreidel_access a where a.user_id = p.id),
           exists(select 1 from dreidel_requests r where r.user_id = p.id)
    from profiles p
    where coalesce(trim(p.username), '') <> ''
    order by lower(p.username)
    limit 2000;
end $$;

revoke all on function public.dreidel_user_all() from public;
grant execute on function public.dreidel_user_all() to authenticated;
