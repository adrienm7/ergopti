--- tests/unit/gestures/engine/config/test_enable_transaction.lua

--- ==============================================================================
--- MODULE: Gesture Enable Transaction
--- DESCRIPTION:
--- Proves that the master gesture state becomes visible only after the touchpad
--- reader opens, including the disabled-at-boot path used by the daemon.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local TomlCodec = require("core.text.engine.toml_codec")

local MODULES = {
	"gestures.engine.manager",
	"gestures.adapters.touchpad_finder",
	"gestures.engine.mt_decoder",
	"platform.input.evdev_reader",
	"core.logger.engine.shim",
}

--- Runs one manager instance over deterministic device, decoder, and log fakes.
--- @param open_fails boolean
--- @param init_opts table
--- @param body function
--- @param no_touchpad boolean|nil The machine has no touchpad (a desktop).
local function with_manager(open_fails, init_opts, body, no_touchpad)
	local saved = {}
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name] end

	local errors = {}
	local logger = helpers.make_logger_stub()
	logger.error = function(_scope, message, ...)
		errors[#errors + 1] = string.format(message, ...)
	end

	local reader = Fakes.evdev_reader({
		events = { { type = 0, code = 0, value = 0 } },
		open_fails = open_fails,
	})
	local real_open = reader.open
	reader.open = function(path, slot)
		reader.open_attempt = { path = path, slot = slot }
		return real_open(path, slot)
	end

	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["platform.input.evdev_reader"] = reader
	package.loaded["gestures.adapters.touchpad_finder"] = {
		read_resolution = function() return nil end,
		read_axes = function() return nil end,
		find = function()
			if no_touchpad then return nil, "no device reports multitouch slots" end
			return {
				path = "/dev/input/event-test-touchpad",
				name = "Test Touchpad",
				max_fingers = 5,
				semi_mt = false,
			}
		end,
	}
	package.loaded["gestures.engine.mt_decoder"] = {
		new = function()
			return {
				feed = function()
					return { fingers = 3, direction = "left", tap = false }
				end,
			}
		end,
	}
	package.loaded["gestures.engine.manager"] = nil

	local ok, result = pcall(function()
		local manager = require("gestures.engine.manager")
		manager.init(init_opts)
		return body(manager, reader, errors)
	end)

	for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
	if not ok then error(result, 0) end
	return result
end

helpers.describe("gestures: enabling after disabled boot", function()
	helpers.it("does not block while loading a FIFO modifier-chord catalogue", function()
		local uv = require("luv")
		local shell = require("core.process.adapters.shell_runner")
		local path = os.tmpname()
		os.remove(path)
		assert(shell.run("mkfifo -- " .. shell.quote(path)))
		local code = string.format([[package.path = %q
require("tests.support.core.system_commands_init")
local paths = require("core.fs.engine.paths")
local original = paths.shared
paths.shared = function(name) if name == "shortcuts/data/actions/modifier_chords.json" then return %q end; return original(name) end
local manager = require("gestures.engine.manager")
assert(type(manager.get_action_names()) == "table")
]], package.path, path)
		local exited, expired, status, signal = false, false, nil, nil
		local timer = assert(uv.new_timer())
		local child
		child = assert(uv.spawn(assert(arg[-1]), { args = { "-e", code } }, function(code, sig)
			exited, status, signal = true, code, sig
			uv.timer_stop(timer); uv.close(timer); uv.close(child)
		end))
		assert(require("core.timing.engine.native_timer").start(uv, timer, 60000, 0, function()
			expired = true; child:kill("sigkill")
		end))
		while not exited do uv.run("once") end
		uv.run("nowait")
		os.remove(path)
		helpers.assert_eq(expired, false, "gesture catalogue loading must not wait for a FIFO writer")
		helpers.assert_eq(status, 0)
		helpers.assert_eq(signal, 0)
	end)
	helpers.it("refuses a gesture configuration FIFO without blocking startup", function()
		local uv = require("luv")
		local shell = require("core.process.adapters.shell_runner")
		local path = os.tmpname()
		os.remove(path)
		assert(shell.run("mkfifo -- " .. shell.quote(path)))
		local code = string.format([[package.path = %q
require("tests.support.core.system_commands_init")
local manager = require("gestures.engine.manager")
manager.init({ enabled = false, persist = true, config_path = %q })
assert(manager.is_enabled() == false)
]], package.path, path)
		local exited, expired, status, signal = false, false, nil, nil
		local timer = assert(uv.new_timer())
		local child
		child = assert(uv.spawn(assert(arg[-1]), { args = { "-e", code } }, function(code, sig)
			exited, status, signal = true, code, sig
			uv.timer_stop(timer); uv.close(timer); uv.close(child)
		end))
		assert(require("core.timing.engine.native_timer").start(uv, timer, 60000, 0, function()
			expired = true; child:kill("sigkill")
		end))
		while not exited do uv.run("once") end
		uv.run("nowait")
		os.remove(path)
		helpers.assert_eq(expired, false, "gesture startup must not wait for a FIFO writer")
		helpers.assert_eq(status, 0)
		helpers.assert_eq(signal, 0)
	end)

	helpers.it("does not block or launch an editor for a personal-file FIFO", function()
		local uv = require("luv")
		local shell = require("core.process.adapters.shell_runner")
		local path = os.tmpname()
		os.remove(path)
		assert(shell.run("mkfifo -- " .. shell.quote(path)))
		local code = string.format([[package.path = %q
require("tests.support.core.system_commands_init")
local manager = require("gestures.engine.manager")
require("settings.engine.paths").config = function() return %q end
local calls = 0
os.execute = function() calls = calls + 1; return 0 end
assert(manager.execute_action("open_personal_info"))
assert(calls == 0, "a special endpoint must not be opened as a file")
]], package.path, path)
		local exited, expired, status, signal = false, false, nil, nil
		local timer = assert(uv.new_timer())
		local child
		child = assert(uv.spawn(assert(arg[-1]), { args = { "-e", code } }, function(code, sig)
			exited, status, signal = true, code, sig
			uv.timer_stop(timer); uv.close(timer); uv.close(child)
		end))
		assert(require("core.timing.engine.native_timer").start(uv, timer, 60000, 0, function()
			expired = true; child:kill("sigkill")
		end))
		while not exited do uv.run("once") end
		uv.run("nowait")
		os.remove(path)
		helpers.assert_eq(expired, false, "opening a personal file must not wait for a FIFO writer")
		helpers.assert_eq(status, 0)
		helpers.assert_eq(signal, 0)
	end)

	helpers.it("still opens a regular or absent personal file", function()
		local path = os.tmpname()
		local Paths, original_execute = require("settings.engine.paths"), os.execute
		local original_config, calls = Paths.config, 0
		local ok, err = pcall(function()
			Paths.config = function() return path end
			os.execute = function() calls = calls + 1; return 0 end
			with_manager(false, { enabled = false, persist = false }, function(manager)
				manager.execute_action("open_personal_info")
				os.remove(path)
				manager.execute_action("open_personal_info")
			end)
			helpers.assert_eq(calls, 2)
		end)
		Paths.config, os.execute = original_config, original_execute
		os.remove(path)
		if not ok then error(err, 0) end
	end)

	helpers.it("opens the touchpad before publishing enabled and dispatches its events", function()
		local result = with_manager(false, { enabled = false, persist = false }, function(manager, reader)
			helpers.assert_eq(manager.is_enabled(), false, "the daemon starts this feature disabled")
			local enabled = manager.enable()
			local dispatched = {}
			local real_dispatch = manager.dispatch_gesture
			manager.dispatch_gesture = function(gesture)
				dispatched[#dispatched + 1] = gesture
				return real_dispatch(gesture)
			end
			manager.pump()
			return {
				enabled = enabled,
				state = manager.is_enabled(),
				reading = manager.is_reading(),
				open_attempt = reader.open_attempt,
				dispatched = dispatched,
			}
		end)

		helpers.assert_true(result.enabled and result.state,
			"enable must report and publish success after the reader opens")
		helpers.assert_true(result.reading, "enabled gestures must have a live reader")
		helpers.assert_eq(result.open_attempt.path, "/dev/input/event-test-touchpad")
		helpers.assert_eq(result.open_attempt.slot, "touchpad")
		helpers.assert_eq(#result.dispatched, 1,
			"the first event after a hot enable must reach gesture dispatch")
		helpers.assert_eq(result.dispatched[1].direction, "left")
	end)

	helpers.it("keeps the feature disabled and logs when opening the reader fails", function()
		local result = with_manager(true, { enabled = false, persist = false }, function(manager, reader, errors)
			return {
				enabled = manager.enable(),
				state = manager.is_enabled(),
				reading = manager.is_reading(),
				open_attempt = reader.open_attempt,
				errors = errors,
			}
		end)

		helpers.assert_eq(result.enabled, false, "a failed open must be an enable failure")
		helpers.assert_eq(result.state, false, "failure must not publish an enabled state")
		helpers.assert_eq(result.reading, false, "failure must leave no reader to pump")
		helpers.assert_eq(result.open_attempt.path, "/dev/input/event-test-touchpad")
		helpers.assert_true(#result.errors >= 1, "the failed transition must be visible in the error log")
		helpers.assert_true(table.concat(result.errors, "\n"):find("could not start", 1, true) ~= nil,
			"the error must explain why the feature remained disabled")
	end)

	-- hardening-a-startup-zero-error: a config.toml with gestures on, on a
	-- desktop, logged an ERROR (and opened the error window) at every start.
	helpers.it("starts a machine without a touchpad with gestures configured on, disabled and without an error", function()
		local result = with_manager(false, { enabled = true, persist = false }, function(manager, reader, errors)
			return {
				state = manager.is_enabled(),
				reading = manager.is_reading(),
				open_attempt = reader.open_attempt,
				errors = errors,
			}
		end, true)

		helpers.assert_eq(result.state, false, "no touchpad leaves gestures disabled")
		helpers.assert_eq(result.reading, false, "no touchpad leaves no reader to pump")
		helpers.assert_eq(result.open_attempt, nil, "no device is opened")
		helpers.assert_eq(#result.errors, 0, "a desktop is not an error: " .. table.concat(result.errors, "; "))
	end)

end)

helpers.describe("gestures: durable master state", function()

	helpers.it("commits both states and restores each one after a fresh module load", function()
		local path = os.tmpname()
		local fh = assert(io.open(path, "w"))
		fh:write("[gestures]\nenabled = false\n")
		fh:close()

		local ok, err = pcall(function()
			with_manager(false, { persist = true, config_path = path }, function(manager, reader)
				helpers.assert_eq(manager.is_enabled(), false,
					"a persisted off state must suppress the manifest default")
				helpers.assert_eq(reader.open_attempt, nil,
					"restoring off must not open the touchpad")
				helpers.assert_true(manager.set_enabled(true), "enabling must commit")
				helpers.assert_true(manager.is_enabled(), "the committed on state must be active")
			end)

			with_manager(false, { persist = true, config_path = path }, function(manager, reader)
				helpers.assert_true(manager.is_enabled(), "a fresh instance must restore on")
				helpers.assert_eq(reader.open_attempt.path, "/dev/input/event-test-touchpad")
				helpers.assert_true(manager.set_enabled(false), "disabling must commit")
				helpers.assert_eq(manager.is_enabled(), false, "the committed off state must be active")
			end)

			with_manager(false, { persist = true, config_path = path }, function(manager, reader)
				helpers.assert_eq(manager.is_enabled(), false, "a fresh instance must restore off")
				helpers.assert_eq(reader.open_attempt, nil,
					"the restored off state must leave the touchpad closed")
			end)
		end)

		os.remove(path)
		if not ok then error(err, 0) end
	end)

	helpers.it("keeps a saved ON in config.toml when the boot reader cannot open (R5 parity)", function()
		-- macOS once saved the refused posture over config.toml; a boot refusal
		-- here must stay in memory, and a later save of another key must not
		-- turn the saved switch off either.
		local path = os.tmpname()
		local fh = assert(io.open(path, "w"))
		fh:write("[gestures]\nenabled = true\n")
		fh:close()

		local ok, err = pcall(function()
			with_manager(true, { persist = true, config_path = path }, function(manager)
				helpers.assert_eq(manager.is_enabled(), false,
					"a reader that cannot open must leave gestures off for this session")
				helpers.assert_true(manager.set_action("tap_3", "none"),
					"an unrelated gesture save must still commit")
			end)
			local out = assert(io.open(path, "r"))
			local decoded = TomlCodec.decode(out:read("*a"))
			out:close()
			helpers.assert_eq(decoded.gestures.enabled, true,
				"the runtime refusal must never rewrite the saved master switch")
			helpers.assert_eq(decoded.gestures.tap_3, "none")
		end)

		os.remove(path)
		if not ok then error(err, 0) end
	end)

	helpers.it("rolls activation back when the durable write fails", function()
		local blocker = os.tmpname()
		local impossible = blocker .. "/config.toml"
		local result = with_manager(false, {
			persist = true,
			config_path = impossible,
			enabled = false,
		}, function(manager)
			return {
				committed = manager.set_enabled(true),
				enabled = manager.is_enabled(),
				reading = manager.is_reading(),
			}
		end)

		os.remove(blocker)
		helpers.assert_eq(result.committed, false, "a failed write must reject the transition")
		helpers.assert_eq(result.enabled, false, "a failed write must roll the public state back")
		helpers.assert_eq(result.reading, false, "a failed write must close the speculative reader")
	end)

end)
