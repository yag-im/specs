# Spec Delta

## REMOVED Requirements

### Requirement: yagsvc is a modular monolith with five domains
**Reason**: Behaviour owned solely by yagsvc that no other repository depends on; it belongs in yagsvc's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `yagsvc`, capability `domain-structure` (`openspec/specs/domain-structure/spec.md`).

### Requirement: Kubernetes workloads and replicas
**Reason**: Behaviour owned solely by infra that no other repository depends on; it belongs in infra's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `infra`, capability `cluster-workloads` (`openspec/specs/cluster-workloads/spec.md`).

### Requirement: Secrets management
**Reason**: Behaviour owned solely by infra that no other repository depends on; it belongs in infra's repo-local specs and is removed here to avoid duplication.
**Migration**: Moved unchanged to repository `infra`, capability `cluster-workloads` (`openspec/specs/cluster-workloads/spec.md`).
