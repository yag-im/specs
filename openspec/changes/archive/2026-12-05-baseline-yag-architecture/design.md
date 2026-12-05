# Design: Baseline the yag.im system architecture

## Context

See `proposal.md` for why this change exists. This document reconstructs the **current** system and explains how the baseline is organised. Every defect, inconsistency, risk and open question lives in the persistent register **`ISSUES.md`** at the root of the specs repository (`X-nn`, `Q-nn`).

**Sources.**
- Eight repositories at pinned commits:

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

- The per-repo inventories in `yag-analysis/<repo>.md`, including `infra.md`.
- One operator statement (2026-12-05): role `yag` owns every database object in existing environments, and the single-owner migration was run by hand and its script then deleted.

**Validation performed.**
- An independent review checked every spec requirement against the source; its findings are folded into this revision.
- The jobs unit tests were run (38 passed).
- yagsvc's live OpenAPI spec was diffed against the three committed client snapshots.

**Not executed.** Builds (streamd, webapp, sqldb image), `tofu plan`, Ansible and Packer runs, and anything end-to-end. Claims that depend on runtime behaviour of Istio, Envoy, GStreamer or Next.js are tagged [Inferred].

## Goals / Non-Goals

**Goals:**
- Reconstruct services, dependencies, contracts, entity ownership, workflows, persistence boundaries, cross-service state transitions, failure propagation, deployment topology and invariants (§§1–10).
- Describe the existing system exactly, including defects. Every requirement carries owner, producers and consumers, status, issue references and source evidence.
- Keep one persistent, ID-stable issues and TODO register that later changes can close item by item.

**Non-Goals:**
- Fixing, redesigning or recommending anything. Fixes come later, as separate OpenSpec changes that cite `X-nn`.
- Specifying the internals of repos that weren't analysed: `yag-im/jukebox` images, the ports tooling. They are named as dependencies and their gaps are open questions.

## Decisions

**D1 — The baseline is a change, not a direct write to `openspec/specs/`.** It is reviewed before it becomes the source of truth.

**D2 — Capabilities follow cross-service contracts, not repositories.** There are 13 capabilities. Each shared contract has one home that lists every producer and consumer. Alternative considered: one spec per repo; rejected because it splits contracts in two and hides inconsistencies.

**D3 — Provenance is inline in every requirement.** Each requirement carries an `Owner · Producers/Consumers · Status · Issues · Evidence` line. As a result, 81 requirement descriptions exceed 500 characters and `openspec validate --strict` warns about each; plain validation passes. Alternative considered: a separate traceability table; rejected because evidence would drift away from the claim it supports. Task 1.3 asks reviewers to confirm this trade-off.

**D4 — Issues are described, never resolved, in specs.** Where behaviour is defective or two services disagree, the requirement states what happens and cites `X-nn`. "SHALL" means "the current implementation does this", not that it is desired.

**D5 — The issues register lives outside the change (`ISSUES.md`).** The change and its `design.md` are archived; the register is not. Specs reference only IDs. Alternative considered: keeping the register in `design.md`; rejected because the IDs would stop resolving once the change is archived.

**D6 — `edge-gateway` is a capability of its own.** The infra repo showed that routing, ext_authz coverage, header propagation and sticky hashing form a contract between infra, webapi, sigsvc, webapp and streamd. Spreading it across other specs would hide X-31.

**D7 — Operator statements count as evidence.** They are tagged `[Confirmed — operator statement <date>]` and are used only where code history cannot show runtime state (database ownership).

---

## 1. Services and responsibilities

| Unit | Runtime | Responsibility | State | Prod replicas |
|---|---|---|---|---|
| webapp | Next.js 14, `next start` on 80 | Catalogue UI (SSR via in-cluster `API_URL`), game player, WebRTC consumer, input capture, analytics and ads | Browser cookie and storage only | 2 |
| webapi | FastAPI on gunicorn/uvicorn, port 80 | OAuth login, signed `session` cookie, `/auth/verify` for ext_authz, account/app/status proxy to yagsvc | Cookie only | 2 |
| sigsvc | websockets on asyncio, port 80 | Signalling relay; proxies session messages to yagsvc | In-memory peers and cache | 2 (sticky) |
| yagsvc | FastAPI modular monolith, 8080 (Service 80), ClusterIP only | account, app, session, jukebox (Docker, SSH, OVH), port (IGDB, S3) | Only DB client | 2 |
| jobs | Python daemon, `schedule` | Node sync every 66 s and session/container trim every 5 s. Scale is disabled | None | 1 |
| streamd | C, GStreamer webrtcsink, inside jukebox containers | X11 capture, H.264 encode, producer signalling, XTest input, inactivity exit | None | 1 per session |
| sqldb | PostgreSQL 16.1 StatefulSet | Schema, triggers, constraints; operator scripts | Owns `yag` DB | 1 |
| infra | OpenTofu, Ansible, Packer, AWS CDK | K8s cluster, Istio gateways, OVH network and VMs, jukebox and appstor hosts, otel stack, DNS and CDN, SSM secrets | tfstate (local) | — |

