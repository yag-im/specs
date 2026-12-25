# yag.im — Known Issues & Open Questions

Persistent register of every inconsistency, defect, risk and open question found while reverse-engineering the yag.im platform. The OpenSpec baseline describes **current behaviour as it is**. Shared requirements live in this store (`yag-specs`, `openspec/specs/*`), and behaviour owned by a single repository lives in that repository's `openspec/specs/*`. Requirements affected by an item cite its ID (`X-nn`, `Q-nn`). In each item, `Specs:` lists where it is cited: `store: <capabilities>` and `<repo>: <capabilities>`.

How to use:
- A box is ticked only when the issue is **closed**: fixed by a later OpenSpec change (link it), or explicitly accepted as intended (state who decided and when).
- Do not renumber. Add new items at the end.
- Severity reflects impact on users, security or operations, as judged at baseline time.
- **Sources** (pinned commits):

  | Repo | Commit |
  |---|---|
  | sqldb | `ccde1f3` |
  | yagsvc | `4eb12b2` |
  | webapi | `794efca` |
  | webapp | `03f54ae` |
  | jobs | `8aaf464` |
  | sigsvc | `303d084` |
  | streamd | `8072a62` |
  | infra | `14100e6` |

  Evidence is `repo:path[:line] symbol`.

Status legend: `open` · `accepted` (intended, keep) · `defect` (issue filed: link) · `fixed` (change: link).

---

## Issues

### Data and schema

- [ ] **X-01** · Medium · open · sqldb ↔ yagsvc — DB enum `cluster.region` = {us-west-1, us-east-1} and `cluster.node_flavor` = {rise-3, sys-3, b3-7, b3-8, t2-le-45, l4-90}. The yagsvc ORM and `OvhNodeFlavor` add `eu-central-1` and {custom-1, b2-7, d2-2, d2-8, l4-180, t2-le-90}, and lack `b3-7`. Writing an ORM-only value fails in the DB; reading a `b3-7` row raises in yagsvc. Dedicated `CUSTOM-1` is lower-cased on sync and rejected. Local infra configures `eu-central-1` as a DC. Evidence: sqldb `init/104_cluster_create_tables.sql:5-8`; yagsvc `models/cluster.py:11-29`, `jukebox/ovh_defs.py OvhNodeFlavor`, `jukebox/cluster_scaler.py:64`; infra `tofu/envs/local/main.tf:158`. Specs: store: cluster-autoscaling, platform-data-ownership.
- [ ] **X-02** · Medium · open · sqldb/infra — Schema delivery is untracked.
  - `init/` alone has the cluster schema, `apps_lib`, `pg_stat_statements`, the CPU-core index, `sys-3`, and the single-owner `yag` model. The ownership migration was run by hand and its script deleted (operator statement, 2026-12-05; commit `2c171b6`).
  - Existing environments get changes by recreating the volume and restoring a data-only dump (sqldb `README.md:76-87`), or by manual DDL (infra `doc/cloud-prod.md:56-58`).
  - The README refers to a missing `upsert_releases.sh`, a missing `update.sh` and a removed `cluster.jukebox_nodes` table.
  - Specs: store: platform-data-ownership.
- [ ] **X-03** · Low · open · sqldb ↔ yagsvc ↔ webapp — Stored JSON differs from the schema comments: `apps_lib` keys, `users_dcs.dcs` as a list rather than a float, and IGDB `genres` inserted as strings into an `INT[]` column. Nullability also differs (`sessions.updated`, `webrtc_stats_logs.user_id`, `games.*`). Evidence: sqldb `init/101…:10`, `init/103…:23`; yagsvc `port/service.py:62-64`, `models/*.py`. Specs: store: platform-data-ownership.
- [ ] **X-50** · High · open · infra/sqldb — PostgreSQL has a single replica with no backup, WAL archive, snapshot or HA. The only backup is a manual data-only `pg_dump` to a developer machine. Prod pins sqldb image `0.0.2` while dev runs `0.0.154`, so the prod schema can't be inferred from the image (see Q-15). Evidence: infra `tofu/modules/sqldb/main.tf:73-165`, `tofu/envs/prod/main.tf:85`; sqldb `scripts/dump_db.sh`. Specs: store: platform-data-ownership.
- [ ] **X-51** · Medium · open · infra/yagsvc — Per-user app clones (`clones/<user>/<slug>/<uuid>`, including saves) are region-local, never replicated and never deleted. Only `apps/` is replicated, east to west (lsyncd). Docker images on nodes are never pruned. Evidence: infra `ansible/roles/appstor/files/clone_app.sh:13-34`, `ansible/roles/appstor_master/templates/lsyncd.conf.lua.j2:11-23`, `ansible/roles/docker/handlers/main.yml:1-3`. Specs: store: jukebox-container-runtime, platform-data-ownership.

