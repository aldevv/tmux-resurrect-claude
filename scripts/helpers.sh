#!/usr/bin/env bash
# Shared detection used by the tpm entrypoint and the save strategy.

REGISTRY_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-resurrect-claude"
CLAUDE_MATCH_PATTERN='"~^(/[^ ]*)?claude( |$)"'

# Prints the tmux-resurrect install dir, or nothing if it isn't installed.
resurrect_dir() {
	local base candidate
	for base in \
		"${TMUX_PLUGIN_MANAGER_PATH:-}" \
		"$HOME/.tmux/plugins" \
		"${XDG_CONFIG_HOME:-$HOME/.config}/tmux/plugins"; do
		[[ -n $base ]] || continue
		candidate="${base%/}/tmux-resurrect"
		if [[ -d $candidate/save_command_strategies ]]; then
			echo "$candidate"
			return 0
		fi
	done
	return 1
}

# The strategy rewrites command lines read out of /proc, so a system without it
# would break every pane, not just claude ones.
has_procfs() {
	[[ -d /proc/self ]]
}

# `claude` on PATH is not enough: a broken node install still leaves the wrapper
# behind, and resurrect would then save a resume line that fails on restore.
claude_works() {
	command -v claude >/dev/null 2>&1 && claude --version >/dev/null 2>&1
}
