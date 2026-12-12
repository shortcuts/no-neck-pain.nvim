local api = require("no-neck-pain.util.api")
local constants = require("no-neck-pain.util.constants")
local log = require("no-neck-pain.util.log")
local event = require("no-neck-pain.util.event")
local state = require("no-neck-pain.state")
local ui = require("no-neck-pain.ui")
local helpers = require("no-neck-pain.util.helpers")

local main = {}

local skip_entering_in_progress = false

-- Toggle the plugin by calling the `enable`/`disable` methods respectively.
--
---@param scope string: debug/trace identifier for logging (not execution scope) - used in debug output only
---@private
function main.toggle(scope)
    if state:is_active_tab_registered() then
        return main.disable(scope)
    end

    main.enable(scope)
end

--- Toggles the scratch_pad feature of the plugin.
---@private
function main.toggle_scratch_pad()
    if not state:is_active_tab_registered() then
        return
    end

    local current_state = state.tabs[state.active_tab].scratchpad_enabled

    -- save new state of the scratch_pad and update tabs
    state:set_scratch_pad(not current_state)

    -- map over both sides and let the init method either setup or cleanup the side buffers
    for _, side in pairs(constants.SIDES) do
        local id = state:get_side_id(side)
        if id ~= nil and vim.api.nvim_win_is_valid(id) then
            vim.api.nvim_set_current_win(id)
            ui.init_scratch_pad(side, id, current_state)
        end
    end

    -- restore focus
    local prev_win = state:get_previously_focused_win()
    if prev_win ~= nil and vim.api.nvim_win_is_valid(prev_win) then
        vim.api.nvim_set_current_win(prev_win)
    end

    state:save()
end

--- Toggles the config `${side}.enabled` and re-inits the plugin.
---
---@param scope string: debug/trace identifier for logging (not execution scope) - used in debug output only
---@param side "left" | "right": the side to toggle.
---@private
function main.toggle_side(scope, side)
    if not state:is_active_tab_registered() then
        log.debug(scope, "skipped because the current tab is not registered")

        return state:save()
    end

    _G.NoNeckPain.config = vim.tbl_deep_extend("keep", {
        buffers = {
            [side] = {
                enabled = not _G.NoNeckPain.config.buffers[side].enabled,
            },
        },
    }, _G.NoNeckPain.config)

    if not _G.NoNeckPain.config.buffers[side].enabled then
        ui.close_win(scope, state:get_side_id(side), side)
        state:set_side_id(nil, side)
    end

    if not (state:is_side_valid("left") or state:is_side_valid("right")) then
        _G.NoNeckPain.config = vim.tbl_deep_extend(
            "keep",
            { buffers = { left = { enabled = true }, right = { enabled = true } } },
            _G.NoNeckPain.config
        )

        return main.disable(scope)
    end

    state:scan_layout(scope)

    main.init(scope)
end

