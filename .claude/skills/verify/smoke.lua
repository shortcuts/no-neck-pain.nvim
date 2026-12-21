-- Toggle, resize and bad input, as a user would do them. Copy it and add the steps your change touches.
vim.o.columns = 200
require("no-neck-pain").setup({ width = 100 })
vim.cmd("edit Makefile")

vim.cmd("NoNeckPain")
vim.wait(100)
dump("on")
local wins = vim.api.nvim_tabpage_list_wins(0)
check(#wins == 3, "on: left, main and right windows")
check(vim.api.nvim_win_get_width(0) == 98, "on: main width is width - 2")

vim.cmd("NoNeckPainResize 60")
vim.wait(100)
dump("resize 60")
check(vim.api.nvim_win_get_width(0) == 58, "resize: main width follows")

vim.cmd("NoNeckPain")
vim.wait(100)
dump("off")
check(#vim.api.nvim_tabpage_list_wins(0) == 1, "off: only the main window is left")
check(#vim.fn.getbufinfo({ buflisted = 1 }) == 1, "off: no listed side buffer is left")

-- should fail: the plugin refuses the command and says why
local ok, err = pcall(vim.cmd, "NoNeckPainResize 60")
check(not ok and err:find("must be enabled") ~= nil, "resize while off is refused")
vim.v.errmsg = ""

finish()