Not analysed: `yag-im/jukebox` (runner images; `restart_streamd.sh`, entrypoint) and the ports tooling.

## 2. Dependency graph

```mermaid
flowchart LR
  subgraph Internet
    UA[Browser<br/>webapp client]
    OAUTH[OAuth providers]
    CDN[(CloudFront cdn.yag.im<br/>S3 cdn.yag.im)]
    STUN[Google STUN]
  end
  subgraph K8s["OVH managed K8s yag-k8s (default ns, no sidecars)"]
    GW{{istio-gw-public<br/>80/443/2207<br/>ext_authz → webapi}}
    WEBAPP[webapp ×2]
    WEBAPI[webapi ×2]
    SIG[sigsvc ×2]
    YAG[yagsvc ×2<br/>ClusterIP]
    JOBS[jobs ×1]
    DB[(sqldb ×1<br/>PVC 10Gi)]
    OTEL[otel / Loki / Prometheus / Grafana]
    BASTION[bastion]
  end
  subgraph Hosts["OVH vRack 192.168.0.0/16"]
    JB[jukebox hosts<br/>dockerd :2375 no TLS]
    CT[game container<br/>jukebox image + streamd]
    AS[appstor hosts<br/>btrfs + NFS :2049]
  end
  OVHAPI[OVH API / OpenStack]
  IGDB[Twitch OAuth / IGDB]

  UA -- "https /, /api, /auth" --> GW
  UA -- "wss /webrtc (ext_authz)" --> GW
  GW --> WEBAPP & WEBAPI
  GW -- "sticky hash sigsvc_wsconnid" --> SIG
  GW -. "/auth/verify" .-> WEBAPI
  WEBAPP -- "API_URL (in-cluster)" --> WEBAPI
  WEBAPI --> OAUTH
  WEBAPI & SIG & JOBS --> YAG
  YAG --> DB
  YAG -- "Docker API" --> JB --> CT
  YAG -- "SSH clone_app.sh" --> AS
  JB -- "NFS appstor0-vol" --> AS
  YAG --> OVHAPI & IGDB & CDN
  CT -- "wss /webrtc/streamd (no ext_authz)" --> GW
  CT <== "WebRTC media + input DC" ==> UA
  UA & CT --> STUN
  UA --> CDN
  JB & AS -- "host metrics" --> OTEL
```

All edges are [Confirmed] from code and infra config. The only cycles are browser ↔ container media and the streamd → gateway → sigsvc path. Specs: system-architecture, edge-gateway.

## 3. Cross-service contracts

| Contract | Producer(s) | Consumer(s) | Spec |
|---|---|---|---|
| Gateway routes, ext_authz, `x-auth-uid` propagation, sticky hash | infra (+ webapi `/auth/verify`) | webapi, sigsvc, webapp, streamd | edge-gateway |
| webapi public API (`/api/*`, `/auth/*`) | webapi | webapp (client + SSR), gateway | user-identity, app-catalog |
| yagsvc REST (37 operations, RFC 9457) | yagsvc | webapi (8 ops), sigsvc (9), jobs (6), operators, ports tooling | service-error-contract, app-catalog, game-session-lifecycle, cluster-autoscaling |
| `yagsvc.json` snapshots | yagsvc | webapi, sigsvc, jobs | system-architecture |
| Signalling messages | webapp, streamd, sigsvc | the same three | signaling-protocol |
| `sigsvc_wsconnid` cookie / `WS_CONN_ID` | webapp → yagsvc → streamd | sigsvc, gateway hash | signaling-protocol, game-session-lifecycle |
| Container environment, labels, `restart_streamd.sh` | yagsvc | streamd, jukebox image, jobs | jukebox-container-runtime |
| `input` data channel | webapp | streamd | remote-input-channel |
| DB schema and enums | sqldb | yagsvc | platform-data-ownership |
| `clone_app.sh`, NFS `appstor0-vol` | infra (scripts and volumes) | yagsvc, containers | jukebox-container-runtime, platform-data-ownership |
| CDN keys `covers/`, `screenshots/` | yagsvc (port publish) | webapp | app-catalog |
| Port YAML descriptor | ports tooling | yagsvc | app-catalog |

