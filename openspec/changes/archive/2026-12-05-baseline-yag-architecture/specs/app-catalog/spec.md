# Spec Delta

## Purpose

Defines how the yag.im game catalogue is exposed and maintained: search and details through webapi and yagsvc, age-mode filtering, autocomplete, personal "my stuff" lists, release ingestion and media publishing (ports), and the public cluster-capacity view.

## ADDED Requirements

### Requirement: Catalogue search contract
webapi `POST /api/apps/search` SHALL accept, and reject any other field:
- `app_name` (≥ 3 chars);
- `publisher_name`, `lang`;
- `my_stuff` (`FAVORITES` or `RECENTLY_PLAYED`, by member name);
- `offset`, `limit` (default 100, no bounds);
- `order_by` (`ts_added` default, `year_released` or `name`).

webapi SHALL forward the request with the optional cookie user's id to yagsvc `POST /apps/search`. yagsvc SHALL accept `app_name` ≥ 2 chars and cap `limit` at 200.
Owner: webapi (edge), yagsvc (query) · Producers: webapp (SSR and client) · [Confirmed] · Evidence: webapi `dto/app.py:14-23`, `api/app.py:25-27`, `services/yagsvc.py:111-116`; yagsvc `app/schemas.py:184-192`.

#### Scenario: Paged infinite list
- **WHEN** webapp loads page *n* of `/games`
- **THEN** it sends `{offset: n*25, limit: 25, ...}` and stops when a page returns `apps: []` or the request fails

#### Scenario: Short keyword
- **WHEN** `app_name` has 2 characters
- **THEN** webapi rejects it with 422, which webapp shows as an empty list

### Requirement: Single active search filter
yagsvc SHALL apply at most one filter, in this order of precedence:
1. `app_name` (ILIKE on release, game or alternative name);
2. `publisher_name` (ILIKE on the publisher company);
3. `lang`;
4. `my_stuff`;
5. none.

Ordering SHALL be `ts_added` (uuid DESC), `year_released` (year DESC, then uuid DESC) or `name` (ASC).
Owner: yagsvc · Producers: webapp (may send several filters) · [Confirmed] · Evidence: yagsvc `app/service.py:425-449`. Issue: X-24.

#### Scenario: Keyword plus publisher
- **WHEN** webapp sends `app_name=quest` and `publisher_name=Sierra`
- **THEN** only the name filter applies

### Requirement: Age-mode filtering of search results
yagsvc search SHALL return only visible releases, filtered by the requesting user's age mode:
- `K`: ESRB < 10, or tag `kids`, or genre 1000000 without the `adults`/`mature` tags;
- `T` (also anonymous users): ESRB < 11, or no ESRB and no `adults`/`mature` tags;
- `A`: everything.
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `app/service.py:311-345`.

#### Scenario: Anonymous visitor
- **WHEN** an anonymous request searches
- **THEN** teen rules apply

### Requirement: Release details lookup
webapi `GET /api/apps/{id}` and yagsvc `GET /apps/{id}` SHALL accept a 36-character release uuid or a numeric `games.releases.id`. They SHALL return the release only if `is_visible`, and SHALL apply **no** age-mode filter. A missing or hidden release SHALL be 404 `app-release-not-found` at yagsvc, which becomes 409 at webapi.
Owner: yagsvc · Consumers: webapi; webapp game page (SSR via `API_URL`, no cookie forwarded) and player · [Confirmed] · Evidence: yagsvc `app/service.py:114-125`; webapp `src/games/game-details-query.tsx:5-25`. Issue: X-43.

#### Scenario: Kid account opens an adult title by URL
- **WHEN** a kid-mode user opens `/games/<id>/<slug>` for an adult-rated release
- **THEN** the details are shown and the game can be launched

#### Scenario: Hidden release
- **WHEN** a release has `is_visible=false`
- **THEN** webapp renders its 404 page for it

### Requirement: Response-field nullability differs between yagsvc and webapi
Some search-item fields (`cover_image_id`, `lang`, `name`, `slug`, `year_released`, `platform`, `distro_format`) and some release-detail fields SHALL be nullable in yagsvc but required in webapi's DTOs. A null value SHALL therefore make webapi fail response validation with 500.
Owner: webapi vs yagsvc · [Confirmed] schemas; runtime [Inferred] · Evidence: webapi `services/dto/appsvc.py:37-132,165-175`; yagsvc `app/schemas.py:195-205`. Issue: X-10.

#### Scenario: Release without a cover
- **WHEN** yagsvc returns `cover_image_id: null`
- **THEN** the webapi search request fails with 500

### Requirement: Autocomplete (ACL) contract
webapi `POST /api/apps/search/acl` SHALL accept `{app_name?(≥3), company_name?(≥3), kids_mode=false}`. It SHALL send `{app_name, publisher_name: company_name}` to yagsvc, with no `user_id`, and drop `kids_mode`. yagsvc SHALL filter only by `app_name` and age mode (always teen through webapi). It SHALL return at most 25 names, unordered and possibly duplicated. webapp SHALL NOT call this route.
Owner: webapi, yagsvc · [Confirmed] · Evidence: webapi `api/app.py:30-32`, `services/yagsvc.py:103-108`; yagsvc `app/service.py:352-357`. Issues: X-09, X-42.

