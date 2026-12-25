# Proposal: Session timers measure paused-container age from the pause (X-17)

## Why

The "Session timers" requirement in `game-session-lifecycle` states the X-17 defect as current behaviour: jobs ages paused containers from Docker creation, so a container older than 15 minutes is stopped about 5 s after it is paused, and Resume fails. jobs change `fix-paused-container-age` fixes the rule. This change updates the shared timer contract to match, so the store and jobs agree once the fix is deployed.

## What Changes

- Update "Session timers". The paused-container rule (> 900 s) now measures from the `updated` of the `paused` session that owns the container (matched by `container.id`), not from container creation.
- State that a paused container whose owning session is in another status, for example `pending` while a resume is in progress, is not aged by that rule.
- State that a paused container with no owning session is still aged from creation. The orphan-container rule (> 30 s) is unchanged.
- Replace the "Pause late in a long session" scenario, which describes the defect, with the fixed outcome. Add a scenario for a resume in progress.
- Drop the X-17 citation from the requirement, since it no longer describes a defect.
- Specs and `ISSUES.md` only; no code changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `game-session-lifecycle`: the "Session timers" requirement changes what the paused-container rule measures from.

## Impact

- **Specs:** `openspec/specs/game-session-lifecycle/spec.md` ("Session timers"), once archived.
- **`ISSUES.md`:** the X-17 status note gains a reference to this change. X-17 is closed only after both changes are archived and the jobs fix is deployed.
- **Dependency:** jobs change `fix-paused-container-age` implements the behaviour. Archive this change only after that fix is live, so the store describes what is deployed.
- **Consumers:** none need to change. jobs owns the rule. yagsvc already provides the data the rule depends on: it writes `sessions.container.id`, refreshes `updated` on pause, and sets `pending` before it unpauses on resume.
