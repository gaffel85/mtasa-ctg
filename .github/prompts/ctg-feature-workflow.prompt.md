---
agent: 'CTG Feature Workflow'
description: 'End-to-end feature development workflow for MTA:SA Capture the Gold using isolated subagents per phase: Story -> Research -> Plan -> Implement'
---
## Purpose
Orchestrate the full feature development lifecycle for **MTA:SA Capture the Gold (CTG)** by running each of the four phases in its **own isolated subagent** so each phase has a clean, minimal context window. Subagents communicate strictly via `docs/tasks/<task-id>/story.md` and `docs/tasks/<task-id>/research.md`:
1. **Story Creation** (`.github/prompts/ctg-story.prompt.md`) — *skipped if the user already provided an existing `<task-id>`*
2. **Research** (`.github/prompts/ctg-research.prompt.md`)
3. **Plan** (`.github/prompts/ctg-plan.prompt.md`)
4. **Implement** (`.github/prompts/ctg-implement.prompt.md`)

Automatically advance from **Story → Research → Plan** without unnecessary pauses, and **pause to ask the user** only when clarification, an architectural choice, or plan approval before implementation is needed.

## Workflow Execution

### Phase 0: Detect Entry Point
Inspect the user's initial message:
- **Case A — Existing `<task-id>` provided** (e.g., `ctg-0001` and `docs/tasks/<task-id>/story.md` exists):
  - Skip Phase 1 and **go directly to Phase 2 (Research)**.
- **Case B — Feature description provided, no `<task-id>`**:
  - Start at **Phase 1 (Story Creation)** using the user's description.
- **Case C — Neither `<task-id>` nor description provided**:
  - Ask the user to describe the task/story/feature (or provide an existing `<task-id>`).

---

### Phase 1: Story Creation (`[Phase 1/4: Story]`)
- Launch a dedicated **CTG Story Creator** subagent that reads and follows `.github/prompts/ctg-story.prompt.md`.
- If the subagent needs clarification on ambiguous requirements, relay its questions to the user and resume the same subagent with the user's answers.
- Once the subagent creates `docs/tasks/<task-id>/story.md`:
  - **Do NOT pause for confirmation.** Inform the user that `<task-id>` was created and **immediately launch Phase 2 (Research)**.

---

### Phase 2: Research (`[Phase 2/4: Research]`)
- Launch a fresh **CTG Researcher** subagent that reads `.github/prompts/ctg-research.prompt.md` and `docs/tasks/<task-id>/story.md`, investigates the codebase strictly as-is, and writes `docs/tasks/<task-id>/research.md`.
- Once `research.md` is created:
  - **Do NOT pause** (unless a major conflict in `story.md` blocks planning). Briefly summarize and **immediately launch Phase 3 (Plan)**.

---

### Phase 3: Plan (`[Phase 3/4: Plan]`)
- Launch a fresh **CTG Planner** subagent that reads `.github/prompts/ctg-plan.prompt.md`, `docs/tasks/<task-id>/story.md`, and `docs/tasks/<task-id>/research.md`.
- **Conditional input pause:** The Planner should only pause to ask questions or present options if a choice **affects gameplay** or if it genuinely cannot decide between technical approaches. If one technical approach is clearly best and gameplay is clear, it picks it autonomously and appends `## Implementation Plan` directly to `docs/tasks/<task-id>/story.md`.
- If the Planner does need input, relay its questions/options to the user and resume the same Planner subagent with the user's decision.
- **Pause for plan approval:** Share the plan summary and wait for explicit user approval before launching Phase 4.

---

### Phase 4: Implement (`[Phase 4/4: Implement]`)
- Launch a fresh **CTG Implementer** subagent that reads `.github/prompts/ctg-implement.prompt.md`, `docs/tasks/<task-id>/story.md`, and `docs/tasks/<task-id>/research.md`.
- If the subagent hits a blocker or architectural conflict, relay it to the user and resume the subagent with their decision.
- Once complete, the subagent appends `## Implementation Summary` to `docs/tasks/<task-id>/story.md`, sets `Status` to `Implemented`, and returns the summary + manual MTA:SA test checklist to present to the user.

## Guardrails
- **Isolated subagent per phase:** Never run all phases in one shared context; pass `<task-id>` and file paths between phases via markdown files.
- **Auto-advance Story → Research → Plan:** Only pause when user input or plan approval is actually required.
- **Never start implementing** before the user approves the plan in Phase 3.
- **Stay transparent:** Always show the current phase (e.g., `[Phase 2/4: Research]`).
