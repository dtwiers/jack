---
id: RIP-002
title: Multi-title rip queue
category: RIP
status: done
priority: high
depends_on: [RIP-001]
created: 2026-07-28
updated: 2026-12-08
---

# RIP-002: Multi-Title Rip Queue

## Summary

Allow users to select several scanned MakeMKV titles and atomically queue them
as independent, ordered single-title Rips.

## Problem

The disc page currently supports one title at a time. Users need to select the
titles they want from one disc without creating a parent batch model, duplicate
physical work, or a custom scheduler that fights Oban.

## Goals

- Add clear checkbox selection and one Rip Selected action on the disc page.
- Create one ordinary Rip and one ordinary Oban job for each selected title in
  one all-or-nothing transaction.
- Preserve FIFO title order and straightforward per-job lifecycle semantics.
- Provide flat queue management, derived positions, and submission-scoped
  cancellation without adding a submission lifecycle object.

## Non-Goals

- Guided identity review, copy, skip, or resume. See `MED-001`.
- Automatic or manual disc ejection. See `RIP-003`.
- Parent batch/submission tables, aggregate status/progress, a reservation
  manager, or a submission detail route.
- Parallel optical ripping, changed queue concurrency, content-based title
  deduplication, or likely-main-feature heuristics.
- Audio/subtitle track selection, encoding, or Jellyfin placement.

## User Experience

The disc page starts with no selected titles. Users select raw zero-based
MakeMKV title indexes, use Select All/Clear when useful, see the selected count
and estimated total size, then choose Rip Selected.

After a successful transaction, the page flashes the exact queued count and
opens the lowest selected title in the existing one-title identity page. The
remaining titles are independently identifiable until `MED-001` improves that
experience.

The `/rips` page remains a flat list. Active/queued Rips appear in derived Oban
order, followed by terminal history newest first. A related Rip detail page may
offer simple previous/next title links, but does not imply shared lifecycle
state or display a submission UUID.

## Requirements

### Selection And Validation

- Use raw zero-based MakeMKV indexes in the UI, form params, snapshots,
  database fields, and MakeMKV commands.
- Do not select titles by default.
- Provide Select All, Clear, selected count, estimated total size, and a
  disabled Rip Selected action when no eligible title is selected.
- Clear unsent selection on remount, navigation, or observed disc fingerprint
  change. It is ephemeral LiveView UI state only.
- On submit, parse, deduplicate, and sort indexes numerically. Reject the
  entire request if it is empty, forged, missing, stale, or contains a current
  nonterminal duplicate.
- Do not deduplicate distinct MakeMKV indexes based on matching name, duration,
  size, or playlist/segment data.
- Existing nonterminal duplicates open the existing job. Failed/cancelled Rips
  use RIP-001 Retry Existing; completed Rips use RIP-001 confirmed Rerip.

### Transactional Submission

- Add nullable `submission_id` UUID to Rips. Every new Rip Selected action,
  including a single-title one, assigns one shared value. Historical Rips may
  remain nil.
- `submission_id` correlates records created by one click only. It owns no
  state, progress, scheduling, or reservation behavior.
- Add an index on `submission_id` and enforce one raw title index per non-null
  submission.
- Use one `Ecto.Multi` with individual Rip and unique Oban job inserts in
  ascending title order. The Basic Oban engine must not use unsupported bulk
  unique insertion.
- Roll back every inserted Rip and job if any insert fails. Do not broadcast
  inside the transaction.
- Broadcast one aggregate global Rip-created event only after commit.

### Queue Semantics

- Keep the Oban `:rip` queue at concurrency one and preserve its five-second
  dispatch cooldown.
- Selected jobs run FIFO in ascending zero-based title order.
- A job completes its 30-second automatic retry cycle before the next queued
  Rip begins. During retry delay it keeps its Oban turn but releases the
  optical lock, then revalidates/reacquires it before retrying.
- A terminal failure does not stop the next queued title.
- Manual Retry puts its new Oban job at the queue end.
- A job whose fingerprint is absent independently enters `waiting_for_disc`,
  snoozes without consuming a physical attempt, and releases both worker
  capacity and the optical lock.
- Check Again wakes every waiting job for the same fingerprint. Normal Oban
  order determines which runs.
- A job may use any detected drive with the expected fingerprint; its original
  drive is only a preference.
- Do not add submission-level reservation, waiting updates, or a custom
  application scheduler.

### Queue Management

- Derive and show `Running`, `Next`, or `Queued #N` for active queue rows; do
  not persist queue position.
