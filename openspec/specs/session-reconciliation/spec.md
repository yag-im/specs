# session-reconciliation Specification

## Purpose

Defines the cross-service aspects of the jobs service's background reconciliation: which jobs run in each environment, and the absence of coordination between job runs. The trim rules and runner mechanics are jobs-internal and live in the jobs repository's specs.

## Requirements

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

### Requirement: No coordination across replicas or jobs
jobs SHALL have no leader election or lock. Each deployed environment SHALL run one replica. Within that process, sync and scale (when enabled) SHALL be able to run at the same time and both write `cluster.nodes`.
Owner: jobs, infra · [Confirmed] · Evidence: jobs `main.py:38-60`; infra `tofu/modules/jobs/main.tf`. Issue: X-40.

#### Scenario: Duplicate close
- **WHEN** two closes for the same stale session race
- **THEN** yagsvc deletes the row once and logs the second close as already closed
