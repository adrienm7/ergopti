--- diagnostics/ui/report_shortcut.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut (macOS)
--- DESCRIPTION:
--- Cmd+Shift+R while the application itself is in front opens « Signaler un bug »
--- (_shared/diagnostics/engine/report_shortcut.lua).
---
--- FEATURES & RATIONALE:
--- 1. The hotkey exists only while our application is in front. macOS delivers a
---    registered hotkey system-wide, so it is bound when our application is
---    activated and released when another one is: Safari and Chrome keep their
---    own Cmd+Shift+R.
--- 2. Bound anew on each activation, so its letter follows the keyboard layout.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "report_shortcut"
local CHORD = "Cmd+Shift+R"

local _watcher = nil
local _binding = nil

--- Releases the hotkey.
--- @return boolean released True when no hotkey remains.
local function release()
	if _binding == nil then return true end
	if require("platform.input.hotkey_registrar").unbind(_binding) ~= true then
		Logger.error(LOG, "%s could not be released.", CHORD)
		return false
	end
	_binding = nil
	return true
end

--- Starts following the application in front.
--- @param report function Opens the bug report.
--- @param ports table|nil Test seams { own_bundle, watch, frontmost, now, repeat_ms }.
--- @return boolean started
function M.start(report, ports)
	assert(_watcher == nil, "the bug report shortcut cannot start twice")
	ports = ports or {}
	local Front = require("hotstrings.adapters.front_application")
	local own = ports.own_bundle or Front.own_bundle_id()
	if type(own) ~= "string" or own == "" then
		Logger.error(LOG, "The application's own bundle identifier is unreadable; %s stays off.", CHORD)
		return false
	end
	local press = require("diagnostics.engine.report_shortcut").new({
		now = ports.now or function() return require("core.events.timer_scheduler").now_ns() / 1e6 end,
		repeat_ms = ports.repeat_ms or require("core.timing.engine.timings").ms("ui", "bug_report_shortcut_repeat_ms"),
		report = report,
	})
	local function follow(bundle)
		if bundle ~= own then return release() end
		if _binding ~= nil then return true end
		local refusal
		_binding, refusal = require("platform.input.hotkey_registrar").bind(CHORD, press,
			{ without_accessibility = true })
		if _binding == nil then Logger.warn(LOG, "%s is unavailable: %s.", CHORD, tostring(refusal)) end
		return _binding ~= nil
	end
	_watcher = (ports.watch or Front.watch)(follow)
	if _watcher == nil then
		Logger.error(LOG, "The application in front cannot be followed; %s stays off.", CHORD)
		return false
	end
	local read, bundle = (ports.frontmost or Front.frontmost_bundle_id)()
	if read then follow(bundle) end
	return true
end

--- Stops following and releases the hotkey. Called with the shutdown's watchers.
--- @return boolean stopped
function M.stop()
	if _watcher ~= nil then
		_watcher:stop()
		_watcher = nil
	end
	return release()
end

return M
