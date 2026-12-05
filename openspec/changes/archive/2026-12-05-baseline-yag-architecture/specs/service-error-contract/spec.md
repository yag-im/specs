# Spec Delta

## Purpose

Defines how failures are represented and passed between yag.im services: yagsvc's RFC 9457 problem documents, how webapi, sigsvc, jobs and webapp translate them, and the timeouts, retries and partial-commit behaviour on each inter-service hop.

## ADDED Requirements

### Requirement: yagsvc reports failures as RFC 9457 problems
yagsvc SHALL return application errors as `application/problem+json` with `type`, `title`, `status` and `instance`. `detail` and extension members SHALL be omitted when null. Problem `type` ids SHALL be explicit and unique. Request validation errors SHALL be 422 `validation` without input echo. Unhandled errors SHALL be 500 with no internals. Framework 404/405 SHALL keep FastAPI's default body.
Owner: yagsvc · Consumers: webapi, sigsvc, jobs · [Confirmed] · Evidence: yagsvc `errors.py:19-26`, `api/errors.py:78-98`; fastapi-rfc9457 `handlers.py` (`exclude_none`); `tests/unit/test_api.py`.

#### Scenario: Cluster full during placement
- **WHEN** placement finds no node
- **THEN** yagsvc returns 503 `cluster-out-of-resources` with no `detail`

### Requirement: yagsvc problem catalogue
yagsvc SHALL use these problem types:

| Status | Types |
|---|---|
| 400 | `malformed-body` |
| 404 | `user-not-found`, `session-not-found`, `app-release-not-found`, `node-not-found`, `container-not-found`, `cloud-instance-not-found`, `app-not-found` |
| 409 | `session-conflict` |
| 422 | `validation`, `invalid-cloud-instance-request`, `company-not-found`, `platform-not-found`, `ua-lock-pointer-unknown` |
| 429 | `sessions-quota-exceeded` |
| 500 | `missing-setting`, `inconsistent-data`, unhandled |
| 502 | `docker-api-failed`, `app-clone-failed`, `cloud-api-failed`, `igdb-failed`, `s3-failed` |
| 503 | `cluster-out-of-resources` (no node, or 3 failed core allocations) |
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `errors.py`, `account/errors.py`, `session/errors.py`, `jukebox/errors.py`, `port/errors.py`, `session/service.py:114`.

#### Scenario: Docker daemon error during launch
- **WHEN** the remote Docker API returns an error while starting a container
- **THEN** yagsvc returns 502 `docker-api-failed`

### Requirement: Some invalid inputs and environment faults surface as 500
yagsvc SHALL return a generic 500 in these cases:
- an unknown runner name;
- an unknown platform slug;
- a `preferred_dcs` string that is not a valid region;
- unparseable WebRTC stats JSON;
- a reserved-core node with no other free core;
- a node with no GPU;
- an OVH server with an unknown status, flavour or region;
- an untagged image or unlabelled `jukebox_*` container while building cluster state;
- an SSH connection or authentication failure during clone;
- a cross-provider OAuth id collision.
Owner: yagsvc · [Confirmed] code paths · Evidence: yagsvc `app/service.py:240-271`, `session/stats.py:28`, `jukebox/service.py:163-183,246-274`, `jukebox/ovh_client.py:112-151`, `jukebox/container.py:71-104`, `account/service.py:76-88`. Issues: X-23, X-30, X-33, X-34, X-47.

#### Scenario: Invalid preferred DC from a client
- **WHEN** sigsvc forwards `preferred_dcs: ["mars-1"]`
- **THEN** yagsvc returns 500 after the pending session row is already committed

### Requirement: webapi maps yagsvc failures to HTTP 409
webapi SHALL turn any yagsvc response other than 200, or a 200 whose body has the wrong type, into `YagSvcProblem`: status 409, `type` `/api/problems/yag-svc`, raw yagsvc body as text in `detail`. The one exception is a 404 on the cookie-user lookup, which SHALL be treated as anonymous. Transport errors and webapi response-validation failures SHALL be 500.
Owner: webapi · Producers: yagsvc · Consumers: webapp · [Confirmed] · Evidence: webapi `biz/errors.py:20-30`, `services/helpers.py:24-32`, `services/yagsvc.py:64-70`. Issue: X-11.

#### Scenario: Missing user on profile read
- **WHEN** `GET /api/accounts/user` names an id yagsvc does not know
- **THEN** webapi returns 409 with the `user-not-found` problem embedded as text

### Requirement: sigsvc maps yagsvc problems to signalling codes
sigsvc SHALL map a yagsvc problem's `type` to a peer error code, regardless of HTTP status:
- `session-not-found` → 1404;
- `sessions-quota-exceeded` → 1429;
- anything else, including non-JSON bodies and transport errors → 1409.

The error message SHALL be the problem's `detail`, falling back to `title`, then to the raw body.
Owner: sigsvc · Producers: yagsvc · Consumers: webapp · [Confirmed] · Evidence: sigsvc `services/yagsvc.py:50-115`; `tests/test_yagsvc.py`.

#### Scenario: Cluster full
- **WHEN** `createSession` hits yagsvc 503 `cluster-out-of-resources`
- **THEN** the consumer receives `{"type":"error","code":1409,"message":"No resources available in the cluster"}`

### Requirement: Only business exceptions reach signalling peers
sigsvc SHALL send `error` frames only for its business exceptions:
- 1400: unknown message type, unknown role, or `getSessions` from an unregistered peer;
- 1404: unknown peer, or the session was not found;
- 1409: an operational error or a yagsvc error;
- 1429: quota.

