## MODIFIED Requirements

### Requirement: Session timers
jobs' session rules (pending > 20 s, paused > 600 s, orphan session > 30 s) SHALL measure from `sessions.updated`, which any row update refreshes. The orphan-container rule (> 30 s) SHALL measure from creation. The paused-container rule (> 900 s) SHALL measure from its owning session's `updated` (by `container.id`) while that session is `paused`, and from creation when it has no owner.
Owner: jobs, sqldb · [Confirmed] · Evidence: jobs `jobs/trim_sessions.py`; sqldb `init/102…:37-50`.

#### Scenario: Pause late in a long session
- **WHEN** a container created 20 minutes ago is paused
- **THEN** jobs does not stop it on the next tick, and the 600 s paused-session window applies

#### Scenario: Resume of a long-running session
- **WHEN** resume has set a session to `pending` while its container, created more than 900 s ago, is still paused
- **THEN** the paused-container rule does not stop the container
