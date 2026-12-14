# Handover: a dedicated partner-route model (v6_api, PR 2920)

Written 2026-12-14 for the next agent. Sources: the session that built c2corg/v6_api PR 2792 (merged) and PR 2891
(open), the PR 2920 description, the git history, and the exploratory artifact. Everything marked **verified** was
checked against code, GitHub or the live APIs during that session. Revised the same day after a review with the owner:
section 8 is the agreed plan.

**Start here**: section 8 (the plan and its steps), then section 9 (repo rules that will block a push otherwise).
Sections 3-7 are background: why the catalogue was dropped, what it looked like (to borrow code from), the matcher and
the report's numbers. Section 7 records options of 2026-12-08, some superseded by section 8.

Contents of this folder (the orphan branch):

| File | What it is |
| --- | --- |
| `HANDOVER.md` | this document |
| `partner-routes-and-c2c.artifact.html` | the exploratory report "Partner routes and c2c waypoints: is linking them worth it?" (2026-11-28), saved byte for byte (version `1795891497-2d0e`, 280 lines) |
| `partner-routes-before-after.svg` | three panels: before (master), the scrapped catalogue (+3 tables, +3 jobs) and the lighter alternative (4 columns) |
| `scrapped-catalogue-design/patches/` | the 8 commits of the scrapped catalogue as `git format-patch` files (apply them to `505bfe4`) |
| `scrapped-catalogue-design/drop-commit/` | the commit that dropped the catalogue (`b771c1e`), for reference |
| `test-env-sandbox.md` | how the test environment was built in the sandbox (Docker, PG 18 + PostGIS, Redis, Elasticsearch) |

Open the artifact HTML in a browser (it loads one Google Fonts stylesheet, IBM Plex, nothing else). Its live copy is the
claude.ai artifact `93mX4bH7uqsEKMk31Tuw8B` (owner only); the `?sk=` share key of the link the owner pasted is deliberately
not copied here.

---

## 1. The mission and the decision to reverse

The owner (GitHub `eddy-geek`, Camptocamp) wants, in their words:

> I want to revert this decision and actually have a dedicated partner route table with an as-close-as-possible model for
> c2c and partner routes, to simplify integration on the ui side. With the current design the facts of a route
(grades, orientations, height gain, start, summits) live in the outings' JSON and have to be re-derived per
request; the UI wants one object per route, comparable to a c2c route; and the per-route waypoint links (section 4.3)
need a home.

"This decision" to be reverted is the one written in the description of PR 2792:

> The first version of this PR had a catalogue of partner routes (`partner_routes`, `partner_outing_routes`,
> `partner_route_documents`, a details crawl, stored c2c route matches). The tables were dropped: the route data is
> repeated on the outings instead (about 10 outings per topo once backfilled, a few MB a year), and a partner route is
> derived from `partner_outings.routes` and the waypoint links when asked for (`GET /partner-routes`, below). The UI
> groups by route id and takes the most recent outing for an up-to-date title.

So the next step is a **real `partner_routes` table whose columns and API shape are as close as possible to a c2c
route**, so that the UI can render a partner route with the components it already has for c2c routes. PR 2920
(branch `feat/partner-route-facts`, by the owner) is the current vehicle: it already carries "facts" of the routes in
c2c vocabulary, but inline in the outings. Decided: the table is built on the PR 2920 branch, after PR 2891 is
merged (section 8).


## 2. State of the world on 2026-12-14

| Item | State |
| --- | --- |
| c2corg/v6_api PR 2792 `feat(partners): routes, waypoint links and skitour GPX of the partner outings` | **merged** to `master` (merge commit `390b4a7e`) |
| PR 2891 `feat(partners): label the nearby outings of a route or a waypoint by relation (route, summit, nearby)` | **open**, base `master` (it was stacked on 2792), 4 commits, +1187/-66 over 10 files, **203 commits behind master, conflicting** (`mergeable_state: dirty`): one file, `web/openapi.py` |
| PR 2920 `feat(partners): facts of the routes, in c2c's vocabulary, inline in the outings` | **open**, 1 commit (`cc74647`), 29 files, +1899/-62, **120 commits behind master, conflicting** (`mergeable_state: dirty`): one file, `web/openapi.py` |
| c2corg/c2c_ui issue 5550 | open: the UI work for `for_route` / `for_waypoint` / `relation` (PR 2891) |
| `master` | `60f76aec` at the time of writing. Since the merge of 2792 it also has: the partner outings backfill (`cf69390d`, routes, waypoint links and GPX of the older outings), `fix(partners): match partner routes on real titles (#2905)` (`404724e4`, matcher rewrite), several waypoint linking fixes, and new git hooks (section 9) |

What `master` has today for partner routes (**verified** on `origin/master`):

- `partner_outings.routes` (JSONB, nullable): `[{"id": "<route id on the site>", "title": "...", "url"?: "..."}]`, main
  route first. NULL = not read this run (kept on upsert via `COALESCE`), `[]` = read, none.
- `partner_outing_waypoints(outing_id, document_id, role summit|start|end|hut, position, method, score, matched_at)`,
  one migration `b8d4f2a6c1e9` for both (the only revision of the branch after the squash).
- `GET /partner-routes` (`views/partner_routes.py`, 498 lines): routes derived at request time, grouped by
  `(source, route id)` from the outings linked to a c2c waypoint (`w=`) or a c2c route (`r=`). It is **not** a general
  listing: `parse_params` requires `w` or `r` (`w or r is required`), refuses both together, and has no default date
  window. Kept that way: no general listing is planned (section 8).
