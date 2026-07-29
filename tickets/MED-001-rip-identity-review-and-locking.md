---
id: MED-001
title: Rip identity review and locking
category: MED
status: todo
priority: high
depends_on: [RIP-001]
created: 2026-07-28
updated: 2026-07-28
---

# MED-001: Rip Identity Review and Locking

## Summary

Provide a clear needs-identity work queue for Rips and a straightforward
single-Rip screen to search, manually enter, copy, edit, lock, or remove
identity metadata.

## Problem

Identity handling is currently a loosely sketched per-Rip experience. Users
need an immediately understandable way to see all Rips needing review, choose
one in any order, lock reliable provider or local metadata, and return to a
detail view that makes the result clear.

## Goals

- Add a Needs Identity filter/tab to the existing Rip list.
- Make provider search, manual external-ID entry, local entry, same-disc copy,
  locking, editing, and removal reliable for one chosen Rip.
- Keep scanned source information separate from normalized identity metadata.
- Make a valid local identity acceptable for later encoding/placement.
- Reuse and stabilize the existing provider/cache/identity implementation only
  as needed for this workflow.

## Non-Goals

- Forced next-title navigation, skip/resume state, prescribed identity order,
  submission summaries, or a wizard.
- Automatic copying or locking several records at once.
- Rip/Oban scheduling changes, disc ejection, final Jellyfin path generation,
  or existing-library curation.
- A provider API-key storage migration or complete provider subsystem rewrite.

## User Experience

`/rips` gains a Needs Identity tab/filter and unresolved count. It shows any
unidentified Rip except cancelled Rips, ordered with active queue work first
and completed/failed history newest first. Users choose any row in any order.

The existing identity page remains an explicit-search, one-Rip screen. Search,
manual external ID/local entry, and Copy Identity fill one editable confirmation
form; nothing persists until Lock is chosen. Lock navigates to that Rip detail,
which displays the normalized identity and includes a breadcrumb back to Needs
Identity. The locked Rip disappears from that list. Edit Identity and confirmed
Remove Identity remain available from detail.

## Requirements

### Needs Identity List

- Add a Needs Identity filter/tab and visible unresolved count on `/rips`.
- Include Rips with `identity_locked_at` nil in `pending`, `validating_disc`,
  `waiting_for_disc`, `ripping`, `retrying`, `cancelling`, `completed`, and
  `failed` states. Exclude `cancelled`; retain access to them in All Rips.
- Order active/queued rows in current derived queue order, then completed and
  failed history newest first.
- Show source disc/title data, raw zero-based title index, Rip status, and
  duration/size where available, with an Identify action.
- Update count and membership live through RIP-001 global Rip PubSub events.
- Do not group, order, or otherwise depend on `submission_id`.

### Provider Discovery

- Run searches only on explicit submit.
- Query configured OMDb/IMDb, TMDB, and TVDB providers independently.
- Preserve successful results if another configured provider fails, and expose
  loading, empty, fresh/cached, not-configured, partial-failure, and total
  failure states clearly.
- Use the existing database cache and refresh behavior.
- Selecting a provider result loads normalized detail into an editable
  confirmation form before persistence.

### Manual And Local Identity

- Support manual external identity with a valid IMDb, TMDB, or TVDB source/ID
  and editable normalized metadata.
- Support provider-free local identity using `identity_source: :local`.
- A local lock requires normalized title and content kind. It may omit provider
  ID and provider media kind.
- Reuse the existing normalized metadata shape: content kind is `movie`,
  `movie_part`, `episode`, `special`, or `extra`, with applicable
  season/episode, part, and extra details.
- Validate applicable field combinations. Do not invent a free-form metadata
  format or silently infer/increment episode or part numbers.
- `identity_locked_at` is the authoritative identified marker. A valid local
  identity satisfies the later identity-before-encoding requirement.

### Copy, Lock, Edit, And Remove

- Offer every other identified Rip with the same `disc_fingerprint`, regardless
  of Rip status, sorted by raw zero-based title index.
- When one candidate exists, offer a direct labeled Copy Identity action. When
  several exist, provide a compact chooser with title index and identity
  title/year.
- Copy all provider/local and content metadata into the editable confirmation
  form. Do not fetch a provider, mutate the source Rip, or persist until Lock.
