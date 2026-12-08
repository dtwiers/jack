---
id: RIP-001
title: Reliable rip execution
category: RIP
status: done
priority: critical
depends_on: []
created: 2026-07-28
updated: 2026-12-08
---

# RIP-001: Reliable Rip Execution

## Summary

Turn the existing pending single-title Rip record into a durable, reliable
MakeMKV job. A selected title starts independently of the originating
LiveView, reports live and durable state, validates its output, supports safe
retry/cancellation, and is visible to every authenticated household user.

## Problem

The app currently creates one `:pending` Rip per selected title but never
starts MakeMKV. `Jack.Ripper.Coordinator.rip/3` is disconnected from the
database record, does not persist progress or terminal outcomes, and is linked
to the initiating process. Several shared parser/reducer paths also cannot
reliably process rip progress.

## Goals

- Execute one selected MakeMKV title through a durable Oban `:rip` job.
- Keep one authoritative, shared Rip record for lifecycle, progress, output,
  errors, and history.
- Preserve one durable record for every actual MakeMKV invocation.
- Make the active hardware operation visible through `Jack.MasterStatus` and
  all durable Rip state visible through global Rip PubSub updates.
- Validate the expected physical disc before running and use only safe staging
  paths.
- Give either authenticated household user the ability to inspect, identify,
  retry, cancel, rerip, play, and delete Rips.

## Non-Goals

- Selecting several titles at once, submission-level cancellation, or bulk
  queue creation. See `RIP-002`.
- Guided identity review, local identities, or identity copying. See
  `MED-001`.
- Automatic or manual disc ejection. See `RIP-003`.
- Audio/subtitle track selection; preserve MakeMKV's default selected tracks.
- Final Jellyfin naming, placement, ownership, or mode changes.
- Parallel optical operations for multiple drives. Keep drive-aware data
  structures, but serialize all optical operations globally for now.
- Automatic retry of physical work beyond the explicit behavior below.

## User Experience

The existing per-title Rip action creates and queues exactly one job, then
opens identity selection while the rip continues independently. The user may
navigate away, reconnect, or use another authenticated browser without
interrupting the job.

The status bar, dashboard, Rip list, and Rip detail display current state.
The detail page exposes progress, concise errors, compact attempt history,
Retry for terminal failed/cancelled Rips, and cancel controls appropriate to
the lifecycle. Active jobs cannot be deleted. Completed Rips may be reripped
only after explicit confirmation; the new Rip preserves the old record and
copies its locked identity, if any.

## Requirements

### Durable Rip Lifecycle

- Use these parent statuses: `pending`, `validating_disc`,
  `waiting_for_disc`, `ripping`, `retrying`, `cancelling`, `completed`,
  `failed`, and `cancelled`.
- A Rip starts as `pending`. A worker atomically claims only an eligible
  pending/retryable Rip so duplicate delivery cannot run the same title twice.
- A title selected from the current title-selection screen may skip disc
  validation for its first physical attempt because the title was just read
  from that disc. Every later physical attempt, including automatic/manual
  retry, waiting-disc recheck, rerip, and recovery requeue, validates the
  expected fingerprint first. Validation does not create an attempt directory
  or consume an attempt.
- An absent or mismatched disc changes the Rip to `waiting_for_disc`, checks
  again every five minutes, supports an immediate Check Again action, and
  fails after 24 continuous hours. This failure is manually retryable and does
  not consume an automatic runtime retry.
- A running cancellation request changes the Rip to `cancelling` until the
  correct MakeMKV port stops. Cancellation must win any completion/failure
  race. Pending, waiting, and retrying Rips may become `cancelled`
  immediately.
- Retry a failed or cancelled Rip manually as a new two-attempt cycle on the
  existing Rip. Attempt numbers always increase.
- A manual retry enters the end of the current Oban queue.

### Attempts And Progress

- Add normalized `rip_attempts` records. Each physical MakeMKV invocation
  records its positive attempt number, lifecycle, start/finish timestamps,
  output directory, exit code, validation result, and concise error.
- A parent Rip represents the whole lifecycle: `started_at` is the first
  attempt start, `finished_at` is final terminal completion, and runtime is
  the sum of attempt runtimes.
- Persist current and overall percentage, task labels, current attempt, and
  last-progress timestamp on the parent Rip.
