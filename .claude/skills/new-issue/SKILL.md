---
name: new-issue
description: "Create a GitHub issue in trankhacvy/just-dice, in the template the github-issue playbook builds from, from a request, a chat discussion, or a defect found mid-task. Use for 'create an issue', 'file a ticket', 'log this', or 'track this' in this repo. Use it instead of pstack's Linear-based new-issue skill."
---

# New issue

Create the issue directly, without showing a draft first. Follow [`.agents/github-issues.md`](../../../.agents/github-issues.md) for the template, labels, and statuses. Never use Linear.

1. Pull the ask from the conversation: what is wrong or missing, who notices, and why it matters. Read the code it touches only as far as you need to name files and write real checks.
2. Search for a duplicate with `gh issue list --state all --search "<words>"`. If one exists, comment the new detail there and report its link instead of creating.
3. Split by outcome. Two outcomes are two issues. Mention each in the other's Context.
4. Fill the template. Each Done when item is a check someone can run in the browser, in a test, or with a command. If you cannot write one real check, ask the owner the one question that would let you, and create nothing until they answer.
5. Pick labels: size, type, area. Size by the work, not the line count. Hard when it needs a design choice the owner should make, touches money, keys, or the account layout, or spans several areas.
6. Write the body to a file. Create the issue with `gh issue create --title "..." --body-file <file>` and one `--label` per label. The title is imperative, under 70 characters, and names the thing. Leave it in Backlog (no status label) unless the owner said Todo.
7. For a follow-up of another issue, add the `Follow-up` label and link it as a sub-issue with the command in `github-issues.md`.
8. When you have a screenshot, publish it with `.claude/skills/verify/scripts/publish-evidence.sh N <file>` after the issue exists, and comment the link it prints.

Write the body through **unslop**, in simple English.

**Reply:** the issue number and link, its size, and its Done when list.