- `partners/route_matching.py` (316 lines, pure, no DB): title matcher partner route to c2c route (section 5).
- skitour GPX tracks, `partners/places.py`, `jobs/partner_waypoints.py`, `jobs/partner_tracks.py`,
  `jobs/backfill_partner_outings.py`.
- Docs: `docs/partner-outings.md` ("Partner routes", "GET /partner-routes", "Waypoints of the outings", "Backfill
  (temporary)": the backfill is documented as temporary).

What PR 2920 adds (from its description; **not re-read in code** by the author of this handover):

- Each entry of `partner_outings.routes` can carry `facts`: elevation_min/max, height_diff_up/access,
  mtb_height_diff_portages, route_length (m), orientations, ski_rating_min/max, `ratings` (grades on a c2c scale:
  global_rating, rock_free_rating, rock_required_rating, ice_rating, mixed_rating, engagement_rating, ski_exposition...),
  `grades_raw` (scales c2c lacks, as written: CAI hiking `EE`, MTB `MC+/BC/S0`, snowshoe `MR`), `start`, `summits`.
- gulliver.it: reads every field of `mobile/routes?id=` per activity (it kept 6 fields, ski only); fixes a top altitude of
  `0` stored as 0 m, a descending ride with min above max, and climbing/crag/ferrata/ice using `alt` not `alt_top`.
- skitour.fr: one page of `/api/topos` per run (and per backfill step), cycling, cached as `topo:<id>`; gives ski rating,
  exposure (`expo` 1-4 mapped to `E1`-`E4`), alpine grade, orientation, height difference, start.
- `GET /partner-routes` serves the facts over the outings' columns.
- 2920 states on purpose "no new table: a route repeats a few times at most, and the outing is re-read and upserted anyway"
  (the opposite of the new direction), and says a route cached by the previous version is read again within the budget.
- Not in 2920: per-route waypoint links (a route inherits the links of all its outings; needs a `route_ref` on
  `partner_outing_waypoints` and per-topo summits from `/api/topo/{id}`), bivouak/gipfelbuch route pages, the UI route line.
  Also: the skitour `/api/topos` path is only tested on the documented example format and needs one run of
  `python -m c2corg_api.partners shapes skitour` with a valid key.

## 3. How the thread got here (timeline)

1. **2026-11-24..28**: the partner outings feature (PR 2792 started as a draft) harvests outings of skitour.fr,
   gulliver.it, bivouak.net, gipfelbuch.ch, skitourenportal.eu, on-ice.it. The first version of the PR adds a catalogue
   of partner routes. An exploratory report (the artifact in this folder) measures whether linking partner routes to c2c
   is worth it (section 6).
2. **2026-12-08**: the owner finds the PR too big (about 2k lines, 3.4k with tests) and asks if it can be lived without.
   A cost/value analysis is made with five alternatives (A-E: see section 7). Decision: drop the route tables, keep a
   `routes` JSONB on each outing, add `partner_outing_waypoints`, add skitour GPX, handle outings edited after creation.
   The agent re-added a route table too fast in the middle of that; the owner pushed back ("wow, you went a bit fast
   re-adding the route table, do we still cut in complexity here?") and the tables went again (commit `b771c1e`).
   The owner also asked for ids without duplicate urls: store `{id, title}` and build the url per source.
3. **2026-12-09**: waypoint links, evolution handling, reviews (Sonnet then Opus), migration squash into one revision,
   `GET /partner-routes` as a derived view (first pieces of a "route-first catalogue", also to port the matcher before
   it was dropped), then a "relation fold" (`for_route` / `for_waypoint`, `relation`) which was split into PR 2891 and
   trimmed (about 870 lines of duplicate tests and prose removed). PR 2792 merged afterwards.
4. **2026-12-10..12**: the backfill (`cf69390d`, 12-10), the matcher improvements (#2905, 12-11) and linking fixes land on
   master; on 12-12 the owner opens PR 2920 (facts inline in the outings).
5. **2026-12-14**: the owner decides to go back to a dedicated route entity and asks for this handover.

## 4. The scrapped design (the catalogue) and how to recover it

This is the design of the **first version of PR 2792**, kept in 8 commits. It is a working implementation (3044
insertions, 50 deletions over 51 files, about 1.9k lines of code and 0.9k of tests), not a sketch.

### 4.1 Recovery

The commits `192487d..abf08a2` are **not on master and not on any remote branch**: they exist in the agent's git
store and in the patch files of this folder. The patches apply cleanly to the merge base and reproduce the exact tree
of `abf08a2` (**verified**: `git am` on `505bfe4`, trees identical):

```bash
git switch -c recover/partner-routes-catalogue 505bfe4f        # master of 2026-12-08, the base of the patches
git am /path/to/scrapped-catalogue-design/patches/*.patch
```

Then read it, or port pieces onto current master with `git cherry-pick -n` of single files / `git diff 505bfe4f HEAD -- <path>`
applied by hand: master has moved a lot (253 commits since `505bfe4f`, the matcher was rewritten, `partner_outing_waypoints` exists).
The drop commit (`drop-commit/`, original `b771c1e`) shows what the adapters looked like when they stopped writing the
tables, which is the reverse of what to restore. Its parent is `c2d500e` (after the skitour GPX commit `f70fd8b`), not
`abf08a2`: it is a reference to read, it will not apply to the recovered tree.

**Do not reuse the revision ids** of the scrapped migrations (`d7a3c9e1f5b2`, `e5b1d4a8c7f3`, and `a3c7e1b9d5f2` of the
drop commit): a development database that ran them is stamped at one of them and needs
`alembic stamp c4e8a2f6d1b3` before `alembic upgrade head` (the PR 2792 description says so). Give a restored migration new
ids and rebase it on the current head (`b8d4f2a6c1e9` and whatever came after).

| Patch | Original | What |
| --- | --- | --- |
| 0001 | `192487d` | store the routes of the partner outings: models, migration `d7a3c9e1f5b2`, `jobs/partner_routes.py`, adapters give `HarvestedRoute` |
| 0002 | `9c18732` | keep the language, activities, start point and areas of routes |
| 0003 | `02d01f1` | read the start point, language and route pages of the sources (bivouak, gipfelbuch details) |
| 0004 | `6a2ea6d` | store the details and areas of routes in the harvest |
| 0005 | `0390be4` | `GET /partner-routes` (list) and the filters like the outings |
| 0006 | `5937385` | docs of the route details phase |
| 0007 | `ea0d7de` | match the partner routes to the c2c summits, routes and accesses: `jobs/partner_route_matching.py`, migration `e5b1d4a8c7f3` |
| 0008 | `abf08a2` | expose the matches and filter by c2c route or waypoint (`r=`, `w=`) |

Not in the patches (no commit has them; they exist only as the description of a brief in the thread): a **skitour topo details phase** via
`/api/topo/<id>` (sommets, refuges, depart, orientation, denivele, dif_ski, difficulte, gpx; at most 3 topos per run
because of the 1000 requests / 24 h quota) and a `partner_route_documents` to `partner_outing_waypoints` rename. Neither is in the branch history
(no commit has them): they were redirected before being committed. PR 2920's `/api/topos` paging is the modern version of the first.

### 4.2 Tables

Migration `d7a3c9e1f5b2` (schema `guidebook`):

`partner_routes`: `id` serial PK; `source` varchar(32) NOT NULL; `external_id` varchar(128) NOT NULL (the site's route id,
or a `name:...` key when the site gives none, gipfelbuch); UNIQUE `(source, external_id)`; `title` varchar(300) NOT NULL;
`lang` varchar(2); `url` varchar(500); `summit_name` varchar(200); `elevation_max` smallint;
`activities` activity_type[] NOT NULL default `{}` (the union of its outings; no GIN index because PostgreSQL 9.6 had no
operator class for enum arrays, which is moot on PG 18); `geom` POINT 3857 (summit or route point) with `geom_quality`
varchar(16) `summit|none` and a GiST index; `start_geom` POINT 3857; `area_ids` integer[] NOT NULL default `{}` with a
GIN index (areas of `geom`, else of `start_geom`); `details_status` `ok|failed|invalid`, `details_attempts` smallint NOT NULL default 0,
`details_fetched_at`; `first_seen_at`, `fetched_at` timestamptz default now().

`partner_outing_routes`: `(outing_id FK partner_outings ON DELETE CASCADE, route_id FK partner_routes ON DELETE CASCADE,
position smallint default 0)`, PK `(outing_id, route_id)`, index on `route_id`. `position` 0 is the main route (a skitour
outing can link several topos).

Migration `e5b1d4a8c7f3`: `partner_route_documents(route_id FK, role route|summit|access, document_id FK documents,
method manual|name|geom|name_geom, score real, matched_at)`, PK `(route_id, role, document_id)`; partial UNIQUE indexes
`one_route` and `one_summit` per `route_id`; index on `document_id`.

### 4.3 Jobs

- **`jobs/partner_routes.py`** (after the outings upsert in the harvest): upserts the routes by `(source, external_id)`,
  keeps what a new sighting lacks, links each outing to its routes only when the outing names routes in the run, assigns
  areas (`assign_areas`, as outings do). Rows are never purged with their outings.
- **`jobs/partner_route_details.py`** (a slow phase after the tracks, like `partner_tracks.py`): at most
  `partners.route_details_per_run` (3) pages per run, `partners.route_details_interval_seconds` (10 s at least) apart,
  its own transport and request budget, retries with backoff (4 attempts), a block (403, challenge) stops the phase,
  `details_status` ok / failed / invalid. Adapters opt in with `route_details_url(external_id, url)` and
  `parse_route_details(markup)` returning `lon, lat, elevation_max, summit_name`. bivouak.net read the topo page (2 per
  run, the site asks for 10 s), gipfelbuch.ch `/routen/<id>` for the summit point. skitour and gulliver had no phase.
- **`jobs/partner_route_matching.py`** (after the routes upsert, plus a CLI to backfill:
  `python -m c2corg_api.jobs.partner_route_matching <config_uri>`), cheap explainable rules:

| role | rule | method, score |
| --- | --- | --- |
| `summit` | the c2c summit waypoint with the same folded name and an altitude within tolerance (`partner_locations.matches`); within `SUMMIT_DISTANCE = 500` m of the route's `geom` when it has one | `name_geom` (metres), else `name` (exactly one waypoint) |
| `access` | the c2c `access` waypoints within `ACCESS_DISTANCE = 300` m of `start_geom`, the nearest `MAX_ACCESS = 2` | `geom` (metres) |
| `route` | among the c2c routes of the matched summit (main waypoint or association) sharing an activity, the best title (summit `title_prefix` included): Jaccard of the folded words, `MIN_SIMILARITY = 0.5`; none when two are within `AMBIGUITY = 0.1` | `name` (similarity) |

  The job replaces its own rows only; a `manual` row is never replaced nor deleted (the hook for a future moderation
  surface). A distance query used a GiST box (`ST_Expand` in EPSG:3857, a metre is up to 2 units below 60 N) then
  geography distance.

### 4.4 What each site gave as a route (adapter side)

| Source | Route concept | `external_id` | URL | Summit point `geom` | Start `start_geom` |
| --- | --- | --- | --- | --- | --- |
| skitour.fr | the topos of the outing (`topos[]` of `/api/sorties?c=1`), 0, 1 or several | topo id | `skitour.fr/topos/<id>` | no | `depart` of the outing when it links one topo |
| gulliver.it | the itinerary the report comments on (`comment_post_ID`) | WordPress post id | the report link without its date and id | no | its start point (route lookup, up to 24 per run) |
| bivouak.net | the topo in the breadcrumb of the detail page ("Sommet > Voie") | topo id | `topos/topo-<id>-...html` (the slug is ignored) | the map centre | no |
| gipfelbuch.ch | the route named under the summit in the listing | the id of `/routen/<id>` when the page read is about the same route, else `name:<summit>\|<altitude>\|<route>` (folded; one route can exist under both keys until a page is read). **On master every gipfelbuch route id is the name key** (`route_key`): the numeric id of the scrapped design is no longer produced, real urls carry a slug (`^/routen/(\d+)-`) | the page read for the summit | the summit (but the map of a report is often on the route: 5 of 29 matched summits were 1.5-4 km away) | no |
| skitourenportal.eu, on-ice.it | none (free titles) | no row | | | |

### 4.5 API of the scrapped design

- `GET /partner-outings` items got `routes: [{id, source, document_id, url, title, summit_name, lang}]` for both sides:
  `id` is `<source>:<external id>` (`c2c:<id>` for the routes a c2c outing is associated with, `url` null).
- `GET /partner-routes` (`a`, `bbox`, `act`, `sources`, `limit`, `offset`, `pl`; latest outing first): the same reference
  plus `activities`, `elevation_max`, `geometry` (`summit`, or `start`), `areas`, `outing_count`, `last_outing_date`,
  `credit`, and the matches as `documents`.
- Filters `r=<c2c route id>` and `w=<c2c waypoint id>` on both endpoints: the outings (partner and c2c) of that route, or
  of the routes whose summit or access it is. These were the filters the c2c pages needed.

### 4.6 Why it was dropped, and the cost list

Said by the analysis on 2026-12-08, all still true:

- **Size**: 1.9k lines of code plus 0.9k of tests for a feature whose first UX gain (recent partner conditions on a c2c
  summit page) needs only the summit link.
- **Crawl**: extra page reads on bivouak (10 s apart) and gipfelbuch with their own retry state; each site layout change
  breaks one more selector.
- **Duplicates**: gipfelbuch routes existed under a name key and an id key until a page was read.
- **Never purged**: no reconciliation of routes that vanish on the partner side.
- **Matcher upkeep**: thresholds (Jaccard 0.5, margin 0.1, 500 m, 300 m) need tuning as titles drift, and a quality report.
- **Licence**: fixtures with skitour topos are CC BY-SA topo-guide data; the outing data (text, photos, GPX) is CC BY-NC-ND.
- **Surface**: about 450 lines of API and OpenAPI.

Value that the catalogue did have, and that the owner now wants back: one object per route (title, facts, url, count of
outings, last date) without re-aggregating the outings; a stable place for per-route data; a place to hang a manual
correction (the `manual` method); and size (a few MB a year of repeated JSON vs one row per route).

## 5. The matcher on master (reuse it)

`c2corg_api/partners/route_matching.py` is the port of the old scorer, rewritten in #2905 (`404724e4`):

- Pure and DB-free. Titles folded to word sets (`places.full_key`: no case, accent, punctuation or elevation, Gulliver
  order put right), minus stop words in several languages; the compass is one word whatever the spelling ("Nord-Ouest",
  "nord ovest", "NW", "Nordwest" = `NW`); "voie normale" / "via normale" / "Normalweg" is one word; so is each kind of
  route ("arete" / "cresta" / "Grat").
- The words of the summit are removed from both sides (the partner route's summits, the summit its title names, the c2c
  `title_prefix`): left in, two routes of one summit look alike whatever their names. A title with no word left matches nothing.
- A c2c locale whose `title_prefix` names another summit than the title does neither matches nor blocks.
- Only c2c routes that share an activity with the partner route compete. Score = Jaccard of the two sets as an exact
  `Fraction`; best route wins if `score >= MIN_SIMILARITY (1/2)` and no other competitor is within `AMBIGUITY (1/10)`
  (a gap of exactly 1/10 is not within). Method name: `'name'`.
- It errs on the side of no match: **a wrong c2c route next to the conditions of a ski tour is a safety problem**, worse
  than none. Expected recall is low (section 6).

`views/partner_routes.py` finds the candidate c2c routes (main waypoint or associated waypoint of the partner route's
summits), merges are followed (`redirects_to`), and calls the matcher per request on the small set of one waypoint.
PR 2891 uses the same matcher for the `relation = route` label and caps the matched routes at 50 (`MAX_MATCHED_ROUTES`).

## 6. What the exploratory report found (the artifact)

Data of 2026-11-25..28: recorded fixtures, polite reads of the partner sites and about 800 cached requests to the
production c2c API. Small samples: rates are indicative (about plus or minus 10 points). The dev database extract is too
thin for this test (1,757 summits, 5,755 routes), so production was queried.

**Recommendation of the report**: link partner routes to c2c **summits** (waypoints), not to c2c routes; make the link
automatic only where two independent signals agree, store confidence and status; do not auto-link to c2c routes.

Key numbers:

- Summit links are reliable where the partner gives coordinates. skitour topos: 33 of 33 matched, name and nearest summit
  within 300 m agree in 27 of 27 where both exist (median distance 14 m). gipfelbuch 50%; gulliver 58% but only for the 24 routes looked up (9% for the 89 known only from a slug title);
  on-ice.it and skitourenportal.eu: 18-36% (no coordinates, many crags). All 347 sampled items: 33% (116).
- Route-level match is weak: 92 partner routes with a matched summit gave 14 confident route candidates (15%), of which
  7 correct, 4 plausible, 3 wrong or another route. One more scored 1.0 but was refused by the margin rule.
  Why: the c2c routes of a summit for an activity are few (median 5 for skitour summits, 1 for gipfelbuch and gulliver,
  none for 18 of 92) and names describe different things (an aspect, a start, a way); generic words ("versant", "face",
  "normale") are shared by unrelated routes; partner routes are often variants that c2c merges, or the reverse.
- Distinct routes versus outings: in a few days only 5-17% of outings share a route; over years they do (bivouak topo
  pages: Croix de Chamrousse 50 outings, Les Plagnes 32, Villard-Notre-Dame 17, Vallee Blanche 6; median 3-4 with a long
  tail). So route aggregates need the backfill and mostly pay on popular routes. (The owner's own estimate on
  2026-12-08: 10 outings per topo once backfilled, 50+ over ten years for the most popular skitour route.)
- Ambiguity: 8 of 347 names had two or more c2c candidates; 10 of 347 names are not summits or passes (huts, access
  points, crags): **the link must allow any waypoint type**. The start point matches a c2c `access` waypoint within 300 m
  in 23/31 (skitour) and 11/24 (gulliver) cases: a useful second signal, not unique.
- The partner's own link can be wrong (the author picks the topo): skitour outing 188900 "Dome des Rousses, croupe nord"
  links the topo "Pic du Lac Blanc, Par le tunnel".
- The report's data model options: A `partner_routes` standalone; B plus `partner_route_waypoints(route_id, waypoint
  document_id, method, confidence, status auto|confirmed|rejected, checked_at)`; C plus a c2c route link table (needs a
  human queue); D no table, a geo query. Its proposed path: merge A, D behind a flag if summit pages need it soon, then B
  with two-signal automatic filling, **not C now**.
- Caveat: gulliver.it answers a Cloudflare challenge from the sandbox, so only its recording was used. The skitour key of
  that session was invalid on 2026-11-28, so topos were read from public pages. The report's scripts were not committed.

**Tension to settle with the owner**: the report advises against route-to-route matching (precision), while the owner
now wants partner routes modelled like c2c routes "to simplify the UI". These are compatible if the UI shows partner
routes **next to** c2c routes (both attached to the same waypoint, same row layout) rather than as the **same** route.
Matching stays an optional enhancement (a badge "also on skitour.fr").

## 7. Options considered on 2026-12-08 (for the record, partly superseded by section 8)

| | Idea | Verdict at the time |
| --- | --- | --- |
| A | derive at read time: outings by waypoint, group by route id, take the most recent outing's title, small on-the-fly matcher | **chosen** (it is what master has) |
| B | store the partner route to c2c route link (`partner_route_documents`) | later, if the matcher needs corrections or the read-time cost shows |
| C | put the matched c2c route id in each `routes` JSON entry | rejected: denormalised, stale when c2c changes |
| D | compare GPX tracks to c2c route geometry (buffer overlap) | later, a precision booster where tracks exist (gulliver, skitour) |
| E | one "nearby" query that labels each result `same_route / same_summit / nearby` | **chosen** (PR 2891, `relation`) |

The 4-column variant in the SVG (route_ref, route_title, route_url, waypoint_id, optional start_geom on `partner_outings`)
is what the JSONB approach replaced; skitour can link several topos per outing, hence a list.

## 8. The plan (agreed with the owner on 2026-12-14)

Goal: a `partner_routes` row that a UI component written for a c2c route can display with few changes, **without
growing back the scrapped catalogue** (the owner's pushback of 2026-12-08 still applies: no crawl, no new endpoint mode,
no link tables unless a need shows).

### 8.1 Decisions

| | Decision |
| --- | --- |
| Vehicle | **One branch, one PR: PR 2920** (`feat/partner-route-facts`), rebased on master after 2891 is merged, the table added as new commits replacing its inline storage of facts, then retitled (e.g. `feat(partners): a table of the partner routes, in c2c's vocabulary`). 2920 has one conflict with master (`web/openapi.py`) and one with 2891 (`views/partner_routes.py`), **verified** with `git merge-tree` |
| Facts storage | **One JSONB `facts` column keyed by c2c `Route` column names**, values checked against `models/enums.py` on write. Typed columns only where a filter needs them: `activities` (and `elevation_max` if a sort or filter wants it). 2920's `facts` dict maps onto it almost unchanged |
| API | **The 2891 call carries the route cards**: with `for_route` / `for_waypoint`, `GET /partner-outings` answers `items` plus a `routes` list. `GET /partner-routes` stays as on master (`w=` / `r=`), **no general listing mode** (no UI page browses partner routes by area) |
| Link outing to route | **Keep `partner_outings.routes[].id`**; the table's key `(source, external_id)` is that id. No `partner_outing_routes` table |
| Crawl | **None**: facts come from the listing / API pages 2920 already reads (skitour `/api/topos`, gulliver route lookups). No `route_details_*` phase |
| Matching to c2c routes | **At read time** with `partners/route_matching.py`, as master and 2891 do; no stored match (section 5: precision first) |
| Per-route waypoint links | **Later PR** (see 8.4) |

**c2c route model to mirror** (`c2corg_api/models/route.py`, class `Route`; **verified** columns): `activities`
(array), `elevation_min`, `elevation_max`, `height_diff_up`, `height_diff_down`, `route_length`, `difficulties_height`,
`height_diff_access`, `height_diff_difficulties`, `route_types`, `orientations`, `durations`, `lift_access`, `ski_rating`,
`ski_exposition`, `labande_ski_rating`, `labande_global_rating`, `global_rating`, `engagement_rating`, `risk_rating`,
`equipment_rating`, `ice_rating`, `mixed_rating`, `exposition_rock_rating`, `rock_free_rating`, `rock_required_rating`,
`aid_rating`, `via_ferrata_rating`, `hiking_rating`, `hiking_mtb_exposition`, `snowshoe_rating`, `mtb_up_rating`,
`mtb_down_rating`, `mtb_length_asphalt`, `mtb_length_trail`, `mtb_height_diff_portages`, `rock_types`,
`climbing_outdoor_type`, `slackline_*`, `public_transportation_rating`, plus `main_waypoint_id`, and per-locale
`title`, `title_prefix`, `slope`, `remarks`, `gear`... Also `calculated_duration`, `glacier_gear`, `configuration`; per-locale also `route_history`,
`external_resources` (`title` itself belongs to `DocumentLocale`). PR 2920 named most of its `facts` keys after these
columns (`ratings` uses the c2c enum values; scales c2c lacks stay in `grades_raw` as text), but not all of them:
`ski_rating_min/max` (c2c has one `ski_rating`), `start`, `summits` and `grades_raw` are not c2c columns. Reuse that
vocabulary and the `enums` of `c2corg_api/models/enums.py`.

Note: c2c's single `ski_rating` is the hardest passage: store 2920's `ski_rating_max` under `ski_rating`, keep
`ski_rating_min` as is in `facts`.

### 8.2 PR 2891: the API the c2c route and waypoint pages use

PR 2891 (`GET /partner-outings?for_route=` / `for_waypoint=`, each item with `relation` `route|summit|nearby` and, for
`route`, `match: {document_id, title, score}`) is what c2corg/c2c_ui#5550 plans to call from the route and waypoint
pages (`RecentOutingsBox.vue`, `use-close-partner-outings.ts`). The table serves it, it does not compete with it.

How it works (**verified** on its diff, `views/partner_routes.py` `analyse` and `routes_matching`, shared with
`GET /partner-routes`): for `for_route` it reads every stored outing linked (role `summit`) to the main waypoint and the
associated waypoints of the route, groups their `routes[]` by `(source, id)`, takes the most recent title, runs the
matcher per group, then selects the outings whose `routes` contain a matched id (JSONB containment, no index yet), at
most 50 matched routes. Costs documented: +3 queries (`for_waypoint`), up to +10 (`for_route`). No schema change.

What the table changes for it:

- **Outing items keep their shape** (`relation`, `match`): #5550 is written against it. The answer only gains the
  `routes` list (one item per partner route named by the returned outings: the route shape of 8.3) so the UI renders
  route cards and attaches each outing to its card by `routes[0].id`, in **one request**. The cards and the `route`
  relation agree by construction (same rows).
- `analyse` reads the distinct `partner_routes` rows of the waypoints (title, activities, facts) instead of grouping
  outings; the matcher gets the route's `activities` from the row (union of its outings).
- A GIN `jsonb_path_ops` index on `partner_outings.routes` serves 2891's containment and the derived `outing_count`.

### 8.3 Steps (commits on the 2920 branch)

0. **Merge 2891 first**: rebase on master (one conflict, `web/openapi.py`), mark ready, owner merges. #5550 waits on it.
1. **Rebase 2920** on the new master (resolve `views/partner_routes.py` against 2891).
2. **Table `guidebook.partner_routes`**, expand-only migration on the alembic head (`cd37b5fe8bad` at the time of
   writing, check again): `id` serial PK; `source`, `external_id`, UNIQUE `(source, external_id)`; `title`, `lang`,
   `url` (only when the adapter's `route_url` cannot build it: gulliver, gipfelbuch); `activities` activity_type[];
   `facts` JSONB; `start_geom` POINT 3857; `area_ids` int[] (GIN); `licence`; `first_seen_at`, `last_seen_at`,
   `facts_fetched_at`. Plus the GIN index on `partner_outings.routes`. No `outing_count` / `last_outing_date` columns:
   derive them, store only if measured slow. No purge in v1 (`last_seen_at` allows hiding later).
3. **Harvest writes the table**, in the transaction of the outings upsert: upsert by `(source, external_id)` with
   `COALESCE(excluded.x, stored.x)` per column (a sighting without facts keeps them; a newer title replaces the old
   one). Stop writing `facts` into `partner_outings.routes`; delete 2920's `_keep_stored_facts`. `routes` entries stay
   `{id, title, url?}`. Template: `jobs/partner_routes.py` of patch 0001.
4. **API**: route items shaped like a c2c route listing item (`document_id: null`, `type: 'r'`, `source`, `id`, `title`,
   `activities`, the facts under their c2c names flattened in the item, `geometry` (start), `areas`, `url`, `credit`,
   `licence`, `outing_count`, `last_outing_date`). Served by `GET /partner-routes?w=|r=` and as the `routes` list of
   `GET /partner-outings?for_route=|for_waypoint=`. No string `document_id`: the UI types it as a number for links.
   OpenAPI, `routes.txt`, contract snapshots.
5. **Fill the existing routes**: one `INSERT ... SELECT DISTINCT` over `partner_outings.routes` (title of the most
   recent outing), run once as a CLI, idempotent. Not in a migration (the API is deployed alone, `alembic upgrade head`
   runs while the old version serves). Facts arrive as the next runs read them; run
   `python -m c2corg_api.partners shapes skitour` with a valid key before relying on `/api/topos`.
6. **Docs**: `docs/partner-outings.md` ("Partner routes" says "a route has no row of its own"), the comments on
   `PartnerOuting.routes` and `HarvestedRoute`.

Caveats: gipfelbuch route ids are `name:` keys (section 4.4), so one route can appear twice if its summit name or
altitude varies; skitourenportal and on-ice give no routes. Licences: skitour topo-guide facts CC BY-SA 4.0, outing
data CC BY-NC-ND 4.0, hence `licence` per row.

### 8.4 Later, not in this PR

- Per-route waypoint links `partner_route_waypoints(route_id, document_id, role, method, score)` (the report's option B)
  fed by skitour `/api/topo/{id}` (1000 requests / 24 h): outings that name a topo but have no link would join the
  `summit` group of 2891.
- A stored c2c route match with a manual override (`partner_route_documents` of patch 0007), only if read-time
  matching shows its cost or needs corrections.

## 9. Constraints, conventions and gotchas (all **verified** in the session unless stated)

**Repo workflow**
- Conventional Commits for every commit and PR title: `<type>(<scope>): <subject>` lower case, imperative; branch names
  `feature/...` or `fix/...` (`CLAUDE.md` of v6_api). Open PRs as drafts while pushing; CI and CodeQL do not run on drafts.
- master now **refuses commits authored by Claude and generated branch names** (`claude/...`, `ccr-...`), twice: git hooks
  (`5ace93ba`, `scripts/check-authorship.sh`, installed with `uv run pre-commit install`) **and a CI job on every PR**
  (`.github/workflows/authorship.yml`), so skipping the hooks does not help. The fix is in the environment, not in git:
  set `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` to the owner's own identity in
  the owner's own cloud environment (`docs/claude-code-cloud.md`), keep a `Co-Authored-By` trailer for Claude, never invent
  an identity. The PR 2792 commits predate this rule (authored `Claude <noreply@anthropic.com>`, Unverified on GitHub).
- Only `gh api` works for PRs and issues (`gh pr` / GraphQL are blocked by the proxy). Update a PR body with
  `gh api -X PATCH repos/c2corg/v6_api/pulls/N -F body=@file.md`. Force pushes used
  `git push --force-with-lease=<branch>:<full-sha-of-the-remote-tip>`.
- Do not create a PR unless asked; do not push to a branch you were not given; comment on GitHub only when asked.
- History rewriting trick used on this feature: `git filter-branch --index-filter` over `origin/master..HEAD` to squash
  migrations, because `rebase -i` conflicts when a file is modified by many later commits.

**CI checks and rules that bit this PR** (read `README.md`, `CLAUDE.md`, `docs/claude-code-cloud.md` of master first)
- `scripts/check_migrations.py --base origin/master`: single alembic head; a new migration may not drop or rename
  anything the previous version uses (`op.drop_table`, `drop_column`, `DROP TABLE|COLUMN|SCHEMA` or `RENAME` in executed
  SQL; only `upgrade()` is read). Escape hatch, for a real contract step only: `# cd: allow-destructive <reason>`.
  New tables and nullable columns are fine (expand step). The API is deployed alone, `alembic upgrade head` runs while
  the previous version still serves.
- `ruff` is pinned (`ruff==0.17.7` on master, see `pyproject.toml`; 0.17.6 on the old branch): `ruff check c2corg_api es_migration` and `ruff format --check`. `alembic_migration/` is not
  linted by CI (445 legacy errors if you run it).
- Contract tests: every endpoint needs a `routes.txt` entry and a snapshot (rules in the main `README.md`, "API contract tests"; there is no contract README); warnings are errors in
  pytest (`filterwarnings = error`).
- Docs diagrams (`docs/architecture/src/*.json`, generated HTML, PNG) are rendered with Archify 3.3.2 only (see
  `docs/README.md`); the 3.3.5 schema rejects our JSON.

**Test environment** (`test-env-sandbox.md` in this folder, written for the 2026-12-08 base: it says Elasticsearch 8.19, master's
`docker/Dockerfile.elasticsearch` is now **Elasticsearch 9.6.0**, which CI builds; master also has `scripts/sandbox-up.sh` and
`docs/claude-code-cloud.md` for the dev stack, prefer them): PostgreSQL 18 + PostGIS 3.6, Redis 8.6, Elasticsearch with analysis-icu are required for every run (the test session rebuilds the ES index). Only one pytest session at a time
on the shared `c2corg_tests` DB and index (without `-n`; CI runs `pytest -n 4` with `--cov-fail-under=89`, a database per xdist
worker). `NAVITIA_API_KEY=test-key` like CI. Targeted suite used all along:
`pytest c2corg_api/tests/partners c2corg_api/tests/jobs c2corg_api/tests/views/test_partner_outings.py
c2corg_api/tests/views/test_partner_routes.py c2corg_api/tests/contract c2corg_api/tests/harvest
c2corg_api/tests/test_web_params.py c2corg_api/tests/test_app.py c2corg_api/tests/scripts -q -p no:cacheprovider --no-cov`
(2072 passed, 6 deselected at the merge of 2792). The full `c2corg_api` suite was last run (3037 passed, 1 xfailed) on an
early state of that branch: run it before a PR. Sandbox quirk: the venv's bcrypt wheel (free-threaded abi3t) did not load on
Python 3.15.0b4, patched by hand inside `.venv`: not a CI problem.

**Data and model rules that cost time**
- `partner_outings` upsert overwrites all non-key columns each run and re-reads the last `OVERLAP_DAYS = 2` days
  (outings are edited for a few hours after creation). Tri-state: `None` = not read this run, keep the stored value
  (`COALESCE(excluded.x, stored.x)`); empty (`[]` / `()`) = read, none, delete. Manual rows of link tables are never touched.
- `partner_lookups` caches site lookups (30 days); a cache hit must not erase what a fresh read had (a bivouak detail cached
  before topos existed erased routes once).
- Merged c2c documents: follow `redirects_to`; waypoint merges happen weekly in production. The link must allow any
  waypoint type (hut, crag, access).
- Dates: the listing span is 14 days by default, 31 at most, 366 with `w` (and with a resolved `for_route` / `for_waypoint`).
- Licences: skitour topo-guide data CC BY-SA 4.0; outing texts, photos and GPX CC BY-NC-ND 4.0 ("you may use them
  raw or compiled, respecting the licence": skitour.fr/api). Gulliver and skitour GPX are stored as simplified points
  (2000 at most), credited and linked, served only while the outing still links the file. Recorded fixtures keep only ids,
  coordinates and summit names (`test_fixtures_licence.py` checks it).
- Do not add `g=1` to the skitour listing: it filters to outings that have a GPX. The `gpx` key is present with `c=1`.

**Working method that worked** (the owner liked it, "keep dispatching to subagents"): a Sonnet agent implements from a
written brief; a Haiku agent runs the lint, test and migration checks independently (it also catches flaky tests: an EXPLAIN
assertion on a primary-key plan was removed that way); a Sonnet agent reviews read-only; one Opus pass for a final review
on big changes. Hold the push until the verification is green; one force-push; update the PR description after.

## 10. External facts verified during the session

**skitour.fr API** (verified live 2026-12-08 unless noted)
- Quota: 1000 requests per 24 h, 60 per minute per key. Unknown: whether public GPX downloads count (they need no key).
- `/api/sorties?c=1` carries `topos[]` (ids), `sommets[]`, `depart`, `gpx`. GPX files are public over HTTPS without a key;
  one real file was 5.2 MB (a Strava export), just under the 5 MiB read cap.
- `/api/topo/<id>`: sommets (id, name, altitude, coordinates), refuges, depart, orientation, denivele, dif_ski,
  difficulte, gpx. PR 2920 uses `/api/topos` pages instead (not verified with a real key yet).
- Skitour has the c2c-like fields the owner quoted for the Dome des Ecrins topo: Massif, Sommet, Orientation N,
  Denivele 2175 m, Difficulte de montee F, Difficulte ski 3.2 E2, Pente 35 degrees. 50+ outings over 10 years on a popular topo.
- The API key handed to the first session answered `INVALID API KEY` on 2026-11-28 (a later key worked).

**Route urls from an id alone** (HTTP status from the sandbox)

| Source | Buildable | Check |
| --- | --- | --- |
| skitour | `https://skitour.fr/topos/<id>` (`route_url` on master) | 200 |
| bivouak | `https://www.bivouak.net/topos/topo-<id>.html` (slug ignored; `route_url` on master) | 200 with and without slug |
| gipfelbuch | none on master: ids are `name:` keys and the adapter has no `route_url`; a url exists only when a page was read and stored (the sandbox saw 200 for `/routen/<numeric id>` without slug, 2026-12-08, not re-checkable from the code) | |
| gulliver | not from the id (WordPress post id; `?p=<id>` answered 403 from the sandbox, unverified) | keep a stored url |

**Other**: gulliver.it answers a Cloudflare challenge from the sandbox (use recordings); bivouak.net asks for 10 s between
requests; the production c2c API answers 429 after many page loads in a row.

## 11. Open items at handover

- PR 2891 (relation labels): open, one conflict with master (`web/openapi.py`); c2c_ui#5550 waits for it. Step 0 of 8.3.
- PR 2920: open, one conflict with master and one with 2891; becomes the vehicle of the table (8.1). Both PRs need
  commits under the owner's identity (section 9; this cloud environment sets it).
- Unmeasured at production size: the cost of read-time matching per request, and sorting by relation first (2891)
  removing the top-N shortcut on the date index.
- Waypoint links of older outings come only from the backfill; per-route links are deferred (8.4).

## 12. Quick pointers

| What | Where |
| --- | --- |
| Current docs | `docs/partner-outings.md` on master (sections "Partner routes", "GET /partner-routes", "Waypoints of the outings", "Backfill") |
| Model | `c2corg_api/models/partner_outing.py`; harvest dataclasses `c2corg_api/partners/model.py` (`HarvestedRoute`: id, title, url, already on master, emitted by the adapters that have routes via `normalise.route`) |
| Adapters | `c2corg_api/partners/sources/{skitour,gulliver,bivouak,gipfelbuch,skitourenportal,onice}.py` |
| Jobs | `c2corg_api/jobs/{harvest_partner_outings,partner_waypoints,partner_tracks,partner_locations,backfill_partner_outings}.py` |
| Views | `c2corg_api/views/{partner_outings,partner_routes}.py`, `c2corg_api/web/{partner_outings,openapi}.py` |
| Matcher | `c2corg_api/partners/route_matching.py`, tests `c2corg_api/tests/partners/test_route_matching.py` |
| c2c route model | `c2corg_api/models/route.py`, enums `c2corg_api/models/enums.py` |
| Migration of the partner feature | `alembic_migration/versions/b8d4f2a6c1e9_partner_outing_waypoints.py` |
| PRs | c2corg/v6_api 2792 (merged), 2891, 2920; c2corg/c2c_ui issue 5550 |
