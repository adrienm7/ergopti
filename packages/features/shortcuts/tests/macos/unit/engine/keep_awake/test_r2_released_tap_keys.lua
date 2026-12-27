--- tests/unit/shortcuts/engine/keep_awake/test_r2_released_tap_keys.lua

--- ==============================================================================
--- MODULE: Released Tap Keys Tests (macOS)
--- DESCRIPTION:
--- A deleted tap-key owner lets go of the callbacks it was bound with. The
--- bindings are rebuilt on every pause and resume, so a kept callback would
--- accumulate one dead layer per cycle.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

--- Binds and deletes one owner, keeping only weak references to its callbacks.
local function bind_and_delete(desk)
	local answers = { admitted = true }
	local admission = function() return answers.admitted end
	local decide = function() return answers.action end
	local owner = desk.system.bind_tap_keys(admission, decide)
	helpers.assert_eq(owner:delete(), true)
	return setmetatable({ admission = admission, decide = decide }, { __mode = "v" })
end

helpers.describe("a deleted number-row tap owner", function()
	helpers.it("releases its admission and assignment callbacks", function()
		Desk.with({}, function(desk)
			local kept = bind_and_delete(desk)
			-- The native tap double keeps every callback; macOS drops it with the tap.
			desk.taps[1] = nil
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(kept.decide, "the assignment callback is still held")
			helpers.assert_nil(kept.admission, "the admission callback is still held")
		end)
	end)
end)
