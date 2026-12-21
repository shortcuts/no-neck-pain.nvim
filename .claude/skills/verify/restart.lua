-- `:restart` with the plugin on: the restored layout keeps the plugin on, and turning it off
-- leaves no empty split or listed `[No Name]` buffer (#533). The restarted server runs this file again.
vim.o.columns = 200
require("no-neck-pain").setup({ width = 60 })

if vim.v.startreason ~= "restart" then
    vim.cmd("edit Makefile")
    vim.cmd("NoNeckPain")
    vim.wait(100)
    dump("before restart")
    vim.cmd("restart")
    return
end

-- the session is restored after this file runs
vim.defer_fn(function()
    dump("after restart")
    check(vim.tbl_get(_G, "NoNeckPain", "state", "enabled") == true, "restart: plugin is on")
    local sides = vim.tbl_filter(function(w)
        return vim.bo[vim.api.nvim_win_get_buf(w)].filetype == "no-neck-pain"
    end, vim.api.nvim_tabpage_list_wins(0))
    check(
        #vim.api.nvim_tabpage_list_wins(0) == 3 and #sides == 2,
        "restart: the side windows are the plugin's"
    )

    vim.cmd("NoNeckPain")
    vim.wait(100)
    dump("off")
    check(#vim.api.nvim_tabpage_list_wins(0) == 1, "off: only the main window is left")
    local noname = vim.tbl_filter(function(b)
        return vim.bo[b].buflisted and vim.api.nvim_buf_get_name(b) == ""
    end, vim.api.nvim_list_bufs())
    check(#noname == 0, "off: no listed [No Name] buffer")
    finish()
end, 1000)