### Identity, edge and security

- [ ] **X-04** · Medium · open · streamd ↔ yagsvc ↔ sigsvc ↔ infra — streamd sends cookie `sigsvc_authtoken=$SIGNALER_AUTH_TOKEN`. Infra stopped supplying the variable in commit `cc155e6` (2026-10-24), yagsvc never sets it, and sigsvc never reads it, so the value renders `(null)` [Inferred]. streamd logs the whole pipeline string at INFO. Evidence: streamd `x11/src/main.c:95-107`; yagsvc `jukebox/service.py:302-318`; sigsvc `biz/peer.py:12`; infra `git show cc155e6`. Specs: store: game-stream-producer, jukebox-container-runtime, signaling-protocol; streamd: pipeline-runtime.
- [ ] **X-12** · Medium · open · webapi ↔ yagsvc — `PUT /api/accounts/user` forwards a client-supplied `is_active`. `is_active` is checked only at sign-in; `login_required` and `/auth/verify` don't re-check it. No other writer sets it to false (infra Q-13). Evidence: webapi `dto/account.py:25-40`, `api/auth.py:121-124,204-208`, `services/yagsvc.py:94`. Specs: store: user-identity; webapi: browser-session.
- [ ] **X-29** · High · open · sigsvc — No sender authorisation on session messages. Any connected peer can pause or close any session by id:
  - `handle_end_session` marks the session ending and pauses or closes it even when `other_peer_id` raises for a non-party, which a broad `except` swallows.
  - `startSession` calls yagsvc start for any id.
  - `getSession` and `submitWebRtcStats` accept any id.

  Evidence: sigsvc `biz/webrtc.py:93-123 handle_end_session`, `:143-152 handle_start_session`, `biz/dto.py:49-55 Session.other_peer_id`. Specs: store: signaling-protocol.
- [ ] **X-31** · High · open · infra ↔ sigsvc — ext_authz covers only `/api/*` and **exact** `/webrtc`. `/webrtc/streamd`, and any other `/webrtc<suffix>`, still routes to sigsvc but is not authenticated, and nothing strips a client-sent `x-auth-uid`. sigsvc trusts that header on any path, so a client can open `wss://yag.im/webrtc/streamd` with a forged `x-auth-uid` and act as that user (create, list or end sessions) [Inferred: Istio exact-path and Envoy header semantics]. Evidence: infra `tofu/modules/istio/main.tf:78-112`, `tofu/modules/istio/vs.tf:145-163`; sigsvc `biz/peer.py:57`, `main.py:14-21`. Specs: store: edge-gateway, signaling-protocol.
- [ ] **X-32** · High · open · infra/yagsvc — Remote root-equivalent control surfaces on the private network:
  - Every jukebox node runs dockerd on `tcp://<private-ip>:2375` with no TLS and no auth.
  - There is no host firewall, security group or NetworkPolicy, and per-node K8s Services expose 2375 to every pod.
  - Appstor NFS exports are `rw,insecure,all_squash` to any client.

  Evidence: infra `ansible/roles/jukebox/files/boot/override.conf.tmpl:3`, `tofu/modules/ovh_vms/main.tf:31-70`, `ansible/roles/appstor/files/exports:1-3`. Specs: store: system-architecture; infra: game-host-provisioning.
- [ ] **X-45** · Medium · open · webapi — `next_url` is stored and used as the post-login redirect without validation (open redirect). Evidence: webapi `api/auth.py:181,188,209`. Specs: store: user-identity.
- [ ] **X-46** · Medium · open · webapi/sigsvc/streamd/infra — Secrets reach logs:
  - webapi logs all request headers, including `Cookie`, at INFO;
  - sigsvc logs upgrade headers at DEBUG;
  - streamd logs its pipeline, including the token cookie;
  - yagsvc runs at `APP_LOG_LEVEL=DEBUG` in prod.

  Logs are shipped to Loki, which keeps them 31 days. Evidence: webapi `__init__.py:59`; sigsvc `main.py:20`; streamd `x11/src/main.c:107`; infra `tofu/modules/yagsvc/main.tf:116`, `tofu/modules/otel/helm-values/loki.yaml`. Specs: store: system-architecture; streamd: pipeline-runtime.