--- Creates side buffers and set the tab state, focuses the `curr` window if required.
---@param scope string: debug/trace identifier for logging (not execution scope) - used in debug output only
---@private
function main.init(scope)
    if not state:is_active_tab_registered() then
        error("called the internal `init` method on a `nil` tab.")
    end

    log.debug(
        scope,
        "init called on tab %d for current window %d",
        state.active_tab,
        state:get_side_id("curr")
    )
    -- scope is a debug identifier (e.g., "VimEnter", "WinEnter:1001") passed through for tracing, not execution control

    if state:consume_redraw() then
        ui.move_sides(string.format("%s:consume_redraw", scope))
    end

    local left_before = state:get_side_id("left")
    local right_before = state:get_side_id("right")

    ui.create_side_buffers()

    local left_after = state:get_side_id("left")
    local right_after = state:get_side_id("right")

    local new_left = left_before == nil and left_after ~= nil
    local new_right = right_before == nil and right_after ~= nil

    local action = state:determine_layout_action({
        single_new_side = new_left ~= new_right,
        side_count = (left_after ~= nil and 1 or 0) + (right_after ~= nil and 1 or 0),
        post_count = api.count_layout_wins(state.active_tab),
    })

    if action == "reposition" then
        ui.move_sides(string.format("%s:reposition_new_sides", scope))
    end

    if
        (state:is_side_focused("left") or state:is_side_focused("right"))
        and state:get_previously_focused_win() ~= vim.api.nvim_get_current_win()
    then
        log.debug(
            scope,
            "rerouting focus of %d to %s",
            vim.api.nvim_get_current_win(),
            state:get_previously_focused_win()
        )

        local curr_id = state:get_side_id("curr")
        if curr_id and vim.api.nvim_win_is_valid(curr_id) then
            vim.api.nvim_set_current_win(curr_id)
        end

        if
            vim.api.nvim_win_is_valid(state:get_previously_focused_win())
            and state.active_tab
                == vim.api.nvim_win_get_tabpage(state:get_previously_focused_win())
        then
            vim.api.nvim_set_current_win(state:get_previously_focused_win())
        end
    end

    -- ui.create_side_buffers() may have created/closed side windows without
    -- firing WinEnter/WinClosed (noautocmd), resync the persisted window count
    -- so the next user-triggered event compares against the right baseline.
    state:set_window_count(api.count_layout_wins(state.active_tab))

    state:save()
end

--- Autocmd handler: skips entering NNP side buffers and reroutes focus.
--- Registered for VimEnter/WinEnter events.
---@param p table: autocmd callback params.
---@private
function main._on_skip_entering(p)
    if skip_entering_in_progress then
        return
    end

    p.event = string.format("%s:skip_entering", p.event)
    if not state:is_active_tab_registered() then
        return log.debug(p.event, "skip")
    end

    if not _G.NoNeckPain.config.autocmds.skipEnteringNoNeckPainBuffer then
        state:set_previously_focused_win(vim.api.nvim_get_current_win())
        return
    end

    if state:get_scratch_pad() then
        return log.debug(p.event, "skip because scratchpad is enabled")
    end

    local current_side = vim.api.nvim_get_current_win()
    local other_side
    local left_id = state:get_side_id("left")
    local right_id = state:get_side_id("right")

    if current_side == left_id then
        other_side = right_id
    elseif current_side == right_id then
        other_side = left_id
    else
        state:set_previously_focused_win(vim.api.nvim_get_current_win())
        return
    end

    -- we need to know if the user navigates from ltr or rtl
    -- so we keep track of the encounter of prev,curr to determine
    -- the next valid window to focus

    local wins = vim.api.nvim_tabpage_list_wins(0)
    local idx

    for i = 1, #wins do
        if wins[i] and api.is_side_id(current_side, wins[i]) then
            idx = api.find_next_side_idx(
                i - 1,
                -1,
                wins,
                current_side,
                other_side,
                state:get_previously_focused_win()
            )
            break
        elseif wins[i] and api.is_side_id(state:get_previously_focused_win(), wins[i]) then
            idx = api.find_next_side_idx(
                i + 1,
                1,
                wins,
                current_side,
                other_side,
                state:get_previously_focused_win()
            )
            break
        end
    end

    local new_focus = wins[idx] or state:get_previously_focused_win()

    if not vim.api.nvim_win_is_valid(new_focus) then
        return log.debug(p.event, "aborting reroute, %d is not a valid window", new_focus)
    end

    skip_entering_in_progress = true
    vim.api.nvim_set_current_win(new_focus)
    skip_entering_in_progress = false

    state:set_previously_focused_win(new_focus)

    return log.debug(p.event, "rerouted focus of %d to %d", current_side, new_focus)
end

