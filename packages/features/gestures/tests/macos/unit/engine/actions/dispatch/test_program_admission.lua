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
local eq = helpers.assert_eq

local PROGRAM = '{"version":1,"executable":"/bin/echo","arguments":["a b"]}'
local OTHER_PROGRAM = '{"version":1,"executable":"/bin/echo","arguments":["c"]}'
local PATH = "/fixture/config/config.toml"
local DIGEST = string.rep("0a", 32)

-- Every binding family, with the section of config.toml its assignment is in.
local FAMILIES = {
	{ "tap_3", "gestures", "tap_3", "gestures" },
	{ "script__script_altgr_enter", "shortcuts.script_control", "script_altgr_enter", "gestures" },
	{ "keyboard__primary_1", "shortcuts.keyboard", "primary_1", "shortcut_bindings" },
	{ "tap_key__number_row_left", "shortcuts.tap_keys", "number_row_left", "shortcut_bindings" },
}

--- The configuration file of one family.
local function config_text(family, action, value)
	return "[" .. family[2] .. "]\n" .. family[3] .. ' = "' .. action .. '"\n[gestures.action_parameters]\n"'
		.. family[1] .. "__run_program\" = '" .. value .. "'\n"
end

--- Installs the owners a program run reads, all in agreement.
local function program_world(world, family)
	world.assigned, world.admission = "run_program", function() return true end
	world.runs, world.path, world.digest = {}, PATH, DIGEST
	world.disk = { content = config_text(family, "run_program", PROGRAM), status = "ok" }
	world.saved = { content = world.disk.content, status = "ok" }
	package.loaded["settings.engine.paths"].get = function() return world.path end
	package.loaded["core.fs.adapters.file_system"].read_with_status = function()
		if world.on_read then world.on_read() end
		return world.disk.content, world.disk.status
	end
	package.loaded["settings.engine.preferences.preferences"] = {
		source_snapshot = function() return world.saved end,
		source_matches = function(left, right)
			return right ~= nil and left.status == right.status and left.content == right.content
		end,
	}
	package.loaded["core.crypto.crypto"] = { sha256_bytes = function(content, on_error)
		world.hashed = content
		if world.on_hash then world.on_hash(on_error) end
		return world.digest
	end }
	package.loaded["shortcuts.adapters.apple_shortcuts_native"] = { is_chosen_program = function()
		return world.chosen == true
	end }
	for _, name in ipairs({ "shortcuts.engine.keyboard_shortcuts", "shortcuts.engine.tap_keys" }) do
		package.loaded[name] = { get_action = function(id) return id == family[3] and world.assigned or "none" end }
	end
	package.loaded["shortcuts.engine.script_control"] = { get_shortcut_actions = function()
		return { [family[3]] = world.assigned }
	end }
	local owner = package.loaded["gestures.engine.actions_aux_owner"]
	owner.program_available = function() return world.unavailable ~= true end
	owner.stop_programs = function(parent)
		world.stopped = world.stopped or {}
		world.stopped[#world.stopped + 1] = parent
		return world.stop_answer == nil or world.stop_answer(parent)
	end
	owner.run_program = function(executable, arguments, admitted, parent, source)
		world.runs[#world.runs + 1] = { executable = executable, arguments = arguments, parent = parent, source = source }
		world.admitted = admitted
		if world.start then return world.start() end
		return admitted()
	end
	owner.revalidate_automation = function(executable, arguments, admitted, parent)
		world.revalidated = { executable, arguments, admitted(), parent }
		return true
	end
	world.state = { ga = {}, action_params = { [family[1] .. "__run_program"] = PROGRAM } }
	if family[2] == "gestures" then world.state.ga.tap_3 = "run_program" end
	world.actions.init(world.state)
	eq(world.actions.configure_program_admission(function() return world.admission() end), true)
	--- Runs the binding as its input would, and says whether the program started.
	function world.run()
		world.actions.execute_single("run_program", family[1])
		return world.answer()
	end
end

--- Registers a scenario over a gesture bound to a saved program.
local function program_it(name, body)
	Dispatch.it(name, function(world)
		program_world(world, FAMILIES[1])
		body(world)
	end)
end

--- Answers true for the first `count` questions, then false.
local function open_for(count)
	local asked = 0
	return function()
		asked = asked + 1
		return asked <= count
	end
end

helpers.describe("a saved program", function()
	for _, family in ipairs(FAMILIES) do
		Dispatch.it("runs from " .. family[1], function(world)
			program_world(world, family)
			if family[2] ~= "gestures" then world.state.ga = nil end
			eq(world.run(), true)
			eq(world.runs, { { executable = "/bin/echo", arguments = { "a b" }, parent = family[4],
				source = { source_path = PATH, source_sha256 = DIGEST } } })
			eq(world.hashed, world.disk.content)
			world.assigned = "none"
			if world.state.ga then world.state.ga.tap_3 = "none" end
			eq(world.admitted(), false, "the binding now does something else")
			eq(world.run(), false)
			eq(#world.runs, 1)
		end)

		Dispatch.it("does not run when the file says otherwise for " .. family[1], function(world)
			program_world(world, family)
			for _, content in ipairs({
				config_text(family, "none", PROGRAM), config_text(family, "run_program", OTHER_PROGRAM),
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
		{ "the settings start changing while the file is read", function(w) w.admission = open_for(1) end },
		{ "the native owner is unavailable", function(w) w.unavailable = true end },
		{ "no value is stored", function(w) w.state.action_params = {} end },
		{ "the value is not a program", function(w) w.state.action_params.tap_3__run_program = "ls" end },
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
		program_world(world, FAMILIES[1])
		world.actions.init = init
		local ran = require("shortcuts.engine.workflows.step_value").run("run_program", PROGRAM, {
			parameter_spec = world.actions.get_action_parameter_spec, validate = world.actions.validate_action_parameter,
			execute = function(_, binding) return world.actions.run_program(binding) end,
		})
		eq(ran, false)
		eq(#world.runs, 0)
	end)
end)

helpers.describe("the proof given to the native owner", function()
	local CHANGES = {
		{ "the settings are being changed", function(w) w.admission = function() return false end end },
		{ "its parent is paused", function(w) eq(w.actions.force_cleanup("gestures"), true) end },
		{ "the file moved", function(w) w.path = PATH .. ".moved" end },
		{ "the stored value changed", function(w) w.state.action_params.tap_3__run_program = OTHER_PROGRAM end },
		{ "the binding changed", function(w) w.state.ga.tap_3 = "none" end },
		{ "the settings were read again", function(w) w.saved = { status = "ok", content = "changed" } end },
		{ "the file changed", function(w) w.disk.content = w.disk.content .. "\n" end },
		{ "the file cannot be read", function(w) w.disk.status = "unreadable" end },
		{ "the same value was saved again", function(w)
			eq(w.actions.set_action_parameter("tap_3", "run_program", PROGRAM), true)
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

	for _, index in ipairs({ 1, 3, 6, 9 }) do
		program_it("ends when " .. CHANGES[index][1] .. " during its own check", function(world)
			eq(world.run(), true)
			world.on_read = function()
				world.on_read = nil
				CHANGES[index][2](world)
			end
			eq(world.admitted(), false)
		end)
	end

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
