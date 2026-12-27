--- keyboard/engine/runtime/driver_signals.lua

--- ==============================================================================
--- MODULE: Driver Signals Nobody Hears
--- DESCRIPTION:
--- Removes from the generated Karabiner rules the keys that only tell the
--- driver something: the navigation layer's entry and exit, a tagged control,
--- a tap-hold's modifier marker.
---
--- FEATURES & RATIONALE:
--- 1. Why remove them: the keymap tap deletes these keys before an application
---    sees them. While the taps wait for the Accessibility permission nothing
---    does, and an application takes the unknown key for typing (it replaces a
---    selection) or opens its context menu.
--- 2. Outputs only: `from` holds the keys the user presses, which stay, but for
---    the events a chord sends once both its keys are up.
--- ==============================================================================

local M = {}

local TableUtil = require("core.text.engine.table_util")

--- Removes the signals from every list under a value.
--- @param value table A manipulator, or a part of one.
--- @param is_signal function fn(event) -> boolean
local function strip_value(value, is_signal)
	local options = type(value.from) == "table" and value.from.simultaneous_options
	if type(options) == "table" then strip_value(options, is_signal) end
	for key, nested in pairs(value) do
		if type(nested) == "table" and key ~= "from" then
			local before = #nested
			if before > 0 then
				local kept = {}
				for _, item in ipairs(nested) do
					if type(item) ~= "table" or not is_signal(item) then kept[#kept + 1] = item end
				end
				if #kept ~= before then
					-- An output that was only a signal is no output: an empty list
					-- would be encoded as an object.
					nested = #kept > 0 and kept or nil
					value[key] = nested
				end
			end
			if nested then strip_value(nested, is_signal) end
		end
	end
end

--- Removes the driver signals from every output of the final rules.
--- @param rules table Final rules, whose manipulators are replaced by copies.
--- @param is_signal function fn(event) -> boolean, over one entry of a `to` list.
function M.strip(rules, is_signal)
	for _, rule in ipairs(rules) do
		rule.manipulators = TableUtil.deep_copy_with_keys(rule.manipulators or {})
		strip_value(rule.manipulators, is_signal)
	end
end

return M
