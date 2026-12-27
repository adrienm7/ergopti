--- tests/unit/gestures/engine/actions/dispatch/test_program_admission.lua

--- ==============================================================================
--- MODULE: A program runs only as it was saved
--- DESCRIPTION:
--- A binding starts its program only when the binding, its value and the exact
--- bytes of config.toml agree, and the proof handed to the native owner stops
--- being valid with any later change of one of them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local Program = require("tests.support.gestures.program_fixture")
local eq, program_it = helpers.assert_eq, Program.it
local PROGRAM, OTHER_PROGRAM = Program.PROGRAM, Program.OTHER_PROGRAM

--- Answers true for the first `count` questions, then false.
local function open_for(count)
	local asked = 0
	return function()
		asked = asked + 1
		return asked <= count
	end
end

helpers.describe("a saved program", function()
	for _, family in ipairs(Program.FAMILIES) do
		Dispatch.it("runs from " .. family[1], function(world)
			Program.install(world, family)
			if family[2] ~= "gestures" then world.state.ga = nil end
			eq(world.run(), true)
			eq(world.runs, { { executable = "/bin/echo", arguments = { "a b" }, parent = family[4],
				source = { source_path = Program.PATH, source_sha256 = Program.DIGEST } } })
			eq(world.hashed, world.disk.content)
			world.assigned = "none"
			if world.state.ga then world.state.ga.tap_3 = "none" end
			eq(world.admitted(), false, "the binding now does something else")
			eq(world.run(), false)
			eq(#world.runs, 1)
		end)

		Dispatch.it("does not run when the file says otherwise for " .. family[1], function(world)
			Program.install(world, family)
			for _, content in ipairs({
				Program.config_text(family, "none", PROGRAM), Program.config_text(family, "run_program", OTHER_PROGRAM),
				"[" .. family[2] .. "]\n" .. family[3] .. ' = "run_program"\n', "[other]\nkey = 1\n",
				"[gestures.action_parameters]\n\"" .. family[1] .. "__run_program\" = '" .. PROGRAM .. "'\n",
			}) do
				world.disk.content, world.saved.content = content, content
				eq(world.run(), false, content)
			end
			eq(#world.runs, 0)
		end)
	end

	program_it("runs from a workflow step, which has no line in the file", function(world)
		world.disk.content, world.saved.content = "", ""
		local ran = require("shortcuts.engine.workflows.step_value").run("run_program", OTHER_PROGRAM, {
			parameter_spec = world.actions.get_action_parameter_spec, validate = world.actions.validate_action_parameter,
			execute = function(_, binding) return world.actions.run_program(binding) end,
		})
		eq(ran, true)
		eq(world.runs[1].arguments, { "c" })
		eq(world.admitted(), true, "its value ended with the step, not its right to run")
	end)

	program_it("only checks a chosen Apple Shortcut again", function(world)
		world.chosen = true
		eq(world.run(), false)
		eq(world.revalidated, { "/bin/echo", { "a b" }, true, "gestures" })
		eq(#world.runs, 0)
	end)
end)

helpers.describe("a program that must not start", function()
	local digits = string.rep("0", 63)
	local CASES = {
		{ "the settings are being changed", function(w) w.admission = function() return false end end },
		{ "the settings owner raises", function(w) w.admission = function() error("busy") end end },
		{ "the settings owner does not answer yes", function(w) w.admission = function() return 1 end end },
		{ "the settings are being changed only when first asked", function(w)
			local asked = 0
			w.admission = function() asked = asked + 1; return asked > 1 end
		end },
		{ "the settings start changing while the file is read", function(w) w.admission = open_for(1) end },
		{ "the native owner is unavailable", function(w) w.unavailable = true end },
		{ "no value is stored", function(w) w.state.action_params = {} end },
		{ "the value is not a program", function(w)
			w.state.action_params.tap_3__run_program = "ls"
			w.disk.content = Program.config_text(Program.FAMILIES[1], "run_program", "ls")
			w.saved.content = w.disk.content
		end, true },
		{ "the settings were never read", function(w) w.saved = nil end },
		{ "the settings file is absent", function(w) w.saved.status = "absent" end },
		{ "the settings have no text", function(w) w.saved.content, w.disk.content = 42, 42 end },
		{ "the file cannot be read", function(w) w.disk.status = "unreadable" end },
		{ "the file changed", function(w) w.disk.content = w.disk.content .. "\n" end },
		{ "the file has no digest", function(w) w.digest = nil end },
		{ "the digest is a number", function(w) w.digest = 42 end },
		{ "the digest is short", function(w) w.digest = digits end },
		{ "the digest is long", function(w) w.digest = digits .. "00" end },
		{ "the digest is not hexadecimal", function(w) w.digest = digits .. "g" end },
		{ "the digest starts badly", function(w) w.digest = "g" .. digits end },
	}
	for _, case in ipairs(CASES) do
		program_it("stays off when " .. case[1], function(world)
			case[2](world)
			eq(world.run(), false)
			eq(#world.runs, 0)
			if case[3] then eq(world.hashed, nil, "refused before the file is hashed") end
		end)
	end

	for _, case in ipairs({ { "refuses", function() return false end }, { "answers nothing", function() end },
		{ "answers something else", function() return "started" end }, { "raises", function() error("no task") end } }) do
		program_it("is not reported started when the native owner " .. case[1], function(world)
			world.start = case[2]
			eq(world.run(), false)
			eq(#world.runs, 1)
		end)
	end

	program_it("stays off while its parent is paused", function(world)
		eq(world.actions.force_cleanup("gestures"), true)
		eq(world.actions.run_program("tap_3"), false)
		eq(#world.runs, 0)
	end)

	program_it("reports a digest that was refused", function(world)
		world.digest = nil
		world.on_hash = function(on_error) on_error() end
		eq(world.run(), false)
		eq(world.logged("error", "source hashing refused"), 1)
	end)

	Dispatch.it("stays off before the driver started, even from a workflow step", function(world)
		local init = world.actions.init
		world.actions.init = function() end
		Program.install(world, Program.FAMILIES[1])
		world.actions.init = init
		local ran = require("shortcuts.engine.workflows.step_value").run("run_program", PROGRAM, {
			parameter_spec = world.actions.get_action_parameter_spec, validate = world.actions.validate_action_parameter,
			execute = function(_, binding) return world.actions.run_program(binding) end,
		})
		eq(ran, false)
		eq(#world.runs, 0)
	end)
end)
