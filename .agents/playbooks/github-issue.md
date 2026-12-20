---
extends:
when: The owner names a GitHub issue by number (#12) or link, or asks to do, implement, or pick up an issue in this repo. It takes the place of the bundled Linear issue playbook.
---

### GitHub issue

Follow [`../github-issues.md`](../github-issues.md) for the template, labels, statuses, plan section, local copy, follow-ups, and evidence. Never use Linear in this repo.

**The owner reviews the plan and the evidence, not every line.** The size label sets the path.

| Step | Easy | Medium | Hard |
| --- | --- | --- | --- |
| Plan | short, in a comment | with an `architect` sketch, in a comment | `## Plan` section in the issue body |
| Plan review | none | none | 1 fresh Fable agent at medium effort. A second only after a rewrite, never more than 2 |
| Stop for the owner | no, except a UI mock | no, except a UI mock | after the plan, and at a UI mock |
| Build | you, in one loop | you, in one loop | 1 delegate on the work's role model (`feature, refactoring` or `bug-fix`), 2 at most when the plan splits into disjoint files |
| Check | you | you | 1 fresh agent on the `swarm workers` model that wrote no code runs every Done when check, and you review the diff |
| `arena`, `swarm`, `interrogate` | never | never | only when the owner asks |

Easy and Medium run with no subagents.

1. **Read.** Run `gh issue view N --comments`. Open every image link in the body and comments. Swap the status label to `In Progress`. No size label or no Done when means Hard.
2. **Question the ask** when the issue lists several items or has no real check. For each item, decide whether a user would miss it, which surface it belongs on, and its smallest form. Post that as a table comment with your recommendation, add `Needs you`, and stop. When only Done when is missing, write it, add it to the body, and go on.
3. **Pick the bundled playbook.** The `Bug` label takes Bug fix. Anything else takes Feature, or Refactoring when no behavior changes. Copy its steps into the todolist with this table's changes. A step the table drops stays in the list as `skip: <reason>`. The plan below comes before its build steps.
4. **Plan.** Ground it with `how` over the code it touches. Plain words and short lines, in this order:
   - **What changes for the owner.** 1-3 lines.
   - **How.** A Mermaid diagram of the parts and the flow, then 1-3 lines. Medium and Hard add the `architect` sketch of types and files.
   - **Done when.** Numbered checks you can observe. Start from the issue's list and add what it missed.
   - **Build steps.** Small ordered units, each naming its files, with no design choice left open.
   - **Out of scope** and **Risks.** 1-3 lines each.
   - **UI brief.** When the issue touches UI, per step 2 of the **ui-bar** skill.

   Easy and Medium post the plan as a comment and go on. At any size, a new screen, a new flow, or a layout change then builds its mock per step 3 of **ui-bar**, posts the screenshots with `publish-evidence.sh`, adds `Needs you`, and stops. Hard shows the mock with the plan.
5. **Hard: review, then stop.** A fresh Fable agent that did not write the plan reads it against the code. It reports a wrong premise, a missing check, a check that proves nothing, an open design choice, or a simpler path. Fix the plan. Run a second, fresh Fable review only when the first found a wrong premise or a simpler path and the plan was rewritten. Never run more than two. Findings left after the second go under Open questions in the plan. Write it as the `## Plan` section, add `Needs you`, reply with the issue link, and stop.
6. **Hard: resume** when the owner says go in chat or a comment. Read every comment, apply each to the Plan section, and remove `Needs you`.
7. **Build.** Work in a worktree off `main` on a branch named `N-short-slug`. Save the local copy at `.audit/issue-N.md`. Write the test first for a bug or a behavior change in the rules or the program. Hard: the delegate's brief is the local copy's path, the build steps, and the Done when checks. It works in its own worktree and runs `make check` before it reports.
8. **Check.** Run every Done when check in the browser with the project `verify` skill, plus `make check`. UI changes also run the look-and-fix loop in **ui-bar**. Keep a screenshot or the command output for each check. Hard: the checker runs them. A failure goes to a fresh builder as one fix round, and the checker reruns every check. After 2 failed rounds, comment the failing check and its evidence, add `Needs you`, and stop.
9. **Leftovers.** This step is never skipped.
   - Tick each Done when item in the issue body (`gh issue edit N --body-file`). Leave an item unticked only with `Not done:` and the reason on its line.
   - List what you noticed and did not do: bugs, follow-ups, shortcuts taken, and parts of the plan you skipped.
   - Make each real piece of work a follow-up issue, per Follow-ups in `github-issues.md`. Put smaller notes in one comment on the issue.
   - Leave no bare TODO. Run `git diff main...HEAD -U0 | grep -E '^\+.*\b(TODO|FIXME|HACK|XXX)\b' | grep -vE '#[0-9]+'`. Each hit either names an issue number or goes.
10. **Open the PR** per **Opening a PR**, with this body, 40 lines at most. `.github/pull_request_template.md` has the headings.
    - First line: `Risk: low` when the change is small, the gate and checks pass, and it touches no data, auth, or shared contract. Otherwise `Risk: high` and the reason.
    - `## Why`: `Fixes #N` on its first line, then the goal in 1-2 lines.
    - `## What changed`: plain words, with the plan's diagram when the shape changed.
    - `## Look here`: the 1-3 places that need the owner's judgment, such as a design choice, a risky line, or a guess. Each gets its `file:line` and one line on why. Then say the rest is routine.
    - `## Scope`, `## Tradeoffs`, `## Blast Radius`: per Opening a PR.
    - `## Verification`: one row per Done when check, with the check, ✅ or ❌, and its evidence (an image link from `publish-evidence.sh`, a command with one line of output, or a test name). UI changes add a screenshot per state, and a before and after pair for a changed screen.
    - `## Left for later`: the follow-up issue numbers from step 9, or "none".

    Run **make-pr-easy-to-review** when the commit history is noisy. Never merge. The owner merges.
11. **Close out.**
    - Comment the evidence on the issue, starting with `## Evidence`: a table with one row per Done when item, with ✅ or ❌ and its proof. Proof is an image or video link from `publish-evidence.sh`, a command with one line of output, or a test name. UI issues (`area: game`) show at least one screenshot, and a video (`agent-browser record`) for an animation or a flow. A money change (`area: program`) links a devnet transaction. End with the PR link and a 3-line summary.
    - Run `scripts/issue-ready.sh N`. Fix what it reports and run it again until it passes.
    - Then swap the status label to `In Review`.

**Reply:** the issue and PR links, the Done when table with each result, the follow-up issues created, and anything waiting on the owner.
