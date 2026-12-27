--- tests/support/gestures/program_fixture.lua

--- ==============================================================================
--- MODULE: Saved Program Fixture
--- DESCRIPTION:
--- A binding whose program is saved in config.toml, with every owner a run reads
--- in agreement: a scenario changes one of them and sees what the run becomes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local eq = helpers.assert_eq
local M = {}

M.PROGRAM = '{"version":1,"executable":"/bin/echo","arguments":["a b"]}'
M.OTHER_PROGRAM = '{"version":1,"executable":"/bin/echo","arguments":["c"]}'
M.PATH = "/fixture/config/config.toml"
M.DIGEST = string.rep("0a", 32)

-- Every binding family, with the section of config.toml its assignment is in.
M.FAMILIES = {
	{ "tap_3", "gestures", "tap_3", "gestures" },
	{ "script__script_altgr_enter", "shortcuts.script_control", "script_altgr_enter", "gestures" },
	{ "keyboard__primary_1", "shortcuts.keyboard", "primary_1", "shortcut_bindings" },
	{ "tap_key__number_row_left", "shortcuts.tap_keys", "number_row_left", "shortcut_bindings" },
}

--- The configuration file of one family.
function M.config_text(family, action, value)
	return "[" .. family[2] .. "]\n" .. family[3] .. ' = "' .. action .. '"\n[gestures.action_parameters]\n"'
		.. family[1] .. "__run_program\" = '" .. value .. "'\n"
end

--- Installs the owners a program run reads, all in agreement.
function M.install(world, family)
	world.assigned, world.admission = "run_program", function() return true end
	world.runs, world.path, world.digest = {}, M.PATH, M.DIGEST
	world.disk = { content = M.config_text(family, "run_program", M.PROGRAM), status = "ok" }
	world.saved = { content = world.disk.content, status = "ok" }
	package.loaded["settings.engine.paths"].get = function(key)
		return key == "ConfigTomlPath" and world.path or "/fixture/elsewhere"
	end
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
	world.state = { ga = {}, action_params = { [family[1] .. "__run_program"] = M.PROGRAM } }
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
--- @param name string Test case name.
--- @param body function fn(world)
function M.it(name, body)
	Dispatch.it(name, function(world)
		M.install(world, M.FAMILIES[1])
		body(world)
	end)
end

return M