- [ ] **X-48** · Medium · open · infra/webapi/webapp — The public gateway serves plain HTTP on port 80 for the main and Grafana hosts with `httpsRedirect: false`, in every environment. Neither the `session` nor the `sigsvc_wsconnid` cookie is `Secure`. Evidence: infra `tofu/modules/istio/main.tf:153-166`; webapi `__init__.py:63-65`; webapp `game-player.tsx:362-363`. Specs: store: user-identity; infra: edge-listeners.
- [ ] **X-49** · Low · open · infra ↔ webapi — ext_authz `notPaths` `/api/docs` and `/api/specs` are exact matches, but webapi serves `/api/docs/` and `/api/specs/`, so the API docs require login [Inferred]. Evidence: infra `tofu/modules/istio/main.tf:99`; webapi `__init__.py:37,46`. Specs: store: edge-gateway.
- [ ] **X-54** · Medium · open · webapi — `/api/accounts/*` trusts `x-auth-uid` with no cookie cross-check. A non-numeric value gives 500. `PUT` sets `email`, `name` and `apps_lib` to null when the client omits them. Evidence: webapi `api/account.py:24-33`, `services/yagsvc.py:94`. Specs: store: user-identity; webapi: browser-session.
- [ ] **X-59** · Medium · open · infra — Infrastructure secret hygiene:
  - tofu state, which holds every secret, is local and unencrypted;
  - `kubeconfig` is written with mode 0644;
  - the bastion pod holds the infra private key;
  - Grafana is publicly routed at `grafana.<tld>`.

  Evidence: infra `tofu/modules/ovh_k8s/main.tf:44`, `tofu/modules/bastion/main.tf:45-54`, `tofu/modules/istio/vs.tf:38-73`; infra.md §8. Specs: store: system-architecture; infra: cluster-workloads, edge-listeners.

### Signalling and session lifecycle

- [ ] **X-05** · Low · open · sigsvc ↔ webapp — When `getSession` finds no session, sigsvc replies with the literal `{}`. webapp's parser reports it as an unknown type. webapp never sends `getSession`. Evidence: sigsvc `biz/webrtc.py:200-205`; webapp `src/webrtc/com-channel.js`. Specs: store: signaling-protocol.
- [ ] **X-06** · Low · open · sigsvc ↔ yagsvc ↔ producer — `submitWebRtcStats.stats` must be a JSON **string**, but the manual example sends an object with camelCase keys, and yagsvc reads `remote_inbound_rtp.round_trip_time`. Nothing in the analysed repos sends it; the forked webrtcsink branch name suggests it might (Q-09). DC preference therefore falls back to configured order unless stats arrive. Evidence: sigsvc `biz/dto.py:154-157`, `tests/requests.txt:15`; yagsvc `session/stats.py:28-30`. Specs: store: signaling-protocol.
- [ ] **X-07** · Low · open · sigsvc ↔ streamd — sigsvc's error frame is `{type, code, message}`, and its `endSession` carries an extra `soft`. The upstream GStreamer signalling protocol is believed to differ; this is not verified [Inferred]. Evidence: sigsvc `biz/dto.py:203-208`. Specs: store: signaling-protocol.
- [ ] **X-08** · Low · open · streamd/yagsvc dev configs — Dev env files disagree on the signaller URI (`ws://sigsvc:8085/webrtc/streamd`, `ws://0.0.0.0:8081/webrtc/streamd`). Deployed environments consistently use `wss://<tld>/webrtc/streamd` through the gateway. Evidence: streamd `.devcontainer/artifacts/runtime/.env:36`; yagsvc `.env`; infra `tofu/envs/prod/main.tf:256`. Specs: store: signaling-protocol.
- [ ] **X-14** · Medium · open · webapp — The orphan Resume flow handles only `paused` and `active`.
  - For `pending`, `closed` or null it enters fullscreen and "Connecting" and then does nothing.
  - For more than one session it only logs and leaves the Play button in place.

  Evidence: webapp `src/games/game-player.tsx:150-157,196-199`. Specs: webapp: game-player-flow.
