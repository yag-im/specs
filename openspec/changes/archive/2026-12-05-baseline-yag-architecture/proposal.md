# Proposal: Baseline the yag.im system architecture

## Why

yag.im is spread across eight repositories (`sqldb`, `yagsvc`, `webapi`, `webapp`, `jobs`, `sigsvc`, `streamd`, `infra`), and no system-level specification exists. The cross-service contracts live only implicitly in code and infrastructure config. This change records the behaviour the system has **today**, including its defects, as reviewable OpenSpec requirements. It also starts a persistent issue register, so later changes can fix the problems one at a time against a known baseline.

## What Changes

- Add baseline specifications for the system architecture, the edge/gateway, the shared cross-service contracts and the cross-service domain behaviour. They are reconstructed from source at commits pinned in `ISSUES.md`, the per-repo inventories in `yag-analysis/*.md`, one operator statement (database ownership), and an independent source-level review.
- Describe current behaviour only, however flawed. Defects and inconsistencies are stated as they behave and cite IDs from the persistent register `ISSUES.md` at the specs repo root: 60 issues (`X-01`–`X-60`) and 16 questions (`Q-01`–`Q-16`). Nothing is silently resolved.
- Tag every requirement with owning repo, producers and consumers, [Confirmed] or [Inferred] status, issue IDs and source evidence.
- No **BREAKING** changes: this is a documentation baseline.

## Capabilities

### New Capabilities

- `system-architecture`: services and responsibilities, dependency graph, external dependencies, perimeter trust, K8s workloads and replicas, probes and shutdown, delivery, secrets, observability.
- `edge-gateway`: Istio public gateway hosts and listeners, path routing, ext_authz coverage and `x-auth-uid` propagation, sticky signalling routing, TLS, publicly exposed operational endpoints.
- `platform-data-ownership`: schema ownership, runtime and operator writers, DB-enforced invariants, stored formats, schema delivery and backups, appstor app and clone storage, object storage, persistence boundaries.
- `service-error-contract`: RFC 9457 problems, how each caller maps them (webapi, sigsvc, jobs, webapp), 500-class gaps, timeouts, retries, partial commits.
- `user-identity`: OAuth sign-in, the session cookie, gateway verification, webapi's two identity mechanisms, own-profile read and update, age mode, cross-tab sync.
- `app-catalog`: search, filter precedence, age filtering, release details, autocomplete, "my stuff", port upsert and publish, public cluster status.
- `game-session-lifecycle`: the session entity and `ws_conn` binding, state transitions, creation rules and races, resume, disconnect semantics, close, client orphan handling, timers, quota.
- `signaling-protocol`: handshake identity, roles, producer push, session messages, start, relay, end handling, concurrent disconnect handling, error frames, pod affinity, addressing, client behaviour on signalling loss.
- `jukebox-container-runtime`: host provisioning, occupancy, node and core selection, encoder and image selection, launch spec, app clone, container env contract, pause/resume/stop, image pre-pull.
- `cluster-autoscaling`: OVH inventory sync, node identity and addressing, the scaling algorithms (implemented but disabled), cluster state and status views, region coverage.
- `session-reconciliation`: jobs scheduling and flags, non-overlap, snapshot trimming, matching, orphan and age rules, failure isolation, lack of coordination.
- `game-stream-producer`: streamd producer identity, X11 capture and encode, the undeployed Wayland variant, loading overlay, inactivity watchdog, termination, logging, patched media stack.
- `remote-input-channel`: the `input` data channel, message schema, coordinates and pointer lock, keyboard encoding and injection, Escape handling, producer coverage gaps, activity timer, no gamepad.

### Modified Capabilities

None. `openspec/specs/` is empty.

## Impact

- **Code and infrastructure**: none. No application or infra file changes.
- **Specs**: 13 new capabilities once this change is archived.
- **New persistent file**: `ISSUES.md` (specs repo root), the issues and TODO register that survives the archive. Future fix changes reference and close its items.
- **Not analysed**: `yag-im/jukebox` (runner images, streamd supervision, `restart_streamd.sh`) and the ports tooling. Requirements that depend on them are [Inferred] and linked to open questions.
