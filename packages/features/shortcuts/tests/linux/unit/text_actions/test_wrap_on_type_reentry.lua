--- tests/unit/shortcuts/text_actions/test_wrap_on_type_reentry.lua

--- ==============================================================================
--- MODULE: Wrap-On-Type Reentry (Linux)
--- DESCRIPTION:
--- Reading the context may let other input events in. The event that asked is
--- then over, however many events came and whatever their kind: each of them
--- moves the owner forward, and none brings an earlier one back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Wrap = require("shortcuts.engine.wrap_on_type")
local EvdevCodes = require("platform.input.evdev_codes")

local SHIFT_LEFT = { mods = { shift = true } }
for code, name in pairs(EvdevCodes.CONTROL_NAME_OF) do
	if name == "left" then SHIFT_LEFT.code = code end
end

--- The events that take the ownership, by name.
local EVENTS = {
	["end"] = function(wrap) wrap.end_selection_window() end,
	pointer = function(wrap) wrap.on_pointer_down() end,
	key = function(wrap) wrap.on_key(SHIFT_LEFT) end,
}

--- Plays an event whose context read lets two others in, and counts the reads of
--- the selection. The nested events see no active wrap, so that only an outer
--- event taken for the current one reads anything.
local function reads_after(outer, first, second)
	local wrap, nested, active, reads = nil, false, true, 0
	wrap = Wrap.new({
		is_active = function() return active end,
		get_pair = function() return nil end,
		read_primary = function() reads = reads + 1; return true, "text" end,
		type_text = function() return true end,
		context_epoch = function()
			if not nested then
				nested, active = true, false
				for _, name in ipairs({ first, second }) do if name then EVENTS[name](wrap) end end
				active = true
			end
			return 1
		end,
	})
	EVENTS[outer](wrap)
	return reads, wrap.selection_window_open()
end

helpers.describe("wrap on type, events within an event (Linux)", function()
	helpers.it("drops the outer event whatever came during its context read (wrap-owner-never-returns)", function()
		for _, outer in ipairs({ "pointer", "key" }) do
			for first in pairs(EVENTS) do
				for second in pairs(EVENTS) do
					local label = outer .. " > " .. first .. ", " .. second
					local reads, open = reads_after(outer, first, second)
					helpers.assert_eq(reads, 0, label)
					helpers.assert_eq(open, false, label)
				end
			end
		end
	end)

	helpers.it("opens the window when nothing came", function()
		for _, outer in ipairs({ "pointer", "key" }) do
			local reads, open = reads_after(outer)
			helpers.assert_eq(reads, 1, outer)
			helpers.assert_eq(open, true, outer)
		end
	end)
end)
