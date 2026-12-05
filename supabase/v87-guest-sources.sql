-- v87: cleaner guest counts and where guests come from (5 December 2026).
--
-- 1. Bots and crawlers (GoogleOther, Googlebot, link previewers, headless
--    browsers and the like) are no longer counted as guests. The app skips
--    counting when it can tell it's running in a bot, and bw_track_guest
--    double-checks the request's user agent, which also covers older cached
--    copies of the app.
-- 2. A new guest's first visit records where they came from: the website that
--    linked to the app (its host name only, e.g. l.facebook.com) and any
--    utm_source / utm_medium / utm_campaign tags on the link. Nothing else.
--    The admin dashboard shows the top sources over the last 30 days.
-- Safe to run more than once.

alter table public.bw_guest_visits
  add column if not exists referrer_host text,
  add column if not exists utm_source    text,
  add column if not exists utm_medium    text,
  add column if not exists utm_campaign  text;

-- True when a request's user agent looks like a bot, crawler or link previewer.
create or replace function public.bw_is_bot_request()
returns boolean
language sql
stable
set search_path = public
as $$
  select coalesce(
    lower(nullif(current_setting('request.headers', true), '')::json ->> 'user-agent')
      ~ '(bot|crawl|spider|slurp|googleother|google-inspectiontool|headless|lighthouse|preview|facebookexternalhit|embedly|python|curl|wget|phantomjs)',
    false);
$$;
revoke all on function public.bw_is_bot_request() from public, anon, authenticated;

-- Tidy a tag or host name: trimmed, lower case, at most 100 characters,
-- only letters, digits and . _ - (anything else becomes -). Empty becomes null.
create or replace function public.bw_clean_tag(p text)
returns text
language sql
immutable
as $$
  select nullif(left(regexp_replace(lower(btrim(coalesce(p, ''))), '[^a-z0-9._-]+', '-', 'g'), 100), '');
$$;
revoke all on function public.bw_clean_tag(text) from public, anon, authenticated;

-- New guest visits go through bw_track_guest_v2, which also takes the source.
-- The original bw_track_guest(uuid) stays for older cached copies of the app;
-- both now skip bots.
create or replace function public.bw_track_guest_v2(
  p_guest_id     uuid,
  p_referrer     text default null,
  p_utm_source   text default null,
  p_utm_medium   text default null,
  p_utm_campaign text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_guest_id is null or auth.uid() is not null then return; end if; -- signed-in visits are tracked by bw_track_visit
  if bw_is_bot_request() then return; end if;
  update bw_guest_visits
     set visit_days = visit_days + case when last_seen_at::date < now()::date then 1 else 0 end,
         last_seen_at = now()
   where guest_id = p_guest_id;
  if not found then
    -- Simple flood guard: ignore new IDs beyond 500 an hour.
    if (select count(*) from bw_guest_visits where first_seen_at > now() - interval '1 hour') >= 500 then return; end if;
    insert into bw_guest_visits(guest_id, referrer_host, utm_source, utm_medium, utm_campaign)
    values (p_guest_id, bw_clean_tag(p_referrer), bw_clean_tag(p_utm_source),
            bw_clean_tag(p_utm_medium), bw_clean_tag(p_utm_campaign))
    on conflict (guest_id) do nothing;
  end if;
  delete from bw_guest_visits where last_seen_at < now() - interval '13 months';
end;
$$;
revoke all on function public.bw_track_guest_v2(uuid, text, text, text, text) from public;
grant execute on function public.bw_track_guest_v2(uuid, text, text, text, text) to anon, authenticated;

create or replace function public.bw_track_guest(p_guest_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform bw_track_guest_v2(p_guest_id);
end;
$$;

-- Where a guest came from, as one readable label: the utm_source tag if the
-- link had one, otherwise the linking site (well-known ones by name), otherwise
-- "direct" (typed in, a bookmark, or an app that doesn't pass a referrer).
-- Rows from before v87 recorded nothing and show as "not recorded".
create or replace function public.bw_guest_source_label(g public.bw_guest_visits)
returns text
language sql
immutable
as $$
  select case
    when g.first_seen_at < '2026-12-05 11:00+00' and g.referrer_host is null and g.utm_source is null then 'not recorded'
    when g.utm_source is not null then g.utm_source
    when g.referrer_host is null then 'direct'
    when g.referrer_host ~ '(^|\.)(facebook\.com|fb\.com|fb\.me)$' then 'facebook'
    when g.referrer_host ~ '(^|\.)instagram\.com$' then 'instagram'
    when g.referrer_host ~ '(^|\.)reddit\.com$' then 'reddit'
    when g.referrer_host ~ '(^|\.)(t\.co|twitter\.com|x\.com)$' then 'x'
    when g.referrer_host ~ '(^|\.)google\.[a-z.]+$' then 'google'
    when g.referrer_host ~ '(^|\.)bing\.com$' then 'bing'
    when g.referrer_host ~ '(^|\.)duckduckgo\.com$' then 'duckduckgo'
    when g.referrer_host ~ '(^|\.)(threads\.net|threads\.com)$' then 'threads'
    when g.referrer_host ~ '(^|\.)bsky\.app$' then 'bluesky'
    else regexp_replace(g.referrer_host, '^(www|m|l|lm)\.', '')
  end;
$$;
revoke all on function public.bw_guest_source_label(public.bw_guest_visits) from public, anon, authenticated;

-- Admin dashboard: as v78, plus guest_sources (top 8 over the last 30 days).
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
  if not exists (
    select 1 from public.user_roles ur
    where ur.user_id::text = auth.uid()::text and ur.role = 'admin'
  ) then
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
