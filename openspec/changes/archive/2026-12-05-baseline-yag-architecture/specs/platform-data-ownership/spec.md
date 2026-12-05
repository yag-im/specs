# Spec Delta

## Purpose

Defines who owns yag.im's persistent data: the PostgreSQL schema and which code writes each table, the invariants the database enforces, file and object storage for apps, clones and media, the persistence boundaries of the other services, and how schema changes and backups are handled today.

## ADDED Requirements

### Requirement: sqldb owns the schema; yagsvc is the only runtime database client
sqldb SHALL define one database `yag` with schemas `accounts`, `games`, `sessions`, `stats` and `cluster`. All objects SHALL be owned by the non-superuser role `yag`. yagsvc SHALL be the only service that connects at runtime, as `yag`, and SHALL NOT run DDL. In existing environments the move to single-role ownership was done by a manual script that has since been deleted.
Owner: sqldb (DDL), yagsvc (runtime) · [Confirmed] code; existing-env ownership [Confirmed — operator statement 2026-12-05] · Evidence: sqldb `init/000_create_db.sh:6-22`, commit `2c171b6`; yagsvc `core/database.py`, `models/*` (`create_type=False`); infra `tofu/modules/yagsvc/main.tf:113-150`. Issue: X-02.

#### Scenario: Another service needs data
- **WHEN** webapi, sigsvc, jobs or webapp needs user, app, session or cluster data
- **THEN** it calls a yagsvc HTTP operation, because no other workload has database credentials

### Requirement: Runtime table writers
yagsvc SHALL write these tables at runtime:
- `accounts.users` (account domain: OAuth sign-in creates rows; PUT and PATCH update them);
- `accounts.flask_dance_oauth`;
- `games.games` and `games.releases` (port domain);
- `sessions.sessions` (session domain);
- `stats.webrtc_stats_logs` and `stats.users_dcs`;
- `cluster.nodes` (cluster sync).

No runtime code SHALL read `sessions.sessions_logs`, `stats.webrtc_stats_logs`, `games.regions` or `games.genres`. Rows for appstor nodes in `cluster.nodes` SHALL be synced but never read.
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `account/repository.py`, `port/service.py:81,135,167-176`, `session/repository.py`, `session/stats.py:29-54`, `jukebox/cluster_scaler.py:48-72`, `jukebox/service.py:164`.

#### Scenario: Placement does not use the appstor inventory
- **WHEN** yagsvc clones an app
- **THEN** it uses the hard-coded host `appstor0-<region>`, not `cluster.nodes`

### Requirement: Operator-maintained catalogue data
The operator script `scripts/update_tables.sh <env>` SHALL truncate `games.games`, `games.companies`, `games.genres` and `games.platforms`, `\copy` them from CSV, then re-apply patches `200`–`204`. Those patches insert manual rows with ids ≥ 1000000, change `games.releases.is_visible`, delete a release, and change genres and descriptions.
Owner: sqldb (operator) · [Confirmed] · Evidence: sqldb `scripts/update_tables.sh:26-48`, `scripts/patches/201_patch_games.sql`, `202_patch_games_tmp.sql`.

#### Scenario: Catalogue reload renumbers games
- **WHEN** `update_tables.sh` truncates `games.games` with `RESTART IDENTITY`
- **THEN** existing `games.releases.game_id` values may no longer match, nothing detects it, and releases must be refreshed from the ports project

### Requirement: Session audit log is written by the database
A trigger SHALL copy every INSERT, UPDATE and DELETE on `sessions.sessions` into `sessions.sessions_logs`, logging a DELETE with `status='closed'`. A BEFORE UPDATE trigger SHALL refresh `sessions.sessions.updated`.
Owner: sqldb · [Confirmed] · Evidence: sqldb `init/102_sessions_create_tables.sql:37-72`.

#### Scenario: Closing a session
- **WHEN** yagsvc deletes a session row
- **THEN** `sessions_logs` receives a copy of it with status `closed`, and no live row ever has status `closed`

