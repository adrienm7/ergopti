--- tests/unit/core/lifecycle/daemon/test_daemon_loop_exit.lua

--- ==============================================================================
--- MODULE: The Running Daemon's Way Out
--- DESCRIPTION:
--- What the daemon retires and reports once its loop returns, the name its
--- crash reporter files it under, and the failures of an exit.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local function port(name) return package.loaded[name] end

--- Boots, lets the loop return at once, and answers what the exit then asked.
local function exited(names, facts, prepare)
	local booted
	facts.prepare = Optional.with(names, prepare)
	World.ready(facts, function(world)
		booted = world
		world.forget()
	end)
	return booted
end

--- How many times a port was called once the loop had returned, over an exit
--- whose own shutdown retires nothing: the calls left are the exit's.
local function retired(names, facts, call)
	return exited(names, facts).count(call)
end

helpers.describe("the loop returning on its own", function()
	helpers.it("starts the shutdown, saying why", function()
		local world = exited({}, {})
		helpers.assert_true(world.logged("start", "Shutdown quiescence started (event loop returned)."))
	end)

	helpers.it("closes the watchers once more after the shutdown, then the tray", function()
		local args = { "--device", "/d", "--config", "/c", "--tray" }
		helpers.assert_eq(retired({ "watchers" }, {}, "watchers.stop"), 2)
		helpers.assert_eq(retired({ "tray_icon", "menu_builder" }, { args = args }, "tray.destroy"), 1)
	end)

	helpers.it("hides the prediction window it started", function()
		helpers.assert_eq(retired({ "preview", "overlay" }, {}, "overlay.hide"), 1)
	end)

	helpers.it("reports the session in whole seconds, then what was withheld", function()
		local flushed = 0
		local world = exited({}, {}, function()
			port("metrics.engine.keystats").get_session_stats = function()
				return { keystrokes = 3, words = 1, duration_ms = 1000000 }
			end
			port("metrics.engine.typed_input_withheld").summary = function() return "Withheld: 2 keys." end
			local counters = require("core.logger.engine.perf_counters")
			package.loaded["core.logger.engine.perf_counters"] = setmetatable(
				{ flush_now = function() flushed = flushed + 1 end }, { __index = counters })
		end)
		helpers.assert_true(world.logged("info", "Session ended: 3 keystroke(s), ~1 word(s), 1000s."))
		helpers.assert_true(world.logged("info", "Withheld: 2 keys."))
		helpers.assert_eq(flushed, 1)
	end)
end)

helpers.describe("an exit that cannot finish", function()
	for message, facts in pairs({
		["Native shutdown cleanup remains unacknowledged after event-loop return"] = { guard_stops = false },
		["Final output retirement remains unacknowledged"] = { channel_closes = false },
	}) do
		helpers.it("fails with: " .. message, function()
			World.run(facts, function(world)
				coroutine.resume(world.thread)
				helpers.assert_eq(world.exit, 1)
				helpers.assert_true(world.logged("error", "unhandled error: " .. message))
			end)
		end)
	end
end)

helpers.describe("the crash reporter", function()
	helpers.it("files the daemon under its own name and gets the failure as raised", function()
		World.run({ prepare = function(world)
			local reporter = port("diagnostics.engine.reports.crash_reporter")
			local protect = reporter.protect
			reporter.protect = function(name, body)
				Ports.note(world, "protect", name)
				return protect(name, body)
			end
			port("core.events.loop").run = function() error("loop broke", 0) end
		end }, function(world)
			helpers.assert_eq(world.called("protect"), { { "ergopti_hotstrings" } })
			helpers.assert_true(world.logged("error", "unhandled error: loop broke"))
		end)
	end)
end)

helpers.describe("a session without a preview", function()
	helpers.it("applies no preview switch", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.logged("error", "the preview module has no set_enabled"), false)
		end)
	end)
end)
