--- tests/unit/gestures/engine/config/test_manager_scope_lifecycle.lua

--- ==============================================================================
--- MODULE: Gesture Scope State And Daemon Ports
--- DESCRIPTION:
--- What a captured click obligation and a scope state do once the touchpad was
--- lost, and what the manager takes from the daemon's clock and shortcuts.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local HOLDS = "gestures.engine.click_hold"
local READER = "platform.input.evdev_reader"
local FINDER = "gestures.adapters.touchpad_finder"
local SCOPE = "gestures.engine.scope"

--- A click-hold owner recording which holds it was asked to retire, and did.
local function clicks()
	local record = { captured = {}, retired = {} }
	local holds = setmetatable({
		capture_binding_retirement = function(button, slot)
			record.captured[#record.captured + 1] = tostring(button) .. ":" .. slot
			return function() record.retired[#record.retired + 1] = tostring(button) .. ":" .. slot end
		end,
		retire_binding = function() end,
	}, { __index = function() return function() return function() end end end })
	record.stubs = { [HOLDS] = { new = function() return holds end } }
	return record
end

local function with_clicks(body)
	local record = clicks()
	Fixture.with_manager({ stubs = record.stubs }, function(manager, logs)
		assert(manager.set_action("tap_2", "left_click_toggle"))
		assert(manager.set_action("tap_3", "right_click_toggle"))
		assert(manager.set_action("tap_4", "enter"))
		body(manager, record, logs)
	end)
end

helpers.describe("gestures: a captured click obligation", function()
	helpers.it("asks only for the holds of click toggle bindings", function()
		with_clicks(function(manager, record, logs)
			manager.capture_scope_click_retirement()(true)
			table.sort(record.captured)
			helpers.assert_eq(record.captured, { "1:tap_2", "3:tap_3" })
			helpers.assert_eq(Fixture.logged(logs, "error", "click cleanup"), false)
		end)
	end)

	helpers.it("retires nothing once it was finished, whatever changed since", function()
		with_clicks(function(manager, record)
			local finish = manager.capture_scope_click_retirement()
			finish(false)
			assert(manager.set_action("tap_2", "enter"))
			finish(true)
			helpers.assert_eq(record.retired, {})
		end)
	end)

	helpers.it("retires the right click a committed transaction unbound", function()
		with_clicks(function(manager, record)
			local owner = {}
			assert(manager.acquire_parameter_configuration(owner))
			local receipt = manager.capture_click_configuration(owner, "tap_3")
			local actions = manager.parameter_configuration_actions_snapshot(owner)
			actions.tap_3 = "enter"
			assert(manager.apply_parameter_configuration_actions(owner, actions))
			assert(manager.seal_click_configuration(owner, receipt))
			manager.commit_click_configuration(owner, receipt)
			helpers.assert_eq(record.retired, { "3:tap_3" })
		end)
	end)

	helpers.it("does not keep an abandoned receipt", function()
		with_clicks(function(manager)
			local owner = {}
			assert(manager.acquire_parameter_configuration(owner))
			local probe = setmetatable({ manager.capture_click_configuration(owner, "tap_2") }, { __mode = "v" })
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(probe[1])
		end)
	end)
end)

--- A manager that lost the touchpad it was reading, on a clock the test moves.
local function with_lost_touchpad(body, own_clock)
	local world = { clock = 1000, listed = 0, pad = nil }
	local stubs = {
		[READER] = {
			TOUCHPAD = "touchpad",
			open = function() return world.opens == true end,
			drain = function() return 0, "fatal" end,
			close = function() return true end,
		},
		[FINDER] = {
			list = function() world.listed = world.listed + 1; return {} end,
			find = function()
				if world.pad then return world.pad end
				return nil, "none"
			end,
			read_resolution = function() return nil end,
			read_axes = function() return nil end,
		},
	}
	local init = {}
	if not own_clock then init.now_sec = function() return world.clock end end
	Fixture.with_manager({ stubs = stubs, init = init },
		function(manager, logs)
			manager._test_begin_reading({})
			assert(manager.enable())
			manager.pump()
			assert(not manager.is_reading())
			body(manager, world, logs)
		end)
end

helpers.describe("gestures: a scope state while the touchpad is away", function()
	helpers.it("applies and waits for the touchpad", function()
		with_lost_touchpad(function(manager)
			local state = manager.capture_scope_state()
			state.actions.tap_3 = "enter"
			helpers.assert_eq(manager.apply_scope_state(state), true)
			helpers.assert_eq(manager.get_action("tap_3"), "enter")
		end)
	end)

	helpers.it("is refused when a listed touchpad cannot be opened", function()
		with_lost_touchpad(function(manager, world)
			local state = manager.capture_scope_state()
			state.actions.tap_3 = "enter"
			world.pad = { path = "/dev/input/event-test", name = "Pad", max_fingers = 5 }
			helpers.assert_eq(manager.apply_scope_state(state), false)
			helpers.assert_eq(manager.get_action("tap_3"), "none")
		end)
	end)

	helpers.it("is refused when the reader only claims to have started", function()
		Fixture.with_manager({}, function(manager)
			local state = manager.capture_scope_state()
			state.enabled, state.reading = true, true
			manager.start_reading = function() return true end
			helpers.assert_eq(manager.apply_scope_state(state), false)
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)

	helpers.it("keeps its own clock when the daemon gives none", function()
		with_lost_touchpad(function(manager, world)
			local ok, failure = pcall(manager.pump)
			helpers.assert_true(ok, tostring(failure))
			helpers.assert_eq(world.listed, 0, "the next look is not due yet")
		end, true)
	end)

	helpers.it("looks again on the daemon's clock", function()
		with_lost_touchpad(function(manager, world)
			manager.pump()
			helpers.assert_eq(world.listed, 0)
			world.clock = world.clock + 3600
			manager.pump()
			helpers.assert_eq(world.listed, 1)
		end)
	end)
end)

helpers.describe("gestures: what the daemon hands the manager", function()
	helpers.it("lets a window's shortcut answer its opening action", function()
		local toggles = {}
		Fixture.with_manager({ init = { window_shortcuts = {
			metrics_typing = function(toggle) toggles[#toggles + 1] = type(toggle) end,
		} } }, function(manager)
			helpers.assert_eq(manager.execute_action("open_metrics_typing"), true)
			helpers.assert_eq(toggles, { "function" })
		end)
	end)

	helpers.it("starts with no options at all", function()
		Fixture.with_manager({ init = false }, function(manager)
			manager.start_reading = function() return false, "no_touchpad" end
			local ok, failure = pcall(manager.init)
			helpers.assert_true(ok, tostring(failure))
		end)
	end)

	helpers.it("applies a stored mode that differs from the default", function()
		Fixture.with_manager({ init = false }, function(manager)
			local slot = "swipe_3_left"
			local other = manager.DEFAULT_MODES[slot] == manager.MODE_SINGLE
				and manager.MODE_INCREMENTAL or manager.MODE_SINGLE
			Fixture.with_config("[gestures.modes]\n" .. slot .. ' = "' .. other .. '"\n', function(path)
				manager.init({ enabled = false, persist = true, config_path = path })
				helpers.assert_eq(manager.get_mode(slot), other)
			end)
		end)
	end)

	helpers.it("reports no refusal for a scope that commits", function()
		local scope = { new = function()
			return { apply = function() return true end, release = function() end, pending = function() return false end }
		end }
		Fixture.with_manager({ stubs = { [SCOPE] = scope },
			init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager, logs)
			helpers.assert_eq(manager.apply_scope("clear"), true)
			helpers.assert_eq(Fixture.logged(logs, "error", "was refused"), false)
		end)
	end)
end)
