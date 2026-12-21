#!/bin/sh
# Runs a scenario in a real Nvim TUI under a pseudo-terminal: `:restart` restores the
# session only when a UI is attached, so `nvim --headless` cannot exercise it.
# Usage, from the repo root: .claude/skills/verify/run.sh path/to/scenario.lua
set -eu
here=$(cd "$(dirname "$0")" && pwd)
scenario=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
NNP_VERIFY_LOG=${NNP_VERIFY_LOG:-/tmp/nnp-verify.log}
export NNP_VERIFY_LOG
: >"$NNP_VERIFY_LOG"
cmd="nvim --clean --cmd 'set rtp^=.' --cmd 'luafile $here/layout.lua' -c 'lua run_scenario([[$scenario]])'"
if script --version >/dev/null 2>&1; then # util-linux (Ubuntu)
    timeout 30 script -qec "$cmd" /dev/null </dev/null >/dev/null 2>&1 || true
else # BSD script (macOS)
    timeout 30 script -q /dev/null sh -c "$cmd" </dev/null >/dev/null 2>&1 || true
fi
cat "$NNP_VERIFY_LOG"
grep -q '^RESULT: PASS' "$NNP_VERIFY_LOG"
