# Spec Delta

## Purpose

Defines the game session, a domain entity shared by webapp, sigsvc, yagsvc, jobs and sqldb. It covers the session's fields and states, which service triggers each transition, what each transition does to the game container, and the races between services that are visible today.

## ADDED Requirements

### Requirement: Session entity
A session SHALL have these fields:
- `id`: uuid4 string;
- `app_release_uuid`;
- `user_id`;
- `status` ∈ {`pending`, `active`, `paused`, `closed`};
- `container`: `{id, node_id, region (name form), cpuset_cpus[]}`, or null until placement;
- `ws_conn`: `{id, consumer_id, producer_id?}`;
- `updated`.

yagsvc SHALL own it. sigsvc SHALL expose it to peers with an extra local `ending` flag, which is always `false` in `sessionsList` because that list is built fresh from yagsvc.
Owner: yagsvc (record), sqldb (table) · Consumers: sigsvc, jobs, webapp · [Confirmed] · Evidence: yagsvc `session/schemas.py`; sigsvc `biz/dto.py:26-79`, `biz/sessions_manager.py`; sqldb `init/102…:6-15`.

#### Scenario: Session listed to the browser
- **WHEN** webapp receives `sessionsList`
- **THEN** each session carries the fields above, with `ending: false`

### Requirement: ws_conn binds a session to signalling peers
- `ws_conn.id` SHALL be the browser's `sigsvc_wsconnid` cookie.
- `ws_conn.consumer_id` SHALL be the browser's sigsvc peer id.
- `ws_conn.producer_id` SHALL be streamd's sigsvc peer id, set by `start`.
- yagsvc SHALL pass `id` and `consumer_id` into the container as `WS_CONN_ID` and `WS_CONSUMER_ID`.
- On `start`, yagsvc SHALL store only `producer_id`, ignoring the `id` and `consumer_id` it is sent.
Owner: sigsvc (ids), yagsvc (store and forward), streamd (env) · [Confirmed] · Evidence: sigsvc `biz/sessions_manager.py:36-60`; yagsvc `jukebox/service.py:315-316`, `session/service.py:139-143`; streamd `x11/src/main.c:88,95`.

#### Scenario: Producer pairing data
- **WHEN** a container is launched
- **THEN** streamd presents the browser's `sigsvc_wsconnid` value as its own cookie and advertises `consumerId` equal to the browser's peer id

### Requirement: Session state transitions
Session status SHALL change only as follows:

| From | To | Trigger |
|---|---|---|
| (none) | `pending` | create |
| `pending` | `active` | start (sigsvc `startSession`) |
| `pending` or `active` | `paused` | pause: consumer disconnect, or a soft `endSession` |
| `paused` | `pending` | create for the same app (resume) |
| any | deleted | close |

`closed` SHALL exist only in `sessions_logs`. `start` SHALL NOT check the current state. `pause` SHALL only require a container (409 otherwise).
Owner: yagsvc · Triggers from: sigsvc, jobs · [Confirmed] · Evidence: yagsvc `session/service.py:38-168`.

#### Scenario: Pausing a pending session that has a container
- **WHEN** the consumer disconnects after placement but before `startSession`
- **THEN** sigsvc soft-ends the session and yagsvc Docker-pauses the container, setting `paused`

#### Scenario: Pausing a pending session with no container
- **WHEN** the consumer disconnects while placement is still running
- **THEN** yagsvc pause returns 409 `session-conflict` (X-36)

### Requirement: Session creation rules
yagsvc `POST /sessions/create` SHALL apply these rules in order:
1. If the user has a session for the same app that is not `paused`, or has no container, return 409 `session-conflict`.
2. If the user has a `paused` session for the same app, resume it.
3. If the user has a session for another app, return 429.
4. Otherwise insert a `pending` row and commit **before** placement. A concurrent insert (unique `user_id`) gives 429.
5. Write `container` after placement. On a core collision, stop that container and retry, up to 3 attempts; then return 503.
Owner: yagsvc · Producers: sigsvc `createSession` · [Confirmed] · Evidence: yagsvc `session/service.py:38-116`; `tests/unit/test_session.py`.

#### Scenario: Second click on the same game
- **WHEN** a `createSession` for the same app arrives while the first session is still `pending`
- **THEN** yagsvc returns 409, sigsvc sends 1409, and webapp shows "Service Unavailable"

#### Scenario: Placement fails after the insert
- **WHEN** container launch fails with 404, 502 or 503
- **THEN** the error reaches the consumer and the committed `pending` row remains until jobs deletes it (> 20 s). Retries in that window get 409 or 429

### Requirement: Creation can lose its row to reconciliation
If placement takes more than 20 s (clone over SSH plus `docker run`), jobs' long-pending rule SHALL be able to delete the row before yagsvc writes `container`. yagsvc SHALL then fail with 404 `session-not-found`, sigsvc SHALL send 1404, and the started container SHALL become an orphan.
Owner: yagsvc, jobs · [Confirmed] code paths; timing [Inferred] · Evidence: yagsvc `session/service.py:84-116`, `session/repository.py:27-50`; jobs `jobs/trim_sessions.py:71-78`. Issue: X-28.

#### Scenario: Slow clone
- **WHEN** cloning a large app takes 25 s
- **THEN** the user sees "Game Session Not Found", and the container is later stopped by the orphan sweep