- [ ] **X-15** · Medium · open · webapp ↔ sigsvc — `WebRTCSession.close()` sends `endSession` without `soft`, so an SDP/ICE failure **closes** the session, while a WebSocket drop **pauses** it. Data-channel errors don't close the session. Evidence: webapp `src/webrtc/webrtc-session.js:126-134`, `remote-controller.js:102-116`. Specs: store: game-session-lifecycle.
- [ ] **X-20** · Medium · open · yagsvc ↔ jobs — Closing a `pending` session deletes the row without stopping its container. Cleanup depends on jobs' orphan sweep, which uses container age, and which X-39 can mask. Evidence: yagsvc `session/service.py:147-168`. Specs: store: game-session-lifecycle.
- [ ] **X-27** · Medium · open · sigsvc ↔ webapp — On `endSession`, sigsvc removes the other party from its registry without closing its socket, so that party's later disconnect does no cleanup (this is intentional for resume, per the code comment). `consumers_to_producers_map` is never pruned. Evidence: sigsvc `biz/webrtc.py:44,64-75,105-109`. Specs: store: signaling-protocol; webapp: game-player-flow.
- [ ] **X-28** · High · open · yagsvc ↔ jobs — A session can be reaped while it is still being created. The `pending` row is committed before the SSH clone (which has no timeout) and the container launch. If that takes more than 20 s, jobs deletes the row. yagsvc's container write then touches 0 rows and raises `session-not-found` (404). The consumer gets 1404 "Game Session Not Found" and the container is orphaned. Evidence: yagsvc `session/service.py:84-116`, `session/repository.py:27-50`; jobs `jobs/trim_sessions.py:71-78`. Specs: store: game-session-lifecycle, service-error-contract; jobs: session-trimming.
- [ ] **X-35** · Medium · open · webapp ↔ sigsvc ↔ yagsvc — The producer can register before the consumer knows its session id, because `docker run` completes inside the create call. `producerAdded` then calls `createConsumerSession(pid, null)`, which returns null. The producer is cached, so it is never offered again, and the UI stays on "Connecting". Evidence: webapp `src/webrtc/com-channel.js createConsumerSession`, `gstwebrtc-api.js triggerProducerAdded`, `game-player.tsx:209-215`. Specs: store: signaling-protocol.
- [ ] **X-36** · Medium · open · sigsvc ↔ yagsvc — The close handler runs concurrently with the message loop. If a consumer disconnects during `createSession`, the pause of the container-less pending row returns 409. The exception escapes the close task and skips that consumer's other sessions. The container placed afterwards is orphaned (X-20). A peer that disconnects before registering raises in the same task. Evidence: sigsvc `biz/webrtc.py:49-75,230-231`; yagsvc `session/service.py:128-135`. Specs: store: game-session-lifecycle; sigsvc: connection-handling.
- [ ] **X-37** · Medium · open · sigsvc — The `ending` flag lives only in the cache. After pause or close the cache is invalidated, so a repeated soft end pauses again. If pause or close raises, the cache is never invalidated and `ending` stays true, so later end attempts never close the session until sigsvc restarts. A failed direct end sends an error frame and no `sessionEnded`. Evidence: sigsvc `biz/webrtc.py:93-123`, `biz/sessions_manager.py` cache functions. Specs: store: signaling-protocol.
- [ ] **X-38** · Medium · open · yagsvc — Resume commits `status=pending` and the new `ws_conn` (clearing `producer_id`) before `resume_app`. If unpause or exec fails, the row stays pending, and jobs closes it after more than 20 s without stopping the container. Evidence: yagsvc `session/service.py:46-71`. Specs: store: game-session-lifecycle; yagsvc: request-error-handling.

### Placement, cluster and reconciliation

