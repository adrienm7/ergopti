--- tests/unit/gestures/engine/config/test_manager_startup_state.lua

--- ==============================================================================
--- MODULE: Gesture Startup State
--- DESCRIPTION:
--- What the gesture manager refuses at load, the state it holds before and
--- after it starts, and what it takes from the daemon and the stored file.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local CATALOGUE = "_generated.action_catalogue"
local EMIT = "_generated.gesture_emit_actions"
local FINDER = "gestures.adapters.touchpad_finder"
local HOLDS = "gestures.engine.click_hold"
local CONFLICTS = "gestures.ui.conflicts"

--- A finder double for a machine without a touchpad, counting its searches.
local function no_touchpad()
	local record = { searches = 0 }
	record.stub = {
		find = function() record.searches = record.searches + 1; return nil, "none" end,
		read_resolution = function() return nil end,
		read_axes = function() return nil end,
	}
	return record
end

--- The generated catalogue with its slot families replaced.
local function catalogue_with(single)
	local real = require(CATALOGUE)
	local copy = {}
	for key, value in pairs(real) do copy[key] = value end
	copy.slots = { single = single, axis = real.slots.axis }
	return copy
end

--- The message a manager raises when it loads over this catalogue.
local function load_failure(catalogue)
	local ok, failure = pcall(Fixture.with_manager,
		{ stubs = { [CATALOGUE] = catalogue }, init = false }, function() end)
	helpers.assert_eq(ok, false, "the manager must not load")
	return tostring(failure)
end

helpers.describe("gestures: a broken generated table is named at load", function()
	helpers.it("loads without the emitted actions and says they will not fire", function()
		Fixture.with_manager({ stubs = { [EMIT] = "broken" }, init = false }, function(manager, logs)
			helpers.assert_true(Fixture.logged(logs, "error", "gesture_emit_actions.lua is missing or invalid"))
			helpers.assert_nil(manager.emit_combo_for("copy"))
			helpers.assert_eq(manager.runnable_action_ids()[1] ~= nil, true)
		end)
	end)

	helpers.it("refuses a catalogue that is not a table, by name", function()
		local failure = load_failure(true)
		helpers.assert_true(failure:find("action_catalogue.lua is missing or invalid", 1, true) ~= nil, failure)
	end)

	local nonempty = "generated gesture single slots must be a nonempty dense string array"
	for name, single in pairs({
		empty = {},
		["holding an empty name"] = { "tap_2", "" },
		["holding a name that starts with the key separator"] = { "tap_2", "__tap" },
	}) do
		helpers.it("refuses a slot family " .. name, function()
			local failure = load_failure(catalogue_with(single))
			helpers.assert_true(failure:find(nonempty, 1, true) ~= nil, failure)
		end)
	end

	helpers.it("refuses a slot family with a hole at its start", function()
		local failure = load_failure(catalogue_with({ [2] = "tap_2", [3] = "tap_3" }))
		helpers.assert_true(failure:find("generated gesture single slots must be dense", 1, true) ~= nil, failure)
	end)

	helpers.it("loads without modifier chords when the shared file lists no keys", function()
		local Paths = require("core.fs.engine.paths")
		local original = Paths.shared
		Fixture.with_config('{"platforms":{"linux":{"modifiers":[{"id":"ctrl","xdotool":"ctrl"}]}}}', function(path)
			Paths.shared = function(name)
				if name == "shortcuts/data/actions/modifier_chords.json" then return path end
				return original(name)
			end
			local ok, failure = pcall(Fixture.with_manager, { init = false }, function(manager)
				helpers.assert_eq(manager.is_assignable("ctrl_a"), false)
			end)
			Paths.shared = original
			helpers.assert_true(ok, tostring(failure))
		end)
	end)
end)

