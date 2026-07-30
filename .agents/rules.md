# Agent Rules

These rules apply to any AI agent working on this codebase.

## Plan Before You Write

For any non-trivial change, describe your approach before writing code:
- What files will you touch?
- What existing code are you leveraging?
- How does this fit with the existing architecture?

Use the `/plan` command (`.opencode/commands/plan.md`) for larger tasks, or the `question` tool for specific decisions.

## Single Source of Truth

`Jack.MasterStatus` is the owner and control boundary for ephemeral, system-wide ripper and encoder hardware state. PostgreSQL owns durable/history state, Oban owns queued state, curation is derived from database/filesystem inspection, and LiveViews own only presentation state. When adding hardware state:
1. Add it to MasterStatus's typedstruct
2. Add handle_cast / public API functions
3. Broadcast via `update_notify/1`
4. Subscribe in LiveViews with `PubSub.subscribe(Jack.PubSub, "master_state")`

**Never** create new GenServers or Agents for hardware state that belongs in MasterStatus.

## Don't Duplicate

Before writing a new function, module, or GenServer:
1. Search the codebase for existing implementations
2. If something similar exists, generalize it rather than duplicating
3. When unsure, ask

## Modularity

Split files when there are natural boundaries (discrete responsibilities, separate sub-components). Don't split just for line count.

## TypedStructs

Use `TypedStruct` for state-carrying structs. Use `enforce: true` only when all fields are genuinely required.

## PubSub Pattern

External processes push hardware state changes into MasterStatus via `GenServer.cast`. MasterStatus broadcasts via `PubSub.broadcast` on `"master_state"`. LiveViews react via `handle_info(%MasterStatus{} = state, socket)`.

## Component Design

- Core components (`components/core/`) are generic, reusable, and assume nothing about app context
- One component per file in core/
- Use atoms for enumerated attribute values (variant, color, size)
- Themable components use `variant` + `color` atom attributes matching daisyUI conventions
- Prefer `<button>`, `<progress>`, etc. over `<div>` when the component maps to a native element
- Prefer function components over LiveComponents; ask before escalating

## OpenCode-Specific

The AGENTS.md file contains detailed Phoenix, Ecto, and LiveView guidelines. Read it before making any Elixir-focused changes.