- [x] **X-17** · High · defect (fixed: 2026-12-25-fix-paused-container-age, 2026-12-25-x17-session-timers) · jobs — The "long-paused container" rule measures from container **creation** (> 900 s), not from the pause. A container older than 15 minutes is stopped about 5 s after it is paused, which defeats the 600 s paused-session grace and makes Resume impossible. Evidence: jobs `jobs/trim_sessions.py:59-68`; yagsvc `jukebox/container.py:75`. Specs: store: game-session-lifecycle; jobs: session-trimming.
- [ ] **X-18** · Low · open · jobs ↔ yagsvc — `catch_exceptions(cancel_on_failure=True)` has no effect because the worker ignores `CancelJob`. jobs tolerates `container-not-found` on stop, which yagsvc never returns there. Tracebacks go to stdout via `print`. Evidence: jobs `jobs/misc.py:23-24`, `main.py:17-21`; yagsvc `jukebox/node.py:170-179`. Specs: jobs: job-runner, session-trimming.
- [ ] **X-19** · High · open · yagsvc ↔ jobs — `GET /jukebox/cluster/state` is all-or-nothing, and when it fails jobs skips the whole trim run. It returns 502 if any node's Docker daemon errors. It returns 500 if any `jukebox_*` container has an untagged image (`RepoTags[0]`), missing labels or incomplete data. Evidence: yagsvc `jukebox/cluster.py:55-59`, `jukebox/container.py:71-104`; jobs `jobs/trim_sessions.py:125-132`. Specs: store: cluster-autoscaling; jobs: session-trimming.
- [ ] **X-26** · Low · open · jobs ↔ yagsvc — jobs uses a 10 s read timeout for `close_session`, but the server-side container stop can take up to about 60 s. jobs logs a failure for a close that later succeeds; the next tick retries idempotently [Inferred]. Evidence: jobs `services/yagsvc.py:24`; yagsvc `jukebox/node.py:38,82`. Specs: store: service-error-contract.
- [ ] **X-30** · High · open · yagsvc — Every OpenStack server in the project and every dedicated server on the account is parsed before filtering. A status outside {ACTIVE, BUILD, BUILDING, DELETED, DELETING, ERROR} (for example SHUTOFF or SHELVED), an unknown flavour, or an unknown region raises a `ValueError` and gives 500. The sync job is **enabled in every environment**, so a single such server breaks node sync, and scale too if it were enabled. Evidence: yagsvc `jukebox/ovh_client.py:112-151`, `jukebox/ovh_defs.py:41-47`; infra `tofu/envs/prod/main.tf:106-108`. Specs: store: cluster-autoscaling; yagsvc: request-error-handling.
- [ ] **X-33** · Medium · open · yagsvc — The encoder is chosen from `gpus[0]`. A node with no GPU (flavours b2-7, b3-8, d2-*, t2-le-90) raises `IndexError` and gives 500; the `cpu` fallback is unreachable. `custom-1` lists Intel then NVIDIA, so it always gets a `gpu-intel` image even for a GTX 1060 requirement. Infra bakes `b2-7` CPU images (`packer/images/jukebox`). Evidence: yagsvc `jukebox/service.py:274`, `jukebox/node.py:78`, `jukebox/ovh_defs.py:64-72`. Specs: store: jukebox-container-runtime; yagsvc: request-error-handling.
- [ ] **X-34** · Low · open · yagsvc — With `APP_RESERVE_ADMIN_CPU_CORE` on, a us-west-1 node whose only free core is core 0 is still picked, and `random.sample` of the empty set gives 500 with no fallback. Scale-up also counts core 0 as free. This is latent: the flag is false in every deployed environment (infra `tofu/modules/yagsvc/main.tf:135`) and true only in yagsvc's dev `.env`. Evidence: yagsvc `jukebox/service.py:119-121,246-266`. Specs: yagsvc: container-placement, request-error-handling.
- [ ] **X-39** · Medium · open · jobs — Orphan matching keeps one container per `app_release_uuid|user_id` key (dict overwrite). While a session with the same key exists, extra containers are never treated as orphans. Examples: a leftover from a closed pending session when the user restarts the same game, or a failed core-retry stop. Evidence: jobs `jobs/trim_sessions.py:90-93`. Specs: jobs: session-trimming.
- [ ] **X-40** · Low · open · yagsvc/jobs/infra — Scale-down has several defects, all latent while scale is disabled (X-53):
  - It ignores the environment: any idle, ACTIVE, non-dedicated `jukebox*` instance in the OpenStack project is eligible.
  - Nodes that hold only container-less pending sessions look idle.
  - `node_ix` is global across regions, statuses and environments, so private IPs can collide or overflow.
  - Scale and sync run concurrently on separate jobs threads and both write `cluster.nodes`.

  Evidence: yagsvc `jukebox/cluster_scaler.py:89-96,144-173`; jobs `main.py:38-60`. Specs: store: session-reconciliation; yagsvc: cluster-scaling-algorithm.
- [ ] **X-47** · Low · open · yagsvc — App clone: only a non-zero script exit (`UnexpectedExit`) maps to 502 `app-clone-failed`. SSH connect, auth and DNS errors give 500, and no SSH timeout is configured. Evidence: yagsvc `jukebox/service.py:163-183`. Specs: store: jukebox-container-runtime, service-error-contract; yagsvc: request-error-handling.
- [ ] **X-53** · Low · open · infra ↔ yagsvc — Cluster autoscaling is implemented in yagsvc but disabled in every environment (`APP_ENABLE_CLUSTER_SCALE_JOB=false`). Scale-up would create `l4-90` NVIDIA cloud nodes, while prod runs on dedicated Intel-iGPU nodes. Evidence: infra `tofu/envs/{local,dev,prod}/main.tf` jobs flags; yagsvc `jukebox/cluster_scaler.py:97`. Specs: store: cluster-autoscaling.

