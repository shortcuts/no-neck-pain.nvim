--- Event handling and skip logic for autocmds
---
--- Determines when to skip events and when the plugin should be enabled based on context.
---
---@module "no-neck-pain.util.event"

local log = require("no-neck-pain.util.log")
local api = require("no-neck-pain.util.api")
local state = require("no-neck-pain.state")
local helpers = require("no-neck-pain.util.helpers")

local event = {}

--- determines if a session file is currently being sourced: session files set
--- `g:SessionLoad` while they replay their window layout and unset it at the end.
--- Must be called synchronously from the autocmd callback, before any
--- `vim.schedule`/debounce, as the flag is gone by the time deferred work runs.
---
---@return boolean
---@private
function event.session_loading()
    return vim.g.SessionLoad ~= nil
end

--- determines if this server was started by `:restart`.
---
---@return boolean
---@private
function event.restarted()
    return vim.v.startreason == "restart"
end

--- skips the event if:
--- - the plugin is not enabled
--- - the current window is a relative window
--- - the event is triggered in a different tab
---
---@private
function event.skip()
    local plugin_state = _G.NoNeckPain.state
    if plugin_state == nil or not plugin_state.enabled then
        return true
    end

    if api.is_relative_window() then
        return true
    end

    if api.get_current_tab() ~= state.active_tab then
        log.debug(
            "event.skip",
            "current tab: %d, active tab: %d",
            api.get_current_tab(),
            state.active_tab
        )

        return true
    end

    return false
end

--- determines if we should skip the enabling of the plugin:
---  1. if a tab definition already exists in the state
---  2. if we are focusing a relative window
---  3. if we are focusing a side tree or a dashboard
---  4. if the active tab has been manually disabled
---
---@param scope string: internal identifier for logging purposes.
---@private
function event.skip_enable(scope)
    if state:is_active_tab_registered() then
        log.debug(scope, "skip: is_active_tab_registered")

        return true
    end

    if api.is_relative_window() then
        log.debug(scope, "skip: is_relative_window")

        return true
    end

    if state:is_active_tab_disabled() then
        if scope == "public_api_enable:TabEnter" then
            log.debug(scope, "skip: is_active_tab_disabled,public_api_enable:TabEnter")

            return true
        end

        log.debug(scope, "skip: is_active_tab_disabled,remove_active_tab_from_disabled")

        state:remove_active_tab_from_disabled()

        return false
    end

    local filetype = string.lower(vim.bo.filetype)

    if helpers.is_filetype_integration(filetype) then
        log.debug(scope, "skip: filetype is an integration")
        return true
    end

    return false
end

return event
