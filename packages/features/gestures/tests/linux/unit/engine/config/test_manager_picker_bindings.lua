--- tests/unit/gestures/engine/config/test_manager_picker_bindings.lua

--- ==============================================================================
--- MODULE: Which Bindings the Picker Lets Run a Program
--- DESCRIPTION:
--- The picker marks each action that takes a value with its kind, and grays
--- the program action for a binding that could never start it: only a gesture
--- slot, a shortcut, or a key pair configured as a pair can.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local PAIRS = "shortcuts.engine.key_combinations"

--- The picker's program row and a value-less row, readied for `binding`.
local function readied(manager, binding)
	local items = { { type = "action", id = "run_program" }, { type = "action", id = "enter" },
		{ type = "heading", text = "x" } }
	manager.get_picker_parameter_fields(items, binding)
	return items
end

helpers.describe("picker: the program row", function()
	helpers.it("marks only the actions that take a value with their kind", function()
		World.run({}, function(world)
			local items = readied(world.M, "tap_3")
			helpers.assert_eq(items[1].parameter, "program")
			helpers.assert_eq(items[2].parameter, nil)
			helpers.assert_eq(items[3].parameter, nil)
		end)
	end)

	local CASES = {
		{ binding = "tap_3", open = true },
		{ binding = "keyboard__ctrl_k", open = true },
		{ binding = "combination__pair", domain = "combination", open = true },
		{ binding = "combination__pair", domain = "tap", open = false },
		{ binding = "tap_hold__lshift", domain = "combination", open = false },
		{ binding = "unknown", domain = "combination", open = false },
		{ binding = nil, domain = "combination", open = false },
	}
	for _, case in ipairs(CASES) do
		local name = tostring(case.binding) .. " in the " .. tostring(case.domain) .. " domain"
		helpers.it((case.open and "opens for " or "is grayed for ") .. name, function()
			local owner = setmetatable({ configuration_domain = function() return case.domain end },
				{ __index = require(PAIRS) })
			World.run({ late = { [PAIRS] = owner } }, function(world)
				helpers.assert_eq(readied(world.M, case.binding)[1].disabled, (not case.open) or nil)
			end)
		end)
	end
end)
