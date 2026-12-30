--- tests/unit/gestures/engine/actions/dispatch/test_program_proof.lua

--- ==============================================================================
--- MODULE: The right to run ends with any change
--- DESCRIPTION:
--- The native owner asks again before it starts a program: the answer is no after
--- any change of the binding, its value, its file or its parent. While a program
--- runs, its value cannot change.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local Program = require("tests.support.gestures.program_fixture")
local eq, program_it = helpers.assert_eq, Program.it
local PROGRAM, OTHER_PROGRAM = Program.PROGRAM, Program.OTHER_PROGRAM

helpers.describe("the proof given to the native owner", function()
	local CHANGES = {
		{ "the settings are being changed", function(w) w.admission = function() return false end end },
		{ "its parent is paused", function(w) eq(w.actions.force_cleanup("gestures"), true) end },
		{ "the file moved", function(w) w.path = Program.PATH .. ".moved" end },
		{ "the stored value changed", function(w) w.state.action_params.tap_3__run_program = OTHER_PROGRAM end },
		{ "the binding changed", function(w) w.state.ga.tap_3 = "none" end },
		{ "the binding is gone", function(w) w.state.ga.tap_3 = nil end },
		{ "the settings were read again", function(w) w.saved = { status = "ok", content = "changed" } end },
		{ "the file changed", function(w) w.disk.content = w.disk.content .. "\n" end },
		{ "the file cannot be read", function(w) w.disk.status = "unreadable" end },
		{ "the same value was saved again", function(w)
			eq(w.actions.set_action_parameter("tap_3", "run_program", PROGRAM), true)
		end },
		{ "every value was replaced by the same", function(w)
			eq(w.actions.replace_action_parameters({ tap_3__run_program = PROGRAM }), true)
		end },
	}
	for _, case in ipairs(CHANGES) do
		program_it("ends when " .. case[1], function(world)
			eq(world.run(), true)
			eq(world.admitted(), true)
			case[2](world)
			eq(world.admitted(), false)
		end)
	end

	for _, index in ipairs({ 1, 3, 7, 10 }) do
		program_it("ends when " .. CHANGES[index][1] .. " during its own check", function(world)
			eq(world.run(), true)
			world.on_read = function()
				world.on_read = nil
				CHANGES[index][2](world)
			end
			eq(world.admitted(), false)
		end)
	end

	program_it("ends when the file had moved, even if it is back before the check is over", function(world)
		eq(world.run(), true)
		world.path = Program.PATH .. ".moved"
		world.on_read = function() world.path = Program.PATH end
		eq(world.admitted(), false)
		world.path = Program.PATH
		eq(world.admitted(), true)
	end)

	program_it("ends when every value was replaced and set again before the start", function(world)
		world.on_hash = function()
			eq(world.actions.replace_action_parameters({ tap_3__run_program = PROGRAM }), true)
			eq(world.actions.set_action_parameter("tap_3", "run_program", PROGRAM), true)
		end
		eq(world.run(), false)
		eq(#world.runs, 1)
		eq(world.stopped, nil, "no program was started yet, so none is stopped")
	end)
end)

helpers.describe("changing a value while programs run", function()
	for _, running in ipairs({ "gestures", "shortcut_bindings" }) do
		program_it("is refused until those of " .. running .. " have stopped", function(world)
			eq(world.run(), true)
			world.stop_answer = function(parent) return parent ~= running end
			eq(world.actions.set_action_parameter("tap_3", "run_program", OTHER_PROGRAM), false)
			eq(world.actions.replace_action_parameters({}), false)
			eq(world.stopped, { "gestures", "shortcut_bindings", "gestures", "shortcut_bindings" })
			eq(world.state.action_params, { tap_3__run_program = PROGRAM })
			eq(world.admitted(), true, "a refused change changes nothing")
			world.stop_answer = nil
			eq(world.actions.set_action_parameter("tap_3", "run_program", OTHER_PROGRAM), true)
		end)
	end
end)

helpers.describe("who may ask for a program", function()
	Dispatch.it("is one of the families that can hold one", function(world)
		eq(world.actions.program_binding_supported("tap_3"), false, "no slot is known before the start")
		world.state = { ga = { tap_3 = "none" } }
		world.actions.init(world.state)
		for binding, supported in pairs({ tap_3 = true, tap_4 = false, workflow_step = true, keyboard__a = true,
			script__a = true, tap_key__a = true, keyboard__ = false, script__ = false, tap_key__ = false,
			my_keyboard__a = false, my_script__a = false, my_tap_key__a = false, [42] = false }) do
			eq(world.actions.program_binding_supported(binding), supported, tostring(binding))
		end
		world.state.ga = nil
		eq(world.actions.program_binding_supported("tap_3"), false)
		eq(world.actions.program_binding_supported("keyboard__a"), true)
	end)

	program_it("is not the settings owner itself while it answers", function(world)
		local nested = {}
		world.admission = function()
			nested[#nested + 1] = world.actions.run_program("tap_3")
			return true
		end
		eq(world.run(), true)
		eq(nested[1], false)
		eq(#world.runs, 1)
	end)

	program_it("may ask again after the settings owner raised", function(world)
		world.admission = function() error("busy") end
		eq(world.run(), false)
		world.admission = function() return true end
		eq(world.run(), true)
	end)

	Dispatch.it("needs one settings owner, registered once", function(world)
		eq(world.actions.program_admission_available(), false)
		eq(world.actions.configure_program_admission("owner"), false)
		eq(world.actions.program_admission_available(), false)
		eq(world.actions.configure_program_admission(function() return true end), true)
		eq(world.actions.configure_program_admission(function() return true end), false)
		eq(world.actions.program_admission_available(), true)
	end)
end)
