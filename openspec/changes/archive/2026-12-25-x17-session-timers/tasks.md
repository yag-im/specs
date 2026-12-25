# Tasks

This change touches only specs and `ISSUES.md`. jobs change `fix-paused-container-age` implements the behaviour.

## 1. Spec consistency

- [x] 1.1 Compare the delta with jobs `openspec/changes/fix-paused-container-age/specs/session-trimming/spec.md`. Check that the owner match by `container.id`, the `paused`-only ageing, the creation fallback with no owner, and the 900 s threshold all agree, and that neither spec contradicts the other's scenarios.
- [x] 1.2 After the jobs change is implemented, replace `jobs/trim_sessions.py` in the requirement's Evidence with the final line numbers. Verify that the cited lines contain the paused-container rule.
- [x] 1.3 Run `openspec validate x17-session-timers --strict --store yag-specs`, and verify that it reports the change as valid.

## 2. Issue register

- [x] 2.1 In `ISSUES.md`, update the X-17 status note to "in progress: jobs change fix-paused-container-age, store change x17-session-timers". Leave it unticked, and verify with `grep -n "X-17" ISSUES.md`.

## Workflow follow-up

- Archive with `openspec archive x17-session-timers --store yag-specs` only after the jobs fix is deployed and `fix-paused-container-age` is archived.
- When archiving:
  - In `ISSUES.md`, tick X-17 (`- [x]`), set its status to `fixed`, and link both archived changes and the PRs.
  - Note on X-39 that paused leftover containers are now stopped, while running leftovers remain open.
- After archiving, confirm that `openspec show game-session-lifecycle --type spec --store yag-specs` shows the new "Session timers" text.
