---
id: RIP-003
title: Automatic disc ejection
category: RIP
status: todo
priority: medium
depends_on: [RIP-002]
created: 2026-07-28
updated: 2026-07-28
---

# RIP-003: Automatic Disc Ejection

## Summary

Add a shared, ephemeral auto-eject preference and safe Linux disc-ejection
controls after a selection has finished ripping successfully.

## Problem

After ripping finishes, users should be able to remove the disc with minimal
attention. The app must not eject media still needed by pending, active, or
failed work, and a failed eject command must not corrupt completed Rips.

## Goals

- Provide a shared auto-eject preference that defaults on at application start.
- Eject automatically only when selected work completed successfully and no
  same-disc job still needs the inserted media.
- Provide clear blocked/error state, explicit override, retry, and manual
  ejection controls.
- Coordinate every eject operation with the same optical-operation lock used by
  scanning and ripping.

## Non-Goals

- Durable eject preferences, request records, audit history, or startup
  reconciliation.
- An Oban eject worker or automatic eject retry.
- Per-user or per-submission ejection preferences.
- Changing Rip completion state because eject is blocked or fails.
- Identity gating, deployment/tool-installation automation, or final media
  placement.

## User Experience

Auto-eject is a shared setting, visible and editable on the disc page and
status bar. It defaults on after every Jack restart and broadcasts immediately
to both authenticated users.

When the final eligible Rip completes, Jack ejects the physical disc. If
ejection is blocked by unfinished/failed work, the status bar shows a concise
warning with affected counts and an Eject Anyway action. Users can manually
eject from the status bar or disc page once no optical process is active. A
failed command leaves completed Rips intact and offers Retry Eject from the
status bar and relevant Rip details.

## Requirements

### Ephemeral MasterStatus State

- Add a shared `auto_eject?` setting, initialized to true at MasterStatus
  startup.
- Broadcast preference changes immediately on `master_state`.
- Track ephemeral eject status as `idle`, `ejecting`, `blocked`, or `error`,
  with fingerprint, matched device, message, and affected counts as needed for
  UI/retry.
- Clear eject error/retry context after successful ejection or application
  restart.
- Track an active eject as a drive-aware `:eject` ripper operation.
- MasterStatus remains the owner of ephemeral system-wide ripper/encoder
  hardware state and controls only. PostgreSQL/Oban remain owners of durable
  work/history; curation remains database/directory-derived.

### Automatic Eligibility

- On committed successful Rip completion, read the current auto-eject setting.
  Enabling it later affects future completion checks only and does not itself
  cause an immediate hardware action.
- For automatic ejection, every Rip with the completing record's
  `submission_id` must be completed.
- No same-fingerprint Rip may be `pending`, `validating_disc`,
  `waiting_for_disc`, `ripping`, `retrying`, `cancelling`, or `failed`.
- No other same-fingerprint Oban job may be available, scheduled, or executing.
- Unrelated historical completed/cancelled Rips do not block. Identity state
  does not block.
- Deleting a failed/cancelled Rip is an acknowledgement that may remove its
  blocker from later eligibility checks.
- If an earlier completion was blocked, a later successful completion must
  re-evaluate eligibility.
- If Jack stops after Rip completion but before ejecting, do not reconcile or
  eject automatically after restart; users can eject manually.

### Commands And Locking

- Use optional runtime `JACK_EJECT_PATH`, defaulting to `eject` through PATH.
- Invoke Linux `eject` against the matched drive's device path.
- Use a 30-second application-config timeout and return structured launch,
  exit, timeout, missing-device, and fingerprint-change errors.
- Atomically acquire the global optical lock, transition from completed-rip
  handling to active eject state, revalidate disc fingerprint/device, and run
  the command.
- Do not race scan, info, validation, ripping, or another eject.
- On success, clear the current disc from MasterStatus, represent the drive as
  open, and broadcast hardware state.
