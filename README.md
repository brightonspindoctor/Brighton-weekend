# Brighton Weekend

A mobile web app for finding gigs, comedy, club nights and theatre in Brighton
& Hove, and making plans with friends. It lives at
<https://brightonweekend.co.uk> (GitHub Pages) and can be installed to a
phone's home screen.

## What it does

- **Discover:** this week's events (Monday–Sunday) at the venues you follow,
  day by day, with quick chips for *Tonight* (from 5pm), *This weekend* (Friday to
  Sunday) and *Next 7 days*. New events since your last visit show as a one-line
  summary you can open. Tapping a promoter's sticker shows only their gigs.
- **Not music:** works like Festivals: choose Comedy, Theatre & musicals, Board
  games, Pub quizzes, Pub events or Other, and every upcoming event of that type
  is listed in date order at any venue (the venues in Settings only shape
  Discover). Anything listed here is left off Discover. Theatre & musicals takes
  plays, musicals and dance; workshops, courses and kids' shows go under Other.
  Theatre Royal, The Old Market and Brighton Dome label each show themselves, and
  their label decides (`venue_label`). Elsewhere, outside Theatre Royal's and
  Komedia's own programmes, an event needs a clear sign in its title that it isn't a gig
  (`notMusicKind` in `index.html`). Board games also takes every listing from
  The Dice & Meeple, Brighton Pub Boardgamers and Dice Saloon (Dice Saloon's
  kids' club goes under Other). Ghost walks and ghost tours are left out.
- **Event cards:** Get tickets up front; Add to calendar, Share and Add a genre
  sit behind the ⋯ button. Friends' counts show only when someone's interested or
  going. Listing markers such as "\*\*FREE ENTRY\*\*" become badges ("Free",
  "Extra show") and titles written in capitals are tidied (`scripts/prepare-events.py`).
- **Festivals:** a separate UK festival feed through the end of the next calendar year,
  with a Brighton location filter and festival-type filters. Festivals never enter the
  normal event feed, but can still be marked Interested or Going and appear in Happenings.
  A festival stays listed until its last day, so multi-week ones show while they're on.
- **Search:** by dates and venues (starting on this weekend at the venues you
  follow), artist, promoter or festival.
- **Commitments:** mark any event *Not for me*, *Interested* or *Going*.
- **Guests:** anyone can browse without a login. Marking events, Happenings and
  adding events ask for a free login, and the app carries out what they tried
  once they've signed up.
- **Crew and Happenings (v82):** everyone has a unique @handle (made from
  their name, e.g. `jonny-4821`, and changeable in Settings). You add someone
  by typing their exact handle, or by opening their crew link (`?crew=handle`),
  and they accept or decline in Settings → Your crew. Looking someone up shows
  only their name, handle and icon; lookups and requests are limited to 30 an
  hour. A declined request still shows as sent to the sender. Happenings shows
  what your crew are interested in or going to, with your crew at the bottom.
  Groups were retired in v82: everyone who shared a group was put in each
  other's crew, and old `?group_invite=` links now just say so.
- **You might like:** the top of Happenings suggests up to three events in the
  next six months by the same bands, or in the same genres, as things you've
  marked Interested or Going. Bands are matched on the title; genres only when
  both events have a known genre. *Not for me* on a suggestion stops that act
  being suggested again. Shuffled each time the app is opened; hidden when
  nothing matches. Shown even if your crew is empty. Settings → Suggestions
  switches them off on that device (`bw_recs_off` in localStorage).
- **Community genres:** a music or club night with no genre has *Add a genre*
  in its ⋯ menu. Signed-in users pick from the fixed genre list
  (`GENRE_ORDER`); the most-picked genre shows for everyone. Genres from the
  listings or the tagger always win.
- **Community events:** signed-in users can add events that are missing.
  Anyone can report one from its ⋯ menu; reports go to the admin page, where
  the event can be removed (Online Safety Act; records and review dates are in
  the online safety records doc in the project).
- **Settings:** venues and days, colour scheme (*Seafront after dark* or
  *Seafront by day*), profile icon, your crew (handle, add someone, requests, crew list),
  suggestions on or off, privacy (*Count my visits*: off
  means no guest ID and no visit or ticket-tap counting from that device),
  account, install the app.
- **Messages:** confirmations and errors use in-app toasts and dialogs, not the
  browser's pop-ups. The Welcome back screen only appears when friends have new
  plans, someone joined your crew or someone has asked to join it. Settings
  shows a dot while a crew request is waiting.

## How it's built

| Part | Where |
|---|---|
| The app | `index.html`, one self-contained file: markup, styles (`<style id="bw-styles">`) and logic (`<script id="bw-app">`) |
| Design system | `DESIGN-SYSTEM.md`; `design-system.html` renders every token and component with the app's live stylesheet |
| Event and other pages | `e/<id>/` (with `event.ics`), `this-weekend/`, `tonight/`, `gigs/`, `comedy/`, `club-nights/`, `theatre/`, `venues/` and `sitemap.xml`, built daily by `scripts/build-event-pages.py`, which also writes `pages.css`. `about.html`, `privacy.html`, `terms.html` and `404.html` use the same stylesheet |
| Avatars | `profile-icons/` (the chosen artwork) → `profile-icons/standardized/` (what the app shows), built by `scripts/standardize-avatars.mjs`. See `AVATAR_CREATION.md` |
| Offline caching | `sw.js` (caching only; it doesn't change the page) |
| Sign-in, crew, commitments | Supabase (Google, or an email link and code). Setup: `GOOGLE-SIGN-IN.md` |
| Database definition | `supabase/` (see below) |
| Supabase client library | `vendor/supabase-js-2.117.2.js`, a pinned copy served from this site (no CDN). To upgrade, replace the file and update the filename in `index.html`, `admin.html` and `sw.js` |
| Font | `fonts/plus-jakarta-sans-latin.woff2`, served from this site |
| Event listings | `events.json`, generated by the scrapers below |
| Festival listings | `festivals.json`, generated daily from Fezzy with eFestivals as a secondary discovery source |
| Usage dashboard | `admin.html`: users, guests, avatar switches, Get tickets taps and app installs (v78: the browser's `appinstalled` event on Android and computers; on iPhones and iPads the first open from the home screen) |

## Event data

`.github/workflows/weekly-events.yml` refreshes the listings **once a day**,
normally soon after 01:17 (Europe/London), with backup start times at 05:17,
09:17 and 13:17 because GitHub sometimes starts scheduled runs hours late (a
backup run stops straight away if the day's refresh is done). It also runs on
manual dispatch and whenever a scraper file changes on `main`. It runs:

1. `scripts/scrape-events.py`: the venue websites in `event-sources.json`
   (structured Event data first, visible event cards as a fallback). Komedia's
   listings are filed by Komedia's own booking feed (Ticketsolve), which says
   whether each show is comedy, music, a club night or a kids' show.
2. `scripts/scrape-discovery.py`: Visit Brighton, Eventbrite, Ticketmaster,
   Skiddle, Rival Cults and the promoters, filtered back to known venues.
3. `scripts/prepare-events.py`: cleans titles, normalises times to HH:MM,
   drops doors times posing as finish times, removes headings and buttons read
   as events (`scripts/listing_rules.py`, shared with the scrapers and the
   validator), applies `excluded-events.json`, leaves out Patterns' recurring
   nights and merges duplicates: the same show from two sources, two listings
   sharing one show's ticket link, and Brighton Dome's comedy festival listings
   of shows that are on at Komedia. Talks the
   listing filed as something else are filed as Talk when the title says so
   ("In Conversation", "Q&A", "Interview", "Podcast", "Book Tour"), so they
   show under Not music → Other (or Pub events at a pub).
4. `scripts/check-tickets.py`: follows each event's ticket link as close to
   buying as it can (a listing page → the event's card → its booking button →
   the seller, at most three steps) and marks shows **Sold out** only when a
   page says so: the seller's structured data gives every ticket type as sold
   out (on DICE, every type on the waiting list), or the event's page or its
   card on the venue's listings has a "Sold out" / "Fully booked" label and no
   live booking button. Seller data saying tickets are on sale wins over a
   label. Results are kept in `ticket-cache.json`: events in the next three
   weeks are rechecked daily, later ones every four days, within a 20-minute
   limit. Pages that can't be read leave the event as it was. If this step
   fails, the day's listings are still published.
5. `scripts/tag-genres.py`: a genre only when the listing names it or
   MusicBrainz or Wikidata confidently knows the act (cached in `genre-cache.json`).
   The same lookup gives music events a Listen link (`spotify`, the artist's
   Spotify id) when MusicBrainz knows the act for certain, links it to exactly
   one Spotify artist, and the title is just that act (plus support acts,
   "Live + Signing" and the like). Otherwise there's no link, never a search.
6. `scripts/validate-events.py` and `scripts/validate-required-events.py`:
   refuse to publish a small or malformed file, or one missing the events in
   `required-events.json`.
7. `scripts/build-event-pages.py`: the shareable event pages and their
   calendar files, This weekend, Tonight, the Gigs, Comedy, Club nights and
   Theatre guides, a page per venue, and the sitemap.
8. `scripts/indexnow.py`: after the push, tells Bing (IndexNow) about new
   pages. The key is the `<32 hex characters>.txt` file in the repo root.

An event's identity is **venue + date + title + start time**, so separate
sessions of the same show on one day are kept (a "Matinee" or "Later Set"
listing is never merged into the plain one unless both give the same time).
Event `id`s never change once published, because saved Interested/Going
choices, the "new since your last visit" summary and shared links use them:
a merged duplicate's id is kept in `also_ids`, and the kept listing takes the
id from the last published `events.json` (`prepare-events.py` reads it from
git).

Source notes: `EVENT-DATA-SOURCES.md`.

### Festival data

`.github/workflows/festivals.yml` refreshes `festivals.json` daily (soon after
02:37, with a backup at 10:37). The scraper
uses Fezzy as the primary discovery source and eFestivals as a music-festival
cross-check, deduplicating by festival name, date and location. Each Fezzy
page's "Official site" and this year's "tickets" links are followed: the
ticket button goes to the festival's own ticket page (or its official site,
kept as `official_url`), and when the official site's schema.org data gives
this edition's dates for a festival of the same name, they replace Fezzy's
(`dates_from: "official site"`), and any performers it lists become the
festival's `lineup` (used when festival-headliners.json has no acts for it).
Ticking acts you saw is for signed-in users only. Ids stay the same when a date moves by up to
45 days. Sport and
outdoor events are left out by their title. Hand-confirmed Brighton festivals
are in `brighton-festivals.json`. Announced headliners are kept by hand in
`festival-headliners.json`, keyed by festival id (so they only show for that
edition), each with its source. The same file can list the other announced
acts (`acts`, with `acts_source`): headliners show on the card, and tapping the
card opens the rest A to Z (a leading "The" is ignored). For a multi-day
festival, `days` (with `days_source`) maps each date to the acts announced for
it, headliners included; the opened card groups acts by day, with undated acts
under "Day not announced". Once a festival has started, signed-in users can tick
the acts they saw (`bw_acts_seen`, v86; only the person who ticked sees them).
The app reads the file directly, so a change shows as soon as it's merged. The published window runs from today to 31
December of the following year. Festival ids start with `festival:`, so their
Interested/Going choices use the same `event_interest` table without mixing
festivals into `events.json`.

## Database (Supabase)

- `supabase/schema.sql` is the reference for what is running (exported on
  5 October 2026, with v74 and v75 folded in).
- The numbered files are the change history. `v70` (invite previews), `v72`
  (guest visits), `v73` (venue list) and `v76` (usage counts) are live but not
  yet folded into `schema.sql`. `v77` (reports of community events and an
  hourly pg_cron clean-up) is new: run it in the SQL Editor if it isn't live.
- `v82` (Crew) replaces groups. `v83` drops the group tables and functions;
  run it 30 days after v82, once Crew has been checked.
- `v84` adds read-only `*_named` views (e.g. `crew_named`, `usage_events_named`)
  that show display names next to user IDs in the Table Editor. The app can't
  read them.
- `v85` (tidy-up, 5 November 2026): the hourly clean-up also clears crew
  lookups after a day and declined crew requests after 6 months; handles
  change only through `bw_set_handle`; drops the unused `bw_set_profile_icon`
  and `bw_custom_events_venue_idx`; and makes the policies call `auth.uid()`
  once per query.
- `v86` (acts seen, 14 November 2026): `bw_acts_seen` holds the festival acts
  each person ticked as seen, read and written only through
  `bw_my_acts_seen` and `bw_set_act_seen` (at most 3,000 ticks each); rows go
  with the account.
- `v87` (guest sources, 5 December 2026): bots and crawlers are no longer
  counted as guests (checked in the app and again by `bw_track_guest` from the
  user agent). A new guest's first visit records the linking site's host name
  and any `utm_source` / `utm_medium` / `utm_campaign` tags on
  `bw_guest_visits` (via `bw_track_guest_v2`); the admin page lists new guests by source for 30 days.
- `v88` (data-centre filter, 20 December 2026): guest visits from cloud,
  hosting and scanner networks aren't counted, whatever their user agent says.
  `bw_is_bot_request` checks the caller's IP against `bw_datacenter_ranges`,
  which `.github/workflows/datacenter-ranges.yml` refreshes every Monday from
  RIPEstat and Palo Alto's published scanner ranges. IPs are compared, not stored.
- `v89` (missing venues, 27 December 2026): Alexandra Palace and Brighton Beach
  can be picked when adding a community event.
- `v90` (admin two-factor, 27 December 2026): once an admin sets up an
  authenticator app on `admin.html`, the admin functions need its code as well
  as the password.
- Backups: an encrypted copy every night once two secrets are set; see
  `BACKUPS.md`.
- When you change the database, add a new numbered file, run it in the
  Supabase SQL Editor and update `schema.sql`. When a venue is added, update the
  venue list in the database along with `VENUES` in `index.html`.

## Making changes

- When you change `index.html`, bump `VERSION` in `sw.js` and the matching
  `sw.js?v=` number at the end of `index.html`, so installed copies drop
  their old cache.
- Follow the rules at the end of `DESIGN-SYSTEM.md`: tokens not hex values,
  no `!important`, no inline styles, and reuse `eventCard()`.
- Earlier changelogs and notes are in the git history.