## 4. Shared entities and ownership

| Entity | System of record | Writers | Readers | Notes |
|---|---|---|---|---|
| User | `accounts.users` | yagsvc ← webapi (sign-in, PUT, PATCH) | webapi, yagsvc search | `apps_lib` shape set by webapp; `is_active` writable by the user (X-12, X-41) |
| Release / game | `games.*` | operator scripts, yagsvc port | yagsvc → webapi → webapp | soft refs; `is_visible` |
| Session | `sessions.sessions` | yagsvc ← sigsvc, jobs | sigsvc, jobs, webapp (through sigsvc) | one per user; `closed` only in the log |
| Peer | sigsvc memory | sigsvc | sigsvc | per pod; pairing relies on the sticky hash |
| Container | Docker on the host (truth); `sessions.container` (placement view) | yagsvc | jobs, yagsvc | views reconciled by jobs (X-19, X-39) |
| Node | OVH (truth); `cluster.nodes` | yagsvc sync | yagsvc | sync fragile (X-30); prod is fixed dedicated hosts |
| App clone (incl. saves) | appstor `clones/` | yagsvc (via `clone_app.sh`) | containers over NFS | region-local, never deleted (X-51) |
| Media | S3 `cdn.yag.im` | yagsvc port publish | webapp | CloudFront |

## 5. End-to-end workflows

### 5.1 Sign-in
1. webapp sends the browser to `/auth/{p}?next_url`; the gateway passes `/auth/*` through without ext_authz.
2. webapi sends the browser to the provider; the provider calls back to webapi.
3. webapi fetches user info and calls yagsvc `POST /users/oauth/sign_in`.
4. If the user is active, webapi sets `session.user_id` and redirects 302 to the unvalidated `next_url` (X-45).

### 5.2 Browse
1. **SSR:** webapp calls `POST ${API_URL}/apps/search` in-cluster, forwarding the cookie; webapi resolves the optional cookie user.
2. **Client:** the browser calls `/api/apps/search`, which the gateway excludes from ext_authz; the cookie identity is optional.
3. yagsvc applies age filtering: teen rules when anonymous.

### 5.3 Play (new session)

```mermaid
sequenceDiagram
  autonumber
  participant UA as webapp
  participant GW as istio-gw-public
  participant W as webapi
  participant S as sigsvc pod (hash of W-cookie)
  participant Y as yagsvc
  participant D as sqldb
  participant A as appstor
  participant N as jukebox dockerd
  participant P as streamd
  participant J as jobs
  UA->>GW: GET /api/accounts/user
  GW->>W: /auth/verify/api/accounts/user (cookie)
  W-->>GW: 200 x-auth-uid=U
  GW->>W: GET /api/accounts/user + x-auth-uid
  UA->>GW: WSS /webrtc (cookies session, sigsvc_wsconnid=W)
  GW->>W: ext_authz → x-auth-uid=U
  GW->>S: upgrade (hash W) + x-auth-uid
  S-->>UA: welcome{C}
  UA->>S: setPeerStatus{listener}; getSessions
  S->>Y: GET /sessions/users/U/sessions → []
  UA->>S: createSession{app}
  S->>Y: POST /sessions/create {U, ws_conn{W,C}} (≤55 s)
  Y->>D: INSERT pending; COMMIT
  Y->>A: SSH clone_app.sh (no timeout)
  Y->>N: docker run (env WS_CONN_ID=W, WS_CONSUMER_ID=C, SIGNALER_URI=wss://<tld>/webrtc/streamd)
  Note over J,D: if >20 s have passed, jobs may already have deleted the row (X-28)
  Y->>D: UPDATE container (unique core index; ≤3 attempts)
  Y-->>S: {session_id X}
  S-->>UA: sessionCreated{X}
  P->>GW: WSS /webrtc/streamd (cookie W, Host <tld>) — no ext_authz
  GW->>S: same pod (hash W)
  P->>S: setPeerStatus{producer, consumerId C}
  S-->>UA: peerStatusChanged → producerAdded (may arrive before sessionCreated: X-35)
  UA->>S: startSession{Pid, X}
  S->>Y: POST /sessions/X/start → active
  S-->>P: startSession{C,X}
  S-->>UA: sessionStarted
  P-->>UA: peer{offer}; UA-->>P: peer{answer}; ICE both ways (relayed)
  P-->>UA: media (STUN only) + "input" data channel
```