### Catalogue and accounts

- [ ] **X-09** · Low · open · webapi ↔ yagsvc — ACL request field drift: webapi `company_name` becomes yagsvc `publisher_name`, and `kids_mode` is dropped. Minimum lengths are 3 in webapi and 2 in yagsvc. yagsvc ignores `publisher_name` and `my_stuff` for ACL. Evidence: webapi `services/yagsvc.py:103-105`; yagsvc `app/schemas.py:212-216`, `app/service.py:352-357`. Specs: store: app-catalog.
- [ ] **X-10** · Medium · open · webapi ↔ yagsvc — Some response fields are nullable in yagsvc but required in webapi DTOs (search items and release details), so a null value makes webapi return 500 [runtime Inferred]. Evidence: webapi `services/dto/appsvc.py:37-132,165-175`; yagsvc `app/schemas.py:195-205`. Specs: store: app-catalog.
- [ ] **X-11** · Medium · open · webapi — Every yagsvc response other than 200 (404, 422, 429, 5xx) becomes webapi 409, with the raw body as text in `detail`. Transport errors become 500. Evidence: webapi `biz/errors.py:24`, `services/helpers.py:24-32`. Specs: store: service-error-contract.
- [ ] **X-13** · Low · open · webapp ↔ webapi ↔ yagsvc — Type drift: webapp types `apps_lib` as a string while it is a dict, and types the search item `id` as a number while it is sent as a string. webapp tolerates the empty PATCH response with a local merge. Evidence: webapp `src/games/game-player-helpers.tsx:25-31`, `src/account/user-profile-hooks.ts:91-103`. Specs: store: app-catalog; webapp: profile-sync.
- [ ] **X-22** · Low · open · webapp ↔ yagsvc — Age-mode arithmetic: webapp uses 365-day years, yagsvc uses calendar years. webapi's `DEFAULT_AGE_MODE = TEEN` is unused, while the default `dob` makes new users kid. Evidence: webapp `src/account/profile.tsx:20-39`; yagsvc `app/service.py:319-325`; webapi `dto/account.py:17`. Specs: store: user-identity.
- [ ] **X-24** · Low · open · webapp ↔ yagsvc — yagsvc applies one search filter by precedence; webapp keeps `publisher` and `lang` in the URL alongside `keyword`, and they are silently ignored. Evidence: yagsvc `app/service.py:425-433`; webapp `src/games/game-search-form.tsx`. Specs: store: app-catalog.
- [ ] **X-41** · Medium · open · webapp ↔ yagsvc — `apps_lib.recently_played_games` is read by yagsvc but written by nothing in any repo, so RECENTLY_PLAYED is always empty. Favourites are written by webapp from the URL segment. A `/games/<uuid>/…` URL stores a uuid string, and the FAVORITES search then fails `list[int]` validation with 500. Evidence: yagsvc `app/schemas.py:28-30`, `app/service.py:394-410`; webapp `src/app/games/[...gameId]/page.tsx:149`, `src/account/user-profile-hooks.ts:116-137`. Specs: store: app-catalog, platform-data-ownership.
- [ ] **X-42** · Low · open · webapi ↔ yagsvc — Autocomplete (ACL) through webapi is always anonymous (teen rules), because no `user_id` is sent. Results have no ORDER BY or DISTINCT. Evidence: webapi `api/app.py:30-32`; yagsvc `app/service.py:352-357`. Specs: store: app-catalog.
- [ ] **X-43** · Medium · open · yagsvc — Release details and the run path apply no age-mode filter, so any account can open and play a release by id regardless of rating. Evidence: yagsvc `app/service.py:114-125`. Specs: store: app-catalog.
- [ ] **X-44** · Low · open · yagsvc — Port upsert ordering and commits:
  - `lock_pointer` is inferred first.
  - The game update and the IGDB insert are committed before the publisher and platform checks, so a 422 leaves game changes behind.
  - Body `descr.uuid` and `descr.igdb_slug` are required but ignored.
  - Publish uploads the IGDB cover only when the release has no localized media at all.

  Evidence: yagsvc `port/service.py:83,118-179`, `port/media_assets.py:65`. Specs: store: app-catalog; yagsvc: port-ingestion, request-error-handling.

