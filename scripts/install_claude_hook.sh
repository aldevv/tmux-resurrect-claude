#!/usr/bin/env bash
# One-time wiring of the SessionStart hook into Claude Code's settings.json.
# Idempotent, backs up the file, and refuses to write anything it can't parse.
# Pass --uninstall to remove the entry again.
set -euo pipefail

CURRENT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
HOOK_PATH="$CURRENT_DIR/session_registry_hook.sh"
SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"

die() {
	echo "$1" >&2
	exit 1
}

command -v jq >/dev/null 2>&1 || die "jq is required"
[[ -f $SETTINGS ]] || die "no settings.json at $SETTINGS (set CLAUDE_CONFIG_DIR if it lives elsewhere)"
jq -e . "$SETTINGS" >/dev/null 2>&1 || die "$SETTINGS is not valid JSON, refusing to touch it"

cp "$SETTINGS" "$SETTINGS.bak"

if [[ ${1:-} == --uninstall ]]; then
	jq --arg p "$HOOK_PATH" '
		(.hooks.SessionStart // []) |= map(
			.hooks |= map(select(.command != $p))
		) | (.hooks.SessionStart // []) |= map(select((.hooks | length) > 0))
	' "$SETTINGS" >"$SETTINGS.tmp"
	mv "$SETTINGS.tmp" "$SETTINGS"
	echo "removed the SessionStart hook from $SETTINGS (backup at $SETTINGS.bak)"
	exit 0
fi

if jq -e --arg p "$HOOK_PATH" '
	[.hooks.SessionStart // [] | .[].hooks // [] | .[].command] | index($p)
' "$SETTINGS" >/dev/null 2>&1; then
	echo "already installed in $SETTINGS"
	rm -f "$SETTINGS.bak"
	exit 0
fi

jq --arg p "$HOOK_PATH" '
	.hooks.SessionStart = ((.hooks.SessionStart // []) +
		[{hooks: [{type: "command", command: $p}]}])
' "$SETTINGS" >"$SETTINGS.tmp"
jq -e . "$SETTINGS.tmp" >/dev/null || die "generated invalid JSON, left $SETTINGS untouched"
mv "$SETTINGS.tmp" "$SETTINGS"

echo "installed the SessionStart hook in $SETTINGS (backup at $SETTINGS.bak)"
echo "existing claude panes register on their next start, /clear or compact."
