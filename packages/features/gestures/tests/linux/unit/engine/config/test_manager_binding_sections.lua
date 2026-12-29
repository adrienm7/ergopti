--- tests/unit/gestures/engine/config/test_manager_binding_sections.lua

--- ==============================================================================
--- MODULE: Gesture Binding Sections
--- DESCRIPTION:
--- A gesture, tap-hold, keyboard, script, tap-key, pair or chord binding is read
--- from its own section and owner, and runs a user's program only while that
--- owner and the stored file both still name it.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local PROGRAM = '{"version":1,"executable":"/usr/bin/true","arguments":[]}'
local OTHER = '{"version":1,"executable":"/usr/bin/false","arguments":[]}'

--- The owners each binding family is read from, and what they were asked.
local function owners()
	local world = { actions = {}, chords = {}, guards = {} }
	local function provider(family)
		return { get_action = function(id) return world.actions[family .. ":" .. id] end }
	end
	local combinations = provider("combination")
	combinations.get_chord = function(id) return world.chords[id] end
	combinations.capture_action = function(binding)
		return world.guards.tap and function() return world.guards.tap(binding) end
	end
	combinations.capture_chord = function(binding)
		return world.guards.chord and function() return world.guards.chord(binding) end
	end
	local tap_hold = { get_tap_action = function(id) return world.actions["tap_hold:" .. id] end }
	world.stubs = {
		["shortcuts.engine.keyboard_shortcuts"] = provider("keyboard"),
		["shortcuts.engine.script_chords"] = provider("script"),
		["shortcuts.engine.tap_keys"] = provider("tap_key"),
		["shortcuts.engine.key_combinations"] = combinations,
		["tap_hold.engine.manager"] = tap_hold,
		["gestures.engine.program_owner"] = {
			available = function() return true end,
			new = function(capture)
				return { run = capture, stop = function() return true end }
			end,
		},
	}
	return world
end

local STORED = [==[
[gestures]
tap_3 = "run_program"

[shortcuts.keyboard]
ctrl_k = "run_program"

[shortcuts.script_control]
altgr_x = "run_program"

[shortcuts.tap_keys]
key_y = "run_program"

[shortcuts.tap_hold]
CapsLock = "run_program"

[shortcuts.key_combination_taps]
pair_a = "run_program"

[mod_combos.config.pair_b]
combo = "run_program"
]==]

local BINDINGS = {
	{ "tap_3" }, { "keyboard__ctrl_k", "keyboard:ctrl_k" }, { "script__altgr_x", "script:altgr_x" },
	{ "tap_key__key_y", "tap_key:key_y" }, { "tap_hold__CapsLock", "tap_hold:CapsLock" },
	{ "combination__pair_a", "combination:pair_a" }, { "combination__pair_b" },
}

--- Runs a body with every family bound to the same program in a real file.
local function with_bindings(body, init)
	local world = owners()
	for _, row in ipairs(BINDINGS) do
		if row[2] then world.actions[row[2]] = "run_program" end
	end
	world.chords.pair_b = "run_program"
	world.guards.tap = function() return true end
	world.guards.chord = function() return true end
	Fixture.with_config(STORED, function(path, read)
		local options = { persist = true, config_path = path }
		for key, value in pairs(init or {}) do options[key] = value end
		Fixture.with_manager({ stubs = world.stubs, init = options }, function(manager)
			for _, row in ipairs(BINDINGS) do
				helpers.assert_eq(manager.set_action_parameter(row[1], "run_program", PROGRAM), true, row[1])
			end
			body(manager, world, path, read)
		end)
	end)
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

helpers.describe("gestures: every binding family is read from its own section", function()
	helpers.it("starts the stored program for each family", function()
		with_bindings(function(manager)
			for _, row in ipairs(BINDINGS) do
				local scalar, admitted = manager.run_program(row[1])
				helpers.assert_eq(scalar, PROGRAM, row[1])
				helpers.assert_eq(admitted(), true, row[1])
			end
		end)
	end)

	helpers.it("starts nothing when the owner runs another action", function()
		with_bindings(function(manager, world)
			for _, row in ipairs(BINDINGS) do
				if row[2] then world.actions[row[2]] = "enter" end
			end
			world.chords.pair_b = "enter"
			manager.set_action("tap_3", "enter")
			for _, row in ipairs(BINDINGS) do helpers.assert_nil(manager.run_program(row[1]), row[1]) end
			helpers.assert_nil(manager.run_program("unknown__x"))
			helpers.assert_nil(manager.run_program(nil))
		end)
	end)

	helpers.it("starts nothing for a pair or chord whose owner gives no valid guard", function()
		with_bindings(function(manager, world)
			world.guards.tap, world.guards.chord = nil, function() return false end
			helpers.assert_nil(manager.run_program("combination__pair_a"))
			helpers.assert_nil(manager.run_program("combination__pair_b"))
		end)
	end)
end)

helpers.describe("gestures: a running program keeps its admission only while nothing moved", function()
	helpers.it("withdraws admission when the pair owner, the file or the value changes", function()
		with_bindings(function(manager, world, path, read)
			local open = true
			world.guards.tap = function() return open end
			local _, pair = manager.run_program("combination__pair_a")
			helpers.assert_eq(pair(), true)
			open = false
			helpers.assert_eq(pair(), false)

			local _, gesture = manager.run_program("tap_3")
			local before = read()
			write(path, before .. "\n# edited elsewhere\n")
			helpers.assert_eq(gesture(), false)
			write(path, before)
			helpers.assert_eq(gesture(), true)
			helpers.assert_eq(manager.set_action_parameter("tap_3", "run_program", OTHER), true)
			helpers.assert_eq(gesture(), false, "a newer revision")
		end)
	end)

	helpers.it("withdraws admission while another transaction owns the configuration", function()
		with_bindings(function(manager)
			local _, admitted = manager.run_program("keyboard__ctrl_k")
			local owner = {}
			helpers.assert_eq(manager.acquire_parameter_configuration(owner), true)
			helpers.assert_eq(admitted(), false)
			helpers.assert_nil(manager.run_program("keyboard__ctrl_k"))
			manager.release_parameter_configuration(owner)
		end)
	end)

	helpers.it("withdraws admission while the daemon is paused or cannot tell", function()
		local state = false
		with_bindings(function(manager)
			local _, admitted = manager.run_program("tap_3")
			helpers.assert_eq(admitted(), true)
			state = true
			helpers.assert_eq(admitted(), false)
			state = "raise"
			helpers.assert_eq(admitted(), false)
		end, { is_paused = function()
			if state == "raise" then error("pause unknown") end
			return state
		end })
	end)

	helpers.it("starts nothing without persistence, a stored value or a matching file", function()
		with_bindings(function(manager, _, path)
			write(path, "[gestures]\ntap_3 = \"enter\"\n")
			helpers.assert_nil(manager.run_program("tap_3"), "the file names another action")
			os.remove(path)
			helpers.assert_nil(manager.run_program("tap_3"), "the file is gone")
		end)
		local world = owners()
		Fixture.with_manager({ stubs = world.stubs }, function(manager)
			manager.set_action("tap_3", "run_program")
			manager.set_action_parameter("tap_3", "run_program", PROGRAM)
			helpers.assert_nil(manager.run_program("tap_3"))
		end)
	end)
end)
