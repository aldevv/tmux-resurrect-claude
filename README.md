# tmux-resurrect-claude

[tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect) doesn't bring Claude
Code back. It only relaunches programs on its own whitelist (`vim`, `less`, `htop`, and
a handful more), so a restored `claude` pane comes back as a bare shell.

This plugin teaches it two things:

- restore `claude` panes at all
- restore **the conversation each pane was actually running**, not a fresh session

## Install

Requires tmux-resurrect. With [tpm](https://github.com/tmux-plugins/tpm), above your
`run '.../tpm'` line:

```tmux
set -g @plugin 'tmux-plugins/tmux-resurrect'
set -g @plugin 'aldevv/tmux-resurrect-claude'
```

Then `prefix + I`. That's enough to get `claude` panes relaunching.

To also restore each pane's own conversation, register the Claude Code hook once:

```sh
~/.config/tmux/plugins/tmux-resurrect-claude/scripts/install_claude_hook.sh
```

It adds a `SessionStart` entry to your `settings.json`, backs the file up first, and is
safe to re-run. `--uninstall` takes it back out. Panes that are already running register
themselves on their next start, `/clear` or compact.

## How it works

Resurrect's save file has no room for a session id, and a claude process doesn't expose
one (no env var, no open handle on its transcript). So the mapping is built from both
ends:

1. The `SessionStart` hook writes `$TMUX_PANE -> session id` into
   `~/.cache/tmux-resurrect-claude/`.
2. On save, the plugin's strategy reads the pane's `TMUX_PANE` out of
   `/proc/<pid>/environ`, looks up that file, and writes
   `claude --resume <id>` into the save file.
3. Restore replays that line as-is.

Your original flags are kept. A `--resume` or `--continue` already on the command line
is replaced rather than stacked, so repeated restores stay clean. The prompt the pane was
started with is dropped, so a restore doesn't send it again.

Headless `claude -p` runs started from inside a pane don't register, so they can't take
over the pane's entry.

## When it does nothing

It exits quietly, changing no resurrect settings, if any of these hold:

- tmux-resurrect isn't installed
- there's no `/proc` (the strategy reads command lines from it, so macOS is out)
- `claude` isn't on `PATH`, or `claude --version` fails

Without the `SessionStart` hook it still restores claude panes, just without the
conversation. A registry entry pointing at a deleted transcript, or one left behind by
an earlier tmux server, is ignored rather than trusted.

To see which of those applies:

```sh
~/.config/tmux/plugins/tmux-resurrect-claude/resurrect_claude.tmux --check
```

## What it sets

- `@resurrect-save-command-strategy` to `claude`. The strategy handles non-claude panes
  the same way resurrect's bundled `linux_procfs` does, reading direct children from
  `/proc`. That also avoids a bug in the default `ps` strategy, whose pid prefix match
  can save a grandchild's command line instead of the pane's own.
- appends a `claude` pattern to `@resurrect-processes`, keeping any entries you already
  have there.

## Tests

```sh
tests/test_save_strategy.sh
```

Runs from inside tmux, drives a throwaway pane, and covers the resume path plus every
fallback.
