#!/usr/bin/env bash
# tpm entrypoint. Runs on every tmux start and on every tmux.conf reload, so every
# step here is idempotent. Stays completely inactive unless tmux-resurrect, /proc and
# a working claude are all present, leaving resurrect's own settings untouched.
#
# Run with --check to print why it is or isn't active.
set -uo pipefail

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/scripts/helpers.sh"

is_check_mode=0
[[ ${1:-} == --check ]] && is_check_mode=1

say() {
	((is_check_mode)) && echo "$1"
	return 0
}

inactive() {
	say "inactive: $1"
	exit 0
}

resurrect="$(resurrect_dir)" || inactive "tmux-resurrect is not installed (this plugin extends it)"
say "found tmux-resurrect at $resurrect"

has_procfs || inactive "no /proc on this system, the save strategy needs it"
claude_works || inactive "claude is not installed or 'claude --version' failed"
say "claude $(claude --version 2>/dev/null | head -1) detected"

# resurrect only accepts a bare strategy name, resolved inside its own directory, so
# the script has to be reachable from there.
strategy_link="$resurrect/save_command_strategies/claude.sh"
if [[ $(readlink -f "$strategy_link" 2>/dev/null) != "$(readlink -f "$CURRENT_DIR/scripts/save_command_strategy.sh")" ]]; then
	ln -sfn "$CURRENT_DIR/scripts/save_command_strategy.sh" "$strategy_link" || inactive "could not link the strategy into $resurrect"
fi
say "strategy linked: $strategy_link"

tmux set-option -g @resurrect-save-command-strategy 'claude'

# Append rather than replace: the user may already list their own processes here.
current_processes="$(tmux show-options -gqv @resurrect-processes)"
case "$current_processes" in
*'claude( |$)'*) ;;
'') tmux set-option -g @resurrect-processes "$CLAUDE_MATCH_PATTERN" ;;
*) tmux set-option -g @resurrect-processes "$current_processes $CLAUDE_MATCH_PATTERN" ;;
esac
say "@resurrect-processes: $(tmux show-options -gqv @resurrect-processes)"

if [[ -d $REGISTRY_DIR ]] && compgen -G "$REGISTRY_DIR/pane_*" >/dev/null; then
	say "active: panes will resume their own conversations"
else
	say "active, but no session registry yet: claude panes will restart fresh."
	say "run scripts/install_claude_hook.sh to restore each pane's own conversation."
fi
