#!/usr/bin/env bash
# Exercises session_registry_hook.sh with a throwaway cache dir. Needs jq.
#
# Run: tests/test_registry_hook.sh
set -uo pipefail

REPO="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
HOOK="$REPO/scripts/session_registry_hook.sh"
CACHE=$(mktemp -d)
trap 'rm -rf "$CACHE"' EXIT
entry="$CACHE/tmux-resurrect-claude/pane_7"
failures=0

run_hook() { # $1=entrypoint (empty = unset) $2=session id
	local -a env_args=(XDG_CACHE_HOME="$CACHE" TMUX="/tmp/sock,4242,0" TMUX_PANE=%7)
	[[ -n $1 ]] && env_args+=(CLAUDE_CODE_ENTRYPOINT="$1")
	printf '{"session_id":"%s","transcript_path":"/t/%s.jsonl"}' "$2" "$2" |
		env -u CLAUDE_CODE_ENTRYPOINT "${env_args[@]}" bash "$HOOK"
}

assert_eq() { # $1=test name, $2=expected, $3=actual
	if [[ $2 == "$3" ]]; then
		echo "ok   - $1"
	else
		echo "FAIL - $1"
		echo "       expected: $2"
		echo "       actual  : $3"
		failures=$((failures + 1))
	fi
}

run_hook cli interactive-id
assert_eq "registers an interactive session" "interactive-id" "$(head -1 "$entry" 2>/dev/null)"

run_hook sdk-cli headless-id
assert_eq "a headless claude -p in the same pane keeps the interactive entry" \
	"interactive-id" "$(head -1 "$entry" 2>/dev/null)"

run_hook "" no-entrypoint-id
assert_eq "registers when the entrypoint is unknown" "no-entrypoint-id" "$(head -1 "$entry" 2>/dev/null)"

echo
if ((failures)); then
	echo "$failures test(s) failed"
	exit 1
fi
echo "all tests passed"
