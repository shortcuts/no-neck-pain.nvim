-- Helpers for the scenarios that `run.sh` drives. Output goes to a log file, because the TUI owns stdout.
local log = vim.env.NNP_VERIFY_LOG or "/tmp/nnp-verify.log"
local failed = false

function _G.say(msg)
    local f = assert(io.open(log, "a"))
    f:write(msg, "\n")
    f:close()
end

--- One line per window of the current tab: name, width, filetype. Side windows have ft=no-neck-pain.
function _G.dump(label)
    local rows = {}
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local b = vim.api.nvim_win_get_buf(w)
        rows[#rows + 1] = string.format(
            "%s(w=%d,ft=%s)",
            vim.fn.fnamemodify(vim.api.nvim_buf_get_name(b), ":t"),
            vim.api.nvim_win_get_width(w),
            vim.bo[b].filetype
        )
    end
    local s = _G.NoNeckPain and _G.NoNeckPain.state
    say(
        string.format(
            "[%s] cols=%d enabled=%s %s",
            label,
            vim.o.columns,
            tostring(s and s.enabled),
            table.concat(rows, " ")
        )
    )
end

function _G.check(ok, what)
    say((ok and "ok   " or "FAIL ") .. what)
    failed = failed or not ok
end

function _G.finish()
    if vim.v.errmsg ~= "" then
        check(false, "v:errmsg is empty, got: " .. vim.v.errmsg)
    end
    say("RESULT: " .. (failed and "FAIL" or "PASS"))
    vim.cmd("qa!")
end

--- Runs a scenario file; an error in it fails the run instead of leaving the TUI on a prompt.
function _G.run_scenario(path)
    local ok, err = pcall(dofile, path)
    if not ok then
        check(false, "scenario raised: " .. tostring(err))
        finish()
    end
end