### Requirement: Session uniqueness constraints
`sessions.sessions.user_id` SHALL be UNIQUE. A partial unique index SHALL reject two sessions whose `container` has the same `node_id` and the same first `cpuset_cpus` entry; only the first core is covered.
Owner: sqldb · Consumers: yagsvc (maps the user violation to 429; retries core allocation up to 3 times) · [Confirmed] · Evidence: sqldb `init/102…:13,17-19`; yagsvc `session/service.py:79-116`.

#### Scenario: Concurrent creates for one user from two tabs
- **WHEN** two creates for the same user race past the application check
- **THEN** the second insert violates `user_id UNIQUE`, and yagsvc returns 429

### Requirement: Soft references and foreign keys
`games.releases.game_id`, `games.releases.platform_id`, `sessions.app_release_uuid` and `stats.webrtc_stats_logs.session_id` SHALL have no foreign keys. The only real FKs SHALL be to `accounts.users(id)`, with no ON DELETE action.
Owner: sqldb · [Confirmed] · Evidence: sqldb `init/100…:54,59`, `init/102…:9`, `init/103…:4-26`.

#### Scenario: Deleting a user
- **WHEN** an operator deletes an `accounts.users` row that sessions, logs, stats or OAuth links reference
- **THEN** the delete fails on the FK

### Requirement: Identifier and region formats in stored data
- `sessions.sessions.container.region` SHALL be stored as the enum member name (e.g. `US_EAST_1`).
- `cluster.nodes.region`, the keys of `stats.users_dcs.dcs`, and `stats.webrtc_stats_logs.region` SHALL be stored as the value (e.g. `us-east-1`).
- `games.releases.uuid` SHALL be whatever text the port caller puts in the URL path. UUIDv7 is the convention but is not enforced.
- `games.releases.uuidv4` SHALL be kept and used in appstor paths for older releases.
- The numeric `games.releases.id` SHALL also appear in public URLs.
Owner: yagsvc, sqldb · [Confirmed] · Evidence: yagsvc `session/schemas.py:42-43`, `port/api.py:28`, `port/service.py:163-176`, `jukebox/service.py:345-353`; sqldb `releases/2026-02-21.sql`.

#### Scenario: Session listing shows the name form
- **WHEN** webapp receives a session in `sessionsList`
- **THEN** `container.region` is `US_WEST_1`

### Requirement: Diverging enum and JSON shapes between schema and code
- **Enums:** the DB SHALL accept `cluster.region ∈ {us-west-1, us-east-1}` and `cluster.node_flavor ∈ {rise-3, sys-3, b3-7, b3-8, t2-le-45, l4-90}`. yagsvc declares more values and lacks `b3-7`.
- **`apps_lib` writers:** webapp writes `{favorite_games: [string ids]}` through webapi PATCH. yagsvc stores any dict and reads `favorite_games` and `recently_played_games` as `list[int]`. Nothing writes `recently_played_games`.
- **`stats.users_dcs.dcs`:** stored as `{region: [rtt…≤100]}`.
- **`games.games.genres`:** IGDB inserts write string ids into `INT[]`.
Owner: sqldb, yagsvc, webapp · [Confirmed] · Evidence: sqldb `init/104…:5-8`, `init/101…:10`, `init/103…:23`; yagsvc `models/cluster.py:11-29`, `app/schemas.py:28-30`, `port/service.py:62-64`; webapp `src/account/user-profile-hooks.ts:116-137`. Issues: X-01, X-03, X-41.

#### Scenario: Sync meets an ORM-only flavour
- **WHEN** cluster sync inserts a node whose flavour is `l4-180`
- **THEN** PostgreSQL rejects the enum value and the sync request fails

### Requirement: Schema delivery and backups
A database SHALL get its schema from `init/*` only when its data directory is empty. Existing environments SHALL change only by one of these:
- recreating the PVC, letting the image re-initialise it, and running a data-only `restore_db.sh`;
- hand-run `releases/*.sql` or ad-hoc DDL.