- Offer submission-scoped Cancel Remaining from the jobs list and Rip detail.
- Confirmation must list exact zero-based title indexes/counts to cancel and
  identify active titles left untouched.
- Cancel only `pending`, `waiting_for_disc`, and `retrying` Rips with the same
  `submission_id`. Exclude `validating_disc`, `ripping`, and `cancelling`;
  those retain RIP-001 per-Rip cancellation.
- Make Cancel Remaining idempotent, authenticated-household-wide, and unable
  to affect a different submission or merely same-fingerprint Rips.
- Route cancellation through RIP-001 lifecycle and Oban APIs.
- Allow individual terminal record deletion even if it makes the correlation
  incomplete.

## Technical Approach

Use RIP-001's normalized disc/title snapshot and fingerprint as the sole
authoritative source for submission validation. Extend the Media context with a
nonbroadcasting multi-insert API and post-commit broadcast helper. Each Oban
job continues to receive only a `rip_id` and loads its own durable state.

`submission_id` is deliberately a lightweight correlation column. It supports
per-click cancellation and convenient detail navigation, but no code should
derive execution eligibility from a parent/sibling/reservation abstraction.
Oban remains the queue.

## Dependencies

- `RIP-001`: shared Rip lifecycle, snapshots/fingerprint, one-title Oban
  worker, global Rip events, cancellation APIs, and global optical lock.

## Implementation Guidelines

- Keep checked title indexes as ephemeral LiveView state until submit.
- Validate all title indexes and fingerprints server-side; never trust params
  or a prior rendered scan alone.
- Reuse RIP-001 transition, duplicate, and cancellation APIs. Do not create a
  second worker, operation manager, or state process.
- Preserve zero-based title numbering exactly as MakeMKV exposes it.
- Use `Ecto.Multi` and post-commit events to prevent phantom UI updates.

## Decisions

- No titles are selected by default.
- A selection is all-or-nothing at creation time, but each resulting physical
  Rip is independent afterward.
- A single selected title still receives `submission_id`.
- Waiting is an independent per-job state, not a bulk update.
- The queue remains flat and does not visually group records by submission.

## Open Questions

None.

## Acceptance Criteria

- [x] A user can select one or more valid zero-based title indexes, see count
  and estimated size, and queue them with one action.
- [x] Empty, forged, stale, duplicate, or newly conflicting input rejects the
  entire selection without creating rows, jobs, or events.
- [x] Every successful selection commits exactly one Rip and unique Oban job
  per title in title-index order, then emits one post-commit global event.
- [x] Distinct but similar-looking MakeMKV titles are preserved as distinct
  selections.
- [x] Initial jobs execute FIFO; automatic retry completes before the next job;
  terminal failure continues the queue; manual retry joins the queue end.
- [x] Waiting jobs release execution capacity and optical hardware state, and
  Check Again wakes jobs for the same fingerprint.
- [x] `/rips` presents active queue order/positions before terminal history
  without a submission group UI.
- [x] Cancel Remaining accurately previews and cancels only inactive matching
  jobs, leaving active hardware work untouched.
- [x] Existing duplicate, failed/cancelled, and completed records direct users
  to the agreed existing job/retry/rerip actions rather than creating copies.

## Closure Note

Closed at the project owner's direction. The RIP-002 manual real-disc checks
were provisionally approved; they were not actually verified.

## Test Plan

- Test selection normalization, stale fingerprints, forged indexes, Select All
  eligibility, and zero-based labels.
- Test every transactional rollback point, no pre-commit event, aggregate
  post-commit event, submission constraints, and concurrent duplicates.
- Test Oban FIFO, retry-before-next, failure continuation, queue-end manual
  retry, snoozing, Check Again, and alternate matching drives.
- Test list ordering/positions, flat presentation, detail navigation, and
  exact-impact Cancel Remaining using LiveView key IDs.
- Use captured multi-title MakeMKV fixtures and mocked runners only.
- Complete a manual real-disc checklist that selects and executes several
  titles in increasing raw index order.

## Rollout / Operations

Verify the production queue still has concurrency one and the existing
five-second dispatch cooldown. The manual checklist must confirm atomic
creation, title order, a retry, a waiting-disc case, and submission-scoped
cancellation on the deployment host.

## References

- `tickets/RIP-001-reliable-rip-execution.md`
- `lib/jack_web/live/disc_detail_live.ex`
- `lib/jack/media.ex`
- `config/config.exs`
