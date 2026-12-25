--- tests/unit/platform/input/synthetic_input/test_wayland_selection_counter.lua

--- ==============================================================================
--- MODULE: The Wayland Clipboard Change Counter
--- DESCRIPTION:
--- The watcher's command and bounds, what it counts, and each way it says that a
--- copy cannot be confirmed. No program starts.
--- ==============================================================================

local h = require("tests.helpers")
local Counter = require("clipboard.adapters.wayland_selection_counter")
local Logger = require("core.logger.engine.shim")

--- Runs a case over a scripted watcher; its log is kept.
--- @param script table { operation = the started process, missing = boolean }
--- @param body function Receives the world.
local function with_watcher(script, body)
	local world = { cancels = 0, logs = {} }
	local held = { Logger.info, Logger.warn }
	for _, level in ipairs({ "info", "warn" }) do
		Logger[level] = function(source, text, ...)
			assert(source == "clipboard.adapters.wayland_selection_counter", "the log names its module")
			world.logs[#world.logs + 1] = level .. ": " .. text:format(...)
		end
	end
	world.operation = { started = true, cancel = function(operation)
		assert(operation == world.operation, "the exact watcher is cancelled")
		world.cancels = world.cancels + 1
	end }
	world.ports = {
		has_command = function(name) return name == "wl-paste" and not script.missing end,
		start_process = function(executable, arguments, options, done)
			world.call = { executable, arguments, options.owner, options.capture_tail, options.max_output_bytes }
			world.output, world.done = options.on_output, done
			if script.operation ~= nil then return script.operation end
			return world.operation
		end,
	}
	Counter.stop()
	local ok, err = pcall(body, world)
	Counter.stop()
	Logger.info, Logger.warn = held[1], held[2]
	if not ok then error(err, 0) end
end

local UNSUPPORTED = { nil, "unsupported" }

h.describe("Wayland clipboard counter", function()
	h.it("counts one change per line of the watcher and keeps none of the content", function()
		with_watcher({}, function(world)
			h.assert_eq({ Counter.read() }, UNSUPPORTED)
			h.assert_eq(Counter.start(world.ports), true)
			local cat = require("core.process.engine.system_commands").path("cat")
			h.assert_eq(world.call, { "wl-paste", { "--watch", "/bin/sh", "-c", cat .. " >/dev/null; echo" },
				"wayland-selection-counter", true, 64 })
			h.assert_eq(Counter.read(), 0)
			world.output("\n", "stdout")
			world.output("\n\n", "stdout")
			world.output("warning\n", "stderr")
			world.output("", "stdout")
			h.assert_eq({ Counter.read() }, { 3 })
			h.assert_eq(world.logs, { "info: Watching the Wayland clipboard for the tap-hold copy check." })
		end)
	end)

	h.it("starts once, and again from zero after a stop", function()
		with_watcher({}, function(world)
			Counter.start(world.ports)
			world.output("\n", "stdout")
			local ok, err = pcall(Counter.start, world.ports)
			h.assert_eq(ok, false)
			h.assert_contains(err, "wayland selection counter already started")
			Counter.stop()
			h.assert_eq(world.cancels, 1)
			h.assert_eq({ Counter.read() }, UNSUPPORTED)
			Counter.stop()
			h.assert_eq(world.cancels, 1)
			h.assert_eq(Counter.start(world.ports), true)
			h.assert_eq(Counter.read(), 0)
		end)
	end)

	h.it("says once that the compositor offers no watch", function()
		with_watcher({}, function(world)
			Counter.start(world.ports)
			world.done()
			world.done()
			h.assert_eq({ Counter.read() }, UNSUPPORTED)
			h.assert_eq({ #world.logs, world.logs[2] }, { 2,
				"info: wl-paste --watch ended: this compositor offers no clipboard watch (data-control)." })
		end)
		with_watcher({}, function(world)
			Counter.start(world.ports)
			Counter.stop()
			world.done()
			h.assert_eq(#world.logs, 1, "a stopped watcher ends silently")
		end)
	end)

	h.it("does not start without the program, or when it refuses", function()
		with_watcher({ missing = true }, function(world)
			h.assert_eq(Counter.start(world.ports), false)
			h.assert_nil(world.call)
			h.assert_eq(world.logs, { "info: wl-paste is not installed: Wayland copies cannot be confirmed." })
		end)
		for _, case in ipairs({ { { started = false, error = "ENOENT" }, "ENOENT" }, { { started = 1 }, "nil" }, { false, "false" } }) do
			with_watcher({ operation = case[1] }, function(world)
				h.assert_eq(Counter.start(world.ports), false)
				h.assert_eq(world.logs, { "warn: wl-paste --watch could not start: " .. case[2] .. "." })
				world.done()
				h.assert_eq(#world.logs, 1, "its end is not another report")
				h.assert_eq({ Counter.read() }, UNSUPPORTED)
				Counter.start(world.ports)
			end)
		end
	end)
end)

h.describe("Wayland clipboard counter: a watcher that ended", function()
	h.it("stops counting when the watcher no longer runs", function()
		with_watcher({}, function(world)
			local running = true
			world.operation.is_running = function(operation) return operation == world.operation and running end
			Counter.start(world.ports)
			h.assert_eq(Counter.read(), 0)
			running = false
			h.assert_eq({ Counter.read() }, UNSUPPORTED)
			running = true
			h.assert_eq({ Counter.read() }, UNSUPPORTED, "for good")
		end)
	end)

	h.it("forgets a watcher that cannot be cancelled", function()
		for _, cancel in ipairs({ false, function() error("gone") end }) do
			with_watcher({}, function(world)
				world.operation.cancel = cancel or nil
				Counter.start(world.ports)
				Counter.stop()
				h.assert_eq({ Counter.read() }, UNSUPPORTED)
				h.assert_eq(Counter.start(world.ports), true)
				world.operation.cancel = nil
			end)
		end
	end)

	h.it("asks the driver's own runners when the caller gives none", function()
		local names = { "core.process.adapters.shell_runner", "core.process.adapters.owned_process" }
		with_watcher({}, function(world)
			local restore = h.keep_loaded(names)
			package.loaded[names[1]] = { has_command = world.ports.has_command }
			package.loaded[names[2]] = { start = world.ports.start_process }
			local ok, started = pcall(Counter.start)
			restore()
			h.assert_eq({ ok, started, world.call and world.call[1] }, { true, true, "wl-paste" })
		end)
	end)
end)
