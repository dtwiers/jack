# Jack Application Plan

## Purpose

This document is the planning index for Jack. It captures the application's
overall direction and links to the detailed tickets that deliver it.

## Product Direction

### Vision

Jack is a Phoenix LiveView application to be deployed on my household ProxMox server, tied with a
4k blu ray drive, that will automate the process of ripping, decrypting, re-encoding (to a lower
bitrate and possibly higher tech codec), and movies for my personal Jellyfin library. At time of
writing (before this software is active), my Jellyfin library has over 600 movies and over 300
episodes of TV shows.

### Primary Users

Primary users will be myself and my wife as we are the only adults in the house, thus the only
ones with regular physical access to place a disc in the Blu Ray drive. The results, however,
as they operate on my Jellyfin library, are shared with more family members and close friends.

### Goals

The primary functional goals are threefold:

1. Rip/Decrypt videos reliably while showing current status the way MakeMKV would graphically,
but enabling headless interaction through a web interface. The interface does not need to conform
exactly to that of MakeMKV, and we can automate some steps because this is _my_ software, not
intended to be used by anybody else.
2. Encode videos, with audio & subtitles, using ffmpeg. As the various configurations for ffmpeg
can get incredibly complex, a DSL consisting of a KDL file easily edited from the web app would
function as an "ffmpeg preset". The encoded videos should appear on the Jellyfin server on
Jellyfin's next video sweep - so the library will need to be mounted and the application will
need to `chown` and `chmod` each file correctly in order for Jellyfin to pick it up properly.
This can be derived in app config, as it is entirely unnecessary in development.
3. Curate videos. Most of the 600+ movies I have in the library have scraped fine, but
occasionally, a surprise happens and it scrapes the wrong movie. I want a manual, but helpfully
automated (few clicks, few decisions, low typing) process for going through each movie folder
and renaming it with proper metadata provider IDs using their APIs. The application should be
able to determine videos that have already been processed in this way. It should be noted that
**during the ripping process**, a modified version of this process should be done with the user
so that by the time we encode the videos, we know how to name the files and where to put them
in the Jellyfin library.

As this will be locally (my hardware) deployed, fancy Docker or CI deployments are unnecessary
and undesired. A simple script that builds the application, and rsyncs it to the correct
CT will be enough (this script will be run on an "admin CT" local to the server that I already
have as a local SSH entrypoint for interaction, and it has SSH aliases to all required CTs)

That said, my Proxmox server also has an OAuth provider that I'd like to use for authorization
here, so I'd like to set that up as well - but for now, email and password or passwordless
is fine during development, but I'll want to improve on that somewhat before we deploy.

### Non-Goals

This is running on a 6 core, Ryzen 5600 and it will have some GPU on it. It isn't exactly
"constrained" but it won't be a speed demon. One or two video streams encoding will be its
maximum video concurrency. We're not looking to get any sort of concurrency or complexity
award.

### Constraints

TBD

### Architecture Principles

LiveViews own only ephemeral presentation state, such as open panels, modal visibility, and
form interaction state. `Jack.MasterStatus` owns and controls ephemeral, system-wide ripper
and encoder hardware state: active operations, process and port identity, drive state, and
live progress. PostgreSQL owns durable business and history state, while Oban owns queued
execution state. Curation status is derived from PostgreSQL and filesystem inspection rather
than stored in MasterStatus. New GenServers or Agents may manage self-contained lifecycle
concerns, but must not overlap MasterStatus hardware state.

### Rip Execution Boundary

RIP-001 establishes the durable execution boundary for all later ripping work.
One selected title creates one shared Rip record and one Oban `:rip` job. The
worker owns execution independently of the originating LiveView, while
PostgreSQL owns lifecycle, attempt, progress, output, and history state.

`Jack.MasterStatus` owns only ephemeral system-wide optical hardware state:
active operation identity, process/port identity, drive state, live progress,
and the global optical-operation lock. It must not become a second job store.
The lock serializes scan, info, validation, rip, and future eject operations;
it does not prevent future encoder work from overlapping.

Rip records are authenticated-household-global. `current_scope` remains
required for authorization, but `created_by_user_id` is attribution only and
is nilified when the account is deleted. Committed durable Rip changes are
published on the global `"rips"` PubSub topic so every authenticated household
session can observe the same history and controls.

### Delivery Sequence

`CORE-001` is the completed baseline. `RIP-001` is the prerequisite for
`RIP-002` multi-title queueing and `MED-001` identity review. `RIP-003` depends
on `RIP-002` because its automatic-ejection eligibility depends on submission
correlation and same-disc queue state. Encoding and curation remain future
areas whose durable state must follow the same PostgreSQL/Oban boundary.