### Streaming and input

- [ ] **X-16** · Medium · open · webapp ↔ streamd — Input coverage gaps:
  - On X11, buttons 4/5 (Back/Forward) become wheel events, and horizontal or sub-unit scroll becomes scroll-up.
  - Touch events are ignored by both variants.
  - On Wayland, pointer-lock deltas are applied as absolute positions.
  - Under pointer lock, button and scroll x/y also carry deltas.

  Evidence: streamd `x11/src/navi.c:47-59,135-142`, `wayland/src/navi/navi.c:63-67`; webapp `src/webrtc/remote-controller.js:34-39,227-239,318-320`. Specs: store: remote-input-channel.
- [ ] **X-21** · Low · open · streamd ↔ yagsvc — `MAX_INACTIVITY_DURATION` default is 3600 in streamd code, 600 in yagsvc and in every deployed environment, and 1800 in streamd's dev env. Evidence: streamd `x11/src/utils.h:8`; yagsvc `core/config.py:83`; infra `tofu/modules/yagsvc/main.tf`. Specs: store: game-stream-producer, jukebox-container-runtime.
- [ ] **X-25** · Low · open · streamd ↔ yagsvc — The Wayland variant is not built by the root CMake (although `build.sh --window-system wayland` builds it), and it is likely broken: missing log includes, overlay placed after the encoder, `profile=baseline`, no NVIDIA branch. No deployed runner uses Wayland. yagsvc's resume restart "works only in X11". Evidence: streamd `CMakeLists.txt:10`, `build.sh:44-53`, `wayland/src/main.c:58-61`; infra `tofu/envs/prod/main.tf:246-254`. Specs: store: jukebox-container-runtime; streamd: pipeline-runtime.
- [ ] **X-55** · Low · open · streamd — Some startup failures crash with SIGSEGV instead of exiting 1, because the code logs and continues with NULL pointers. Cases: `gst_parse_launch` failure, a missing `ximagesrc0` or `overlay`, an `XOpenDisplay` failure, or an unset `LOADING_DURATION`. Evidence: streamd `x11/src/main.c:108-131,149`, `x11/src/navi.c:153-157`. Specs: streamd: pipeline-runtime.

### Errors, operations and delivery

- [ ] **X-23** · Low · open · sigsvc ↔ yagsvc — Client-supplied `preferred_dcs` is forwarded unvalidated, and the committed pending row stays behind after a failure.
  - A string that is not a valid region gives 500 from `DcRegion(dc)`.
  - `eu-central-1` is a valid region with no nodes, so it gives 503.

  The OVH create path rejects `eu-central-1` with 422. webapp currently always sends `null`. Evidence: yagsvc `app/service.py:227,271`, `jukebox/ovh_cluster.py:37-55`; sigsvc `biz/dto.py:106`. Specs: store: cluster-autoscaling; yagsvc: request-error-handling.
- [ ] **X-52** · Low · open · infra/services — Only yagsvc has K8s probes. Nothing reads the `enabled.txt` drain marker. `terminationGracePeriodSeconds` is unset (30 s) and equals `GRACEFUL_STOP_SLEEP` (30 s), so pods are SIGKILLed around the time `start.sh` would forward SIGTERM [Inferred]. Evidence: infra `tofu/modules/*/main.tf`; `*/runtime/bin/start.sh`. Specs: store: system-architecture.
- [ ] **X-56** · Low · open · infra ↔ jukebox — Runner versions differ between the ansible pre-pull list and tofu `APP_RUNNERS_CONF`, and between dev and prod. The `runners.*.gpu` key is declared but never read by yagsvc. Evidence: infra `ansible/roles/jukebox/defaults/main.yml:33-39`, `tofu/envs/prod/main.tf:246-254`, `tofu/modules/yagsvc/variables.tf:61-68`. Specs: store: jukebox-container-runtime.
- [ ] **X-57** · Low · open · infra ↔ service CI — Service CI publishes images; infra pins tags by hand in tofu and deploys manually (no CI in infra). Dev runs yagsvc `0.0.0` vs prod `0.1.0`, and sqldb `0.0.154` vs prod `0.0.2`. yagsvc publishes only when semantic-release cuts a release. Evidence: infra `tofu/envs/dev/locals.tf:25-33`, `tofu/envs/prod/main.tf:82-88`; yagsvc `.github/workflows/release.yml`. Specs: store: system-architecture.
- [ ] **X-58** · Low · open · infra — Internal drift in infra:
  - The local env references an undeclared `module.ovh`.
  - Prod appstor VMs are created without cloud-init `boot.env`.
  - Appstor volume type and size differ between tofu and the scripts.
  - The bastion host default is wrong for prod.
  - Local ansible region names are wrong.
  - `otelcol_gw_ip` is hard-coded.
  - The packer `intel` branch is unreachable.
  - `doc/storage.md` lists exports that no longer exist.
  - Dev DNS `PUBLIC_IP` is `127.0.0.1`.
  - The AWS CDK tests are stale.

  Details: `yag-analysis/infra.md` contradictions X7, X9–X13, X17, X19, X20 and X22. Specs: none (infra-internal).
