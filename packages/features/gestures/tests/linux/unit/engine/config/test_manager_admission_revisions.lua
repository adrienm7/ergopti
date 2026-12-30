--- tests/unit/gestures/engine/config/test_manager_admission_revisions.lua

--- ==============================================================================
--- MODULE: Gesture Admission Revisions
--- DESCRIPTION:
--- Work admitted before a configuration change stays refused after it, however
--- many changes follow, and no change is published while the native window
--- switch cannot be retired.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local PROGRAM = '{"version":1,"executable":"/usr/bin/true","arguments":[]}'
local PROGRAM_OWNER = "gestures.engine.program_owner"
local WINDOW = "shortcuts.adapters.window_switch"
local STORED = '[gestures]\ntap_3 = "run_program"\n'

--- A program owner whose run is the manager's own admission.
local function program_stub()
	return {
		available = function() return true end,
		new = function(capture)
			return { run = capture, stop = function() return true end }
		end,
	}
end

--- Applies the current assignments, or parameters, under a transaction token.
local function transaction(manager, apply, snapshot)
	local owner = {}
	assert(manager.acquire_parameter_configuration(owner))
	assert(manager[apply](owner, manager[snapshot](owner)))
	assert(manager.release_parameter_configuration(owner))
end

--- Changes that leave the stored program and its file exactly as they were.
local UNCHANGING = {
	{ "a scope state", function(manager) assert(manager.apply_scope_state(manager.capture_scope_state())) end },
	{ "the same assignment", function(manager) assert(manager.set_action("tap_3", "run_program")) end },
	{ "applied assignments", function(manager)
		transaction(manager, "apply_parameter_configuration_actions", "parameter_configuration_actions_snapshot")
	end },
	{ "the same parameter", function(manager)
		assert(manager.set_action_parameter("tap_3", "run_program", PROGRAM))
	end },
	{ "applied parameters", function(manager)
		transaction(manager, "apply_parameter_configuration", "parameter_configuration_snapshot")
	end },
}

--- Changes that keep the parameter map and the delivery lease untouched.
local KEEPING_PARAMETERS = {
	{ "an assignment", function(manager) assert(manager.set_action("tap_2", "enter")) end },
	{ "a reset", function(manager) assert(manager.reset_defaults()) end },
	{ "a clear", function(manager) assert(manager.disable_all_actions()) end },
	{ "a restart", function(manager) manager.init({ enabled = false }) end },
}

helpers.describe("gestures: an admission never comes back", function()
	for index, first in ipairs(UNCHANGING) do
		local second = UNCHANGING[index % #UNCHANGING + 1]
		helpers.it("stays refused after " .. first[1] .. " and then " .. second[1], function()
			Fixture.with_config(STORED, function(path)
				Fixture.with_manager({ stubs = { [PROGRAM_OWNER] = program_stub() },
					init = { persist = true, config_path = path } }, function(manager)
					assert(manager.set_action_parameter("tap_3", "run_program", PROGRAM))
					local _, admitted = manager.run_program("tap_3")
					helpers.assert_eq(admitted(), true)
					first[2](manager)
					helpers.assert_eq(admitted(), false, "after " .. first[1])
					second[2](manager)
					helpers.assert_eq(admitted(), false, "after " .. second[1])
				end)
			end)
		end)
	end

	for index, first in ipairs(KEEPING_PARAMETERS) do
		local second = KEEPING_PARAMETERS[index % #KEEPING_PARAMETERS + 1]
		helpers.it("withdraws delivery through " .. first[1] .. " and then " .. second[1], function()
			Fixture.with_manager({}, function(manager)
				local guard = manager.capture_parameter_delivery_guard()
				first[2](manager)
				helpers.assert_eq(guard(), false, "after " .. first[1])
				second[2](manager)
				helpers.assert_eq(guard(), false, "after " .. second[1])
			end)
		end)
	end

	helpers.it("does not match a document changed twice during the comparison", function()
		Fixture.with_manager({}, function(manager)
			local url = "https://example.org"
			manager.set_action_parameter("tap_3", "open_url", url)
			local document = { gesture_parameters = { tap_3__open_url = url } }
			local changed = false
			helpers.assert_eq(manager.parameter_configuration_matches(nil, document, function()
				if not changed then
					changed = true
					manager.set_action("tap_2", "enter")
					manager.reset_defaults()
				end
				return true
			end), false)
		end)
	end)
end)

--- A window switch owner with one native operation it may fail to settle.
local function window_world()
	local world = { pending = false, settles = false, stays = false }
	world.stub = { available = function() return true end, new = function()
		return {
			has_pending = function() return world.pending end,
			invalidate = function()
				if world.settles and not world.stays then world.pending = false end
				return world.settles
			end,
			stop = function() return true end,
		}
	end }
	return world
end

helpers.describe("gestures: nothing changes while the window switch cannot be retired", function()
	for _, case in ipairs({
		{ name = "refuses to retire", settles = false, stays = false },
		{ name = "is still running after retiring", settles = true, stays = true },
	}) do
		helpers.it("refuses every change when the operation " .. case.name, function()
			local world = window_world()
			Fixture.with_manager({ stubs = { [WINDOW] = world.stub } }, function(manager)
				local state = manager.capture_scope_state()
				state.actions.tap_3 = "enter"
				world.pending, world.settles, world.stays = true, case.settles, case.stays
				helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
				helpers.assert_eq(manager.apply_scope_state(state), false)
				helpers.assert_eq(manager.acquire_parameter_configuration({}), false)
				helpers.assert_eq(manager.get_action("tap_3"), "none")
			end)
		end)

		helpers.it("refuses a transaction's maps when the operation " .. case.name, function()
			local world = window_world()
			Fixture.with_manager({ stubs = { [WINDOW] = world.stub } }, function(manager)
				local owner = {}
				assert(manager.acquire_parameter_configuration(owner))
				local actions = manager.parameter_configuration_actions_snapshot(owner)
				actions.tap_3 = "enter"
				world.pending, world.settles, world.stays = true, case.settles, case.stays
				helpers.assert_eq(manager.apply_parameter_configuration_actions(owner, actions), false)
				helpers.assert_eq(manager.apply_parameter_configuration(owner,
					{ tap_3__open_url = "https://example.org" }), false)
				helpers.assert_eq(manager.get_action("tap_3"), "none")
				helpers.assert_eq(manager.get_all_action_parameters(), {})
			end)
		end)
	end

	helpers.it("retires a settling operation and publishes", function()
		local world = window_world()
		Fixture.with_manager({ stubs = { [WINDOW] = world.stub } }, function(manager)
			world.pending, world.settles = true, true
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
		end)
	end)
end)

helpers.describe("gestures: an owned configuration refuses before reaching the writer", function()
	for name, change in pairs({
		assignment = function(manager) return manager.set_action("tap_3", "enter") end,
		parameter = function(manager)
			return manager.set_action_parameter("tap_3", "open_url", "https://example.org")
		end,
		mode = function(manager) return manager.set_mode("swipe_3_left", "incremental") end,
	}) do
		helpers.it("refuses a " .. name .. " without reporting a failed write", function()
			Fixture.with_manager({}, function(manager, logs)
				assert(manager.acquire_parameter_configuration({}))
				helpers.assert_eq(change(manager), false)
				helpers.assert_eq(Fixture.logged(logs, "error", "not persisted"), false)
			end)
		end)
	end
end)
