#!/usr/bin/env bash
# Pushes screenshots to the `evidence` branch and prints Markdown image links for an issue or PR.
# Usage: publish-evidence.sh <issue-or-pr-number> <file>...
set -euo pipefail

[[ $# -ge 2 ]] || { echo "Usage: publish-evidence.sh <number> <file>..." >&2; exit 1; }

number=$1
shift

root=$(git rev-parse --show-toplevel)
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
branch=evidence
work=$(mktemp -d)
cleanup() {
	git -C "$root" worktree remove --force "$work" >/dev/null 2>&1 || true
	git -C "$root" branch -D "$branch-new" >/dev/null 2>&1 || true
	rm -rf "$work"
}
trap cleanup EXIT

if git -C "$root" ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; then
	git -C "$root" fetch -q origin "$branch"
	git -C "$root" worktree add -q --detach "$work" "origin/$branch"
else
	git -C "$root" worktree add -q --detach "$work"
	git -C "$work" checkout -q --orphan "$branch-new"
	git -C "$work" rm -rq --cached . >/dev/null
	git -C "$work" clean -fdxq
fi

mkdir -p "$work/$number"
for file in "$@"; do
	cp "$file" "$work/$number/"
done

git -C "$work" add "$number"
if ! git -C "$work" diff --cached --quiet; then
	git -C "$work" commit -qm "Evidence for #$number"
	git -C "$work" push -q origin "HEAD:refs/heads/$branch" 2>/dev/null
fi

# GitHub renders images inline but not videos, so a video gets a plain link.
for file in "$@"; do
	name=$(basename "$file")
	url="https://github.com/$repo/blob/$branch/$number/$name?raw=true"
	case "${name##*.}" in
	mp4 | mov) echo "[${name%.*} (video)]($url)" ;;
	*) echo "![${name%.*}]($url)" ;;
	esac
done
