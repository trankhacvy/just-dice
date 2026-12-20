#!/usr/bin/env bash
# Creates or updates the issue labels described in AGENTS.md. Safe to run again.
set -euo pipefail

repo="${1:-trankhacvy/just-dice}"

labels=(
	"Easy|0e8a16|Size: small and clear. One loop from plan to PR"
	"Medium|fbca04|Size: needs a design sketch. No stop for the owner"
	"Hard|d93f0b|Size: needs a plan the owner approves before the build"
	"Bug|d73a4a|Type: something is broken"
	"Feature|1d76db|Type: something new for the user"
	"Improvement|5319e7|Type: better code, docs, art, or tooling, same behavior"
	"Todo|c5def5|Status: ready to start"
	"In Progress|0052cc|Status: an agent or person is working on it"
	"In Review|6f42c1|Status: a PR is open"
	"Needs you|b60205|The agent waits for the owner"
	"Follow-up|bfdadc|Found while working on another issue"
	"area: program|0e8a16|The Solana program and its rules"
	"area: web|c2e0c6|Wallet and chain client"
	"area: game|fef2c0|Godot screens, HUD, and flow"
	"area: art|e99695|Art"
	"area: audio|f9d0c4|Music and sound"
	"area: workflow|d4c5f9|Docs, scripts, CI, agent workflow"
)

defaults=(accessibility bug documentation duplicate enhancement "good first issue" "help wanted" invalid question wontfix)

for name in "${defaults[@]}"; do
	gh label delete "$name" --repo "$repo" --yes 2>/dev/null || true
done

for entry in "${labels[@]}"; do
	IFS='|' read -r name color description <<<"$entry"
	gh label create "$name" --repo "$repo" --color "$color" --description "$description" --force
done
