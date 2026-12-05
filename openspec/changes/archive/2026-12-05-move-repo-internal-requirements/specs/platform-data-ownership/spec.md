# Spec Delta

## REMOVED Requirements

### Requirement: Runtime table writers
**Reason**: Behaviour owned solely by yagsvc that no other repository depends on; it belongs in yagsvc's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `yagsvc`, capability `domain-structure` (`openspec/specs/domain-structure/spec.md`).

### Requirement: Operator-maintained catalogue data
**Reason**: Behaviour owned solely by sqldb that no other repository depends on; it belongs in sqldb's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `sqldb`, capability `catalogue-maintenance` (`openspec/specs/catalogue-maintenance/spec.md`).

### Requirement: Session audit log is written by the database
**Reason**: Behaviour owned solely by sqldb that no other repository depends on; it belongs in sqldb's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `sqldb`, capability `schema-integrity` (`openspec/specs/schema-integrity/spec.md`).

### Requirement: Soft references and foreign keys
**Reason**: Behaviour owned solely by sqldb that no other repository depends on; it belongs in sqldb's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `sqldb`, capability `schema-integrity` (`openspec/specs/schema-integrity/spec.md`).

### Requirement: PostgreSQL runtime configuration
**Reason**: Behaviour owned solely by infra that no other repository depends on; it belongs in infra's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `infra`, capability `cluster-workloads` (`openspec/specs/cluster-workloads/spec.md`).
