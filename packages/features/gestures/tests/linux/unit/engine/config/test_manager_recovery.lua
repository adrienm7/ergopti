--- tests/unit/gestures/engine/config/test_manager_recovery.lua

--- ==============================================================================
--- MODULE: Gesture Configuration Recovery
--- DESCRIPTION:
--- An unsettled master switch is finished or undone by the next scope, a window
--- switch still owned blocks every write, and each committed or refused change
--- is said in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local WRITER = "core.text.engine.toml_codec.writer"
local WINDOWS = "shortcuts.adapters.window_switch"
local URL = "https://example.org"

--- A master switch left unsettled: the write was lost and the file holds neither state.
local function unsettled(body)
	local file = { content = "old" }
	local writer = {
		read_classified = function()
			if file.unreadable then error("unreadable") end
			return file.content, "ok"
		end,
		prepare_batch = function() return true, nil, "new", { status = "ok", content = "old" } end,
		batch_write = function()
			file.content = "other"
			error("lost acknowledgment")
		end,
	}
	local scope = { new = function()
		return {
			apply = function() return true end,
			release = function() end,
			pending = function() return false end,
		}
	end }
	Fixture.with_manager({ stubs = { [WRITER] = writer, ["gestures.engine.scope"] = scope },
		init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager)
		file.content = "old"
		manager.start_reading = function()
			manager._test_begin_reading({})
			return true
		end
		manager.enable()
		helpers.assert_eq(manager.set_enabled(false), false)
		body(manager, file, require("settings.engine.scope.registry"))
	end)
end

local function pending_here(registry)
	for _, name in ipairs(registry.pending_names()) do
		if name == "gesture_scope" then return true end
	end
	return false
end

helpers.describe("gestures: an unsettled master switch is finished before the next scope", function()
	helpers.it("waits while the file matches neither state", function()
		unsettled(function(manager, file, registry)
			helpers.assert_eq(pending_here(registry), true)
			helpers.assert_eq({ manager.apply_scope("clear") }, { false, "gesture runtime rollback remains pending" })
			file.unreadable = true
			helpers.assert_eq(manager.apply_scope("clear"), false)
			helpers.assert_eq(pending_here(registry), true)
		end)
	end)

	for _, case in ipairs({ { bytes = "old", enabled = true }, { bytes = "new", enabled = false } }) do
		helpers.it("settles once the file holds the " .. case.bytes .. " state", function()
			unsettled(function(manager, file, registry)
				file.content = case.bytes
				helpers.assert_eq(manager.apply_scope("clear"), true)
				helpers.assert_eq(manager.is_enabled(), case.enabled)
				helpers.assert_eq(pending_here(registry), false)
			end)
		end)
	end
end)

helpers.describe("gestures: a window switch still owned blocks every write", function()
	helpers.it("refuses until the switch is retired", function()
		local window = { pending = true, retires = false }
		local owners = { new = function()
			return {
				has_pending = function() return window.pending end,
				invalidate = function()
					if window.retires then window.pending = false end
					return window.retires
				end,
				stop = function() return true end,
			}
		end }
		Fixture.with_manager({ stubs = { [WINDOWS] = owners },
			init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager)
			helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
			helpers.assert_eq(manager.set_action_parameter("tap_3", "open_url", URL), false)
			helpers.assert_eq(manager.acquire_parameter_configuration({}), false)
			helpers.assert_eq(manager.apply_scope_state(manager.capture_scope_state()), false)
			helpers.assert_eq({ manager.apply_scope("clear") }, { false, "native window retirement remains pending" })
			helpers.assert_eq(manager.get_action("tap_3"), "none")
			window.retires = true
			helpers.assert_eq(manager.acquire_parameter_configuration({}), true)
		end)
	end)
end)

helpers.describe("gestures: every change and refusal is said in the log", function()
	helpers.it("names each committed change", function()
		Fixture.with_manager({}, function(manager, logs)
			manager.set_action("tap_3", "enter")
			manager.set_mode("swipe_3_left", "incremental")
			manager.set_mode("tap_3", "x1")
			manager.reset_defaults()
			manager.disable_all_actions()
			for level, fragments in pairs({
				info = { "Gesture 'tap_3' → 'enter'", "Gesture gestures.modes.swipe_3_left → incremental",
					"Gestures reset to defaults", "Every gesture binding was set to none" },
				warn = { "Refusing gesture mode 'x1' for 'tap_3'" },
			}) do
				for _, fragment in ipairs(fragments) do
					helpers.assert_true(Fixture.logged(logs, level, fragment), fragment)
				end
			end
		end)
	end)

	helpers.it("names each write that was not persisted", function()
		local writer = {
			read_classified = function() return nil, "absent" end,
			batch_write = function() return false, "disk full" end,
		}
		Fixture.with_manager({ stubs = { [WRITER] = writer },
			init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager, logs)
			manager.set_action("tap_3", "enter")
			manager.set_action_parameter("tap_3", "open_url", URL)
			manager.set_mode("swipe_3_left", "incremental")
			manager.reset_defaults()
			manager.disable_all_actions()
			for _, fragment in ipairs({ "Gesture assignment was not persisted",
				"Gesture action parameter was not persisted", "swipe_3_left was not persisted",
				"Gesture defaults were not persisted", "Gesture bindings were not disabled" }) do
				helpers.assert_true(Fixture.logged(logs, "error", fragment), fragment)
			end
		end)
	end)

	helpers.it("says why each stored entry is left out", function()
		Fixture.with_manager({}, function(manager, logs)
			manager.mark_config_reads({
				gestures = { why_slot = "enter", swipe_4_up = 5, swipe_4_down = "why_gone",
					modes = { why_mode = "x1" }, sensitivities = { why_step = 5 } },
				gesture_parameters = { tap_4__send_key = 12, why__nothing = "x" },
			}, function() end)
			for _, fragment in ipairs({ "no gesture slot of this build has this name", "the value is not an action id",
				"action 'why_gone' no longer exists", "not a swipe slot mode (x1 or incremental)",
				"not a swipe slot step in range", "the value no longer fits its action's parameter",
				"no action parameter of this build has this name" }) do
				helpers.assert_true(Fixture.logged(logs, "warn", fragment), fragment)
			end
		end)
	end)
end)

helpers.describe("gestures: what a workflow step and the scope probe read", function()
	helpers.it("reads a step's own value and starts its program", function()
		local Step = require("shortcuts.engine.workflows.step_value")
		local program = '{"version":1,"executable":"/usr/bin/true","arguments":[]}'
		local owner = { available = function() return true end, new = function(capture)
			return { run = capture, stop = function() return true end }
		end }
		Fixture.with_config("", function(path)
			Fixture.with_manager({ stubs = { ["gestures.engine.program_owner"] = owner },
				init = { persist = true, config_path = path } }, function(manager)
				local scalar, admitted
				Step.run("run_program", program, {
					parameter_spec = function() return "program" end,
					validate = function() return true end,
					execute = function(_, binding)
						helpers.assert_eq(manager.get_action_parameter(binding, "run_program"), program)
						scalar, admitted = manager.run_program(binding)
						helpers.assert_eq(admitted(), true)
						return true
					end,
				})
				helpers.assert_eq(scalar, program)
				helpers.assert_eq(manager.get_action_parameter(Step.BINDING, "run_program"), "")
			end)
		end)
	end)

	helpers.it("finds a touchpad scope when it reads one or can find one", function()
		local found = {}
		local finder = { find = function() return found.touchpad end }
		Fixture.with_manager({ stubs = { ["gestures.adapters.touchpad_finder"] = finder } }, function(manager)
			helpers.assert_eq(manager.scope_available(), false)
			found.touchpad = { path = "/dev/input/event0" }
			helpers.assert_eq(manager.scope_available(), true)
			found.touchpad = nil
			manager._test_begin_reading({})
			helpers.assert_eq(manager.scope_available(), true)
		end)
	end)

	helpers.it("captures no scope state once an enabled reader has stopped", function()
		Fixture.with_manager({}, function(manager)
			manager.start_reading = function()
				manager._test_begin_reading({})
				return true
			end
			manager.enable()
			manager.stop_reading()
			helpers.assert_nil(manager.capture_scope_state())
		end)
	end)
end)
