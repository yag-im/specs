# Tasks

This change creates a documentation baseline only. No task modifies application or infrastructure code. Defects are fixed later, in separate changes that cite `ISSUES.md` IDs.

## 1. Structural checks

- [ ] 1.1 Run `openspec validate baseline-yag-architecture` in `specs/` and confirm it reports the change as valid
- [ ] 1.2 Run `openspec show baseline-yag-architecture --json --deltas-only` and confirm 13 capabilities, each requirement with at least one scenario
- [ ] 1.3 Decide on design.md D3: keep inline provenance and accept the 81 `--strict` length warnings, or move provenance to a traceability table. Record the decision in D3
- [ ] 1.4 Cross-check IDs: every `X-nn` and `Q-nn` cited in `specs/**/spec.md` exists in `ISSUES.md`, and every open `ISSUES.md` item that names a spec is cited by that spec. Verify with `grep`

## 2. Evidence verification at the pinned commits

- [x] 2.1 Independent source-level review of all requirements: done 2026-12-05, about 80 findings folded into this revision
- [ ] 2.2 Spot-check the requirements revised after the review (edge-gateway, signaling-protocol, game-session-lifecycle, cluster-autoscaling) against the source at the pinned commits. Confirm by re-reading each cited `repo:path:line`
- [ ] 2.3 Runtime-check the [Inferred] gateway semantics on dev:
  - an anonymous `wss://dev.yag.im/webrtc/streamd` upgrade with a forged `x-auth-uid` reaches sigsvc (X-31);
  - `/api/docs/` requires login (X-49).

  Record the results in `ISSUES.md`
- [ ] 2.4 Run `pg_dump --schema-only` against prod through the bastion and diff it with sqldb `init/`. Record the result in Q-15, and update X-01, X-02 and X-03 and the affected requirements if prod differs
- [ ] 2.5 Re-check every [Inferred] requirement or scenario touched by an answered Q-nn. Upgrade it to [Confirmed] where evidence now exists, then re-run `openspec validate baseline-yag-architecture`

## 3. Issue triage (human decision; no code changes)

For each `ISSUES.md` item, set its status: `accepted`, or `defect` with a link to the issue, or leave it `open`. Do not change spec text except to correct evidence.

- [ ] 3.1 Triage the High items X-17, X-19, X-28, X-29, X-30, X-31, X-32 and X-50, and record the statuses in `ISSUES.md`
- [ ] 3.2 Triage the Medium items, and record the statuses in `ISSUES.md`
- [ ] 3.3 Triage the Low items, and record the statuses in `ISSUES.md`

## 4. Open questions

- [ ] 4.1 Obtain or clone `yag-im/jukebox` and answer Q-03 (entrypoint, streamd supervision, `restart_streamd.sh`, `COLOR_BITS` and `RUN_MIDI_SYNTH`). Update the jukebox-container-runtime and game-stream-producer requirements tagged [Inferred]
- [ ] 4.2 Answer Q-07 (operator workflow for `/ports/*` and the uncalled yagsvc routes), Q-09 (webrtcsink stats), Q-14 (RTCP patch) and Q-16 (OpenStack project separation). Record the answers in `ISSUES.md`

## 5. Integration check

- [ ] 5.1 Walk design.md §5.3 and §7 against signaling-protocol, game-session-lifecycle, jukebox-container-runtime, edge-gateway, game-stream-producer and remote-input-channel. Confirm every message and transition is covered by a scenario, and that specs disagree only where an `X-nn` is cited

## Workflow follow-up

- Archive with `openspec archive baseline-yag-architecture` once groups 1–2 are done (groups 3–4 can continue against `ISSUES.md` afterwards).
- After archiving, confirm that `openspec list --specs` shows 13 capabilities and that `ISSUES.md` remains at the repo root.
