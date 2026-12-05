# Spec Delta

## Purpose

Defines the background reconciliation done by the jobs service: how jobs are enabled, scheduled and isolated, and the rules that close stale sessions and stop orphaned or long-paused containers through yagsvc.

## ADDED Requirements

### Requirement: In-process scheduling with opt-in jobs
jobs SHALL run as one long-lived process (one replica) that schedules itself with the `schedule` library, polling every second:

| Job | Flag | Interval | yagsvc call |
|---|---|---|---|
| sync | `APP_ENABLE_CLUSTER_SYNC_JOB` | 66 s | `POST /jukebox/cluster/state/sync` |
| scale | `APP_ENABLE_CLUSTER_SCALE_JOB` | 1 min | `POST /jukebox/cluster/scale` |
| trim | `APP_ENABLE_SESSIONS_TRIM_JOB` | 5 s | trim rules below |

All flags SHALL default to false. Every deployed environment SHALL set sync=true, scale=false and trim=true. With no flag set, the process SHALL exit 0. Without `APP_YAGSVC_URL` it SHALL fail at import.
Owner: jobs, infra · [Confirmed] · Evidence: jobs `main.py:29-65`, `settings.py:9-17`; infra `tofu/envs/prod/main.tf:106-108`.

#### Scenario: Prod job set
- **WHEN** jobs starts in prod
- **THEN** sync runs every 66 s, trim every 5 s, and scale never

### Requirement: A job never overlaps itself
Each job SHALL have its own worker thread and queue. A tick SHALL enqueue the job only when its queue is empty, so at most one run executes and one waits. Different jobs SHALL run concurrently.
Owner: jobs · [Confirmed] · Evidence: jobs `main.py:17-26,54-61`.

#### Scenario: Slow trim run
- **WHEN** a trim run takes 100 s
- **THEN** exactly one more trim run starts right after it ends

### Requirement: Trim works from one snapshot
Each trim run SHALL read all sessions (`GET /sessions`, 10 s timeout), then the live cluster state (`GET /jukebox/cluster/state`, 120 s), and apply every rule to that snapshot. If either read fails, the whole run SHALL be skipped.
Owner: jobs · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:125-132`. Issue: X-19.

#### Scenario: Cluster state unavailable
- **WHEN** cluster state returns 502 or 500
- **THEN** nothing is trimmed on that tick

### Requirement: Sessions and containers matched by app and user
Trim SHALL match containers to sessions by the key `"{app_release_uuid}|{user_id}"`, built from the container labels, keeping one container per key (the last one seen). It SHALL NOT use `session.container.id`.
Owner: jobs · Producers of labels: yagsvc · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:81-122`. Issue: X-39.

#### Scenario: Leftover container for the same game
- **WHEN** a user has a new session for game G while an old container for G and the same user still runs
- **THEN** the old container is not treated as an orphan while the new session exists

### Requirement: Orphan sweep
Trim SHALL:
- close any session, in any status, that has no matching container and whose `updated` is more than 30 s old;
- stop any container that has no matching session and whose creation is more than 30 s old.
Owner: jobs · Downstream: yagsvc close and stop · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:21,81-122`; `tests/test_job_trim_sessions.py`.

#### Scenario: Container left by a closed pending session
- **WHEN** a pending session's row is deleted while its container keeps running, and no session with the same key exists
- **THEN** the container is stopped on the next tick, because its creation time is already more than 30 s old

### Requirement: Long-pending and long-paused session limits
Trim SHALL close `pending` sessions whose `updated` is more than 20 s old, and `paused` sessions whose `updated` is more than 600 s old. The pending limit SHALL also apply to sessions whose creation request is still running.
Owner: jobs · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:18-20,51-79`. Issue: X-28.

#### Scenario: Abandoned paused session from a short game
- **WHEN** a container created less than 5 minutes before the pause stays paused for 10 minutes
- **THEN** the session is closed by the 600 s rule, and yagsvc stops its container

### Requirement: Paused containers older than 15 minutes are stopped
Trim SHALL stop every container whose Docker status is `paused` and whose **creation** is more than 900 s old, whatever its session state.
Owner: jobs · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:59-68`. Issue: X-17.

#### Scenario: Pause after 20 minutes of play
- **WHEN** a container created 20 minutes ago is paused
- **THEN** it is stopped within about 5 s, the session is later closed as an orphan, and Resume is not possible

### Requirement: Failure isolation and no retries
A failure closing one session or stopping one container SHALL be logged without stopping the run. Failed runs SHALL be retried only by the next tick. `cancel_on_failure` SHALL have no effect. Job tracebacks SHALL be printed to stdout instead of the structured logger.
Owner: jobs · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py:26-38`, `jobs/misc.py:15-24`, `main.py:17-21`. Issue: X-18.

#### Scenario: Sync fails repeatedly
- **WHEN** `POST /jukebox/cluster/state/sync` returns 500 on every call
- **THEN** jobs calls it again every 66 s and prints each traceback

### Requirement: No coordination across replicas or jobs
jobs SHALL have no leader election or lock. Each deployed environment SHALL run one replica. Within that process, sync and scale (when enabled) SHALL be able to run at the same time and both write `cluster.nodes`.
Owner: jobs, infra · [Confirmed] · Evidence: jobs `main.py:38-60`; infra `tofu/modules/jobs/main.tf`. Issue: X-40.

#### Scenario: Duplicate close
- **WHEN** two closes for the same stale session race
- **THEN** yagsvc deletes the row once and logs the second close as already closed
