--- tests/unit/shortcuts/manager/test_sticky_caller.lua

--- ==============================================================================
--- MODULE: A Bad Sticky Id Blames Its Caller (Linux shortcuts)
--- DESCRIPTION:
--- An id that is no sticky action is a programming error: the message points at
--- the line that passed it, not inside the manager.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

helpers.describe("shortcuts manager: a bad sticky id", function()
	helpers.it("names the line that passed it", function()
		Fixture.with(nil, function(_, manager)
			local function call()
				local codes = manager.sticky_codes("select_line")
				return codes
			end
			local _, message = pcall(call)
			helpers.assert_true(message:find("test_sticky_caller.lua:", 1, true) ~= nil, message)
		end)
	end)
end)
