-- v90: two-factor sign-in for the admin page.
--
-- Once an admin has set up an authenticator app (admin.html -> Two-factor
-- sign-in), the admin functions only answer a session that has entered a code
-- (aal2). A stolen password alone then gets nothing. Until an admin has set one
-- up, their password still works, so running this can't lock anyone out.
-- Lost the phone? Delete that user's row in auth.mfa_factors from the Supabase
-- SQL Editor, sign in with the password and set it up again.
-- Safe to run more than once.

create or replace function public.bw_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.user_roles ur
                 where ur.user_id::text = auth.uid()::text and ur.role = 'admin')
     and (coalesce(auth.jwt() ->> 'aal', '') = 'aal2'
          or not exists (select 1 from auth.mfa_factors f
                         where f.user_id = auth.uid() and f.status = 'verified'));
$$;
revoke all on function public.bw_is_admin() from public, anon, authenticated;

-- The same function as v87, but it now asks bw_is_admin() like the others.
create or replace function public.admin_usage_stats()
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  total_count bigint; recent_count bigint; last_seen timestamptz;
  guests_total bigint; guests_recent bigint; guests_converted bigint;
  av json; tk json; ins json; src json;
  today_start timestamptz := (date_trunc('day', now() at time zone 'Europe/London')) at time zone 'Europe/London';
begin
  if not public.bw_is_admin() then
    raise exception 'Not authorised';
  end if;

  select count(*) into total_count from public.app_visitors;
  select count(*) into recent_count from public.app_visitors where last_seen_at >= now() - interval '30 days';
  select max(last_seen_at) into last_seen from public.app_visitors;
  select count(*) into guests_total from public.bw_guest_visits;
  select count(*) into guests_recent from public.bw_guest_visits where last_seen_at >= now() - interval '30 days';
  select count(*) into guests_converted from public.bw_guest_visits where converted_at is not null;

  select coalesce(json_agg(x), '[]'::json) into src from (
    select bw_guest_source_label(g) as source, count(*) as n,
           count(*) filter (where g.converted_at is not null) as signed_up
    from public.bw_guest_visits g
    where g.first_seen_at >= now() - interval '30 days'
    group by 1 order by 2 desc, 1 limit 8) x;

  select json_build_object(
    'total',      count(*),
    'people',     count(distinct user_id),
    'recent',     count(*) filter (where created_at >= now() - interval '30 days'),
    'since',      min(created_at),
    'profiles',   (select count(*) from public.bw_profiles),
    'popular',    (select coalesce(json_agg(x), '[]'::json) from (
                     select split_part(detail, '>', 2) as icon, count(*) as n
                     from public.bw_usage_events where kind = 'avatar_change'
                     group by 1 order by 2 desc, 1 limit 5) x)
  ) into av
  from public.bw_usage_events where kind = 'avatar_change';

  select json_build_object(
    'total',        count(*),
    'recent',       count(*) filter (where created_at >= now() - interval '30 days'),
    'recent_people',count(distinct coalesce(user_id, guest_id::text)) filter (where created_at >= now() - interval '30 days'),
    'recent_users', count(*) filter (where created_at >= now() - interval '30 days' and user_id is not null),
    'recent_pages', count(*) filter (where created_at >= now() - interval '30 days' and detail = 'event_page'),
    'since',        min(created_at),
    'top',          (select coalesce(json_agg(x), '[]'::json) from (
                       select event_id, count(*) as n
                       from public.bw_usage_events
                       where kind = 'ticket_click' and created_at >= now() - interval '30 days'
                       group by 1 order by 2 desc, 1 limit 5) x)
  ) into tk
  from public.bw_usage_events where kind = 'ticket_click';

  select json_build_object(
    'total',        count(*) filter (where kind = 'app_install'),
    'recent',       count(*) filter (where kind = 'app_install' and created_at >= now() - interval '30 days'),
    'today',        count(*) filter (where kind = 'app_install' and created_at >= today_start),
    'signed_in',    count(*) filter (where kind = 'app_install' and user_id is not null),
    'platforms',    (select coalesce(json_object_agg(detail, n), '{}'::json) from (
                       select detail, count(*) as n from public.bw_usage_events
                       where kind = 'app_install' group by 1) x),
    'open_devices', count(distinct coalesce(user_id, guest_id::text)) filter (where kind = 'app_open' and created_at >= now() - interval '30 days'),
    'open_today',   count(*) filter (where kind = 'app_open' and created_at >= today_start),
    'since',        min(created_at) filter (where kind = 'app_install')
  ) into ins
  from public.bw_usage_events where kind in ('app_install', 'app_open');

  return json_build_object(
    'total_users', total_count,
    'recent_users', recent_count,
    'last_seen', last_seen,
    'total_guests', guests_total,
    'recent_guests', guests_recent,
    'converted_guests', guests_converted,
    'guest_sources', src,
    'avatars', av,
    'tickets', tk,
    'installs', ins
  );
end;
$$;
revoke all on function public.admin_usage_stats() from public, anon;
grant execute on function public.admin_usage_stats() to authenticated;
