# GitHub issue conventions

Shared by the `github-issue` playbook and the project `new-issue` skill. This repo tracks work in [GitHub Issues](https://github.com/trankhacvy/just-dice/issues). Never use Linear. Read and write issues with the `gh` CLI.

## Issue template

Every issue an agent creates uses this body, in this order. Drop an empty section, except Goal and Done when.

```markdown
## Goal

What is wrong or missing, and why it matters. 1-2 lines.

## Done when

- [ ] A check someone can run: a browser screen state, a command and its output, or a test name.

## Out of scope

- What not to touch.

## Context

- Files, PRs, screenshots, related issues.

## Open questions

- What is still undecided.
```

## Labels

Every issue gets one size, one type, and one or more areas. Run `scripts/setup-labels.sh` to create them.

| Kind | Labels |
| --- | --- |
| Size | `Easy` (one loop from plan to PR), `Medium` (needs a design sketch, no stop for the owner), `Hard` (needs a plan the owner approves) |
| Type | `Bug`, `Feature`, `Improvement` |
| Area | `area: program`, `area: web`, `area: game`, `area: art`, `area: audio`, `area: workflow` |
| Other | `Follow-up`, `Needs you` |

No size label, or no Done when, counts as Hard.

## Statuses

GitHub issues are only open or closed, so status is a label on an open issue.

| Status | How it shows |
| --- | --- |
| Backlog | Open, no status label |
| Todo | Open, `Todo` |
| In Progress | Open, `In Progress` |
| In Review | Open, `In Review`, with a linked PR |
| Done | Closed as completed, by the PR's `Fixes #N` when the owner merges |
| Canceled | Closed as not planned: `gh issue close N --reason "not planned"` |

Keep one status label at a time. Move with `gh issue edit N --add-label "In Progress" --remove-label Todo`. `Needs you` means the agent waits for the owner. Remove it when work resumes.

## Commands

| Task | Command |
| --- | --- |
| Read an issue | `gh issue view N --comments` |
| Read as JSON | `gh issue view N --json number,title,body,labels,comments` |
| Search for a duplicate | `gh issue list --state all --search "<words>"` |
| Create | `gh issue create --title "..." --body-file <file> --label Easy --label Bug --label "area: game"` |
| Comment | `gh issue comment N --body-file <file>` |
| Edit the body | `gh issue edit N --body-file <file>` |
| Check an issue is ready for review | `scripts/issue-ready.sh N` |
| Link a sub-issue | `gh api repos/trankhacvy/just-dice/issues/PARENT/sub_issues -F sub_issue_id=$(gh api repos/trankhacvy/just-dice/issues/CHILD -q .id)` |

Always write bodies and comments to a file and pass `--body-file`. Inline `--body` breaks on backticks and quotes.

## Plan section

A Hard issue's plan is a `## Plan` section at the end of the issue body. The first time, append it. On a revision, replace everything from `## Plan` to the end. Keep the rest of the body as it is. The owner approves by saying go in chat or commenting "approved" or "go".

## Local copy

At the start of a build, fetch the issue and its comments once with `gh issue view N --comments > .audit/issue-N.md`. Delegates read that file, not GitHub. `.audit/` is git-ignored. Fetch again only when the owner says the issue changed.

## Follow-ups

A follow-up is a new issue with the template, the labels `Follow-up`, a type, and a size guess, linked as a sub-issue of the parent. Search for a duplicate first. The bar is that someone would do this work. Below the bar, it is one line in the closing comment.

## Screenshots and evidence

`gh` cannot upload images into an issue or PR. Run `.claude/skills/verify/scripts/publish-evidence.sh N <files>`. It pushes the files to the `evidence` branch and prints Markdown links to paste into a comment or the PR body: images show inline, videos (`.mp4`, `.mov`) as a link.

Evidence goes on the issue, not only the PR. Before an issue moves to In Review, its Done when items are ticked (or say `Not done:` and why) and an `## Evidence` comment proves each one. `scripts/issue-ready.sh N` checks this.

## Writing

Keep comments short and plain, through **unslop**, in simple English. Put long logs in a collapsed block at the end:

```markdown
<details><summary>Agent notes</summary>

Details for agents go here.

</details>
```