#### Scenario: Publisher-only autocomplete
- **WHEN** only `company_name` is supplied
- **THEN** up to 25 names come back, filtered only by teen age mode

### Requirement: "My stuff" lists
yagsvc SHALL resolve `my_stuff` from `accounts.users.apps_lib`, validated as `list[int]`:
- `FAVORITES` from `favorite_games`, ordered by name;
- `RECENTLY_PLAYED` from `recently_played_games`, keeping the stored order.

webapp SHALL write `favorite_games` through PATCH as strings taken from the URL id segment. Nothing in any repository SHALL write `recently_played_games`.
Owner: yagsvc (read), webapp (write) · [Confirmed] · Evidence: yagsvc `app/schemas.py:28-30`, `app/service.py:390-410`; webapp `src/app/games/[...gameId]/page.tsx:149`, `src/account/user-profile-hooks.ts:116-137`. Issues: X-41, X-13.

#### Scenario: Favourite added from a numeric URL
- **WHEN** a user favourites release `123` from `/games/123/slug`
- **THEN** `"123"` is stored, and the FAVORITES search returns it after int coercion

#### Scenario: Favourite added from a uuid URL
- **WHEN** a user favourites from `/games/<uuid>/slug`
- **THEN** the uuid string is stored, and the FAVORITES search later fails with 500

#### Scenario: Recently played list
- **WHEN** any user opens the RECENTLY_PLAYED list
- **THEN** it is empty

### Requirement: Port upsert ingests a release
yagsvc `POST /ports/apps/{igdb_slug}/releases/{app_release_uuid}` SHALL parse a raw YAML body (not described in OpenAPI). The path ids SHALL override the required-but-ignored body ids. The steps SHALL be:
1. Infer `ua.lock_pointer` from the runner if absent; failure → 422 `ua-lock-pointer-unknown`.
2. Update the game's refs, ESRB and tags by IGDB slug. If no game exists, fetch it from IGDB and insert it, **committing immediately**. Not on IGDB → 404 `app-not-found`; more than one match → 500 `inconsistent-data`.
3. Resolve the publisher by exact name and the platform by slug; failure → 422.
4. Upsert the release by uuid and commit.
Owner: yagsvc · Producers: ports tooling, run from a developer devcontainer [Inferred] (Q-07) · [Confirmed] · Evidence: yagsvc `port/api.py:31-79`, `port/service.py:83,118-179`. Issue: X-44.

#### Scenario: Malformed YAML
- **WHEN** the body is not valid YAML
- **THEN** yagsvc returns 400 `malformed-body`

#### Scenario: Unknown publisher after a game insert
- **WHEN** the game was just fetched from IGDB and `descr.publisher` matches no company
- **THEN** yagsvc returns 422 `company-not-found`, the new game row stays committed, and no release is written

### Requirement: Port publish uploads media to the CDN bucket
yagsvc `POST /ports/.../publish` SHALL find the release by uuid and game slug, without checking visibility. It SHALL then upload:
- localized media files from `APP_PORTS_DATA_MEDIA_DIR`;
- the IGDB cover, only when the release has no localized media at all;
- every IGDB screenshot for the game.

Uploads go to S3 `APP_PORTS_CDN_BUCKET` as `covers/<id>.jpg` and `screenshots/<id>.jpg`. Failures SHALL be 502 `s3-failed` or `igdb-failed`. This depends on `/mnt/data` and an AWS profile, neither of which the yagsvc pod has.
Owner: yagsvc · Consumers: webapp (`https://cdn.yag.im/...`) · [Confirmed] code; in-cluster unusable [Inferred] · Evidence: yagsvc `port/media_assets.py:24-77`, `core/config.py:63-66`; infra `tofu/modules/yagsvc/main.tf` (no `/mnt/data` volume). Issue: X-44.

#### Scenario: Localized screenshots without a localized cover
- **WHEN** the release has localized screenshots but no localized cover
- **THEN** no IGDB cover is uploaded

### Requirement: Public cluster capacity view
webapi `GET /api/status` SHALL proxy yagsvc `GET /jukebox/cluster/status` with no authentication. The response is `{regions:[{region, usage}]}`, where `usage` = session containers ÷ total cores per region, computed from the database only. webapp `/status` SHALL colour usage green up to 0.5, orange up to 0.75, and red above.
Owner: yagsvc (computation), webapi (proxy), webapp (UI) · [Confirmed] · Evidence: yagsvc `jukebox/service.py:361-376`; webapi `api/cluster.py`; webapp `src/app/status/page.tsx`.

#### Scenario: Anonymous status check
- **WHEN** an anonymous browser opens `/status`
- **THEN** it gets per-region usage without any Docker daemon being contacted