### 5.4 Leave, resume, exit
- **Tab close or network drop.**
  1. The consumer socket closes.
  2. sigsvc forwards `endSession{soft:true}` to streamd and drops it from the registry.
  3. yagsvc pauses the container; the row becomes `paused`.
  4. If the socket dropped mid-game, webapp reloads the page.
- **Next Play.** `getSessions` returns the orphan.
  - Resume on a paused session sends `createSession` for the same app. yagsvc sets the row to `pending` with the new `ws_conn` (committed), unpauses, and runs `restart_streamd.sh W' C'`. The restarted streamd then registers [Inferred: Q-03].
  - The resume window is shortened by X-17: a container created more than 15 minutes ago is stopped about 5 s after the pause.
- **Exit Game.** A hard `endSession`: streamd is told, yagsvc closes the session, webapp receives `sessionEnded` and reloads.
- **Game, streamd or inactivity exit.** streamd exits after 600–660 s without input, or when the game ends. Its socket closes, sigsvc does a hard end, yagsvc closes the session, and the container is auto-removed.

### 5.5 Background
- **jobs trim** (every 5 s) runs on one snapshot; any cluster-state failure skips the run (X-19). It closes orphaned sessions (> 30 s), pending sessions (> 20 s) and paused sessions (> 600 s). It stops orphaned containers (> 30 s after creation) and paused containers (> 900 s after creation).
- **jobs sync** (every 66 s) asks yagsvc to reconcile `cluster.nodes` with OVH. It is fragile against unknown server states (X-30).
- **Scaling** is not run in any environment (X-53).

### 5.6 Catalogue and media
- An operator runs `update_tables.sh` for the IGDB CSVs and patches; releases are then refreshed from the ports project.
- The ports tooling, presumably from a developer devcontainer, calls yagsvc `/ports/...` (upsert) and `/publish` (S3) (Q-07).

## 6. Persistence boundaries

- **PostgreSQL.** yagsvc is the only runtime client; operators use scripts through the bastion. Single replica, no backups (X-50).
- **sigsvc.** Pod memory; pairing depends on the sticky hash; lost on restart.
- **Jukebox hosts.** Docker state is the truth for containers; containers are auto-removed with their logs.
- **Appstor.** `apps/` is replicated east to west. `clones/` is region-local and never deleted (X-51).
- **Browser.** `session` and `sigsvc_wsconnid` cookies (neither Secure), localStorage, sessionStorage.
- **S3/CloudFront** for media; the S3 `yag-im-ports` bucket exists but no analysed code writes to it.
- **Loki.** Logs kept 31 days, possibly containing cookies (X-46).

## 7. Cross-service state transitions

```mermaid
stateDiagram-v2
  [*] --> pending: createSession → sigsvc → yagsvc (row committed)
  pending --> pending: container written after placement
  pending --> active: startSession → yagsvc start
  pending --> paused: consumer disconnect / soft end (needs container; else 409, X-36)
  active --> paused: consumer disconnect / soft endSession (orphan Resume on active)
  paused --> pending: Resume → createSession same app (committed before unpause, X-38)
  active --> deleted: Exit (hard end) / producer disconnect / webapp WebRTC error (X-15) / any peer's endSession (X-29)
  paused --> deleted: dialog Close / jobs >600 s / jobs orphan after container stopped at >900 s since creation (X-17)
  pending --> deleted: jobs >20 s, even mid-create (X-28) / orphan >30 s; container not stopped (X-20)
  deleted --> [*]: sessions_logs 'closed'
```

Coupled lifecycles:

