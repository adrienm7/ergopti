--- tests/unit/core/lifecycle/daemon/test_daemon_loop_refusals.lua

--- ==============================================================================
--- MODULE: What Stops The Daemon Before Its Loop
--- DESCRIPTION:
--- Refused signal handlers, a refused output channel, a lost loop owner, a hook
--- that does not start, and the notices a start only logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local function port(name) return package.loaded[name] end

--- A start that must end in the unhandled-error exit, with its reason.
local function fails(facts, message, body, status)
	World.run(facts, function(world)
		helpers.assert_eq(world.exit, status or 1, message)
		helpers.assert_true(world.logged("error", "unhandled error: " .. message), message)
		if body then body(world) end
	end)
end

helpers.describe("refused signal handlers", function()
	local REFUSED = "Native signal handlers unavailable; refusing input capture"

	helpers.it("say so, quit and capture nothing", function()
		fails({ signals_start = false, prepare = function(world)
			port("core.lifecycle.engine.shutdown.signal_handlers").start = function()
				return false, "no handle"
			end
			port("core.events.loop").run = function() Ports.note(world, "retired") end
		end }, REFUSED, function(world)
			helpers.assert_true(world.logged("error", "Signal handler admission refused: no handle."))
			helpers.assert_true(world.logged("start", "Shutdown quiescence started (signal handler startup refused)."))
			helpers.assert_eq(world.count("retired"), 0, "nothing was pending")
			helpers.assert_eq(world.count("hook.start"), 0)
		end)
	end)

	helpers.it("wait for pending native work, and say when it stays", function()
		for _, settles in ipairs({ true, false }) do
			fails({ signals_start = false, guard_stops = false, prepare = function(world)
				port("core.events.loop").run = function(callbacks)
					world.period = callbacks.periodSec
					world.guard_stops = settles
					callbacks.onIdle()
				end
			end }, settles and REFUSED or "Startup signal cleanup remains unacknowledged", function(world)
				helpers.assert_eq(world.period, 0.25)
			end)
		end
	end)
end)

helpers.describe("an output channel that cannot open", function()
	local MESSAGE = "Fast output unavailable; refusing input capture"

	helpers.it("is reported with the tray only when one was asked for", function()
		for _, tray in ipairs({ true, false }) do
			local args = { "--device", "/d", "--config", "/c", tray and "--tray" or nil }
			fails({ channel_opens = false, args = args, prepare = Optional.with({ "tray_icon" }) }, MESSAGE,
				function(world)
					local ports = world.called("access.report")[1][1]
					helpers.assert_eq(ports.tray, tray and port("tray.adapters.menu") or nil)
				end, 77)
		end
	end)
end)

helpers.describe("a layout read late", function()
	helpers.it("is warned about before the keyboard is grabbed", function()
		World.ready({ prepare = function(world)
			local reads = 0
			port("layouts.adapters.keyboard_layout").refresh_unless_current = function()
				reads = reads + 1
				return reads > 1
			end
			world.reads = function() return reads end
		end }, function(world)
			helpers.assert_true(world.logged("warn", "Layout unresolved — read again before the keyboard is grabbed."))
			helpers.assert_eq(world.logged("error", "Layout unresolved before the grab"), false)
		end)
	end)

	helpers.it("still unread gets a problem row naming the report entry", function()
		for _, reported in ipairs({ true, false }) do
			World.ready({ layout_ready = false, args = { "--device", "/d", "--config", "/c", "--tray" },
				prepare = Optional.with({ "tray_icon", "menu_builder" }, function(world)
					world.optional["core.i18n.engine.i18n"] = { get = function(key)
						if key == "menu.debug.report_bug" then return "🐞 Report a bug" end
						if key == "startup.linux_layout_unresolved_body" then return "Use {1} now" end
						return key
					end }
					port("core.ui.engine.component_status").report = function(problem)
						world.problem = problem
						return reported
					end
					package.loaded["platform.system.notifier"] = {}
					local publish = port("layouts.adapters.keyboard_layout").publish_current_capture
					port("layouts.adapters.keyboard_layout").publish_current_capture = function(...)
						world.layout_ready = true
						return publish(...)
					end
				end) }, function(world)
				helpers.assert_eq(world.problem.body, "Use Report a bug now")
				world.layout_ready = false
				helpers.assert_eq(world.problem.active(), true)
				world.idle()
				helpers.assert_eq(world.count("menu.build"), 1)
			end)
		end
	end)
end)