- Update MasterStatus for every meaningful parsed message. Persist changed
  progress no more than once every two seconds, but persist task/lifecycle
  transitions immediately.
- Reset progress when an attempt starts. Clear it on completion. Keep the last
  observed progress on failure or cancellation for diagnosis.
- Show compact attempt outcomes on the Rip detail page, not raw process logs.
  Full MakeMKV output belongs in application logs.

### Execution And Recovery

- Use the existing Oban `:rip` queue with concurrency one. The worker owns
  durable execution and must never be linked to a LiveView.
- A physical attempt uses the configured MakeMKV executable, stored drive and
  title index, and a fresh output directory at
  `<staging-root>/rip-<rip-id>/attempt-<number>`.
- Success requires exit code zero, exactly one non-empty MKV in that attempt
  directory, and successful ffprobe inspection.
- Retry once after a 30-second delay for timeout, nonzero exit, unexpected
  process termination, or missing/empty/multiple/unprobeable output. Retry
  output validation failures too.
- Do not automatically retry cancellation, disc mismatch/expiry, invalid
  configuration, missing executable, or invalid staging storage.
- Before a retry invokes MakeMKV, revalidate a valid output left by a crash or
  transient validation failure and finalize it instead of rereading the disc.
  This output-only recovery path does not require a disc read because it does
  not start another physical attempt.
- On application startup, reconcile an active Rip. Requeue it only when the
  current cycle has an unused attempt; otherwise make it failed. Never leave
  it silently active.

### Disc, Paths, And Hardware State

- Persist a deterministic fingerprint from normalized disc type, name, volume,
  and selected-title characteristics including index, source file, size,
  duration, and segment map. Persist normalized `disc_snapshot` and
  `title_snapshot` for diagnostics.
- Replace the stale `titles` map with those explicit snapshots. Existing Rip
  data is disposable; the migration may delete all current Rip rows rather
  than add legacy-path compatibility.
- Require `JACK_RIP_STAGING_ROOT` to be an absolute path in production. A
  missing or relative value prevents production startup. A valid but missing
  or unwritable root lets the UI start but makes a Rip fail with an actionable
  non-retryable error.
- Support optional runtime `JACK_MAKEMKVCON_PATH` and `JACK_FFPROBE_PATH`,
  defaulting to PATH command names.
- Keep MakeMKV inactivity timeout at five minutes, expected-disc recheck at
  five minutes, ffprobe timeout at 30 seconds, and automatic retry delay at
  30 seconds in application config, not environment variables.
- Canonicalize and contain every output-discovery/deletion path beneath the
  staging root. Reject traversal and symlink escapes.
- Preserve partial output until terminal Rip deletion. Terminal deletion
  recursively removes only that Rip's contained attempt tree.

### Shared Access And MasterStatus

- Rename `user_id` to nullable `created_by_user_id` with `on_delete:
  :nilify_all`. It is attribution only; deletion of an account preserves shared
  household Rip history.
- Rips are authenticated-household-global resources. Context functions still
  accept `current_scope`, but authorize an authenticated user rather than
  filtering by creator. Document this explicit exception in `AGENTS.md`.
- Publish committed durable Rip changes on one global Rip PubSub topic.
- MasterStatus owns only ephemeral system-wide hardware state: active ripper
  and encoder operations, process/port identity, drive state, and live
  progress. PostgreSQL and Oban own durable/queued/history state. Remove
  `curation_state`; future curation dashboard status is derived from directory
  scans and database queries.
- Retain unbounded drive-aware operation structures, but apply one global
  optical-operation lock for scan, info, validation, rip, and future eject
  operations. Re-key active operations by drive/operation identity rather than
  only operation kind.
- Ripping may overlap future encoding work.

### Runner Hardening

- Correct rip progress reducers so they accept a rip operation rather than
  requiring an info operation.
- Resolve drives by actual MakeMKV drive index rather than list position.
- Safely ignore/log unknown parser records and guard zero progress maxima.
- Return structured launch, exit, timeout, cancellation, and unexpected-runner
  results.
- Always clean up active operations and broadcast registration changes,
  including launch/stream exceptions.
- Preserve and test scan/info behavior while correcting shared code.

## Technical Approach

Use a transaction to create a shared Rip and its unique Oban job, then publish
only committed events. A worker loads the Rip by ID, acquires the global
optical slot nonblockingly, validates its disc fingerprint, creates a
`RipAttempt`, and streams MakeMKV output through hardened shared parser and
MasterStatus paths. The database transition APIs own all parent/attempt state
changes and global broadcasts.