- Keep original scanned `title_name` and source snapshot unchanged. Store
  normalized title/year/content metadata separately in identity metadata.
- Detail must display provider/source link and ID when present, normalized
  title/year, poster when available, provider media kind, content kind, and
  applicable season/episode/part/extra fields. Display local identities as
  Local without a provider link.
- Edit must require explicit confirmation before replacing an existing lock.
- Remove Identity must require confirmation, clear every lock/provider/metadata
  field, broadcast the committed change, and return to Needs Identity.

### Access And Routing

- Reuse `/rips`, `/rips/:id`, and `/ripper/identify`; do not add a wizard or
  new identity route.
- Keep all routes in the existing `:require_authenticated_user` pipeline and
  `live_session :require_authenticated_user` because the shared Rips remain
  household-private.
- Any authenticated household user may review, copy, edit, lock, or remove
  identity on a Rip.

## Technical Approach

Extend the current MediaIdentity target and locking APIs rather than creating a
parallel identity system. Update the Rip schema/changesets to permit `:local`
only with valid local metadata, while retaining source-ID validation for
provider-backed locks. Use committed Media updates and global Rip broadcasts so
the list/detail views refetch shared durable data after changes.

## Dependencies

- `RIP-001`: shared Rip access, global events, durable fingerprint/snapshot,
  and stable Rip detail/list lifecycle views.

## Implementation Guidelines

- Use explicit forms driven by `to_form/2` and the project input components.
- Keep provider calls asynchronous and mockable with the existing provider
  behavior/Mox setup. Never call live APIs in automated tests.
- Use the current identity-page plan's normalized content fields. Improve only
  the provider/search/locking behavior required by this ticket.
- Keep critical identity state in PostgreSQL, never in a LiveView assign.

## Decisions

- Identity work is a list/filter users may approach in any order, not a
  rapid-fire next-title sequence.
- Lock completion is determined by `identity_locked_at`, not by provider ID.
- Local identity is a first-class, explicitly labeled source.
- Copy Identity is a paste-then-edit shortcut only.
- Cancelled Rips are omitted from Needs Identity but remain explicitly
  accessible from All Rips.

## Open Questions

None.

## Acceptance Criteria

- [ ] Needs Identity lists every unresolved non-cancelled Rip in the agreed
  order with an accurate live count and Identify action.
- [ ] A user can choose any list item, search configured providers explicitly,
  and still use successful results when another provider fails.
- [ ] Provider selection, manual external ID, local identity, and Copy Identity
  all populate editable confirmation before a lock is committed.
- [ ] Local identity validates title/content kind, records `:local`, has no
  provider link/ID requirement, and is eligible for later encoding.
- [ ] Provider-backed identities retain valid source-ID validation and display
  useful normalized detail on Rip detail.
- [ ] Copy candidates are same-fingerprint identified Rips, never perform an
  external request, and never persist before Lock.
- [ ] Locking navigates to detail; breadcrumb return removes the locked record
  from Needs Identity.
- [ ] Edit explicitly replaces a lock; Remove Identity clears it and returns
  the Rip to Needs Identity.
- [ ] Shared authenticated users see only committed updates and can perform all
  agreed actions.

## Test Plan

- Test provider/local changesets, conditional fields, source validation,
  encoding eligibility, source-title preservation, locking/editing/removal,
  global access, and committed broadcasts.
- Test Needs Identity membership/count/order and live removal/reappearance.
- Test provider loading/error/empty/cache states using Mox/captured responses.
- Test manual external/local modes, copy one/many/no candidate behavior, no
  provider request on copy, editable copy data, detail presentation, and
  breadcrumbs with LiveView key IDs.
- Complete a manual walkthrough with one configured real provider, local entry,
  copy/edit/remove, detail presentation, and breadcrumbs. No optical hardware
  is required.

## Rollout / Operations

Confirm at least one provider is configured before the manual provider
walkthrough. Local entry must remain usable when every provider is unavailable.
No provider key storage or deployment changes are required.

## References

- `features/identity-page.md`
- `tickets/RIP-001-reliable-rip-execution.md`
- `lib/jack/media_identity.ex`
- `lib/jack_web/live/identity_live.ex`
