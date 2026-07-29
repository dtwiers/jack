---
id: CORE-001
title: Restore trustworthy baseline
category: CORE
status: todo
priority: critical
depends_on: []
created: 2026-07-29
updated: 2026-07-29
---

# CORE-001: Restore Trustworthy Baseline

## Summary

Remove confirmed cruft and make routing, authentication, tests, coverage, and
`mix precommit` trustworthy before implementing feature tickets.

## Problem

The project currently has an unachievable 90% coverage gate against a roughly
56% suite, async tests that mutate singleton/global state, a guest-accessible
hardware status bar, stale references to deleted components, dead routes, and
placeholder or unused code. A green check cannot currently be trusted, and
feature work would build on misleading architecture and nondeterministic tests.

## Goals

- Make `mix precommit` deterministic, check-only, and green from a clean
  worktree.
- Protect hardware controls from unauthenticated users.
- Remove only confirmed dead code, artifacts, routes, and tests.
- Establish the approved MasterStatus boundary before RIP-001 builds on it.
- Set an honest nondecreasing coverage ratchet that moves toward 90%.
- Preserve intentional experiments and unfinished product work.

## Non-Goals

- Redesigning Rip lifecycle, schema, shared access, Oban workers, staging, or
  parser behavior. See RIP-001.
- Implementing multi-title queueing, identity workflow changes, or disc
  ejection. See RIP-002, MED-001, and RIP-003.
- Reworking dashboard data/query behavior or extracting its components.
- Implementing encoding or removing its intentionally visible placeholders.
- Rewriting provider identity behavior beyond repairs required by local auth
  test coverage.
- Removing intentional QueryMacros or the Chrome development integration.

## User Experience

Unauthenticated requests to `/` redirect to login. Registration, login, and
magic-link pages remain public but cannot mount the operational status bar or
invoke hardware controls.

Authenticated users retain the existing dashboard at `/`, including drive
status, Rip stats/recent links, navigation, and the intentional encoder
placeholders. The component gallery remains available only at
`/dev/show-and-tell` when development routes are enabled.

## Requirements

### Routing And Authentication

- Move `live "/"` into the existing `:require_authenticated_user` pipeline
  and `live_session :require_authenticated_user`.
- Keep registration, login, and magic-link routes in the existing public
  `:current_user` session.
- Render `StatusBarLive` only when `@current_scope.user` is present. Public
  pages must not mount it or expose hardware cancellation controls.
- Remove the nonfunctional `/curate/identify` route and obsolete documentation
  that instructs users to use it.
- Move ShowAndTellLive to `/dev/show-and-tell` inside the existing
  `:dev_routes` block. It must not be exposed in production.
- Retain the development-only Chrome workspace route and DevToolsController.

### MasterStatus And Documentation

- Remove the unused `curation_state` field from MasterStatus.
- Remove the unsubscribed `"ripper_state"` broadcast and retain
  `"master_state"`.
- Correct MasterStatus module documentation.
- Update `plan.md` and `AGENTS.md` to establish these rules:
  - LiveViews own only ephemeral presentation state.
  - MasterStatus owns ephemeral, system-wide ripper/encoder hardware state and
    controls.
  - PostgreSQL and Oban own durable and queued business state.
  - Curation status is derived from database/filesystem inspection.
  - New GenServers/Agents must not overlap MasterStatus hardware state.

### Tests

- Make test modules synchronous when they mutate application configuration or
  the named MasterStatus singleton.
- Capture and restore exact prior application configuration rather than guessed
  defaults.
- Reset MasterStatus deterministically before and after tests that mutate it.
- Keep ordinary SQL-sandbox tests asynchronous when they do not touch global
  state.
- Delete the two OIDC integration placeholder tests that only assert `true`.
- Repair and unskip local password login, magic-link login, and unconfirmed-user
  confirmation tests.
- Add regression coverage that proves:
  - Unauthenticated `/` redirects to `/users/log-in`.
  - Login and registration pages do not mount StatusBarLive.
  - Authenticated `/` renders the dashboard and operational status bar.
  - Guests cannot access hardware cancellation controls.
- Replace brittle HomeLive raw-HTML assertions with stable, semantic DOM
  assertions and deterministic MasterStatus setup.
- Run the complete suite under several explicit seeds while implementing this
  ticket to expose ordering problems.

### Precommit And Coverage

- Make `mix precommit` check-only:
  - `compile --warning-as-errors`
  - `deps.unlock --check-unused`
  - `format --check-formatted`
  - `credo --strict`
  - `test --cover`
- Running precommit must not modify source files, `mix.lock`, or formatting.
- Remove stale/nonexistent coverage exclusions.
- Stop excluding active business modules merely to make coverage pass,
  including `Jack.Media`, `Jack.Media.RipInspector`, and
  `Jack.AuthController`.