MasterStatus is a live hardware projection, not a second job store. It tracks
the active process and live progress only. The worker releases the optical
lock between attempts and during waits, revalidating state before each physical
operation.

## Dependencies

None. This ticket absorbs the runner/parser corrections required for reliable
end-to-end single-title execution.

## Implementation Guidelines

- Follow the existing authenticated route and LiveView session patterns.
- Keep all durable state transitions in the Media/ripping contexts, not in
  LiveViews.
- Reuse `Jack.MasterStatus`, `Jack.Ripper.Parser`, and the process runner;
  generalize them rather than create a competing rip manager or GenServer.
- Use Mox/captured process output in automated tests. Do not invoke physical
  hardware from the test suite.
- Update `plan.md` and `AGENTS.md` to codify the approved MasterStatus
  boundary and authenticated-global Rip exception.

## Decisions

- A title starts immediately after its Rip is created; identity is required
  before later encoding, not before ripping.
- The first physical attempt created directly from the current title scan may
  trust that scan and skip a second disc validation. All later physical
  attempts validate the stored fingerprint first; valid output-only recovery
  does not perform another disc read.
- One Oban job represents one MakeMKV title.
- MakeMKV retains all of its default tracks.
- Output attempts use separate directories and partial data is preserved.
- Failed/cancelled Rips are manually retryable; completed Rips use confirmed
  rerip that creates a new record and copies locked identity.
- No Jellyfin permissions or final placement occurs in staging.

## Open Questions

None.

## Acceptance Criteria

- [x] Selecting one scanned title atomically creates one shared Rip and one
  unique Oban job, with no duplicate execution under repeated delivery.
- [x] The worker executes independently of the originating LiveView and uses a
  created, absolute, contained attempt directory under the staging root.
- [x] A first physical attempt selected from the current title scan may skip
  duplicate disc validation; every later physical attempt validates the
  expected fingerprint first. Absent or mismatched media waits, can be checked
  again, and fails after 24 hours without consuming a physical attempt.
- [x] The status bar, dashboard, Rip list, and Rip detail update for durable
  progress and all lifecycle outcomes.
- [x] Every physical invocation creates a correct RipAttempt, and parent timing
  and progress follow the agreed rules.
- [x] Success requires zero exit, one non-empty MKV, and successful ffprobe;
  metadata and file path are committed before the Rip becomes completed.
- [x] Retryable failures receive one delayed retry; non-retryable failures do
  not; manual Retry starts a fresh two-attempt cycle at the queue end.
- [x] Cancellation addresses the correct port and cannot be overwritten by a
  later generic completion/failure event.
- [x] Both authenticated users can operate shared Rips, and creator deletion
  does not delete their history.
- [x] Output discovery and deletion cannot escape the staging root.
- [x] Shared parser/reducer fixes correctly process scan, info, and rip data
  with actual drive indexes, unknown records, zero maxima, and cleanup.

## Closure Note

Closed at the project owner's direction. Six manual real-disc checks are marked
"Provisionally passed; not fully verified" in
`features/rip-001-real-disc-checklist.md`; they were accepted provisionally, not
actually verified.

## Test Plan

- Test transition APIs, attempts, progress throttling, broadcasts, global
  authorization, account deletion, and contained deletion paths.
- Test atomic job creation, duplicate delivery, startup reconciliation,
  configured-path failures, missing executables, and crash finalization.
- Test captured MakeMKV success, nonzero exit, timeout, malformed/unknown
  records, cancellation races, output validation, and ffprobe outcomes with
  mocks.
- Test all progress surfaces and lifecycle controls with LiveView tests using
  key DOM IDs.
- Document and complete the manual real-disc MakeMKV/ffprobe checklist. Six
  checklist items were accepted provisionally by the project owner and are not
  fully verified. Automated tests never touch optical hardware.

## Rollout / Operations

Set absolute production staging and optional executable paths before deploying.
Verify that the service user can create and remove staging directories and run
MakeMKV and ffprobe. The required manual checklist must cover completion,
failure, cancellation, retry, and recovery on the deployment host.

## References

- `features/identity-page.md`
- `lib/jack/ripper/coordinator.ex`
- `lib/jack/master_status.ex`
- `lib/jack/media.ex`