--- Autocmd handler: reacts to WinEnter/WinClosed events to keep layout in sync.
---@param p table: autocmd callback params.
---@private
function main._on_win_change(p)
    -- a session restore closes and recreates every window; let `SessionLoadPost`
    -- rebuild the layout once instead of reacting to each intermediate step
    if event.session_loading() then
        return
    end

    local s = string.format("%s:%d", p.event, vim.api.nvim_get_current_win())
    vim.schedule(function()
        -- Update active tab first (TabEnter debounce might not have run yet)
        state:set_active_tab(api.get_current_tab())

        if not state:is_active_tab_registered() or event.skip() then
            return
        end

        -- Use the window count observed at the end of the previous event, not one
        -- recomputed within this same call (which would always equal post_win_count
        -- since no window can appear/disappear between the two), so a real count
        -- change (e.g. a fresh :vsplit) is actually detected.
        local live_win_count = api.count_layout_wins(state.active_tab)
        local pre_win_count = state:get_window_count() or live_win_count

        local old_integration_ids = {}
        for name, opts in pairs(state:get_integrations()) do
            if opts.id ~= nil then
                old_integration_ids[name] = opts.id
            end
        end

        local init = state:scan_layout(s)

        local new_integration_found = false
        for name, opts in pairs(state:get_integrations()) do
            if _G.NoNeckPain.config.debug then
                log.debug(
                    s,
                    "post-scan integration '%s': id=%s, old_id=%s",
                    name,
                    tostring(opts.id),
                    tostring(old_integration_ids[name])
                )
            end
            if opts.id ~= nil and not old_integration_ids[name] then
                new_integration_found = true
                break
            end
        end

        -- Validate that stored window IDs are still valid after layout change
        local valid_wins = vim.api.nvim_tabpage_list_wins(state.active_tab)
        local post_win_count = api.count_layout_wins(state.active_tab)
        local valid_win_set = {}
        for _, win_id in ipairs(valid_wins) do
            valid_win_set[win_id] = true
        end

        local left_cleared, right_cleared = state:validate_sides(s, valid_win_set)

        state:set_window_count(post_win_count)

        -- Early exit if no changes and active window is a side buffer
        if
            not state.tabs[state.active_tab].redraw
            and (state:is_side_focused("left") or state:is_side_focused("right") or state:is_side_focused(
                "curr"
            ))
            and not init
            and pre_win_count == post_win_count
        then
            return
        end

        -- Determine action based on layout state
        local action = state:determine_layout_action({
            event_name = p.event,
            columns_changed = init,
            new_integration_found = new_integration_found,
            pre_count = pre_win_count,
            post_count = post_win_count,
            left_cleared = left_cleared,
            right_cleared = right_cleared,
        })

        log.debug(
            s,
            "action=%s, new_integration_found=%s, init=%s, pre=%d, post=%d",
            tostring(action),
            tostring(new_integration_found),
            tostring(init),
            pre_win_count,
            post_win_count
        )

        if action == "disable" then
            log.debug(s, "a side window was closed, disabling plugin")
            api.debounce(s, function()
                main.disable(s)
            end)
        elseif action == "init" then
            local current_win = vim.api.nvim_get_current_win()
            if
                not api.is_relative_window(current_win)
                and not state:is_side_focused("left")
                and not state:is_side_focused("right")
            then
                state:set_previously_focused_win(current_win)
            end
            api.debounce(s, main.init)
        elseif action == "redraw" then
            -- `ui.create_side_buffers` clears the flag itself, through the
            -- guarded accessor: the tab can be gone once the timer fires.
            api.debounce(s, ui.create_side_buffers)
        end
    end)
end

