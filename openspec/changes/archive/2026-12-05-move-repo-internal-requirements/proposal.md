# Proposal: Move repo-internal requirements to repo-local specs

## Why

This repository becomes the shared OpenSpec store `yag-specs`, which every yag.im repository references. Each repository now keeps its own OpenSpec root for behaviour only it owns. A requirement must live in exactly one place, so requirements owned solely by one repository, and not relied on by any other, move out of the store into that repository.

## What Changes

- Remove 43 requirements from the store. Each one moves unchanged into the repo-local baseline of its owning repository (`baseline-<repo>` change in that repository).
- The placement rule:
  - **Stays in the store:** system-level requirements, and contracts that more than one repository implements or relies on.
  - **Moves to the repository:** behaviour owned by exactly one repository that no other repository depends on.
- 86 requirements remain in the store. `ISSUES.md` stays in the store.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `app-catalog`: 2 requirements removed (moved to repo-local specs).
- `cluster-autoscaling`: 2 requirements removed (moved to repo-local specs).
- `edge-gateway`: 3 requirements removed (moved to repo-local specs).
- `game-session-lifecycle`: 1 requirements removed (moved to repo-local specs).
- `game-stream-producer`: 4 requirements removed (moved to repo-local specs).
- `jukebox-container-runtime`: 3 requirements removed (moved to repo-local specs).
- `platform-data-ownership`: 5 requirements removed (moved to repo-local specs).
- `remote-input-channel`: 3 requirements removed (moved to repo-local specs).
- `service-error-contract`: 4 requirements removed (moved to repo-local specs).
- `session-reconciliation`: 7 requirements removed (moved to repo-local specs).
- `signaling-protocol`: 3 requirements removed (moved to repo-local specs).
- `system-architecture`: 3 requirements removed (moved to repo-local specs).
- `user-identity`: 3 requirements removed (moved to repo-local specs).

## Impact

- Requirement text is unchanged; it only moves.
- Repository changes: `baseline-sqldb`, `baseline-yagsvc`, `baseline-webapi`, `baseline-webapp`, `baseline-jobs`, `baseline-sigsvc`, `baseline-streamd` and `baseline-infra`. Each repository's `openspec/config.yaml` lists this store under `references`.
