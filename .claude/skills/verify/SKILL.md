---
name: verify
description: Use before committing a change, to run the checks that cover it and catch the usual mistakes.
---

# verify

Run the checks that cover the change, fastest first. Fix the first failure before you run the next check.

| Check | Command |
| --- | --- |
| Dependencies, once | `make deps` |
| Format (CI runs `stylua --check`) | `make lint` |
| Docs, must leave `doc/` unchanged | `make documentation && git status --short doc` |
| One test file | `make test-<name>` |
| All tests, about 3 min | `make test` |

## Watch for

- The deps track upstream HEAD. When `test_integrations` fails, run it on `main` before you blame the change.
- `make documentation` names the help file after the clone directory. Clone into `no-neck-pain.nvim`.
- The tests stub `:restart`. Try a restart change by hand in Nvim.

**Reply:** each command you ran and whether it passed.
