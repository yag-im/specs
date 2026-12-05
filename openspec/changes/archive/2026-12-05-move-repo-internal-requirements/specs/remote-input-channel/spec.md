# Spec Delta

## REMOVED Requirements

### Requirement: Escape key handling
**Reason**: Behaviour owned solely by webapp that no other repository depends on; it belongs in webapp's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `webapp`, capability `input-capture` (`openspec/specs/input-capture/spec.md`).

### Requirement: No gamepad input
**Reason**: Behaviour owned solely by webapp that no other repository depends on; it belongs in webapp's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `webapp`, capability `input-capture` (`openspec/specs/input-capture/spec.md`).

### Requirement: Any upstream event resets the inactivity timer
**Reason**: Behaviour owned solely by streamd that no other repository depends on; it belongs in streamd's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `streamd`, capability `pipeline-runtime` (`openspec/specs/pipeline-runtime/spec.md`).
