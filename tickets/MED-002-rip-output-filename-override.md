---
id: MED-002
title: Rip output filename override
category: MED
status: in_progress
priority: medium
depends_on: [RIP-001]
created: 2026-12-08
updated: 2026-12-08
---

# MED-002: Rip Output Filename Override

## Summary

Allow a user to choose an optional base filename for a Rip's MKV output. The
filename is durable Rip output metadata, independent of the Rip's media identity.

## Problem

MakeMKV chooses a default output name, which may not be useful for later
identification or playback. Users need to choose a safe filename without
changing the Rip's provider/local identity or its scanned disc and title data.

## Goals

- Save an optional, suffix-free output filename for one Rip.
- Apply the desired name when output is finalized, or rename an already-completed
  output when the user changes the name afterward.
- Keep all renames inside the Rip's validated staging attempt directory and
  never overwrite an existing file.

## Non-Goals

- Changing provider or local identity metadata, or using identity metadata to
  generate a filename automatically.
- Choosing final Jellyfin paths, moving files out of staging, or renaming encoded
  outputs.
- Batch naming or adding submission-level naming behavior.

## User Experience

The existing Rip identity page offers an optional filename form. Users enter a
base filename without `.mkv`; Jack appends the suffix. Saving the field does not
lock, edit, or remove the Rip's media identity. A pending Rip uses the latest
saved name when its output is finalized. Saving a name for a completed Rip
renames its existing output immediately. Leaving the field blank keeps the
current name.

Invalid names show a validation error. If a completed file cannot be renamed,
the page reports the failure and the original file remains available.

## Requirements

- Store the optional base filename on the Rip, independently from identity
  fields and snapshots.
- Normalize whitespace-only input to no new filename. Blank input must not
  clear an already-saved override.
- Reject `.`, `..`, path separators, NUL, an explicit `.mkv` suffix (case
  insensitive), and names longer than 251 bytes.
- Append `.mkv` exactly once when constructing the destination path.
- Validate the source output and destination against the Rip's contained staging
  attempt directory. Do not follow symlinks outside the staging root.
- Refuse to overwrite an existing destination. Renaming a file to its current
  path is a no-op.
- Persist the final `file_path` after a successful rename. A failed rename must
  preserve the original output and return an error for the UI to report.
- Apply a saved override to output from a new attempt and to valid output
  recovered from a prior attempt, using the latest saved value.

## Technical Approach

Reuse the existing Rip changeset and Media API for the durable desired filename,
`Jack.Ripper.Staging` for contained-path validation and safe rename, and the
existing execution/finalization path for applying the latest saved name. The
LiveView owns only the filename form state; it does not perform filesystem work.

## Dependencies

- `RIP-001`: provides durable Rip lifecycle and validated staging/output paths.
  The filename operation relies on that contained output boundary.

## Implementation Guidelines

- Keep filename validation in the Rip changeset and repeat filesystem safety
  checks in Staging; do not trust LiveView validation alone.
- Do not couple filename changes to identity locking, provider calls, or title
  snapshots.
- Preserve the current output if a destination conflict or filesystem error
  prevents a rename.

## Decisions

- The desired filename is independent of media identity; it is not copied from
  provider or local identity metadata.
- The user supplies a base name without `.mkv`; Jack appends the extension.
- Blank input means keep the current name, not clear the saved override.

## Open Questions

None.

## Acceptance Criteria

- [x] A user can save a suffix-free filename without changing the Rip's identity.
- [x] A saved filename is used for new output, completed output can be renamed,
  and `file_path` reflects the actual file location.
- [x] Unsafe names and explicit `.mkv` suffixes are rejected; a destination
  conflict does not overwrite either file.
- [ ] A rename failure is reported while the original completed output remains
  available and the desired filename remains independently stored.

## Test Plan

- [x] Test changeset/API validation and that filename updates do not alter
  identity fields.
- [x] Test filename application on completion, after completion, and when a
  retry uses the latest saved value.
- [x] Test staging containment, unsafe names, and destination conflicts.
- [ ] Add/confirm coverage for the completed-output rename failure path and its
  user-visible error.

## Rollout / Operations

No hardware-specific deployment steps. The existing staging root must remain
configured and writable; normal database migration and deployment procedures
apply if the Rip schema changes.

## References

- `tickets/RIP-001-reliable-rip-execution.md`
- `tickets/MED-001-rip-identity-review-and-locking.md`
- `features/identity-page.md`
- `lib/jack/ripper/staging.ex`
