# Spec Delta

## REMOVED Requirements

### Requirement: Client behaviour on signalling loss
**Reason**: Behaviour owned solely by webapp that no other repository depends on; it belongs in webapp's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `webapp`, capability `game-player-flow` (`openspec/specs/game-player-flow/spec.md`).

### Requirement: Disconnect handling runs concurrently
**Reason**: Behaviour owned solely by sigsvc that no other repository depends on; it belongs in sigsvc's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `sigsvc`, capability `connection-handling` (`openspec/specs/connection-handling/spec.md`).

### Requirement: Single-process state and sequential per-connection processing
**Reason**: Behaviour owned solely by sigsvc that no other repository depends on; it belongs in sigsvc's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `sigsvc`, capability `connection-handling` (`openspec/specs/connection-handling/spec.md`).
