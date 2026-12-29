--- tests/unit/gestures/engine/config/test_manager_master_clicks.lua

--- ==============================================================================
--- MODULE: Gesture Master Click Release
--- DESCRIPTION:
--- Switching gestures off releases the clicks they hold only once the switch is
--- committed, and nothing is on before the daemon initializes the manager.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local WRITER = "core.text.engine.toml_codec.writer"

--- Runs a body over a persisted, reading manager that counts click releases.
local function switching(publish, body)
	local seen = { captured = 0, released = 0, fail = false, content = "old" }
	local holds = {
		retire_binding = function() end,
		capture_binding_retirement = function() return function() end end,
		capture_retirement = function()
			seen.captured = seen.captured + 1
			return function()
				if seen.fail then error("release refused") end
				seen.released = seen.released + 1
			end
		end,
	}
	local writer = {
		read_classified = function() return seen.content, "ok" end,
		prepare_batch = function() return true, nil, "new", { status = "ok", content = "old" } end,
		batch_write = function()
			if publish == "refuse" then return false, "disk full" end
			seen.content = "new"
			if publish == "lost" then error("lost acknowledgment") end
			return true
		end,
	}
	Fixture.with_manager({ stubs = { [WRITER] = writer,
		["gestures.engine.click_hold"] = { new = function() return holds end } },
		init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager, logs)
		seen.content = "old"
		manager.start_reading = function()
			manager._test_begin_reading({})
			return true
		end
		manager.enable()
		body(manager, seen, logs)
	end)
end

helpers.describe("gestures: the master switch releases held clicks only once committed", function()
	for _, publish in ipairs({ "accept", "lost" }) do
		helpers.it("releases them once when the disable is committed: " .. publish, function()
			switching(publish, function(manager, seen)
				helpers.assert_eq(manager.set_enabled(false), true)
				helpers.assert_eq({ seen.captured, seen.released }, { 1, 1 })
			end)
		end)
	end

	helpers.it("keeps them when the disable is refused", function()
		switching("refuse", function(manager, seen)
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(seen.released, 0)
		end)
	end)

	helpers.it("captures nothing when switching on", function()
		switching("accept", function(manager, seen)
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_eq({ seen.captured, seen.released }, { 0, 0 })
		end)
	end)

	helpers.it("logs a release that fails and still frees the configuration", function()
		switching("accept", function(manager, seen, logs)
			seen.fail = true
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_true(Fixture.logged(logs, "error", "Could not advance captured gesture click cleanup"))
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
		end)
	end)

	helpers.it("is off, unbound and unread before the daemon initializes it", function()
		Fixture.with_manager({ init = false }, function(manager)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(manager.is_reading(), false)
			helpers.assert_eq(manager.get_action("tap_3"), "none")
			helpers.assert_eq(manager.get_all_action_parameters(), {})
		end)
	end)
end)