- On failure, retain observed disc state and record ephemeral error context.
- Automatic eject never retries itself. Retry Eject rechecks current disc,
  lock, and queue impact before issuing a new command.

### Manual Controls

- Show the shared auto-eject toggle on the status bar and disc page.
- Show Eject Disc on both surfaces when a disc is present and no optical
  operation is active.
- Disable direct ejection while an optical operation is active.
- When unfinished/waiting/failed same-fingerprint Rips exist, confirmation
  lists affected counts and warns that they will wait for reinsertion. An
  authenticated user may explicitly proceed.
- Eject Anyway and Retry Eject reuse the same command/locking path.
- Either authenticated household user may change the setting, override a
  blocker, eject, or retry a failed command.

## Technical Approach

Extend RIP-001's optical-operation APIs and MasterStatus projection with a
short-lived eject operation. Completion handling performs a read of durable Rip
and Oban state only to decide whether this ephemeral hardware action is safe;
it does not create a durable eject model. Use a configurable executable wrapper
with the same structured process-result discipline as MakeMKV/ffprobe.

## Dependencies

- `RIP-002`: `submission_id`, atomic multi-title creation, and same-disc
  completion checks.

## Implementation Guidelines

- Reuse the RIP-001 global optical lock and process abstraction; do not add a
  separate eject GenServer or queue worker.
- Keep all eject preference/error data ephemeral in MasterStatus.
- Recheck durable eligibility immediately before invoking hardware commands.
- Keep completed Rip state immutable in response to eject outcomes.
- Update `plan.md` and `AGENTS.md` with the refined MasterStatus hardware-state
  and controls boundary if RIP-001 has not already done so.

## Decisions

- Auto-eject is global, current, and default-on after restart.
- A selection's all-successful completion and every same-disc durable/Oban
  blocker must clear before automatic ejection.
- Failed or cancelled selected work blocks automatic ejection.
- Manual ejection may override unfinished work after clear confirmation.
- Eject errors are visible/retryable but ephemeral and never change Rip status.

## Open Questions

None.

## Acceptance Criteria

- [ ] Both authenticated users see and can change one immediately synchronized,
  default-on auto-eject setting.
- [ ] Successful completion ejects only when every selection member completed
  and no same-fingerprint Rip/Oban blocker remains.
- [ ] Failed/cancelled/unfinished work produces an understandable blocked state
  and never silently ejects the disc.
- [ ] Manual Eject Disc accurately warns about affected work, honors the global
  optical lock, and may proceed after confirmation.
- [ ] Linux eject success clears the observed disc and marks its drive open;
  command failure retains state and preserves all completed Rips.
- [ ] Retry Eject revalidates state and is available from the status bar and
  relevant Rip details.
- [ ] Restart clears ephemeral eject state and never performs deferred
  automatic ejection.

## Test Plan

- Test eligibility with every lifecycle blocker, same-fingerprint Oban state,
  current-worker exclusion, selection completion, identity independence, and
  deleted failed/cancelled blockers.
- Test MasterStatus defaults, broadcasts, active eject operation, blocked/error
  state, successful clearing, and restart reset.
- Test command success, missing executable, nonzero exit, timeout, missing/wrong
  device, and fingerprint changes with mocks.
- Test synchronized LiveView controls, disabled active operation behavior,
  exact-impact confirmation, Eject Anyway, and Retry Eject by DOM ID.
- Complete a manual deployment-host checklist for global toggle, successful
  auto-eject, blocked override, failed-command recovery where practical, and
  manual ejection. Automated tests never touch optical hardware.

## Rollout / Operations

Configure `JACK_EJECT_PATH` if the service user cannot resolve `eject` through
PATH. Verify the deployment user has permission to eject the configured optical
device. The manual checklist is required before completion.

## References

- `tickets/RIP-001-reliable-rip-execution.md`
- `tickets/RIP-002-multi-title-rip-queue.md`
- `lib/jack/master_status.ex`
- `lib/jack_web/live/status_bar_live.ex`
