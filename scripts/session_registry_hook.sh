#!/usr/bin/env bash
# Claude Code SessionStart hook. Records which claude session id is live in which tmux
# pane, so save_command_strategy.sh can resume that pane's own conversation.
#
# Prints nothing on purpose: SessionStart stdout is fed to Claude as context.
set -uo pipefail

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/helpers.sh"

[[ -n ${TMUX:-} && -n ${TMUX_PANE:-} ]] || exit 0

# A headless `claude -p` started from inside a pane inherits that pane's TMUX_PANE.
# Registering it would overwrite the interactive session's entry, and the next restore
# would reopen the headless run's conversation in that pane.
case ${CLAUDE_CODE_ENTRYPOINT:-cli} in
cli) ;;
*) exit 0 ;;
esac

input=$(cat)
session_id=$(jq -r '.session_id // ""' <<<"$input" 2>/dev/null)
transcript=$(jq -r '.transcript_path // ""' <<<"$input" 2>/dev/null)
[[ -n $session_id ]] || exit 0

# $TMUX is "<socket>,<server pid>,<session index>". The server pid is what lets the
# save strategy spot an entry left behind by a previous tmux server.
server_pid=${TMUX#*,}
server_pid=${server_pid%%,*}

mkdir -p "$REGISTRY_DIR"
printf '%s\n%s\n%s\n' "$session_id" "$transcript" "$server_pid" \
	>"$REGISTRY_DIR/pane_${TMUX_PANE#%}"
