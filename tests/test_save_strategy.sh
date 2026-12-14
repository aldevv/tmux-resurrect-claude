#!/usr/bin/env bash
# Exercises save_command_strategy.sh against a real tmux pane running a real process
# whose argv[0] basename is "claude". Needs tmux, python3 and /proc.
#
# Run: tests/test_save_strategy.sh
set -uo pipefail

REPO="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
STRATEGY="$REPO/scripts/save_command_strategy.sh"
REGISTRY_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-resurrect-claude"
FAKE_DIR=$(mktemp -d)
SESSION_ID=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
failures=0

command -v tmux >/dev/null || {
	echo "SKIP: tmux not installed"
	exit 0
}
[[ -n ${TMUX:-} ]] || {
	echo "SKIP: run me from inside tmux"
	exit 0
}

cleanup() {
	[[ -n ${pane:-} ]] && tmux kill-pane -t "$pane" 2>/dev/null
	[[ -n ${pane:-} ]] && rm -f "$REGISTRY_DIR/pane_${pane#%}"
	rm -rf "$FAKE_DIR"
}
trap cleanup EXIT

cp "$(command -v python3)" "$FAKE_DIR/claude"
printf 'import time\ntime.sleep(300)\n' >"$FAKE_DIR/sleeper.py"

server_pid=${TMUX#*,}
server_pid=${server_pid%%,*}
transcript="$FAKE_DIR/transcript.jsonl"
: >"$transcript"

read -r pane_pid pane < <(tmux new-window -d -P -F '#{pane_pid} #{pane_id}')
mkdir -p "$REGISTRY_DIR"

write_registry() { # $1=session_id $2=transcript $3=server_pid
	printf '%s\n%s\n%s\n' "$1" "$2" "$3" >"$REGISTRY_DIR/pane_${pane#%}"
}

# $1=command to run in the pane, waits for it to be the pane's live child
run_in_pane() {
	tmux send-keys -t "$pane" C-c
	sleep 0.4
	printf 'exec %s <%s\n' "$1" "$FAKE_DIR/sleeper.py" >"$FAKE_DIR/run.sh"
	tmux send-keys -t "$pane" "bash $FAKE_DIR/run.sh" C-m
	sleep 1.5
}

# $1=test name, $2=expected output, $3=actual output
assert_eq() {
	if [[ $2 == "$3" ]]; then
		echo "ok   - $1"
	else
		echo "FAIL - $1"
		echo "       expected: $2"
		echo "       actual  : $3"
		failures=$((failures + 1))
	fi
}

claude_cmd="$FAKE_DIR/claude -"

write_registry "$SESSION_ID" "$transcript" "$server_pid"
run_in_pane "$claude_cmd --dangerously-skip-permissions"
assert_eq "resumes the pane's own session" \
	"$FAKE_DIR/claude --resume $SESSION_ID - --dangerously-skip-permissions " \
	"$(bash "$STRATEGY" "$pane_pid")"

run_in_pane "$claude_cmd --resume 11111111-2222-3333-4444-555555555555 --dangerously-skip-permissions"
assert_eq "replaces a stale --resume instead of stacking one" \
	"$FAKE_DIR/claude --resume $SESSION_ID - --dangerously-skip-permissions " \
	"$(bash "$STRATEGY" "$pane_pid")"

run_in_pane "$claude_cmd --continue"
assert_eq "replaces --continue" \
	"$FAKE_DIR/claude --resume $SESSION_ID - " \
	"$(bash "$STRATEGY" "$pane_pid")"

run_in_pane "$claude_cmd --settings '{\"a\":1}' --add-dir=/tmp --dangerously-skip-permissions 'do the task'"
assert_eq "drops the prompt the pane was started with" \
	"$FAKE_DIR/claude --resume $SESSION_ID - --settings \\{\\\"a\\\":1\\} --add-dir=/tmp --dangerously-skip-permissions " \
	"$(bash "$STRATEGY" "$pane_pid")"

run_in_pane "$claude_cmd --add-dir /a /b --model opus"
assert_eq "keeps the values of flags that take them" \
	"$FAKE_DIR/claude --resume $SESSION_ID - --add-dir /a /b --model opus " \
	"$(bash "$STRATEGY" "$pane_pid")"

run_in_pane "$claude_cmd --dangerously-skip-permissions"
original="$FAKE_DIR/claude - --dangerously-skip-permissions "

write_registry "$SESSION_ID" "$transcript" 999999
assert_eq "falls back when the registry is from another tmux server" \
	"$original" "$(bash "$STRATEGY" "$pane_pid")"

write_registry "$SESSION_ID" "$FAKE_DIR/deleted.jsonl" "$server_pid"
assert_eq "falls back when the transcript is gone" \
	"$original" "$(bash "$STRATEGY" "$pane_pid")"

rm -f "$REGISTRY_DIR/pane_${pane#%}"
assert_eq "falls back when the pane was never registered" \
	"$original" "$(bash "$STRATEGY" "$pane_pid")"

run_in_pane "$claude_cmd --resume 11111111-2222-3333-4444-555555555555 --dangerously-skip-permissions 'do the task'"
assert_eq "falls back without replaying the prompt" \
	"$FAKE_DIR/claude - --resume 11111111-2222-3333-4444-555555555555 --dangerously-skip-permissions " \
	"$(bash "$STRATEGY" "$pane_pid")"

mkdir -p "$FAKE_DIR/projects/orig"
: >"$FAKE_DIR/projects/orig/$SESSION_ID.jsonl"
write_registry "$SESSION_ID" "$FAKE_DIR/projects/other/$SESSION_ID.jsonl" "$server_pid"
run_in_pane "$claude_cmd --dangerously-skip-permissions"
assert_eq "finds the history of a session resumed from another directory" \
	"$FAKE_DIR/claude --resume $SESSION_ID - --dangerously-skip-permissions " \
	"$(bash "$STRATEGY" "$pane_pid")"

write_registry "$SESSION_ID" "$transcript" "$server_pid"
run_in_pane "sleep 300"
assert_eq "leaves a non-claude pane alone" \
	"sleep 300 " "$(bash "$STRATEGY" "$pane_pid")"

echo
if ((failures)); then
	echo "$failures test(s) failed"
	exit 1
fi
echo "all tests passed"
