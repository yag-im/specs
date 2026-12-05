# Spec Delta

## REMOVED Requirements

### Requirement: Some invalid inputs and environment faults surface as 500
**Reason**: Behaviour owned solely by yagsvc that no other repository depends on; it belongs in yagsvc's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `yagsvc`, capability `request-error-handling` (`openspec/specs/request-error-handling/spec.md`).

### Requirement: Partial commits inside yagsvc requests
**Reason**: Behaviour owned solely by yagsvc that no other repository depends on; it belongs in yagsvc's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `yagsvc`, capability `request-error-handling` (`openspec/specs/request-error-handling/spec.md`).

### Requirement: webapp shows dialogs only for codes 1404, 1409 and 1429
**Reason**: Behaviour owned solely by webapp that no other repository depends on; it belongs in webapp's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `webapp`, capability `game-player-flow` (`openspec/specs/game-player-flow/spec.md`).

### Requirement: jobs tolerates stop-target-gone problems
**Reason**: Behaviour owned solely by jobs that no other repository depends on; it belongs in jobs's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `jobs`, capability `session-trimming` (`openspec/specs/session-trimming/spec.md`).
