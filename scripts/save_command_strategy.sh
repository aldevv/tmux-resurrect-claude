#!/usr/bin/env bash
# tmux-resurrect save-command strategy. $1 = pane pid.
# Prints the command line resurrect should replay when it restores this pane.
#
# For a claude pane it emits `claude --resume <that pane's session id>`, looked up in
# the registry written by scripts/session_registry_hook.sh. Every other pane, and any
# claude pane it can't identify, gets the plain command line instead, which matches
# resurrect's bundled linux_procfs strategy.
set -uo pipefail

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/helpers.sh"

pane_pid=${1:-}
[[ -n $pane_pid ]] || exit 0

# Direct children only. resurrect's default ps strategy prefix-matches the pid, so it
# picks up grandchildren and saves those instead (claude's MCP servers, for example).
child_pid=$(pgrep -P "$pane_pid" 2>/dev/null | head -1)
[[ -n $child_pid && -r /proc/$child_pid/cmdline ]] || exit 0

mapfile -d '' -t argv </proc/"$child_pid"/cmdline
((${#argv[@]})) || exit 0

# %q so spaces and quotes inside an argument survive the trip through the save file.
print_original() {
	printf '%q ' "${argv[@]}"
}

if [[ ${argv[0]##*/} != claude ]]; then
	print_original
	exit 0
fi

# Rebuilds a claude command line without the prompt the pane was started with: replayed
# on restore it arrives as a new message. With a session id ($1) it also swaps any
# resume/continue args for --resume <id>, so repeated restores don't stack them.
#
# A bare word belongs to the flag before it when that flag takes values, which is how
# claude itself parses it; any other bare word is the prompt.
print_rebuilt() {
	local session_id=${1:-} arg is_resume_value=0 values_left=0 is_variadic=0
	local single_value_flags=' --settings --model --fallback-model --permission-mode --session-id --system-prompt --system-prompt-file --append-system-prompt --append-system-prompt-file --output-format --input-format --agent --agents --name -n --setting-sources --debug-file --max-budget-usd --json-schema --effort --max-turns --permission-prompt-tool --worktree -w '
	local multi_value_flags=' --add-dir --allowedTools --allowed-tools --disallowedTools --disallowed-tools --tools --mcp-config --plugin-dir --betas --file '
	local -a rebuilt=("${argv[0]}")
	[[ -n $session_id ]] && rebuilt+=(--resume "$session_id")
	for arg in "${argv[@]:1}"; do
		if ((is_resume_value)); then
			is_resume_value=0
			if [[ $arg != -* ]]; then
				[[ -z $session_id ]] && rebuilt+=("$arg")
				continue
			fi
		fi
		if [[ $arg != -* ]]; then
			if ((values_left > 0)); then
				values_left=$((values_left - 1))
				rebuilt+=("$arg")
			elif ((is_variadic)); then
				rebuilt+=("$arg")
			fi
			continue
		fi
		values_left=0
		is_variadic=0
		case $arg in
		--resume | -r)
			is_resume_value=1
			[[ -z $session_id ]] && rebuilt+=("$arg")
			continue
			;;
		--resume=* | --continue | -c)
			[[ -z $session_id ]] && rebuilt+=("$arg")
			continue
			;;
		esac
		if [[ $single_value_flags == *" $arg "* ]]; then
			values_left=1
		elif [[ $multi_value_flags == *" $arg "* ]]; then
			is_variadic=1
		fi
		rebuilt+=("$arg")
	done
	printf '%q ' "${rebuilt[@]}"
}

tmux_pane=$(tr '\0' '\n' </proc/"$child_pid"/environ 2>/dev/null | sed -n 's/^TMUX_PANE=//p' | head -1)
registry="$REGISTRY_DIR/pane_${tmux_pane#%}"
if [[ -z $tmux_pane || ! -r $registry ]]; then
	print_rebuilt
	exit 0
fi

{
	read -r session_id
	read -r transcript
	read -r server_pid
} <"$registry" || true

current_server_pid=${TMUX#*,}
current_server_pid=${current_server_pid%%,*}

# A session resumed from another directory reports a transcript path under that
# directory's project folder, while its history stays in the original one.
if [[ -n ${session_id:-} && -n ${transcript:-} && ! -f $transcript ]]; then
	for candidate in "${transcript%/*/*}"/*/"$session_id.jsonl"; do
		[[ -f $candidate ]] && transcript=$candidate && break
	done
fi

# Pane ids are only unique within one tmux server, so an entry from an older server
# may point at someone else's conversation. The transcript check catches a session
# whose history has since been deleted.
if [[ -z ${session_id:-} || ${server_pid:-} != "$current_server_pid" || ! -f ${transcript:-} ]]; then
	print_rebuilt
	exit 0
fi

print_rebuilt "$session_id"