### Requirement: Resume reuses a paused session
For a `createSession` naming the app of the user's `paused` session, yagsvc SHALL:
1. set the session to `pending` with the new `ws_conn{id, consumer_id}`, clear `producer_id`, and **commit**;
2. unpause the container;
3. run `restart_streamd.sh <ws_conn.id> <consumer_id>` in it, detached;
4. return the same `session_id`.

Whether the restarted streamd registers with the new consumer id depends on the jukebox image (Q-03).
Owner: yagsvc · Producers: sigsvc ← webapp resume dialog · [Confirmed] steps 1–4; re-registration [Inferred] · Evidence: yagsvc `session/service.py:46-71`, `jukebox/service.py:84-94`. Issue: X-38.

#### Scenario: Resume fails at Docker
- **WHEN** the unpause fails with 502
- **THEN** the row stays `pending`, and jobs deletes it after 20 s without stopping the container

### Requirement: Disconnect pauses, producer loss closes
When a peer disconnects, sigsvc SHALL end each of its sessions found through yagsvc:
- **consumer:** a soft end. sigsvc forwards `endSession{soft:true}` to the producer, drops the producer from its registry, and calls yagsvc `pause`.
- **producer:** a hard end. sigsvc forwards `endSession` to the consumer, drops it, and calls yagsvc `close`.

An explicit `endSession` SHALL be hard unless `soft: true`.
Owner: sigsvc · Downstream: yagsvc, streamd, webapp · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:49-123`.

#### Scenario: Browser tab closed
- **WHEN** the consumer WebSocket closes during play
- **THEN** streamd receives `endSession{soft:true}`, the container is Docker-paused, and the row becomes `paused`

#### Scenario: Game exits
- **WHEN** streamd's WebSocket closes because the container ended
- **THEN** sigsvc calls `close`, the row is deleted, and webapp receives `endSession` and reloads

### Requirement: Close is idempotent and best-effort on the container
yagsvc `POST /sessions/{id}/close` SHALL stop the container only when the session is `active` or `paused` and has one, and SHALL then delete the row. A failed stop SHALL be logged and the close continues. An unknown session id SHALL return 200.
Owner: yagsvc · Producers: sigsvc, jobs · [Confirmed] · Evidence: yagsvc `session/service.py:147-168`. Issue: X-20.

#### Scenario: Closing a pending session that has a container
- **WHEN** a `pending` session that already has a container is closed
- **THEN** the row is deleted without stopping the container

### Requirement: Client orphan-session handling
Before playing, webapp SHALL send `getSessions`:
- **No sessions:** enter fullscreen and send `createSession`.
- **More than one:** only log, leaving the Play button visible.
- **Exactly one:** show a resume dialog:
  - Resume on a `paused` session sends `createSession` for its app.
  - Resume on an `active` session sends `endSession{soft:true}`, then `createSession` when `sessionEnded` arrives.
  - Resume on a `pending`, `closed` or null session enters fullscreen and "Connecting" and sends nothing.
  - Close sends `endSession` (hard), then `createSession` for the current game.
Owner: webapp · [Confirmed] · Evidence: webapp `src/games/game-player.tsx:150-157,185-204,475-494`. Issue: X-14.

#### Scenario: Orphan in pending state
- **WHEN** the only orphan is `pending` and the user clicks Resume
- **THEN** the UI stays on "Connecting"

### Requirement: Client-initiated hard close on WebRTC failure
webapp's `WebRTCSession.close()` SHALL send `endSession` without `soft` whenever the state is not idle, including after SDP or ICE errors, so sigsvc closes the session. Data-channel errors SHALL only drop the remote controller.
Owner: webapp · Downstream: sigsvc, yagsvc · [Confirmed] · Evidence: webapp `src/webrtc/webrtc-session.js:126-134`, `remote-controller.js:102-116`. Issue: X-15.

#### Scenario: ICE failure mid-launch
- **WHEN** ICE negotiation fails for a new session
- **THEN** the session row is deleted and the container stopped, rather than paused

### Requirement: Session timers
jobs' session rules (pending > 20 s, paused > 600 s, orphan session > 30 s) SHALL measure from `sessions.updated`, which any row update refreshes. Container rules (orphan container > 30 s, paused container > 900 s) SHALL measure from Docker container **creation** time.
Owner: jobs, sqldb · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:18-21,51-122`; sqldb `init/102…:37-50`. Issue: X-17.

#### Scenario: Pause late in a long session
- **WHEN** a container created 20 minutes ago is paused
- **THEN** jobs stops it within about 5 s, so the 600 s paused-session window does not apply

### Requirement: Quota is one session per user
A user SHALL have at most one session in any state, enforced by the yagsvc check and the DB constraint. A session for another app SHALL be reported as code 1429, "Too Many Game Sessions". A same-app conflict SHALL be reported as 1409, "Service Unavailable".
Owner: yagsvc, sqldb · Consumers: sigsvc, webapp · [Confirmed] · Evidence: yagsvc `session/service.py:40-82`; webapp `server-error.tsx`.

#### Scenario: Second game while one is paused
- **WHEN** a user with a paused session for game A creates one for game B
- **THEN** yagsvc returns 429 and webapp shows "Too Many Game Sessions"