helpers.describe("gestures: the state before and after the daemon starts it", function()
	helpers.it("accepts no empty action id", function()
		Fixture.with_manager({ init = false }, function(manager)
			helpers.assert_eq(manager.is_assignable(""), false)
			helpers.assert_eq(manager.is_assignable("none"), true)
		end)
	end)

	helpers.it("offers no scope before a touchpad was ever read", function()
		local finder = no_touchpad()
		Fixture.with_manager({ init = false, stubs = { [FINDER] = finder.stub } }, function(manager)
			helpers.assert_eq(manager.scope_available(), false)
		end)
	end)

	for _, scoped in ipairs({ false, true }) do
		helpers.it("does not touch the touchpad while a transaction owns the configuration, "
			.. (scoped and "after a scope state" or "from the start"), function()
			local finder = no_touchpad()
			Fixture.with_manager({ stubs = { [FINDER] = finder.stub } }, function(manager)
				if scoped then assert(manager.apply_scope_state(manager.capture_scope_state())) end
				assert(manager.acquire_parameter_configuration({}))
				finder.searches = 0
				helpers.assert_eq({ manager.start_reading() }, { false })
				helpers.assert_eq(finder.searches, 0)
				manager._test_begin_reading({})
				helpers.assert_eq(manager.stop_reading(), false)
				helpers.assert_eq(manager.is_reading(), true)
			end)
		end)
	end

	helpers.it("runs the axis slot of the finger count for an unbound direction", function()
		local toggles = {}
		local holds = setmetatable({
			toggle = function(button, slot) toggles[#toggles + 1] = button .. ":" .. slot; return true end,
		}, { __index = function() return function() return function() end end end })
		Fixture.with_manager({ stubs = { [HOLDS] = { new = function() return holds end } } }, function(manager)
			manager._test_begin_reading({})
			assert(manager.enable())
			assert(manager.set_action("swipe_3_horiz", "left_click_toggle"))
			manager.dispatch_gesture({ fingers = 3, direction = "left", tap = false })
			helpers.assert_eq(toggles, { "1:swipe_3_horiz" })
		end)
	end)

	helpers.it("announces the start and its overlaps once it is ready", function()
		local notified = {}
		Fixture.with_manager({ stubs = { [CONFLICTS] = { notify_boot = function(manager)
			notified[#notified + 1] = manager
		end } } }, function(manager, logs)
			helpers.assert_eq(notified, { manager })
			helpers.assert_true(Fixture.logged(logs, "info", "Gestures manager initialised (enabled=false)."))
		end)
	end)

	helpers.it("takes empty options when it is given none", function()
		Fixture.with_manager({ init = false, stubs = { [FINDER] = no_touchpad().stub } }, function(manager)
			local ok, failure = pcall(manager.init, "options")
			helpers.assert_true(ok, tostring(failure))
		end)
	end)

	helpers.it("forgets the previous daemon's handlers and takes the new window shortcuts", function()
		Fixture.with_manager({ init = { action_handlers = { only_first = function() end } } }, function(manager)
			local function listed()
				for _, id in ipairs(manager.runnable_action_ids()) do
					if id == "only_first" then return true end
				end
				return false
			end
			helpers.assert_eq(listed(), true)
			manager.init({ enabled = false })
			helpers.assert_eq(listed(), false)
		end)
	end)
end)

helpers.describe("gestures: what the stored file gives the slots", function()
	local STORED = '[gestures.modes]\nswipe_3_left = "incremental"\n'

	helpers.it("applies a stored mode without calling the file legacy", function()
		Fixture.with_config(STORED, function(path)
			Fixture.with_manager({ init = { persist = true, config_path = path } }, function(manager, logs)
				helpers.assert_eq(manager.get_mode("swipe_3_left"), "incremental")
				helpers.assert_eq(Fixture.logged(logs, "info", "legacy"), false)
			end)
		end)
	end)

	helpers.it("reports nothing unreadable for an empty configuration path", function()
		Fixture.with_manager({ init = { persist = true, config_path = "" } }, function(_, logs)
			helpers.assert_eq(Fixture.logged(logs, "error", "Gesture configuration is unreadable"), false)
		end)
	end)
end)
