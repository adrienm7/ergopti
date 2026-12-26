--- tests/unit/gestures/engine/engine/test_running_capture.lua

--- ==============================================================================
--- MODULE: What a Program or Window Switch May Start From
--- DESCRIPTION:
--- A user program or a window switch starts only for a binding that runs it,
--- as config.toml stores it, and stays admitted only while the script is not
--- paused, nothing changed the configuration, the keyboard is the same one and
--- the owning tap-hold or key pair still says so.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local SCALAR = '{"version":1,"executable":"/bin/sh","arguments":[]}'
local KEYBOARD = "platform.input.keyboard_hook"

--- Reads a whole file.
local function read_file(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

--- Writes a whole file.
local function write_file(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

--- The provider of one binding family, answering the actions of `bound`.
local function provider(bound)
	return { get_action = function(id) return bound[id] end, get_chord = function(id) return bound["chord_" .. id] end }
end

--- Runs a case over a persisted configuration; `env` holds every port's answer.
--- @param initial string config.toml before the case.
--- @param body function(world, env)
local function capturing(initial, body)
	local env = { paused = false, bound = {}, guard = true, step = SCALAR,
		receipt = { ready = true, generation = 1 }, path = os.tmpname() }
	write_file(env.path, initial)
	local captures = {}
	local keys = provider(env.bound)
	local function guard() return env.guard end
	local modules = {
		["gestures.engine.program_owner"] = { new = function(capture)
			captures.program = capture
			return { run = function(binding) return capture(binding) end, stop = function() return true end }
		end },
		["shortcuts.adapters.window_switch"] = { new = function(capture)
			return { run = function(binding) return capture(binding) end, stop = function() return true end,
				has_pending = function() return false end }
		end },
		["shortcuts.engine.workflows.step_value"] = { BINDING = "workflow_step", read = function() return env.step end },
	}
	local late = {
		["shortcuts.engine.keyboard_shortcuts"] = keys, ["shortcuts.engine.script_chords"] = keys,
		["shortcuts.engine.tap_keys"] = keys,
		["shortcuts.engine.key_combinations"] = setmetatable({
			capture_action = function() if env.no_guard then return nil end; return guard end,
			capture_chord = function() return function() return env.chord_guard ~= false and env.guard end end,
		}, { __index = keys }),
		["tap_hold.engine.manager"] = {
			get_tap_action = function(id) return env.bound[id] end,
			capture_tap_action = function() if env.no_guard then return nil end; return guard, "/tap/path" end,
		},
		[KEYBOARD] = { physical_source_receipt = function() return env.receipt end },
	}
	local ok, failure = xpcall(function()
		World.run({ modules = modules, late = late, init = { persist = true, config_path = env.path,
			is_paused = function()
				if env.paused == "raise" then error("no pause state") end
				return env.paused
			end } }, function(world) body(world, env) end)
	end, debug.traceback)
	os.remove(env.path)
	if not ok then error(failure, 0) end
end

--- config.toml storing `action` for the key k of a shortcuts family.
local function shortcuts_config(family, action)
	return "[shortcuts." .. family .. "]\nk = \"" .. action .. "\"\n"
end

local FAMILIES = {
	{ prefix = "keyboard__", family = "keyboard" },
	{ prefix = "script__", family = "script_control" },
	{ prefix = "tap_key__", family = "tap_keys" },
	{ prefix = "combination__", family = "key_combination_taps" },
}

helpers.describe("capture: a user program", function()
	for _, case in ipairs(FAMILIES) do
		helpers.it("starts the stored program of a " .. case.prefix .. " binding, while nothing changes", function()
			capturing(shortcuts_config(case.family, "run_program"), function(world, env)
				env.bound.k = "run_program"
				local binding = case.prefix .. "k"
				helpers.assert_true(world.M.set_action_parameter(binding, "run_program", SCALAR))
				local value, admitted = world.M.run_program(binding)
				helpers.assert_eq(value, SCALAR)
				helpers.assert_eq(admitted(), true)
				env.paused = true
				helpers.assert_eq(admitted(), false, "paused")
				env.paused = "raise"
				helpers.assert_eq(admitted(), false, "unknown pause state")
				env.paused = false
				env.bound.k = "enter"
				helpers.assert_eq(admitted(), false, "the binding runs something else")
				env.bound.k = "run_program"
				write_file(env.path, read_file(env.path) .. "\n# edited\n")
				helpers.assert_eq(admitted(), false, "the file changed")
			end)
		end)
	end

	helpers.it("withdraws admission after any configuration change", function()
		capturing(shortcuts_config("keyboard", "run_program"), function(world, env)
			env.bound.k = "run_program"
			helpers.assert_true(world.M.set_action_parameter("keyboard__k", "run_program", SCALAR))
			local _, admitted = world.M.run_program("keyboard__k")
			local content = read_file(env.path)
			helpers.assert_true(world.M.set_action("tap_3", "enter"))
			write_file(env.path, content)
			helpers.assert_eq(admitted(), false)
		end)
	end)

	helpers.it("starts a gesture slot's program", function()
		capturing("", function(world)
			helpers.assert_true(world.M.set_action("tap_3", "run_program"))
			helpers.assert_true(world.M.set_action_parameter("tap_3", "run_program", SCALAR))
			local value, admitted = world.M.run_program("tap_3")
			helpers.assert_eq(value, SCALAR)
			helpers.assert_eq(admitted(), true)
		end)
	end)

	helpers.it("starts a workflow step's own program, which no slot stores", function()
		capturing("", function(world)
			local value, admitted = world.M.run_program("workflow_step")
			helpers.assert_eq(value, SCALAR)
			helpers.assert_eq(admitted(), true)
		end)
	end)
end)

helpers.describe("capture: a program a key pair or a stale value holds", function()
	helpers.it("needs the key pair's guard, for its tap and for its chord", function()
		capturing("[shortcuts.key_combination_taps]\nk = \"enter\"\n[mod_combos.config.k]\ncombo = \"run_program\"\n",
			function(world, env)
				env.bound.k, env.bound.chord_k = "enter", "run_program"
				helpers.assert_true(world.M.set_action_parameter("combination__k", "run_program", SCALAR))
				local value, admitted = world.M.run_program("combination__k")
				helpers.assert_eq(value, SCALAR, "the chord answers when the tap runs something else")
				helpers.assert_eq(admitted(), true)
				env.guard = false
				helpers.assert_eq(admitted(), false)
				helpers.assert_eq(world.M.run_program("combination__k"), nil)
				env.bound.chord_k = "tab_next"
				env.guard = true
				helpers.assert_eq(world.M.run_program("combination__k"), nil)
			end)
	end)

	helpers.it("refuses a tap whose guard cannot be captured", function()
		capturing(shortcuts_config("key_combination_taps", "run_program"), function(world, env)
			env.bound.k, env.no_guard = "run_program", true
			helpers.assert_true(world.M.set_action_parameter("combination__k", "run_program", SCALAR))
			helpers.assert_eq(world.M.run_program("combination__k"), nil)
		end)
	end)

	helpers.it("refuses a binding that does not run it, or that the file does not confirm", function()
		capturing(shortcuts_config("keyboard", "enter"), function(world, env)
			helpers.assert_true(world.M.set_action_parameter("keyboard__k", "run_program", SCALAR))
			env.bound.k = "enter"
			helpers.assert_eq(world.M.run_program("keyboard__k"), nil, "another action")
			env.bound.k = "run_program"
			helpers.assert_eq(world.M.run_program("keyboard__k"), nil, "not stored in the file")
			write_file(env.path, "[shortcuts.keyboard\n")
			helpers.assert_eq(world.M.run_program("keyboard__k"), nil, "unreadable file")
			os.remove(env.path)
			helpers.assert_eq(world.M.run_program("keyboard__k"), nil, "no file")
			helpers.assert_eq(world.M.run_program("unknown__k"), nil)
			helpers.assert_eq(world.M.run_program(nil), nil)
		end)
	end)

	helpers.it("refuses a binding with no program value", function()
		capturing(shortcuts_config("keyboard", "run_program"), function(world, env)
			env.bound.k = "run_program"
			helpers.assert_eq(world.M.run_program("keyboard__k"), nil)
		end)
	end)
end)

helpers.describe("capture: a window switch", function()
	helpers.it("admits the stored switch while the same keyboard is read", function()
		capturing(shortcuts_config("keyboard", "alt_tab_monitor"), function(world, env)
			env.bound.k = "alt_tab_monitor"
			local admitted, path = world.M.run_window_switch("keyboard__k")
			helpers.assert_eq(path, env.path)
			helpers.assert_eq(admitted(), true)
			env.receipt = { ready = true, generation = 2 }
			helpers.assert_eq(admitted(), false, "another keyboard generation")
			env.receipt = { ready = false, generation = 1 }
			helpers.assert_eq(admitted(), false, "not ready")
			env.receipt = "gone"
			helpers.assert_eq(admitted(), false, "no receipt")
			env.receipt = { ready = true, generation = 1 }
			env.paused = true
			helpers.assert_eq(admitted(), false, "paused")
			env.paused = false
			env.bound.k = "enter"
			helpers.assert_eq(admitted(), false, "rebound")
			env.bound.k = "alt_tab_monitor"
			write_file(env.path, read_file(env.path) .. "# edited\n")
			helpers.assert_eq(admitted(), false, "edited")
		end)
	end)

	helpers.it("needs a ready keyboard to start", function()
		capturing(shortcuts_config("keyboard", "alt_tab_monitor"), function(world, env)
			env.bound.k = "alt_tab_monitor"
			for _, receipt in ipairs({ false, { ready = false, generation = 1 } }) do
				env.receipt = receipt
				helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil)
			end
		end)
	end)
end)

helpers.describe("capture: a window switch from a tap-hold or a key pair", function()
	helpers.it("admits a tap-hold switch under the tap-hold's own guard", function()
		capturing("", function(world, env)
			env.bound.lshift = "alt_tab_monitor"
			local admitted, path = world.M.run_window_switch("tap_hold__lshift")
			helpers.assert_eq(path, "/tap/path")
			helpers.assert_eq(admitted(), true)
			env.guard = false
			helpers.assert_eq(admitted(), false)
			env.guard, env.paused = true, true
			helpers.assert_eq(admitted(), false)
			env.paused = false
			env.receipt = { ready = true, generation = 9 }
			helpers.assert_eq(admitted(), false)
			env.receipt = { ready = true, generation = 1 }
			env.bound.lshift = "enter"
			helpers.assert_eq(admitted(), false)
			env.bound.lshift, env.no_guard = "alt_tab_monitor", true
			helpers.assert_eq(world.M.run_window_switch("tap_hold__lshift"), nil)
		end)
	end)

	helpers.it("needs the key pair's guard at start and afterwards", function()
		capturing(shortcuts_config("key_combination_taps", "alt_tab_monitor"), function(world, env)
			env.bound.k = "alt_tab_monitor"
			local admitted = world.M.run_window_switch("combination__k")
			helpers.assert_eq(admitted(), true)
			env.guard = false
			helpers.assert_eq(admitted(), false)
			helpers.assert_eq(world.M.run_window_switch("combination__k"), nil)
			env.guard, env.no_guard = true, true
			helpers.assert_eq(world.M.run_window_switch("combination__k"), nil)
		end)
	end)

	helpers.it("refuses a switch nothing persisted, bound or confirms", function()
		capturing(shortcuts_config("keyboard", "enter"), function(world, env)
			env.bound.k = "enter"
			helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil, "another action")
			env.bound.k = "alt_tab_monitor"
			helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil, "the file stores another")
			helpers.assert_eq(world.M.run_window_switch(12), nil)
			write_file(env.path, "[broken\n")
			helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil)
		end)
		World.run({ modules = { ["shortcuts.adapters.window_switch"] = { new = function(capture)
			return { run = function(binding) return capture(binding) end }
		end } } }, function(world)
			helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil, "no persisted configuration")
		end)
	end)