| Entity | Lifecycle |
|---|---|
| Container | running ↔ paused; removed on stop, crash or streamd exit (auto-remove) |
| Peer | connected → registered → detached (removed by the other party's end; socket open) → gone |
| WebRTC session (webapp) | idle → connecting → streaming → closed, never moving backwards |
| Node | registered by sync while ACTIVE; scale-driven transitions unused |

## 8. Failure propagation and recovery

| Origin | Propagation | Recovery |
|---|---|---|
| Docker or SSH script failure during placement | yagsvc 502 → 1409 → "Service Unavailable" → reload | Pending row remains; jobs deletes it after > 20 s. Retries in that window get 409 or 429 |
| SSH connect or auth failure, unknown runner or region | yagsvc 500 → 1409 | as above |
| Slow clone (> 20 s) | jobs deletes the row → yagsvc 404 → 1404 "Game Session Not Found"; container orphaned (X-28) | orphan sweep stops the container |
| Region full | yagsvc 503 → 1409 | none: scaling disabled (X-53) |
| Same-app double create | 409 → 1409 "Service Unavailable" | user waits |
| Other app's session exists | 429 → 1429 "Too Many Game Sessions" | resume or close it |
| Producer registers before `sessionCreated` | UI stuck on "Connecting" (X-35) | manual reload |
| Consumer socket drop | soft end → pause → page reload | resume on the next Play (X-17 may have stopped the container) |
| Producer or game exit | hard end → close → webapp reloads | — |
| sigsvc pod restart | peers on that pod lost; streamd does not reconnect itself | jobs orphan and pending rules |
| A Docker node unreachable, or a bad container image tag or labels | cluster state 502 or 500 → trim skipped every tick (X-19) | none until fixed |
| An OVH server in an unknown state | sync 500 every 66 s (X-30) | none; `cluster.nodes` goes stale |
| yagsvc down | webapi 500 or 409; sigsvc 1409; jobs logs; probes restart pods | K8s liveness on `/healthz` |
| Database volume loss | total | manual data-only dump restore (X-50) |
| Malformed signalling message | no reply; webapp waits | user reload |

## 9. Deployment topology and infrastructure

- **Cluster.** OVH managed Kubernetes `yag-k8s` in US-EAST-VA-1: nodepool d2-8 ×2, private network `yag-pn` (192.168.0.0/16) on the vRack. The app pods have no Istio sidecars.
- **Edge.** Istio `istio-gw-public` (OVH LoadBalancer) serves 80 and 443 for `<tld>` and `grafana.<tld>`, plus 2207 for the bastion. cert-manager provides Let's Encrypt certificates. A private gateway serves the OTLP collector on 4317.
- **Environments.**

  | | local | dev | prod |
  |---|---|---|---|
  | Domain | `yag.mk` | `dev.yag.im` | `yag.im` |
  | Cluster | minikube | OVH | OVH |
  | Image tags | — | sqldb 0.0.154, yagsvc 0.0.0 | sqldb 0.0.2, yagsvc 0.1.0 |
  | Jukebox nodes | — | 2 dedicated | 3 dedicated |
  | DCs | us-west-1, eu-central-1 | us-west-1, us-east-1 | us-west-1, us-east-1 |
- **Game hosts.** Dedicated Intel-iGPU servers on `eno2` (vRack). dockerd listens on the private IP at 2375 with no TLS, and per-node K8s Services make it reachable from every pod. Containers use host networking on hosts with public IPs; there is no firewall.
- **Storage hosts.** One appstor per region (b3-8, 1000 GB volume in prod), btrfs with NFSv4.2 on the private IP. lsyncd replicates `apps/` from the east master to the west replica.
- **Delivery.** Service repos publish to GHCR. Infra pins tags in tofu and is applied by hand with no CI. Secrets come from AWS SSM. tfstate is local.
- **Observability.** otelcol DaemonSet → otelcol-gw → Loki (31 days) and Prometheus (no Alertmanager); Grafana is public. Apps export no telemetry.

## 10. Invariants and constraints

| # | Invariant | Status | Enforced by / issue |
|---|---|---|---|
| I-1 | Only yagsvc touches the database at runtime | Confirmed | credentials only in yagsvc |
| I-2 | At most one session per user | Confirmed | DB unique + yagsvc check |
| I-3 | At most one session per (node, first core); one core per container | Confirmed | DB partial index + 3 retries |
| I-4 | Pending session committed before placement | Confirmed | yagsvc (X-28) |
| I-5 | Placement only in `preferred_dcs[0]`, no fallback | Confirmed | yagsvc |
| I-6 | Node occupancy comes from DB sessions, not Docker | Confirmed | yagsvc |
| I-7 | Consumer and producer meet on one sigsvc pod | Confirmed (config) | gateway sticky hash on `sigsvc_wsconnid` |
| I-8 | Consumer disconnect = pause; producer disconnect = close | Confirmed | sigsvc |
| I-9 | `x-auth-uid` is trustworthy only on ext_authz paths (`/api/*` except apps/status/docs, exact `/webrtc`) | Confirmed / Inferred | gateway (X-31) |
| I-10 | yagsvc, Docker 2375 and NFS are protected only by network placement | Confirmed | none (X-32) |
| I-11 | `closed` never appears on a live row | Confirmed | delete + trigger |
| I-12 | Every session row change is audited | Confirmed | trigger |
| I-13 | Sessions and containers matched by `(app_release_uuid, user_id)` labels | Confirmed | jobs (X-39) |
| I-14 | Enum value sets owned by sqldb; yagsvc runs no DDL | Confirmed | `create_type=False` (X-01) |
| I-15 | Deployed streaming is X11 only; one encoder per binary | Confirmed | runner config, CMake |
| I-16 | No inter-service retries except IGDB, core allocation and the OAuth race | Confirmed | — |
| I-17 | Browser reaches webapp, webapi and sigsvc on one origin; SSR reaches webapi in-cluster | Confirmed | gateway routes, `API_URL` |
| I-18 | Catalogue references are soft (no FKs) | Confirmed | DDL |
| I-19 | Capacity is the fixed set of dedicated nodes (scaling disabled) | Confirmed | jobs flags (X-53) |
| I-20 | A user's game clone lives only in the region where it was first used | Confirmed | appstor (X-51) |

---

## Issues and open questions

All entries live in **`ISSUES.md`**, which is persistent and ID-stable, with a TODO checkbox and status per item. Summary at baseline:

- **Issues:** X-01 to X-60: 60 items, of which 8 High, 25 Medium and 27 Low. The High items are:
  - session reaped mid-create (X-28);
  - no authorisation on session messages (X-29);
  - unknown OVH server states break sync (X-30);
  - forgeable `x-auth-uid` on `/webrtc/streamd` (X-31);
  - unauthenticated Docker and NFS (X-32);
  - paused-container rule uses creation time (X-17);
  - all-or-nothing cluster state (X-19);
  - no database backup or HA (X-50).
- **Open questions:** Q-03, Q-07, Q-09, Q-14, Q-15 and Q-16 remain open. Q-01, Q-02, Q-04, Q-05, Q-06, Q-08 and Q-10 to Q-13 were answered from infra, code or the operator statement.

## Risks / Trade-offs

- **[Risk] Line-number evidence drifts as repos move.** Every citation is tied to the commits pinned in `ISSUES.md`; verify against those commits.
- **[Risk] SHALL statements about defects read as endorsement.** D4 plus the `X-nn` references make them observational. Closing an issue requires a new change that modifies the requirement.
- **[Risk] Inferred runtime semantics** (Istio path matching, Envoy header overwrite, webrtcsink behaviour, Next.js prerendering) could be wrong. They are tagged [Inferred]; tasks group 2 lists targeted runtime checks.
- **[Trade-off] Inline provenance vs strict validation.** See D3.
- **[Trade-off] `ISSUES.md` sits outside OpenSpec tooling.** `openspec validate` does not check it. Task 1.4 cross-checks IDs.

## Migration Plan

There is no system migration.
1. Review this change and `ISSUES.md`.
2. Run `openspec validate baseline-yag-architecture`.
3. Archive. This creates `openspec/specs/<capability>/spec.md` for all 13 capabilities. `ISSUES.md` stays where it is.
4. Fix issues later, one OpenSpec change each, citing `X-nn`. Each fix updates the affected requirement and ticks the item in `ISSUES.md`.

## Open Questions

See `ISSUES.md` → Open questions: Q-03, Q-07, Q-09, Q-14, Q-15, Q-16. None of them blocks archiving the baseline; each is already reflected as [Inferred] in the affected requirements.