- Exclude only justified generated infrastructure, test-support modules, and
  retained development-only tooling.
- After all cleanup and test repair, measure the real coverage and set the
  threshold to the whole-number passing floor at or below the measurement.
- Document 90% as the long-term coverage target. The enforced threshold may
  never decrease in later tickets and should rise with meaningful coverage.

### Confirmed Cleanup

- Remove stale RipJobsLive handlers and `send_update` calls targeting deleted
  `JackWeb.Components.StatusBar`.
- Remove stale `title_progress` and `push_status_bar` logic and the matching
  coverage exclusion.
- Delete `session-ses_1c3d.md` and `tmp-jack-state.ex`.
- Delete empty `Jack.FFmpeg` and `JackWeb.PageHTML` modules.
- Remove confirmed no-op RipperLive/DiscDetailLive handlers, unused task refs
  and assigns, blank audio/subtitle render helpers, and the dead More Info
  button.
- Remove `Media.create_rips_for_titles/2` and its obsolete tests.
- Remove `Coordinator.rip/1` with its hard-coded `/tmp` output path.
- Remove unscoped `Media.delete_rip/1`.
- Remove stale RipManager comments.
- Keep lifecycle status/media-detail APIs for RIP-001 to replace rather than
  deleting them prematurely.
- Keep Jack.QueryMacros and its tests.
- Keep dashboard encoder placeholders.

## Technical Approach

Make the smallest correct removals and route/session changes first, with tests
added or repaired beside each behavior change. Isolate singleton and global-env
tests rather than serializing the entire suite. Once dead modules and false
tests no longer distort the measurement, derive a whole-number coverage floor
from the actual passing suite and enforce it through the check-only precommit
alias.

## Dependencies

None. This is the baseline gate for all implementation tickets.

## Implementation Guidelines

- Preserve the existing authenticated and public LiveView sessions; move routes
  into the correct existing session rather than duplicating session names.
- Use the normal `current_scope` authenticated flow for the dashboard and its
  status bar.
- Do not create compatibility wrappers around deleted dead APIs.
- Keep cleanup focused on confirmed dead/unsafe code. Retained low-coverage
  product code needs tests or a justified development-only exclusion, not
  deletion based solely on coverage.
- Use `apply_patch` for source edits and inspect worktree changes before each
  deletion.

## Decisions

- CORE-001 is one bounded critical ticket, not a cleanup/test split.
- The root page is an authenticated operational dashboard, not a public
  marketing page.
- The dashboard and its visible encoding placeholders are intentional.
- QueryMacros and the Chrome dev integration are intentional experiments.
- ShowAndTellLive is development-only.
- Root transcript/state-dump artifacts are disposable.
- The long-term coverage target is 90%, reached through a nondecreasing ratchet
  rather than fictitious exclusions or an unachievable initial gate.

## Open Questions

None.

## Acceptance Criteria

- [ ] Unauthenticated `/` redirects to login and cannot mount operational
  status controls.
- [ ] Authenticated users retain the dashboard and StatusBarLive.
- [ ] `/curate/identify` is removed and `/dev/show-and-tell` exists only when
  development routes are enabled.
- [ ] MasterStatus has no curation state or dead ripper-state broadcast, and
  project documentation describes the approved state boundary.
- [ ] Confirmed root artifacts, empty modules, stale status-component paths,
  no-op UI controls, and safe dead APIs are removed.
- [ ] Fake OIDC tests and unexplained skipped local-auth tests no longer exist.
- [ ] Tests that mutate global configuration or MasterStatus are synchronous,
  deterministic, and restore exact prior state.
- [ ] Coverage configuration has no stale/nonexistent or convenience
  business-logic exclusions.
- [ ] A measured nondecreasing coverage threshold passes and records 90% as the
  long-term target.
- [ ] `mix precommit` passes twice under different seeds from a clean worktree
  and leaves no tracked-file changes.

## Test Plan

- Run targeted router, layout, StatusBarLive, HomeLive, session-controller,
  auth-controller, and MasterStatus tests as their behavior changes.
- Run the full suite under multiple explicit seeds after singleton/global-env
  isolation.
- Measure coverage after approved cleanup and test repair, then verify the
  resulting ratchet in `mix precommit`.
- Run `mix precommit` twice and compare `git status` before and after each run.
- Manually verify guest redirect, authenticated dashboard, status-control
  visibility, and development-only component-gallery routing.

## Rollout / Operations

No production deployment changes are required. Development users access the
component gallery through `/dev/show-and-tell`; it is intentionally unavailable
outside development routes. Record the measured baseline coverage and
long-term target in project documentation when setting the ratchet.

## References

- `plan.md`
- `AGENTS.md`
- `mix.exs`
- `lib/jack/master_status.ex`
- `lib/jack_web/router.ex`
- `lib/jack_web/components/layouts.ex`
