-- v88: ignore guest visits from data centres (20 December 2026).
--
-- Some scanners and crawlers pose as ordinary Chrome on Windows, so the
-- user-agent check in v87 lets them through (on 20 Dec, five "guests" from
-- Google Cloud and Palo Alto Networks). bw_is_bot_request() now also checks
-- the visitor's IP address against bw_datacenter_ranges: the address ranges
-- of cloud and hosting providers and of known scanners. The address is only
-- compared, never stored.
--
-- The ranges are loaded by .github/workflows/datacenter-ranges.yml
-- (scripts/update-datacenter-ranges.py) every week. While the table is empty
-- only the user-agent check applies.
-- Safe to run more than once.

create table if not exists public.bw_datacenter_ranges (
  net        cidr primary key,
  source     text not null,
  updated_at timestamptz not null default now()
);
alter table public.bw_datacenter_ranges enable row level security;
revoke all on table public.bw_datacenter_ranges from anon, authenticated;
create index if not exists bw_datacenter_ranges_net_gist
  on public.bw_datacenter_ranges using gist (net inet_ops);

-- The caller's IP address: Cloudflare's cf-connecting-ip header, else the
-- first x-forwarded-for entry. Null when neither is there or it isn't an IP.
create or replace function public.bw_request_ip()
returns inet
language plpgsql
stable
set search_path = public
as $$
declare
  h json := nullif(current_setting('request.headers', true), '')::json;
  raw text;
begin
  if h is null then return null; end if;
  raw := btrim(coalesce(nullif(h ->> 'cf-connecting-ip', ''),
                        split_part(coalesce(h ->> 'x-forwarded-for', ''), ',', 1)));
  if raw = '' then return null; end if;
  return raw::inet;
exception when others then
  return null;
end;
$$;
revoke all on function public.bw_request_ip() from public, anon, authenticated;

-- True when a request looks like a bot: a bot-like user agent (v87), or an
-- address in a data-centre range.
create or replace function public.bw_is_bot_request()
returns boolean
language plpgsql
stable
set search_path = public
as $$
declare ip inet;
begin
  if coalesce(
       lower(nullif(current_setting('request.headers', true), '')::json ->> 'user-agent')
         ~ '(bot|crawl|spider|slurp|googleother|google-inspectiontool|headless|lighthouse|preview|facebookexternalhit|embedly|python|curl|wget|phantomjs)',
       false) then
    return true;
  end if;
  ip := bw_request_ip();
  return ip is not null
     and exists (select 1 from bw_datacenter_ranges r where r.net >>= ip);
end;
$$;
revoke all on function public.bw_is_bot_request() from public, anon, authenticated;

-- Fix the linter's "search_path not set" warnings on the v87 helpers.
alter function public.bw_clean_tag(text) set search_path = public;
alter function public.bw_guest_source_label(public.bw_guest_visits) set search_path = public;

-- Remove the five scanner "guests" of 20 December (18:00–20:00 UTC: Google
-- Cloud, Iowa, and Palo Alto Networks, Illinois). The only real guest that day
-- arrived at 11:00.
delete from public.bw_guest_visits
 where first_seen_at >= '2026-12-20 18:00+00' and first_seen_at < '2026-12-20 20:00+00'
   and converted_at is null;
