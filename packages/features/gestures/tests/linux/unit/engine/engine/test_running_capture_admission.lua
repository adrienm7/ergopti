--- tests/unit/gestures/engine/engine/test_running_capture_admission.lua

--- ==============================================================================
--- MODULE: When a Captured Program or Switch Stops Being Admitted
--- DESCRIPTION:
--- The admission captured for a user program or a window switch is withdrawn by
--- a configuration change, refused for an empty value or a file read that did
--- not succeed, asked of the key pair's own action, and kept after a workflow
--- step ended. Each kind keeps one owner from one request to the next.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local SCALAR = '{"version":1,"executable":"/bin/true","arguments":[]}'
local FILE_SYSTEM = "core.fs.adapters.file_system"

--- A constructor of an owner that hands the capture back and counts itself.
local function counting_owner(made, kind)
	return { new = function(capture)
		made[kind] = (made[kind] or 0) + 1
		return { run = capture, stop = function() return true end, has_pending = function() return false end }
	end }
end

--- Runs a case over one persisted file; `state` holds what the ports answer.
local function admitting(content, body)
	local state = { bound = {}, made = {}, step = SCALAR, path = os.tmpname() }
	local file = assert(io.open(state.path, "wb"))
	assert(file:write(content))
	file:close()
	local RealFiles = require(FILE_SYSTEM)
	local provider = { get_action = function(id) return state.bound[id] end }
	local modules = {
		["gestures.engine.program_owner"] = counting_owner(state.made, "program"),
		["shortcuts.adapters.window_switch"] = counting_owner(state.made, "window"),
		["shortcuts.engine.workflows.step_value"] = { BINDING = "workflow_step",
			read = function() return state.step end },
	}
	local late = {
		["shortcuts.engine.keyboard_shortcuts"] = provider,
		["shortcuts.engine.key_combinations"] = {
			get_action = provider.get_action,
			get_chord = function() return nil end,
			capture_action = function(_, action)
				if action ~= state.bound.k then return nil end
				return function() return true end
			end,
		},
		["tap_hold.engine.manager"] = {
			get_tap_action = provider.get_action,
			capture_tap_action = function() return function() return true end, "/tap/path" end,
		},
		["platform.input.keyboard_hook"] = {
			physical_source_receipt = function() return { ready = true, generation = 1 } end,
		},
		[FILE_SYSTEM] = setmetatable({ read_with_status = function(path)
			local text, status = RealFiles.read_with_status(path)
			return text, state.status or status
		end }, { __index = RealFiles }),
	}
	local ok, failure = pcall(World.run, { modules = modules, late = late,
		init = { persist = true, config_path = state.path } }, function(world) body(world.M, state) end)
	os.remove(state.path)
	if not ok then error(failure, 0) end
end

local KEY_STORES = "[shortcuts.keyboard]\nk = \"%s\"\n"

helpers.describe("admission: a user program", function()
	helpers.it("asks the key pair for its program, not for another action", function()
		admitting("[shortcuts.key_combination_taps]\nk = \"run_program\"\n", function(manager, state)
			state.bound.k = "run_program"
			helpers.assert_true(manager.set_action_parameter("combination__k", "run_program", SCALAR))
			helpers.assert_eq(manager.run_program("combination__k"), SCALAR)
		end)
	end)

	helpers.it("starts nothing for an empty stored value", function()
		local empty = KEY_STORES:format("run_program") .. "[gesture_parameters]\nkeyboard__k__run_program = \"\"\n"
		admitting(empty, function(manager, state)
			state.bound.k = "run_program"
			helpers.assert_eq(manager.run_program("keyboard__k"), nil)
		end)
	end)

	helpers.it("keeps a workflow step's program admitted after the step ended", function()
		admitting("", function(manager, state)
			local _, admitted = manager.run_program("workflow_step")
			state.step = ""
			helpers.assert_eq(admitted(), true)
		end)
	end)

	helpers.it("starts neither a program nor a switch from a read that did not succeed", function()
		for action, start in pairs({ run_program = "run_program", alt_tab_monitor = "run_window_switch" }) do
			admitting(KEY_STORES:format(action), function(manager, state)
				state.bound.k = action
				if action == "run_program" then
					helpers.assert_true(manager.set_action_parameter("keyboard__k", action, SCALAR))
				end
				helpers.assert_true(manager[start]("keyboard__k") ~= nil, action)
				state.status = "error"
				helpers.assert_eq(manager[start]("keyboard__k"), nil, action)
			end)
		end
	end)
end)

helpers.describe("admission: a window switch after a configuration change", function()
	local BINDINGS = {
		["a tap-hold"] = { binding = "tap_hold__k", content = "" },
		["a stored shortcut"] = { binding = "keyboard__k", content = KEY_STORES:format("alt_tab_monitor") },
	}
	for name, case in pairs(BINDINGS) do
		helpers.it("is withdrawn from " .. name, function()
			admitting(case.content, function(manager, state)
				state.bound.k = "alt_tab_monitor"
				local admitted = manager.run_window_switch(case.binding)
				helpers.assert_eq(admitted(), true)
				local file = assert(io.open(state.path, "rb"))
				local content = file:read("*a")
				file:close()
				helpers.assert_true(manager.set_action("tap_3", "enter"))
				file = assert(io.open(state.path, "wb"))
				file:write(content)
				file:close()
				helpers.assert_eq(admitted(), false)
			end)
		end)
	end
end)

helpers.describe("admission: one owner for every request", function()
	helpers.it("sends later requests to the program and switch owners made at start", function()
		admitting("", function(manager, state)
			for _ = 1, 2 do
				manager.run_program("keyboard__k")
				manager.run_window_switch("keyboard__k")
			end
			helpers.assert_eq(state.made, { program = 1, window = 1 })
		end)
	end)
end)