- [ ] **X-60** · Low · open · webapp — `next build` runs with no environment in the Dockerfile. Pages Next.js prerenders statically may bake `APP_ENV`, `GA_ID` and the AdSense ids as the string `"undefined"`, even though infra supplies them at runtime [Inferred; not built]. Evidence: webapp `Dockerfile`, `src/common/common-utils.tsx`, `src/app/layout.tsx:24-33`; infra `tofu/modules/webapp/main.tf:68-82`. Specs: store: system-architecture.

---

## Open questions

- [ ] **Q-03** · open — Jukebox image (repo `yag-im/jukebox`, not analysed): entrypoint and supervision of streamd, `restart_streamd.sh`, who reads `COLOR_BITS` and `RUN_MIDI_SYNTH`. Partly answered: infra shows every environment uses x11 images only.
- [x] **Q-01** · resolved (infra) — Gateway: Istio ext_authz on `/api/*` (except apps, status and docs) and exact `/webrtc`. The header is copied on allow and never stripped. TLS on 443 plus plain HTTP on 80. See edge-gateway, X-31, X-48, X-49.
- [x] **Q-02** · resolved (infra) — sigsvc replicas are 3 (local), 1 (dev) and 2 (prod). Stickiness is a gateway consistent hash on the `sigsvc_wsconnid` cookie.
- [x] **Q-04** · resolved (infra) — Appstor uses btrfs + NFSv4.2. `clone_app.sh` makes reflink copies. `appstor0-vol` is an NFS docker volume. Clones are never deleted and never replicated (X-51).
- [x] **Q-05** · resolved (infra) — Prod replicas are webapp, webapi, sigsvc and yagsvc ×2; jobs and sqldb ×1. jobs flags are sync=true, scale=false, trim=true in every environment. `enabled.txt` is unused (X-52).
- [x] **Q-06** · resolved (infra) — No TURN server. Every environment uses Google STUN.
- [ ] **Q-07** · partly resolved — yagsvc is ClusterIP only (no gateway route). No in-cluster caller exists for `/apps/run|pause|resume|stop`, `/jukebox/containers/run`, `/jukebox/nodes/*/pause|resume` or `/jukebox/ovh/*`. `pull_image` is called by hand. `/ports/*` is presumably run from a developer devcontainer (it needs `/mnt/data` and an AWS profile) [Inferred]. Still open: confirm the operator workflow.
- [x] **Q-08** · resolved — Nothing writes `recently_played_games` (became X-41).
- [ ] **Q-09** · open — Does the forked webrtcsink (`add_send_webrtc_stats_1_28_9`) send `submitWebRtcStats`, and in what format?
- [x] **Q-10** · resolved (infra + operator) — Schema reaches environments through volume re-init with a data-only restore, or manual DDL. The ownership migration was run by hand (X-02). There is no backup or HA (X-50).
- [x] **Q-11** · resolved (infra) — `SIGNALER_AUTH_TOKEN` was removed in infra commit `cc155e6`. Nothing validates `sigsvc_authtoken` (X-04).
- [x] **Q-12** · resolved (infra) — Docker port 2375 is reachable from all pods and the private network, with no TLS (X-32).
- [x] **Q-13** · resolved (infra) — Nothing sets `is_active=false` except a user's own PUT (X-12).
- [ ] **Q-14** · open — Are the browser lip-sync effects of the `rtpsource.c` patch (constant RTCP SR timestamp) known and accepted?
- [ ] **Q-15** · open — What is the actual prod schema (enum values, indexes, ownership)? Prod runs sqldb image `0.0.2` plus manual DDL. A `pg_dump --schema-only` of prod compared with `init/` would settle X-01, X-02 and X-03 for prod.
- [ ] **Q-16** · open — Are the dev and prod OpenStack projects separate? Scale-down is environment-agnostic within a project (X-40).
