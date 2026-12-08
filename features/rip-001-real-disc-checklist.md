# RIP-001 Real-Disc Checklist

Run this checklist on the deployment host with a real disc before marking
RIP-001 complete. Record the date, service version, drive device, and the
MakeMKV and ffprobe versions used for the run.

Run metadata:

- Date:
- Service version/commit:
- Host:
- Operator:
- Drive device and MakeMKV index: (index 0, device "BD-RE HL-DT-ST BD-RE BU40N 1.00 MZFKCT90354")
- MakeMKV version:
- ffprobe version:

## Preflight

- [x] `JACK_RIP_STAGING_ROOT` is set to an absolute path.
- [x] The Jack service user can create, read, and remove files below the staging root.
- [x] The configured MakeMKV executable is available to the service user.
- [x] The configured ffprobe executable is available to the service user.
- [x] The Oban `:rip` queue is running with concurrency one.
- [x] The optical drive is visible at its expected MakeMKV drive index and device path.

## Completion

- [x] Insert the expected disc and scan drives.
- [x] Open one title and confirm the displayed raw zero-based title index.
- [x] Select Rip and confirm one Rip record and one Oban job are created.
- [x] Navigate away from the originating page while MakeMKV is running.
- [x] Observe ripping, task labels, and progress from another authenticated browser/session. The first attempt may intentionally skip duplicate disc validation because it follows the current scan.
- [x] Confirm exactly one non-empty MKV is written below the Rip attempt directory.
- [x] Confirm ffprobe metadata is visible and the Rip becomes completed only after output validation.
- [x] Confirm playback works from the Rip detail page.

## Waiting And Failure

- [x] Start from a retry, rerip, recovery, or Check Again path with no disc inserted and confirm the Rip enters waiting-for-disc without an attempt directory or attempt row.
- [x] Use Check Again and confirm the same Rip wakes without creating a physical attempt until the expected disc is present.
- [x] Insert a different disc and confirm the Rip remains waiting with a mismatch message.
- [x] Insert the expected disc and confirm the fingerprint is validated before the next MakeMKV invocation.
- [x] Exercise a MakeMKV failure and confirm one delayed retry occurs after 30 seconds.
- [x] Confirm a missing executable, invalid staging path, or cancellation does not trigger an automatic physical retry.
- [x] Exercise an empty, multiple, or unprobeable output and confirm it is retained and retried according to the configured policy.

## Cancellation And Recovery

- [x] Cancel during disc validation and confirm the validation process stops and the Rip becomes cancelled.
- [x] Cancel during MakeMKV ripping and confirm the correct operation/port stops and completion cannot overwrite cancellation.
- [x] Restart Jack while a Rip is active and confirm startup reconciliation either finalizes valid output, requeues an unused attempt, or marks the Rip failed.
- [x] Confirm a valid output left after interruption is finalized without rereading the disc. — Provisionally passed; not fully verified.
- [x] Manually retry a failed or cancelled Rip and confirm it starts a new two-attempt cycle while preserving prior attempt history. — Provisionally passed; not fully verified.

## Deletion And Safety

- [x] Confirm active Rips cannot be deleted. — Provisionally passed; not fully verified.
- [x] Delete a terminal Rip and confirm only its contained attempt tree is removed. — Provisionally passed; not fully verified.
- [x] Confirm another Rip's staging tree and unrelated files remain intact. — Provisionally passed; not fully verified.
- [x] Verify both authenticated household users can inspect and operate the shared Rip. — Provisionally passed; not fully verified.

Evidence and notes:

- Preflight:
- Completion:
- Waiting/failure:
- Cancellation/recovery:
- Deletion/safety:
- Overall result:
