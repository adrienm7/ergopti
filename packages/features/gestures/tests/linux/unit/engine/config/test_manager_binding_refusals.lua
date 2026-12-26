--- tests/unit/gestures/engine/config/test_manager_binding_refusals.lua

--- ==============================================================================
--- MODULE: Gesture Binding Refusals
--- DESCRIPTION:
--- A slot keeps only an assignable action with a valid value, and a write is
--- refused while another owner holds the configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local URL = "https://example.org"
local PROGRAM_BINDINGS = "settings.engine.preferences.program_binding_transaction"

--- Every public write, with the arguments of an otherwise valid change.
local function writes(manager)
	return {
		action = function() return manager.set_action("tap_3", "enter") end,
		parameter = function() return manager.set_action_parameter("tap_3", "open_url", URL) end,
		mode = function() return manager.set_mode("swipe_3_left", "incremental") end,
		sensitivity = function() return manager.set_sensitivity("swipe_3_left", 7) end,
		reset = function() return manager.reset_defaults() end,
		clear = function() return manager.disable_all_actions() end,
		enable = function() return manager.enable() end,
		disable = function() return manager.disable() end,
		master = function() return manager.set_enabled(false) end,
		init = function() return manager.init({ enabled = false }) end,
	}
end

local function assert_every_write_refused(manager)
	for name, write in pairs(writes(manager)) do
		helpers.assert_eq(write(), false, name .. " must be refused")
	end
	helpers.assert_eq(manager.get_action("tap_3"), "none")
	helpers.assert_eq(manager.get_action_parameter("tap_3", "open_url"), "")
end

helpers.describe("gestures: a configuration owned by another writer refuses every change", function()
	helpers.it("refuses while a parameter transaction holds it, and accepts after release", function()
		Fixture.with_manager({}, function(manager)
			local owner = {}
			helpers.assert_eq(manager.acquire_parameter_configuration(owner), true)
			assert_every_write_refused(manager)
			helpers.assert_eq(manager.release_parameter_configuration(owner), true)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
		end)
	end)

	helpers.it("refuses while a click retirement fence is up", function()
		Fixture.with_manager({}, function(manager)
			local finish = manager.capture_scope_click_retirement()
			helpers.assert_eq(type(finish), "function")
			assert_every_write_refused(manager)
			helpers.assert_nil(manager.capture_scope_click_retirement(), "one fence at a time")
			helpers.assert_eq(manager.acquire_parameter_configuration({}), false)
			finish(false)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
		end)
	end)

	helpers.it("refuses while a program binding is being published, except to its owner", function()
		local owner = {}
		local bindings = {
			pending = function() return true end,
			owns = function(candidate) return candidate == owner end,
		}
		Fixture.with_manager({}, function(manager)
			local previous = package.loaded[PROGRAM_BINDINGS]
			package.loaded[PROGRAM_BINDINGS] = bindings
			local ok, failure = pcall(function()
				assert_every_write_refused(manager)
				helpers.assert_eq(manager.acquire_parameter_configuration({}), false)
				helpers.assert_eq(manager.acquire_parameter_configuration(owner), true)
				manager.release_parameter_configuration(owner)
			end)
			package.loaded[PROGRAM_BINDINGS] = previous
			if not ok then error(failure, 0) end
		end)
	end)
end)

helpers.describe("gestures: a refused value leaves the old binding", function()
	helpers.it("refuses an unknown slot, a non-text slot or action, and an unknown action", function()
		Fixture.with_manager({}, function(manager, logs)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
			helpers.assert_eq(manager.set_action("tap_9", "enter"), false)
			helpers.assert_true(Fixture.logged(logs, "warn", "Unknown gesture slot: tap_9"))
			helpers.assert_eq(manager.set_action(nil, "enter"), false)
			helpers.assert_eq(manager.set_action("tap_3", nil), false)
			helpers.assert_true(Fixture.logged(logs, "error", "must be strings"))
			helpers.assert_eq(manager.set_action("tap_3", "no_such_action"), false)
			helpers.assert_true(Fixture.logged(logs, "warn", "Refusing unknown action 'no_such_action' for slot 'tap_3'"))
			helpers.assert_nil(manager.get_action("tap_9"))
			helpers.assert_eq(manager.get_action("tap_3"), "enter")
			helpers.assert_eq(manager.set_action("tap_3", "none"), true, "none is a valid binding")
			helpers.assert_eq(manager.get_action("tap_3"), "none")
		end)
	end)

	helpers.it("refuses an invalid value, a non-parameter action and a retired binding", function()
		Fixture.with_manager({}, function(manager)
			helpers.assert_eq(manager.set_action_parameter("tap_3", "open_url", URL), true)
			helpers.assert_eq(manager.set_action_parameter("tap_3", "open_url", "ftp://x"), false)
			helpers.assert_eq(manager.set_action_parameter("removed_slot", "open_url", URL), false)
			helpers.assert_eq(manager.get_action_parameter("tap_3", "open_url"), URL)
			helpers.assert_eq(manager.get_all_action_parameters(), { tap_3__open_url = URL })
		end)
	end)

	helpers.it("accepts only a swipe slot's mode and a step in range", function()
		Fixture.with_manager({}, function(manager, logs)
			helpers.assert_eq(manager.get_mode("swipe_3_left"), manager.DEFAULT_MODES.swipe_3_left)
			helpers.assert_nil(manager.get_mode("tap_3"))
			helpers.assert_nil(manager.get_sensitivity("tap_3"))
			helpers.assert_eq(manager.set_mode("tap_3", "x1"), false)
			helpers.assert_eq(manager.set_mode("swipe_3_left", "double"), false)
			helpers.assert_eq(manager.set_sensitivity("tap_3", 7), false)
			helpers.assert_eq(manager.set_sensitivity("swipe_3_left", "wide"), false)
			helpers.assert_true(Fixture.logged(logs, "warn", "Refusing gesture step 'wide' for 'swipe_3_left'"))
			helpers.assert_eq(manager.set_mode("swipe_3_left", "incremental"), true)
			helpers.assert_eq(manager.get_mode("swipe_3_left"), "incremental")
			helpers.assert_eq(manager.set_mode("swipe_3_left", "x1"), true)
			helpers.assert_eq(manager.get_mode("swipe_3_left"), "x1")
			helpers.assert_eq(manager.set_sensitivity("swipe_3_left", 7), true)
			helpers.assert_eq(manager.get_sensitivity("swipe_3_left"), 7)
		end)
	end)
end)

helpers.describe("gestures: an unpersisted change leaves the old binding", function()
	local writer_module = "core.text.engine.toml_codec.writer"
	local function refusing(verdict)
		return {
			read_classified = require(writer_module).read_classified,
			batch_write = function()
				if verdict == "raise" then error("disk gone") end
				return false, "disk full"
			end,
		}
	end
	for _, verdict in ipairs({ "refuse", "raise" }) do
		helpers.it("keeps every setting when the writer does: " .. verdict, function()
			Fixture.with_config(nil, function(path)
				Fixture.with_manager({ stubs = { [writer_module] = refusing(verdict) },
					init = { persist = true, config_path = path } }, function(manager, logs)
					local mode, step = manager.get_mode("swipe_3_left"), manager.get_sensitivity("swipe_3_left")
					helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
					helpers.assert_eq(manager.set_action_parameter("tap_3", "open_url", URL), false)
					helpers.assert_eq(manager.set_mode("swipe_3_left", mode == "x1" and "incremental" or "x1"), false)
					helpers.assert_eq(manager.set_sensitivity("swipe_3_left", step + 1), false)
					helpers.assert_eq(manager.get_action("tap_3"), "none")
					helpers.assert_eq(manager.get_action_parameter("tap_3", "open_url"), "")
					helpers.assert_eq(manager.get_mode("swipe_3_left"), mode)
					helpers.assert_eq(manager.get_sensitivity("swipe_3_left"), step)
					helpers.assert_true(Fixture.logged(logs, "error",
						verdict == "refuse" and "disk full" or "disk gone"))
				end)
			end)
		end)
	end

	helpers.it("does not put a program's value in the log", function()
		Fixture.with_config(nil, function(path)
			Fixture.with_manager({ stubs = { [writer_module] = refusing("refuse") },
				init = { persist = true, config_path = path } }, function(manager, logs)
				local value = '{"version":1,"executable":"/usr/bin/true","arguments":[]}'
				helpers.assert_eq(manager.validate_action_parameter("run_program", value), true)
				helpers.assert_eq(manager.set_action_parameter("tap_3", "run_program", value), false)
				helpers.assert_true(Fixture.logged(logs, "error", "private user program configuration"))
				helpers.assert_eq(Fixture.logged(logs, "error", "disk full"), false)
			end)
		end)
	end)

	helpers.it("refuses an empty batch, and a manager with no configuration path", function()
		Fixture.with_config(nil, function(path)
			Fixture.with_manager({ init = { persist = true, config_path = path } }, function(manager, logs)
				helpers.assert_eq(manager._persist_updates({}), false)
				helpers.assert_eq(manager._persist_updates(nil), false)
				helpers.assert_true(Fixture.logged(logs, "error", "update batch is empty or invalid"))
			end)
		end)
		Fixture.with_manager({ init = { persist = true, config_path = "" } }, function(manager, logs)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
			helpers.assert_true(Fixture.logged(logs, "error", "config path is unavailable"))
		end)
	end)
end)
