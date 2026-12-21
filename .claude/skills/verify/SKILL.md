---
name: verify
description: Use to check a change to no-neck-pain.nvim before committing. Runs the repo gates, then drives the plugin in a real Nvim TUI and tries the changed behavior, including one case that must fail.
---

# Verify a change

Run every command from the repo root. The steps work on Ubuntu without a screen.

## 1. Set up a fresh clone

- **Clone into a directory named `no-neck-pain.nvim`.** `make documentation` names the help file after the directory, so another name writes `doc/<dir>.txt` and changes `doc/tags`.
- **Nvim 0.12 or later.** `:restart` and `v:startreason` need 0.12. Ubuntu's apt `neovim` is too old. Without root, unpack the release into `.ci/` (git-ignored):

  ```sh
  mkdir -p .ci && curl -sfL https://github.com/neovim/neovim/releases/download/v0.12.0/nvim-linux-x86_64.tar.gz | tar xzf - -C .ci
  export PATH="$PWD/.ci/nvim-linux-x86_64/bin:$PATH"
  ```

- **`make deps`** clones 16 plugins into `deps/` (about 1 min). `make test` needs all of them: `test_API` loads incline. The deps track upstream HEAD, so a new upstream commit can break a test that passed yesterday. When a test in `test_integrations` fails, run it on `main` too before you blame your change.
- **stylua**, for `make lint`. Without it, get the binary from the `JohnnyMorganz/StyLua` GitHub releases into `.ci/`.
- `script` (util-linux) and `timeout` (coreutils) come with Ubuntu.

## 2. Run the repo gates

```sh
make lint && make documentation && git status --short doc && make test
```

- `make test` takes about 3 min and stops at the first failing file. Iterate on one file with `make test-<name>`, for example `make test-regression_issues`.
- `make documentation` must leave `doc/` unchanged; CI fails on a diff.
- `make lint` rewrites files. CI runs `stylua --check`.

## 3. Drive the plugin like a user

`run.sh` starts Nvim with the plugin from this checkout in a TUI under a pseudo-terminal. It runs a Lua scenario, prints the log and exits non-zero unless the log ends with `RESULT: PASS`.

```sh
.claude/skills/verify/run.sh .claude/skills/verify/smoke.lua    # toggle, resize, refused command
.claude/skills/verify/run.sh .claude/skills/verify/restart.lua  # real :restart (#533)
```

Scenario helpers from `layout.lua`:

- `dump(label)` logs one line per window: `[on] cols=200 enabled=true (w=50,ft=no-neck-pain) Makefile(w=98,ft=make) (w=50,ft=no-neck-pain)`.
- `check(ok, what)` logs `ok` or `FAIL`. `finish()` also fails on a non-empty `v:errmsg`, then quits.

For each change:

1. Copy `smoke.lua` to a scratch path outside the repo. Replace the steps with the commands, events or config your change touches. Assert on what a user sees: window count, widths, `ft=no-neck-pain` sides, listed buffers.
2. Add one input that must fail: an invalid config, a command while the plugin is off, or the old buggy sequence. Check that the plugin refuses it or the bug no longer shows.
3. Revert your `lua/` change (`git stash` or `git checkout <base> -- lua/`), rerun, and see `RESULT: FAIL`. Restore it and see `RESULT: PASS`.
4. Paste the `run.sh` output for both runs in your report.

## Gotchas

- **The main window is `width - 2`.** Two separators take a column each, so `width = 100` gives a 98-column main window.
- **Set `vim.o.columns`.** The pty is 80 columns, narrower than the default `width = 100`, so the plugin opens no side window.
- **`nvim --headless` cannot test `:restart`.** With no UI attached, the restarted server skips the session restore. `run.sh` attaches a TUI for this reason.
- **`:restart` reruns the scenario** in the new server, before the session is restored. Branch on `vim.v.startreason` and check after a `vim.defer_fn` delay, as `restart.lua` does.
- **The TUI owns stdout.** Log through `say()`, never `print`.
- **A scenario that hangs** (a hit-enter prompt, a missed `finish()`) is killed after 30 s and reported as a failure.
- **The regression tests stub `event.restarted`** because `v:startreason` is read-only. Only `run.sh` exercises the real `:restart` path.