### Coverage Ratchet

CORE-001 measured 58.05% total coverage after removing stale and
convenience exclusions. The enforced 58% threshold is the whole-number
passing floor for that baseline. The long-term target is 90%; later tickets
must not decrease the enforced threshold and should raise it with meaningful
coverage.

## Planning Guidelines

- Create a ticket before implementation work begins. Start by adding an
  unchecked entry to this plan; use `(spec pending)` until its detailed ticket
  file exists.
- Every ticket must make its problem, goals, non-goals, requirements,
  dependencies, implementation guidance, and testable acceptance criteria
  explicit.
- Use a ticket's `Decisions` section for confirmed choices and rationale. Use
  `Open Questions` for unresolved work that could affect delivery.
- Record feature-specific constraints and any deliberate exceptions in the
  ticket's `Implementation Guidelines` section.
- A ticket is done only when its acceptance criteria are complete, appropriate
  automated tests and documented manual checks in its test plan are complete,
  `mix precommit` passes, and related documentation is current.

## Ticket Workflow

1. Add an unchecked, plan-first entry in the appropriate category. An entry
   without a ticket file uses `(spec pending)` instead of a link.
2. Copy `tickets/TEMPLATE.md` to its numbered ticket filename, complete the
   specification, and replace `(spec pending)` with a relative link.
3. Update the ticket's YAML `status` as work proceeds. `blocked` tickets must
   identify the blocker in `Dependencies` or `Open Questions`.
4. When the ticket meets the definition of done, set its YAML `status` to
   `done` and check its plan entry in the same change.

## Ticket Conventions

### Categories

| Category | Scope |
| --- | --- |
| `CORE` | Shared application foundations and cross-cutting behavior |
| `RIP` | Disc-ripping workflows and operations |
| `MED` | Media records, metadata, and media handling |
| `CUR` | Library curation workflows |
| `AUTH` | Authentication and authorization |
| `UI` | Shared or cross-feature user interface work |
| `OPS` | Deployment, operations, observability, and maintenance |
| `DOCS` | Documentation and planning work |

### IDs And Filenames

- Ticket IDs use `CATEGORY-001`, with a three-digit, zero-padded sequence that
  restarts for each category.
- Ticket filenames use `CATEGORY-001-brief-description.md`. The category is
  uppercase; the description is lowercase ASCII kebab-case.
- `tickets/TEMPLATE.md` is a reusable template, not a ticket. Do not add it to
  the ticket index.

### Metadata

Each ticket uses YAML frontmatter with `id`, `title`, `category`, `status`,
`priority`, `depends_on`, `created`, and `updated`.

Allowed statuses:

| Status | Meaning |
| --- | --- |
| `todo` | The ticket is defined but work has not started. |
| `in_progress` | Active work is underway. |
| `blocked` | Work cannot proceed; the blocker is recorded in the ticket. |
| `done` | The ticket meets the definition of done. |

Allowed priorities are `low`, `medium`, `high`, and `critical`. Use `medium`
unless the ticket's impact and urgency require another value.

Set `depends_on` to an empty list when no ticket dependency exists. Otherwise,
list the prerequisite ticket IDs and explain the relationship in the ticket's
`Dependencies` section.

### Completion Reconciliation

The checkbox in this plan is authoritative for whether a ticket is complete.
Ticket YAML is authoritative for the current non-complete status.

- A checked entry must link to a ticket whose `status` is `done`.
- An unchecked entry must not have `status: done`.
- Display the ticket's current status and priority beside each index entry.

Linked entries use this format:

```markdown
- [ ] [RIP-001: Identify ripped media](tickets/RIP-001-identify-ripped-media.md) (todo, medium)
```

Plan-first entries use this format until the specification exists:

```markdown
- [ ] RIP-001: Identify ripped media (spec pending; todo, medium)
```

## Ticket Index

### CORE

- [x] [CORE-001: Restore trustworthy baseline](tickets/CORE-001-restore-trustworthy-baseline.md) (done, critical)

### RIP

- [x] [RIP-001: Reliable rip execution](tickets/RIP-001-reliable-rip-execution.md) (done, critical)
- [ ] [RIP-002: Multi-title rip queue](tickets/RIP-002-multi-title-rip-queue.md) (in_progress, high)
- [ ] [RIP-003: Automatic disc ejection](tickets/RIP-003-automatic-disc-ejection.md) (todo, medium)

### MED

- [ ] [MED-001: Rip identity review and locking](tickets/MED-001-rip-identity-review-and-locking.md) (todo, high)
- [ ] [MED-002: Rip output filename override](tickets/MED-002-rip-output-filename-override.md) (in_progress, medium)

### CUR

### AUTH

### UI

### OPS

### DOCS