Malformed JSON, a missing `type`, a missing `sessionId` on `peer`, and pydantic validation failures (missing or unknown fields, wrong types) SHALL only be logged, with no reply.
Owner: sigsvc · Consumers: webapp, streamd · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:235-274`, `biz/errors.py:3-8`.

#### Scenario: Extra field in createSession
- **WHEN** a consumer sends `createSession` with an unexpected field
- **THEN** sigsvc logs a validation error and does not reply

### Requirement: webapp shows dialogs only for codes 1404, 1409 and 1429
webapp SHALL show a blocking dialog, and reload the page on OK, only for sigsvc codes 1404 ("Game Session Not Found"), 1409 ("Service Unavailable") and 1429 ("Too Many Game Sessions"). Other signalling errors SHALL be logged and reported to analytics without changing the UI. HTTP fetch failures SHALL be shown as empty results, "signed out", or a 404 page; only the profile PATCH throws.
Owner: webapp · Producers: sigsvc, webapi · [Confirmed] · Evidence: webapp `src/games/server-error.tsx:11-31`, `game-player.tsx:164-183`, `user-profile-hooks.ts:54-103`.

#### Scenario: Same-app conflict
- **WHEN** yagsvc returns 409 `session-conflict` to a create
- **THEN** the user sees "Service Unavailable"

### Requirement: jobs tolerates stop-target-gone problems
jobs SHALL treat a stop-container problem whose `type` is `node-not-found` or `container-not-found` as success, whatever the status. Any other HTTP 4xx/5xx SHALL raise `YagsvcProblem`. Transport errors SHALL raise httpx exceptions.
Owner: jobs · Producers: yagsvc · [Confirmed] · Evidence: jobs `services/yagsvc.py:120-136`; yagsvc `jukebox/node.py:170-179`. Issue: X-18.

#### Scenario: Node removed before the stop
- **WHEN** trim stops a container on a node that sync has just removed
- **THEN** yagsvc returns 404 `node-not-found`, and jobs logs a warning and continues

### Requirement: Inter-service timeouts
These client timeouts SHALL apply (httpx timeouts are per phase, not a total):

| Hop | Timeout |
|---|---|
| webapi → yagsvc | read, write and pool 10 s; connect 3 s |
| sigsvc → yagsvc | 10 s per phase, connect 3 s; 55 s for `create_session` |
| jobs → yagsvc, jukebox calls | read 120 s, write 30 s, pool 10 s, connect 3 s |
| jobs → yagsvc, session calls | 10 s, connect 3 s |
| yagsvc → Docker | 55 s (node client), 10 s (pull and update); container stop grace 5 s |
| yagsvc → PostgreSQL | statement 30 s |
| yagsvc → IGDB | connect 3 s, read 120 s |
| yagsvc → images.igdb.com | connect 3 s, read 10 s |

SSH clone and OVH/OpenStack calls SHALL have no configured timeout.
Owner: each caller · [Confirmed] · Evidence: webapi `services/helpers.py:8`; sigsvc `services/yagsvc.py:37-39`; jobs `services/yagsvc.py:23-24`; yagsvc `jukebox/node.py:38,82`, `jukebox/docker_client.py:12`, `core/database.py:23-36`, `port/http.py:8-9`, `port/media_assets.py:47`. Issues: X-26, X-47.

#### Scenario: Slow appstor SSH
- **WHEN** the clone over SSH hangs
- **THEN** sigsvc gives up after 55 s with 1409, and yagsvc keeps working. If more than 20 s have passed, jobs has already deleted the pending row (X-28)

### Requirement: Retries
Only these automatic retries SHALL exist:
- **yagsvc IGDB/Twitch HTTP:** urllib3 `Retry(total=5, backoff_factor=3)` on GET and POST, covering connection and read errors and status codes 429, 500, 502, 503 and 504.
- **yagsvc core allocation:** 3 attempts on a unique-index violation.
- **yagsvc OAuth link creation:** a savepoint and a re-read.
- **jobs:** the next scheduled tick.
- **webapp:** TanStack Query's default retries, for thrown fetch errors only.
Owner: yagsvc, jobs, webapp · [Confirmed] · Evidence: yagsvc `port/http.py:12-33`, `session/service.py:89-116`, `account/repository.py:66-75`; jobs `main.py`; webapp `src/query-client/base-query-client-provider.tsx`.

#### Scenario: Docker call fails transiently
- **WHEN** a Docker or OVH call from yagsvc fails once
- **THEN** the failure propagates as a problem response without retry

### Requirement: Partial commits inside yagsvc requests
A yagsvc request SHALL commit on success and roll back on exception. These steps commit mid-request, and a later failure in the same request SHALL NOT undo them:
- the pending-session insert, before placement;
- the resume path's update to `pending` with the new `ws_conn`, before `resume_app`;
- the container assignment;
- the WebRTC stats insert;
- the port game insert from IGDB;
- cluster sync, per service type.
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `api/dependencies.py:16-30`, `session/repository.py:37,50,69`, `session/service.py:54-71`, `session/stats.py:54`, `port/service.py:83,177`, `jukebox/cluster_scaler.py:75`. Issues: X-38, X-44.

#### Scenario: Container run fails after the session insert
- **WHEN** `run_app` raises during `POST /sessions/create`
- **THEN** the `pending` row stays until jobs' long-pending rule deletes it (> 20 s)