--- Closes the empty edge windows that `:restart` restores in place of the side windows.
---
---@return boolean: whether a side window has been closed.
---@private
function main.close_stale_sides()
    local closed = false
    local wins = vim.tbl_filter(function(win)
        return not api.is_relative_window(win)
    end, vim.api.nvim_tabpage_list_wins(vim.api.nvim_get_current_tabpage()))

    if #wins < 2 then
        return closed
    end

    local function col(win)
        return vim.api.nvim_win_get_position(win)[2]
    end

    table.sort(wins, function(a, b)
        return col(a) < col(b)
    end)

    for _, win in ipairs({ wins[1], wins[#wins] }) do
        local buf = vim.api.nvim_win_get_buf(win)
        local is_empty = vim.api.nvim_buf_get_name(buf) == ""
            and vim.bo[buf].buftype == ""
            and not vim.bo[buf].modified
            and vim.api.nvim_buf_line_count(buf) == 1
            and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""

        if is_empty and #vim.api.nvim_tabpage_list_wins(vim.api.nvim_get_current_tabpage()) > 1 then
            log.debug("SessionLoadPost", "closing stale side window %d", win)
            closed = pcall(vim.api.nvim_win_close, win, true) or closed
            -- closing the window keeps its listed buffer, a stray `[No Name]` in buffer lists
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end
    end

    return closed
end

--- Enables the plugin again on a layout restored by `:restart` that holds stale side windows.
---
---@param scope string: caller of the method.
---@return boolean: whether stale side windows were found and the plugin enabled again.
---@private
function main.restore_after_restart(scope)
    state:set_active_tab(api.get_current_tab())

    if not main.close_stale_sides() then
        return false
    end

    main.enable(scope)

    return true
end

--- On `:quit` of the last ordinary window, closes the side windows before Neovim decides whether
--- it closes the window or exits, so `:quit` exits Neovim like it would without the plugin.
---
--- Otherwise, the window closes first and the plugin calls `:quitall!` afterwards, so the
--- `VimLeavePre` autocmds, e.g., session managers, run on a layout with only the side windows left.
---
---@param p table: QuitPre autocmd callback params.
---@return boolean: whether the side windows have been closed.
---@private
function main._close_sides_before_quit(p)
    -- Do not close if multiple tabs exist.
    if #vim.api.nvim_list_tabpages() > 1 or not state:is_active_tab_registered() then
        return false
    end

    -- Do not close if current window has NOT the quitting buf.
    local curr = vim.api.nvim_get_current_win()
    if p.buf ~= vim.api.nvim_win_get_buf(curr) then
        return false
    end

    local wins = vim.tbl_filter(function(win)
        return win ~= state:get_side_id("left")
            and win ~= state:get_side_id("right")
            and not api.is_relative_window(win)
    end, vim.api.nvim_tabpage_list_wins(state.active_tab))

    -- Do not close if other windows exist.
    if #wins ~= 1 or wins[1] ~= curr then
        return false
    end

    -- Do not close if there are unsaved changes.
    -- Unsaved changes abort the quit, the deferred handler reports them and restores the layout.
    for _, modified in pairs(api.get_opened_buffers()) do
        if modified then
            return false
        end
    end

    log.debug(p.event, "quitting the last window %d, closing sides first", curr)

    main.disable(p.event)

    -- `:quit` can still be aborted, e.g., with more files to edit (E173), restore the sides then.
    vim.schedule(function()
        if vim.v.exiting ~= vim.NIL or not vim.api.nvim_win_is_valid(curr) then
            return
        end
        main.enable(string.format("%s:aborted", p.event))
    end)

    return true
end

--- Autocmd handler: reacts to QuitPre/BufDelete to maintain layout or disable.
---@param p table: autocmd callback params.
---@private
function main._on_buf_delete(p)
    if event.session_loading() then
        return
    end

    -- If we are quitting the last window, shut down the panels.
    if p.event == "QuitPre" then
        if main._close_sides_before_quit(p) then
            return
        end
    end

    -- checked before scheduling: once the window is closed, focus can land on a
    -- focusable float (e.g. nvim-notify) and the event would be ignored (#521)
    local from_float = api.is_relative_window()

    vim.schedule(function()
        local s = string.format("%s:%d", p.event, vim.api.nvim_get_current_win())
        if not state:is_active_tab_registered() or from_float then
            return
        end

        local curr_id = state:get_side_id("curr")

        if p.event == "BufDelete" and curr_id and vim.api.nvim_win_is_valid(curr_id) then
            return
        end

        local refresh = state:scan_layout(s)

        curr_id = state:get_side_id("curr")
        if not curr_id or not vim.api.nvim_win_is_valid(curr_id) then
            if p.event == "BufDelete" and _G.NoNeckPain.config.fallbackOnBufferDelete then
                local win = vim.api.nvim_get_current_win()

                log.debug(s, "`curr` has been deleted, resetting state, now focusing %d", win)

                local opened_buffers = api.get_opened_buffers()

                -- if we are currently on a side window, splitting here would leak
                -- side window options to the newly opened window, which would override
                -- the user's default window options, so we reset them to their initial value
                if
                    api.is_side_id(state:get_side_id("left"), win)
                    or api.is_side_id(state:get_side_id("right"), win)
                    or api.is_relative_window(win)
                then
                    vim.cmd("rightbelow vertical split")

                    local new_win = vim.api.nvim_get_current_win()

                    if not vim.api.nvim_win_is_valid(new_win) then
                        return log.debug(s, "split failed to create a new window, aborting")
                    end

                    log.debug(
                        s,
                        "currently on a side %d, new win is %d, resetting window options",
                        win,
                        new_win
                    )

                    for opt, val in pairs(state.initial_window_opts) do
                        vim.api.nvim_set_option_value(opt, val, { win = new_win, scope = "local" })
                    end
                end

                if vim.tbl_count(opened_buffers) > 0 then
                    local bufname, _ = next(opened_buffers)
                    if bufname and vim.startswith(bufname, "NoNamePain") then
                        bufname = string.sub(bufname, 11)
                    end

                    vim.cmd("buffer " .. bufname)
                    log.debug(s, "fallback to %s", bufname)
                end

                main.disable(string.format("%s:reset", s))
                main.enable(string.format("%s:reset", s))

                return
            end

            local wins = state:get_unregistered_wins(s)
            if #wins == 0 then
                log.debug(s, "no active windows found")

                return main.disable(s)
            end

            state:set_side_id(wins[1], "curr")

            log.debug(s, "re-routing to %d", wins[1])

            return main.init(s)
        end

        if
            p.event == "QuitPre"
            and (not state:is_side_valid("left") or not state:is_side_valid("right"))
            and p.file ~= ""
        then
            log.debug(s, "closed a vsplit when no side buffers were present")

            return main.init(s)
        end

        if
            (state:is_side_enabled("left") and not state:is_side_valid("left"))
            or (state:is_side_enabled("right") and not state:is_side_valid("right"))
        then
            log.debug(s, "one of the NNP side has been closed")

            return main.disable(s)
        end

        if refresh then
            return main.init(s)
        end
    end)
end

--- Initializes the plugin, sets event listeners and internal state.
---
---@param scope string: debug/trace identifier for logging (not execution scope) - used in debug output only
---@private
function main.enable(scope)
    state:set_active_tab(api.get_current_tab())

    if event.skip_enable(scope) then
        return
    end

    local callbacks = _G.NoNeckPain.config.callbacks
    if callbacks.preEnable ~= nil then
        callbacks.preEnable(state)
    end

    log.debug(scope, "calling enable for tab %d", state.active_tab)

    state:set_enabled()
    state:set_tab(state.active_tab)

    -- Capture initial window options from the current normal window
    -- This must be done before creating side buffers to capture user's configured options
    state:capture_initial_window_opts()

    local augroup_name = api.get_augroup_name(state.active_tab)
    vim.api.nvim_create_augroup(augroup_name, { clear = true })

    state:set_side_id(vim.api.nvim_get_current_win(), "curr")
    state:set_previously_focused_win(vim.api.nvim_get_current_win())
    state:scan_layout(scope)

    vim.api.nvim_create_autocmd({ "VimEnter", "WinEnter" }, {
        callback = main._on_skip_entering,
        group = augroup_name,
        desc = "Keeps track of the last focused win, and re-route if necessary",
    })

    main.init(scope)
    state:scan_layout(scope)

    vim.api.nvim_create_autocmd({ "VimResized" }, {
        callback = function(p)
            vim.schedule(function()
                state:set_active_tab(api.get_current_tab())
                if
                    _G.NoNeckPain.state == nil
                    or not _G.NoNeckPain.state.enabled
                    or not state:is_active_tab_registered()
                then
                    return
                end

                main.init(p.event)
                state:mark_tabs_for_resizing(p.event)
            end)
        end,
        group = augroup_name,
        desc = "Resizes side windows after terminal has been resized, closes them if not enough space left.",
    })

    vim.api.nvim_create_autocmd({ "TabEnter" }, {
        callback = function(p)
            api.debounce(p.event, function()
                state:set_active_tab(api.get_current_tab())

                log.debug(p.event, "tab %d entered", state.active_tab)

                local resize_event = state:consume_resize()
                if resize_event then
                    main.init(resize_event)
                    log.debug(resize_event, "tab %d resized", state.active_tab)
                end

                state:refresh_tabs(p.event)
            end)
        end,
        group = augroup_name,
        desc = "Keeps track of the currently active tab and the tab state",
    })

    vim.api.nvim_create_autocmd({ "WinEnter", "WinClosed" }, {
        callback = main._on_win_change,
        group = augroup_name,
        desc = "Keeps track of the state after entering new windows",
    })

    vim.api.nvim_create_autocmd({ "QuitPre", "BufDelete" }, {
        callback = main._on_buf_delete,
        group = augroup_name,
        desc = "keeps track of the state after closing windows and deleting buffers",
    })

    state:save()

    if callbacks.postEnable ~= nil then
        callbacks.postEnable(state)
    end
end

--- Disables the plugin for the given tab, clear highlight groups and autocmds, closes side buffers and resets the internal state.
---@param scope string: debug/trace identifier for logging (not execution scope) - used in debug output only
---@private
function main.disable(scope)
    local callbacks = _G.NoNeckPain.config.callbacks
    if callbacks.preDisable ~= nil then
        callbacks.preDisable(state)
    end

    local active_tab = state.active_tab

    log.debug(scope, "calling disable for tab %d", active_tab)

    local wins = vim.tbl_filter(function(win)
        return win ~= state:get_side_id("left")
            and win ~= state:get_side_id("right")
            and not api.is_relative_window(win)
    end, vim.api.nvim_tabpage_list_wins(active_tab))

    if #vim.api.nvim_list_tabpages() == 1 and #wins == 0 then
        for name, modified in pairs(api.get_opened_buffers()) do
            if modified then
                if vim.startswith(name, "NoNamePain") then
                    name = string.sub(name, 11)
                end

                vim.schedule(function()
                    log.notify(
                        scope,
                        vim.log.levels.ERROR,
                        true,
                        "unable to quit nvim because one or more buffer has modified files, please save or discard changes"
                    )
                    vim.cmd("rightbelow vertical split")
                    vim.cmd("buffer " .. name)
                    -- the split lands next to whichever side got focus, not between them (#515)
                    ui.move_sides(scope)
                    main.init(scope)
                end)
                return
            end
        end

        helpers.safe_delete_augroup(api.get_augroup_name(active_tab))
        helpers.safe_delete_augroup("NoNeckPainVimEnterAutocmd")

        return vim.cmd("quitall!")
    end

    helpers.safe_delete_augroup(api.get_augroup_name(active_tab))

    local sides = { left = state:get_side_id("left"), right = state:get_side_id("right") }
    local curr_id = state:get_side_id("curr")

    if state:refresh_tabs(scope, active_tab) == 0 then
        helpers.safe_delete_augroup("NoNeckPainVimEnterAutocmd")

        log.debug(scope, "no more active tabs left, reinitializing state")
    end

    for side, id in pairs(sides) do
        if vim.api.nvim_win_is_valid(id) then
            -- Safe to use self.namespaces here even after the state:init() inside refresh_tabs above
            -- because init() only resets self.tabs and self.active_tab, not self.namespaces
            state:remove_namespace(vim.api.nvim_win_get_buf(id), side)
            ui.close_win(scope, id, side)
        end
    end

    -- shutdowns gracefully by focusing the stored `curr` buffer
    if curr_id ~= nil and vim.api.nvim_win_is_valid(curr_id) then
        vim.api.nvim_set_current_win(curr_id)

        if _G.NoNeckPain.config.killAllBuffersOnDisable then
            vim.cmd("only")
        end
    end

    state:set_tab_disabled(active_tab)

    state:save()

    if callbacks.postDisable ~= nil then
        callbacks.postDisable(state)
    end
end

return main