There SHALL be no migration tracking. PostgreSQL SHALL run as a single StatefulSet replica with no HA and no automated backup. The only backup SHALL be a manual data-only `pg_dump` through the bastion. Prod SHALL pin sqldb image `0.0.2` and dev `0.0.154`.
Owner: sqldb, infra · [Confirmed] · Evidence: sqldb `README.md:76-87`, `scripts/dump_db.sh`, `scripts/restore_db.sh`; infra `tofu/modules/sqldb/main.tf:73-228`, `doc/cloud-prod.md:56-58`, `tofu/envs/prod/main.tf:85`. Issues: X-02, X-50; Q-15.

#### Scenario: Volume loss
- **WHEN** the prod `sqldb-data-pvc` is lost
- **THEN** only data from the latest manual dump on a developer machine can be restored

### Requirement: PostgreSQL runtime configuration
The sqldb pod SHALL run with a ConfigMap `postgresql.conf` that includes the initdb config and sets `work_mem=64MB`, `shared_preload_libraries='pg_stat_statements'` (max 5000, track all), and logging to stderr. Storage SHALL be a 10 Gi `csi-cinder-high-speed` PVC in dev and prod.
Owner: infra · [Confirmed] · Evidence: infra `tofu/modules/sqldb/main.tf:184-228`, `tofu/envs/prod/main.tf:197-200`.

#### Scenario: Query statistics
- **WHEN** an operator queries `pg_stat_statements` in prod
- **THEN** the library is preloaded by the infra config; the extension itself was created by hand on existing databases [Inferred]

### Requirement: App and clone storage on appstor
- Each region SHALL have an appstor host with btrfs (zstd, bees dedup) at `/opt/yag/data/appstor`, holding `apps/` and `clones/`.
- `apps/` SHALL be replicated from `appstor0-us-east-1` to west replicas by lsyncd.
- `clones/<user_id>/<slug>/<uuid>`, which holds each user's copy of a game including saves, SHALL be region-local, never replicated and never deleted.
- Jukebox containers SHALL mount the clone over NFSv4.2 through Docker volume `appstor0-vol`.
Owner: infra (storage), yagsvc (clone trigger) · [Confirmed] · Evidence: infra `ansible/roles/appstor/files/boot/firstboot.sh:62-114`, `clone_app.sh:13-34`, `ansible/roles/appstor_master/templates/lsyncd.conf.lua.j2`, `ansible/roles/jukebox/files/boot/firstboot.sh:75-87`. Issue: X-51.

#### Scenario: Player switches region
- **WHEN** a user's game was last placed in us-east-1 and the next placement is in us-west-1
- **THEN** a fresh clone is made in us-west-1, and saves from us-east-1 are not available [Inferred]

### Requirement: Object storage
yagsvc SHALL write media to S3 bucket `cdn.yag.im`, served through CloudFront at `https://cdn.yag.im`. Infra SHALL also define a versioned S3 bucket `yag-im-ports` that transitions objects to Deep Archive; no analysed code writes to it.
Owner: yagsvc, infra · [Confirmed] · Evidence: yagsvc `port/media_assets.py:24-43`; infra `aws/aws/cdn_stack.py`, `aws/aws/storage_stack.py`.

#### Scenario: Cover image request
- **WHEN** webapp renders a cover
- **THEN** it loads `https://cdn.yag.im/covers/<image_id>.jpg` from CloudFront

### Requirement: Persistence boundaries of non-database services
- sigsvc SHALL keep peers, the consumer→producer map and a session cache only in process memory.
- jobs and streamd SHALL persist nothing.
- webapi SHALL persist only the signed `session` cookie.
- webapp SHALL persist the `sigsvc_wsconnid` cookie, localStorage `color-mode` and `age_mode_seen`, and sessionStorage `yag_device_info_sent`.
Owner: sigsvc, jobs, streamd, webapi, webapp · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:42-46`, `biz/sessions_manager.py:24`; webapi `__init__.py:63-65`; webapp `src/games/game-player.tsx:362-363`, `src/theme-provider.tsx`, `src/account/switch.tsx`, `src/analytics/device-info-tracker.tsx`.

#### Scenario: sigsvc restarts
- **WHEN** a sigsvc pod restarts
- **THEN** the peer registrations on that pod are lost, and the stored sessions keep their old `consumer_id` and `producer_id` until the next create or start, or until jobs trims them
