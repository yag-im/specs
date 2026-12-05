# Spec Delta

## REMOVED Requirements

### Requirement: A job never overlaps itself
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `job-runner` (`openspec/specs/job-runner/spec.md`).

### Requirement: Failure isolation and no retries
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `job-runner` (`openspec/specs/job-runner/spec.md`).

### Requirement: Trim works from one snapshot
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `session-trimming` (`openspec/specs/session-trimming/spec.md`).

### Requirement: Sessions and containers matched by app and user
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `session-trimming` (`openspec/specs/session-trimming/spec.md`).

### Requirement: Orphan sweep
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `session-trimming` (`openspec/specs/session-trimming/spec.md`).

### Requirement: Long-pending and long-paused session limits
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `session-trimming` (`openspec/specs/session-trimming/spec.md`).

### Requirement: Paused containers older than 15 minutes are stopped
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `session-trimming` (`openspec/specs/session-trimming/spec.md`).