helpers.describe("what is read before the first key", function()
	helpers.it("is read once the input stage opens and before the hook starts", function()
		World.ready({ prepare = function(world)
			local reset = require("hotstrings.engine.word_reset")
			local current = reset.current
			reset.current = function(...) Ports.note(world, "read.word_reset"); return current(...) end
			port("hotstrings.engine.repeat_key").is_enabled = function() Ports.note(world, "read.repeat"); return false end
			port("shortcuts.engine.tap_keys").keys = function() Ports.note(world, "read.tap_keys"); return {} end
		end }, function(world)
			local opened, seen = false, {}
			local stages = 0
			for _, name in ipairs(world.order) do
				if name == "boot.stage" then stages = stages + 1 end
				opened = opened or (name == "boot.stage" and world.called("boot.stage")[stages][1] == "input hooks")
				if name == "hook.start" then break end
				if opened and (name:find("^read%.") or name == "keys.load_media_policy") then seen[name] = true end
			end
			helpers.assert_eq(seen, { ["read.word_reset"] = true, ["read.repeat"] = true,
				["read.tap_keys"] = true, ["keys.load_media_policy"] = true })
			helpers.assert_eq(world.logged("error", "The tap-key list could not be read"), false)
		end)
	end)

	helpers.it("says when the tap keys could not be read", function()
		World.ready({ prepare = function()
			port("shortcuts.engine.tap_keys").keys = function() error("no file", 0) end
		end }, function(world)
			helpers.assert_true(world.logged("error",
				"The tap-key list could not be read before the first key: no file."))
		end)
	end)
end)

--- Swaps the event loop's runner from inside one startup port call.
local function swap_loop(owner, name)
	return function()
		local original = port(owner)[name]
		port(owner)[name] = function(...)
			port("core.events.loop").run = function() end
			return original(...)
		end
	end
end

helpers.describe("an event loop that changed hands during startup", function()
	for label, case in pairs({ ["before the hook starts"] = { "shortcuts.engine.tap_keys", "keys", 0 },
		["after it, before the loop"] = { "diagnostics.ui.field_check.field_report", "show_interrupted_run", 1 } }) do
		helpers.it("stops the start " .. label, function()
			fails({ prepare = swap_loop(case[1], case[2]) }, "Startup event-loop ownership changed", function(world)
				helpers.assert_eq(world.count("hook.start"), case[3])
			end)
		end)
	end
end)

helpers.describe("a hook that does not start", function()
	helpers.it("is told on the terminal and ends the daemon", function()
		fails({ hook_starts = false }, "Keyboard hook startup refused", function(world)
			helpers.assert_eq(world.called("print")[1], { "Error: could not start the keyboard hook." })
		end)
	end)
end)

helpers.describe("the interrupted field report", function()
	helpers.it("is mentioned only when its notice fails", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.logged("error", "The interrupted field report notice failed"), false)
		end)
		World.ready({ prepare = function()
			port("diagnostics.ui.field_check.field_report").show_interrupted_run = function() error("no window", 0) end
		end }, function(world)
			helpers.assert_true(world.logged("error", "The interrupted field report notice failed: no window."))
		end)
	end)
end)

helpers.describe("the line that says the daemon is ready", function()
	local function ready(world)
		for _, line in ipairs(world.log) do
			if line.level == "success" and line.text:find("Daemon ready", 1, true) == 1 then return line.text end
		end
	end

	helpers.it("says whether a tray runs", function()
		for _, case in ipairs({ { {}, "tray=false)", {} }, { { "--tray" }, "tray=false)", {} },
			{ { "--tray" }, "tray=true)", { "tray_icon" } } }) do
			local args = { "--device", "/d", "--config", "/c", case[1][1] }
			World.ready({ args = args, prepare = Optional.with(case[3]) }, function(world)
				helpers.assert_true(ready(world):find(case[2], 1, true) ~= nil, ready(world))
			end)
		end
	end)

	helpers.it("names the layout, or says it is unresolved", function()
		World.ready({}, function(world)
			helpers.assert_true(ready(world):find('layout="Controlled (US)"', 1, true) ~= nil)
		end)
		World.ready({ prepare = function()
			port("layouts.adapters.keyboard_layout").layout_name = function() return nil end
		end }, function(world)
			helpers.assert_true(ready(world):find('layout="unresolved"', 1, true) ~= nil)
		end)
	end)
end)
