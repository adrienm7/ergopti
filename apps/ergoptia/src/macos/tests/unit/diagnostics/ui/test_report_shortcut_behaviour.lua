--- tests/unit/diagnostics/ui/test_report_shortcut_behaviour.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut Behaviour (macOS)
--- DESCRIPTION:
--- The refusals and lifecycle of diagnostics/ui/report_shortcut.lua: an unknown
--- own bundle or an unwatchable front keeps the chord off, a refused bind or
--- release is logged and retried, and the production ports are used when no
--- test seam is given.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWN = "org.example.own"
local MODULES = { "diagnostics.ui.report_shortcut", "platform.input.hotkey_registrar",
	"hotstrings.adapters.front_application", "core.logger.engine.logger", "core.logger.engine.shim",
	"core.events.timer_scheduler", "core.timing.engine.timings", "diagnostics.engine.report_shortcut" }

--- Loads the shortcut over a scripted registrar and front application.
--- @param body function(Shortcut, world, ports)
local function with_shortcut(body)
	helpers.with_fresh_modules(MODULES, function()
		local world = { errors = {}, warnings = {}, binds = {}, unbinds = 0, reports = 0, watches = 0,
			stops = 0, unbind_ok = true, refusal = nil, clock = 0, front = { true, OWN } }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
		logger.warn = function(_, message, ...) world.warnings[#world.warnings + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
		package.loaded["platform.input.hotkey_registrar"] = {
			bind = function(chord, callback)
				world.binds[#world.binds + 1] = chord
				if world.refusal then return nil, world.refusal end
				world.press = callback
				return "handle"
			end,
			unbind = function(handle)
				helpers.assert_eq(handle, "handle")
				world.unbinds = world.unbinds + 1
				return world.unbind_ok
			end,
		}
		local ports = {
			own_bundle = OWN,
			watch = function(callback)
				world.watches = world.watches + 1
				world.follow = callback
				return { stop = function() world.stops = world.stops + 1 end }
			end,
			frontmost = function() return world.front[1], world.front[2] end,
			now = function() return world.clock end,
			repeat_ms = 100,
		}
		body(require("diagnostics.ui.report_shortcut"), world, ports)
	end)
end

local function report_into(world)
	return function() world.reports = world.reports + 1 end
end

helpers.describe("bug report shortcut behaviour", function()
	for name, own in pairs({ empty = "", ["not text"] = 7 }) do
		helpers.it("stays off when the own bundle identifier is " .. name, function()
			with_shortcut(function(Shortcut, world, ports)
				ports.own_bundle = own
				helpers.assert_eq(Shortcut.start(report_into(world), ports), false)
				helpers.assert_eq(world.watches, 0)
				helpers.assert_eq(world.errors,
					{ "The application's own bundle identifier is unreadable; Cmd+Shift+R stays off." })
			end)
		end)
	end

	helpers.it("stays off when the front application cannot be followed, and can be started again", function()
		with_shortcut(function(Shortcut, world, ports)
			local watch = ports.watch
			ports.watch = function() return nil end
			helpers.assert_eq(Shortcut.start(report_into(world), ports), false)
			helpers.assert_eq(#world.binds, 0)
			helpers.assert_eq(world.errors, { "The application in front cannot be followed; Cmd+Shift+R stays off." })
			ports.watch = watch
			helpers.assert_eq(Shortcut.start(report_into(world), ports), true)
		end)
	end)

	helpers.it("refuses a second start and allows one after a stop", function()
		with_shortcut(function(Shortcut, world, ports)
			helpers.assert_eq(Shortcut.start(report_into(world), ports), true)
			local ok, err = pcall(Shortcut.start, report_into(world), ports)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "the bug report shortcut cannot start twice")
			helpers.assert_eq(Shortcut.stop(), true)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(Shortcut.stop(), true, "a second stop has nothing to release")
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.unbinds, 1)
			helpers.assert_eq(Shortcut.start(report_into(world), ports), true)
		end)
	end)

	helpers.it("binds nothing at start when the front application cannot be read", function()
		with_shortcut(function(Shortcut, world, ports)
			world.front = { false, OWN }
			helpers.assert_eq(Shortcut.start(report_into(world), ports), true)
			helpers.assert_eq(#world.binds, 0)
		end)
	end)

	helpers.it("answers each activation and ignores a repetition within the delay", function()
		with_shortcut(function(Shortcut, world, ports)
			Shortcut.start(report_into(world), ports)
			helpers.assert_eq(world.binds, { "Cmd+Shift+R" })
			helpers.assert_eq(world.follow(OWN), true)
			helpers.assert_eq(world.press(), true)
			world.clock = 99
			helpers.assert_eq(world.press(), false)
			world.clock = 100
			helpers.assert_eq(world.press(), true)
			helpers.assert_eq(world.reports, 2)
			helpers.assert_eq(world.follow("com.apple.Safari"), true)
			helpers.assert_eq(world.unbinds, 1)
			helpers.assert_eq(world.follow("com.apple.Safari"), true, "nothing left to release")
			helpers.assert_eq(world.unbinds, 1)
		end)
	end)
end)

helpers.describe("bug report shortcut behaviour (continued)", function()

	helpers.it("warns with the refusal and binds again at the next activation", function()
		with_shortcut(function(Shortcut, world, ports)
			world.refusal = "taken"
			helpers.assert_eq(Shortcut.start(report_into(world), ports), true)
			helpers.assert_eq(world.warnings, { "Cmd+Shift+R is unavailable: taken." })
			helpers.assert_eq(world.follow(OWN), false)
			world.refusal = nil
			helpers.assert_eq(world.follow(OWN), true)
			helpers.assert_eq(#world.binds, 3)
		end)
	end)

	helpers.it("keeps a hotkey that could not be released and reports it at stop", function()
		with_shortcut(function(Shortcut, world, ports)
			Shortcut.start(report_into(world), ports)
			world.unbind_ok = "maybe"
			helpers.assert_eq(world.follow("other"), false)
			helpers.assert_eq(world.errors, { "Cmd+Shift+R could not be released." })
			helpers.assert_eq(world.follow(OWN), true)
			helpers.assert_eq(#world.binds, 1, "the retained hotkey is not bound twice")
			helpers.assert_eq(Shortcut.stop(), false)
			world.unbind_ok = true
			helpers.assert_eq(Shortcut.stop(), true)
			helpers.assert_eq(world.stops, 1)
		end)
	end)

	helpers.it("uses the front application, the monotonic clock and the shared delay by default", function()
		with_shortcut(function(Shortcut, world, ports)
			local now_ns = 0
			package.loaded["hotstrings.adapters.front_application"] = {
				own_bundle_id = function() return OWN end,
				watch = ports.watch,
				frontmost_bundle_id = ports.frontmost,
			}
			package.loaded["core.events.timer_scheduler"] = { now_ns = function() return now_ns end }
			package.loaded["core.timing.engine.timings"] = { ms = function(section, key)
				helpers.assert_eq(section, "ui")
				helpers.assert_eq(key, "bug_report_shortcut_repeat_ms")
				return 5
			end }
			helpers.assert_eq(Shortcut.start(report_into(world)), true)
			helpers.assert_eq(world.binds, { "Cmd+Shift+R" })
			helpers.assert_eq(world.press(), true)
			now_ns = 4999999
			helpers.assert_eq(world.press(), false)
			now_ns = 5000000
			helpers.assert_eq(world.press(), true)
		end)
	end)
end)
