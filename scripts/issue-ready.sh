#!/usr/bin/env bash
# Checks that an issue is ready for review: every Done when item is ticked or says why not,
# and an Evidence comment proves each one. Usage: issue-ready.sh <issue number>
set -euo pipefail

[[ $# -eq 1 ]] || { echo "Usage: issue-ready.sh <issue number>" >&2; exit 1; }

number=$1
not_done_marker="Not done:"
evidence_heading="## Evidence"
evidence_link='/blob/evidence/'
visual_labels='^area: game

body=$(gh issue view "$number" --json body -q .body)
labels=$(gh issue view "$number" --json labels -q '.labels[].name')
evidence=$(gh issue view "$number" --json comments -q '.comments[].body' |
	awk -v heading="$evidence_heading" 'index($0, heading) == 1 { found = 1; text = "" } found { text = text $0 "\n" } END { printf "%s", text }')

# The lines of the Done when section, up to the next heading.
done_when=$(awk '/^## Done when/ { inside = 1; next } /^## / { inside = 0 } inside' <<<"$body")
items=$(grep -cE '^- \[[ xX]\]' <<<"$done_when" || true)
unexplained=$(grep -E '^- \[ \]' <<<"$done_when" | grep -vF "$not_done_marker" || true)

failures=()

[[ $items -gt 0 ]] || failures+=("No Done when items in the issue body.")

[[ -z $unexplained ]] || failures+=("Unticked items with no \"$not_done_marker\" reason:"$'\n'"$unexplained")

if [[ -z $evidence ]]; then
	failures+=("No comment starting with \"$evidence_heading\".")
else
	rows=$(grep -cE '^\|' <<<"$evidence" || true)
	header_rows=2
	proven=$((rows > header_rows ? rows - header_rows : 0))
	[[ $proven -ge $items ]] || failures+=("The Evidence table has $proven rows for $items Done when items.")
fi

if grep -qE "$visual_labels" <<<"$labels" && ! grep -qF "$evidence_link" <<<"$evidence"; then
	failures+=("A UI issue needs at least one image or video from publish-evidence.sh in the Evidence comment.")
fi

if [[ ${#failures[@]} -eq 0 ]]; then
	echo "Issue #$number is ready: $items Done when items, all ticked or explained, with evidence."
	exit 0
fi

echo "Issue #$number is not ready:" >&2
printf -- '- %s\n' "${failures[@]}" >&2
exit 1


body=$(gh issue view "$number" --json body -q .body)
labels=$(gh issue view "$number" --json labels -q '.labels[].name')
evidence=$(gh issue view "$number" --json comments -q '.comments[].body' |
	awk -v heading="$evidence_heading" 'index($0, heading) == 1 { found = 1; text = "" } found { text = text $0 "\n" } END { printf "%s", text }')

# The lines of the Done when section, up to the next heading.
done_when=$(awk '/^## Done when/ { inside = 1; next } /^## / { inside = 0 } inside' <<<"$body")
items=$(grep -cE '^- \[[ xX]\]' <<<"$done_when" || true)
unexplained=$(grep -E '^- \[ \]' <<<"$done_when" | grep -vF "$not_done_marker" || true)

failures=()

[[ $items -gt 0 ]] || failures+=("No Done when items in the issue body.")

[[ -z $unexplained ]] || failures+=("Unticked items with no \"$not_done_marker\" reason:"$'\n'"$unexplained")

if [[ -z $evidence ]]; then
	failures+=("No comment starting with \"$evidence_heading\".")
else
	rows=$(grep -cE '^\|' <<<"$evidence" || true)
	header_rows=2
	proven=$((rows > header_rows ? rows - header_rows : 0))
	[[ $proven -ge $items ]] || failures+=("The Evidence table has $proven rows for $items Done when items.")
fi

if grep -qE "$visual_labels" <<<"$labels" && ! grep -qF "$evidence_link" <<<"$evidence"; then
	failures+=("A UI issue needs at least one image or video from publish-evidence.sh in the Evidence comment.")
fi

if [[ ${#failures[@]} -eq 0 ]]; then
	echo "Issue #$number is ready: $items Done when items, all ticked or explained, with evidence."
	exit 0
fi

echo "Issue #$number is not ready:" >&2
printf -- '- %s\n' "${failures[@]}" >&2
exit 1
