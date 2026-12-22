--- diagnostics/ui/report_shortcut.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut (Linux)
--- DESCRIPTION:
--- Ctrl+Shift+R in one of the application's GTK windows opens « Signaler un bug »
--- (_shared/diagnostics/engine/report_shortcut.lua). The window itself receives
--- the key, so no other application's Ctrl+Shift+R is ever involved.
--- ==============================================================================

local M = {}

-- Gdk keyvals of "r" and "R": Shift and Caps Lock select either.
local KEYVALS = { [0x72] = true, [0x52] = true }

local _press = nil

--- Whether a GdkModifierType value holds one modifier. LGI gives a flag set as a
--- table keyed by name, or a number.
--- @param state any
--- @param name string Flag name.
--- @param bit number Its value, a power of two.
--- @return boolean
local function holds(state, name, bit)
	if type(state) == "number" then return state % (bit * 2) >= bit end
	return type(state) == "table" and state[name] ~= nil and state[name] ~= false
end

--- Handles a window's key press.
--- @param event table|userdata A GdkEventKey: keyval, state.
--- @return boolean handled True stops the event there.
function M.on_key_press(event)
	local keyval, state = event.keyval, event.state
	if not KEYVALS[keyval] or not holds(state, "SHIFT_MASK", 1) or not holds(state, "CONTROL_MASK", 4)
		or holds(state, "MOD1_MASK", 8) or holds(state, "SUPER_MASK", 0x4000000) then return false end
	if _press == nil then
		_press = require("diagnostics.engine.report_shortcut").new({
			now = require("core.logger.engine.monotonic").now_ms,
			repeat_ms = require("core.timing.engine.timings").ms("ui", "bug_report_shortcut_repeat_ms"),
			report = function() require("diagnostics.ui.healthcheck.report").report_bug() end,
		})
	end
	_press()
	return true
end

return M