end)

helpers.describe("capture: what the file says is not enough", function()
	helpers.it("refuses a binding the running configuration no longer runs", function()
		for _, action in ipairs({ "run_program", "alt_tab_monitor" }) do
			capturing(shortcuts_config("keyboard", action), function(world, env)
				env.bound.k = "enter"
				helpers.assert_true(world.M.set_action_parameter("keyboard__k", "run_program", SCALAR))
				local start = action == "run_program" and world.M.run_program or world.M.run_window_switch
				helpers.assert_eq(start("keyboard__k"), nil, action)
			end)
		end
	end)

	helpers.it("refuses a family whose owner cannot answer", function()
		capturing(shortcuts_config("keyboard", "alt_tab_monitor"), function(world)
			package.loaded["shortcuts.engine.keyboard_shortcuts"] = {}
			helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil)
			package.loaded["shortcuts.engine.keyboard_shortcuts"] = 12
			helpers.assert_eq(world.M.run_window_switch("keyboard__k"), nil)
		end)
	end)

	helpers.it("starts a key pair's chord under the chord's own guard", function()
		capturing("[mod_combos.config.k]\ncombo = \"alt_tab_monitor\"\n", function(world, env)
			env.bound.k, env.bound.chord_k = "enter", "alt_tab_monitor"
			local admitted = world.M.run_window_switch("combination__k")
			helpers.assert_eq(admitted(), true)
			env.chord_guard = false
			helpers.assert_eq(admitted(), false)
			helpers.assert_eq(world.M.run_window_switch("combination__k"), nil)
		end)
	end)
end)
