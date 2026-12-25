--- onboarding/engine/accessibility_monitor.lua

--- ==============================================================================
--- MODULE: Accessibility Monitor
--- DESCRIPTION:
--- Follows the Accessibility permission for as long as the app runs, and opens
--- or closes the event tap gate with it: the boot never waits for the grant,
--- a grant given later starts the input owners without a restart, and a
--- permission removed while the app runs releases them at once.
---
--- FEATURES & RATIONALE:
--- 1. One state, one owner: the boot, the first grant and a later removal all
---    go through the gate (keyboard/adapters/event_tap_gate.lua).
--- 2. Polled: macOS tells an app nothing certain when its trust changes. One
---    read a second costs no more than the watchdogs of the taps, and bounds
---    how long a removed permission can leave a live tap holding the keys.
--- 3. The guided wait first: while it resets a stale entry a grant can still be
---    revoked by the running reset, so a grant counts only once `may_open`
---    allows it (onboarding/engine/accessibility_wait.lua).
--- 4. An unreadable state changes nothing, and is logged once.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "accessibility_monitor"

local _monitor = nil

--- Reads the permission once and moves the gate with it.
function M.check()
	local monitor = _monitor
	if monitor == nil then return end
	local opts, gate = monitor.opts, monitor.opts.gate
	local trusted, detail = opts.permission.is_trusted()
	if trusted == nil then
		if not monitor.unreadable then
			monitor.unreadable = true
			Logger.warn(LOG, "The Accessibility permission cannot be read: %s.", tostring(detail))
		end
		return
	end
	monitor.unreadable = false
	if trusted and gate.is_open() then
		gate.retry_refused()
	elseif trusted then
		if opts.may_open() ~= true then return end
		Logger.info(LOG, "Accessibility granted; starting what waited for it.")
		opts.before_open()
		gate.open("permission granted")
		opts.after_open()
	elseif gate.is_open() then
		gate.close("permission removed while running")
		opts.after_removal()
	end
end

--- Starts following the permission.
--- @param opts table {
---   permission = { is_trusted() -> boolean|nil, detail },
---   gate = event tap gate { is_open, open, close, retry_refused },
---   every = fn(seconds, fn) -> handle, committed,
---   poll_seconds = number, between two reads,
---   may_open = fn() -> boolean, false while a grant can still be revoked,
---   before_open = fn(), runs before the first tap starts,
---   after_open = fn(), runs once every waiting owner has started,
---   after_removal = fn(), runs once every tap is released }
--- @return boolean started
--- @return string|nil detail Exact refusal when started is false.
function M.start(opts)
	assert(type(opts) == "table", "accessibility_monitor.start: opts must be a table")
	for _, name in ipairs({ "every", "may_open", "before_open", "after_open", "after_removal" }) do
		assert(type(opts[name]) == "function", "accessibility_monitor.start: " .. name .. " must be a function")
	end
	for _, name in ipairs({ "is_open", "open", "close", "retry_refused" }) do
		assert(type(opts.gate) == "table" and type(opts.gate[name]) == "function",
			"accessibility_monitor.start: gate." .. name .. " must be a function")
	end
	assert(type(opts.permission) == "table" and type(opts.permission.is_trusted) == "function",
		"accessibility_monitor.start: permission.is_trusted must be a function")
	if _monitor ~= nil then return false, "the Accessibility permission is already followed" end
	local handle, committed = opts.every(opts.poll_seconds, M.check)
	if committed ~= true then return false, "the Accessibility poll timer did not arm" end
	_monitor = { opts = opts, handle = handle, unreadable = false }
	return true
end

--- Forgets the monitor (tests only).
function M._reset_for_test()
	_monitor = nil
end

return M
