# RIP-001 Real-Disc Checklist

Run this checklist on the deployment host with a real disc before marking
RIP-001 complete. Record the date, service version, drive device, and the
MakeMKV and ffprobe versions used for the run.

## Preflight

- [ ] `JACK_RIP_STAGING_ROOT` is set to an absolute path.
- [ ] The Jack service user can create, read, and remove files below the staging root.
- [ ] The configured MakeMKV executable is available to the service user.
- [ ] The configured ffprobe executable is available to the service user.
- [ ] The Oban `:rip` queue is running with concurrency one.
- [ ] The optical drive is visible at its expected MakeMKV drive index and device path.

## Completion

- [ ] Insert the expected disc and scan drives.
- [ ] Open one title and confirm the displayed raw zero-based title index.
- [ ] Select Rip and confirm one Rip record and one Oban job are created.
- [ ] Navigate away from the originating page while MakeMKV is running.
- [ ] Observe validation, ripping, task labels, and progress from another authenticated browser/session.
- [ ] Confirm exactly one non-empty MKV is written below the Rip attempt directory.
- [ ] Confirm ffprobe metadata is visible and the Rip becomes completed only after validation.
- [ ] Confirm playback works from the Rip detail page.

## Waiting And Failure

- [ ] Repeat with no disc inserted and confirm the Rip enters waiting-for-disc without an attempt directory or attempt row.
- [ ] Use Check Again and confirm the same Rip wakes without creating a physical attempt until the expected disc is present.
- [ ] Insert a different disc and confirm the Rip remains waiting with a mismatch message.
- [ ] Exercise a MakeMKV failure and confirm one delayed retry occurs after 30 seconds.
- [ ] Confirm a missing executable, invalid staging path, or cancellation does not trigger an automatic physical retry.

## Cancellation And Recovery

- [ ] Cancel during disc validation and confirm the validation process stops and the Rip becomes cancelled.
- [ ] Cancel during MakeMKV ripping and confirm the correct operation/port stops and completion cannot overwrite cancellation.
- [ ] Restart Jack while a Rip is active and confirm startup reconciliation either finalizes valid output, requeues an unused attempt, or marks the Rip failed.
- [ ] Confirm a valid output left after interruption is finalized without rereading the disc.
- [ ] Manually retry a failed or cancelled Rip and confirm it starts a new two-attempt cycle while preserving prior attempt history.

## Deletion And Safety

- [ ] Confirm active Rips cannot be deleted.
- [ ] Delete a terminal Rip and confirm only its contained attempt tree is removed.
- [ ] Confirm another Rip's staging tree and unrelated files remain intact.
- [ ] Verify both authenticated household users can inspect and operate the shared Rip.
