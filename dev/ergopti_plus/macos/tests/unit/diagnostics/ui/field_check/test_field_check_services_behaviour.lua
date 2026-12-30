--- tests/unit/diagnostics/ui/field_check/test_field_check_services_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Services Behaviour (macOS)
--- DESCRIPTION:
--- The production services diagnostics/ui/field_check/init.lua builds when a
--- caller gives none: each one reaches its real owner with exact arguments.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.field_check.field_check_fixture")
local with_window, logged = Fixture.with_window, Fixture.logged
local session_of, handoff = Fixture.session_of, Fixture.handoff

local NATIVE_MODULES = { "diagnostics.adapters.field_check_ports", "platform.focus.application_notifier",
	"core.ui.engine.dialog_util", "core.events.timer_scheduler", "diagnostics.adapters.progress_banner",
	"diagnostics.engine.field_run.field_run", "diagnostics.ui.field_check.field_report_window",
	"core.process.adapters.shell_runner", "clipboard.adapters.clipboard", "diagnostics.ui.healthcheck.report" }

--- Runs the body with every production owner of the native services recorded.
local function with_native(body)
	with_window(function(Window, world)
		helpers.with_fresh_modules(NATIVE_MODULES, function()
			local calls = {}
			local function record(name, answer)
				return function(...)
					calls[#calls + 1] = { name, ... }
					return answer
				end
			end
			local banner = { show = record("banner.show"), close = record("banner.close") }
			package.loaded["diagnostics.adapters.field_check_ports"] = { new = function()
				calls[#calls + 1] = { "ports" }
				return { now_ms = function() return 0 end }
			end }
			package.loaded["platform.focus.application_notifier"] = { send = record("send", true) }
			package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(_, _, first)
				calls[#calls + 1] = { "alert" }
				return world.pick and world.pick(first) or first
			end }
			package.loaded["core.events.timer_scheduler"] = {
				after = function(seconds, fn) calls[#calls + 1] = { "after", seconds }; fn() end,
				every = function() calls[#calls + 1] = { "every" }; return "timer", world.committed end,
				cancel = record("cancel", true),
			}
			package.loaded["diagnostics.adapters.progress_banner"] = banner
			package.loaded["diagnostics.engine.field_run.field_run"] = {
				start_in_app = function(options)
					calls[#calls + 1] = { "start_in_app", options }
					return session_of(world, {})
				end,
				take_interrupted_in_app = function()
					return { dir = "/d", reason = "r", kind = "quit" }
				end,
			}
			package.loaded["diagnostics.ui.field_check.field_report_window"] = {
				open = record("window.open", true), bring_to_front = record("window.front", true),
			}
			package.loaded["core.process.adapters.shell_runner"] = { reveal = record("reveal"), open = record("open") }
			package.loaded["clipboard.adapters.clipboard"] = { write = record("write", true) }
			package.loaded["diagnostics.ui.healthcheck.report"] = { report_field_run = record("issue", "sent") }
			body(Window, world, calls)
		end)
	end)
end

local function named(calls, name)
	for _, call in ipairs(calls) do
		if call[1] == name then return call end
	end
end

helpers.describe("field check production services", function()
	helpers.it("runs a timed check over the real owners", function()
		with_native(function(Window, world, calls)
			world.committed = true
			local set = {}
			local saved = hs.pasteboard
			hs.pasteboard = { setContents = function(text) set[#set + 1] = text; return true end }
			local ok, err = pcall(function()
				helpers.assert_eq(Window.run("field_check_key_accounting"), true)
				helpers.assert_not_nil(named(calls, "ports"))
				helpers.assert_eq(named(calls, "send")[2], "[menu.debug.field_check_key_accounting]")
				helpers.assert_eq(named(calls, "send")[3].kind, "info")
				helpers.assert_contains(named(calls, "send")[3].body, "watch ")
				helpers.assert_not_nil(named(calls, "banner.show"))
				helpers.assert_not_nil(named(calls, "every"))
				world.finish("R")
				helpers.assert_eq(named(calls, "cancel")[2], "timer")
				helpers.assert_not_nil(named(calls, "banner.close"))
				helpers.assert_eq(named(calls, "after")[2], handoff())
				helpers.assert_not_nil(named(calls, "alert"))
				helpers.assert_eq(set, { "report of R" })
			end)
			hs.pasteboard = saved
			assert(ok, err)
		end)
	end)

	helpers.it("refuses a progress timer that was not armed", function()
		with_native(function(Window, world)
			world.committed = false
			local ok, err = pcall(Window.run, "field_check_key_accounting")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err), "field check: the progress timer could not be armed")
		end)
	end)

	helpers.it("runs the field report over the real session, window, coverage and effects", function()
		with_native(function(Window, world, calls)
			local decoded = {}
			package.loaded["core.fs.adapters.json_codec"] = { decode_file = function(path)
				decoded[#decoded + 1] = path
				return { points = {} }
			end }
			helpers.assert_eq(Window.run_field_report(), true)
			helpers.assert_eq(named(calls, "start_in_app")[2], {})
			helpers.assert_eq(decoded, { helpers.driver_root() .. "diagnostics/data/field_todo_coverage.json" })
			world.observer.finished({}, "/dir")
			helpers.assert_eq(world.summary_opts.coverage, { points = {} })
			helpers.assert_eq(named(calls, "window.open")[2], world.controllers[1])
			local effects = world.controllers[1].opts.effects
			local done = function() end
			effects.open_folder("/d", done, "/d/report.json")
			effects.open_folder("/d", done)
			helpers.assert_eq(named(calls, "reveal"), { "reveal", "/d/report.json", done })
			helpers.assert_eq(named(calls, "open"), { "open", "/d", done })
			helpers.assert_eq(effects.copy("t"), true)
			helpers.assert_eq(named(calls, "write")[2], "t")
			package.loaded["clipboard.adapters.clipboard"] = { write = function() return "queued" end }
			helpers.assert_eq(effects.copy("t"), false)
			helpers.assert_eq(effects.issue("line", "text", done), "sent")
			helpers.assert_eq(named(calls, "issue"), { "issue", "line", "text", nil, done })
			world.controllers[1].opts.raise({ check = "lease" })
			helpers.assert_not_nil(named(calls, "window.front"))
		end)
	end)

	helpers.it("raises on an unreadable coverage declaration", function()
		with_native(function(Window)
			package.loaded["core.fs.adapters.json_codec"] = { decode_file = function() return nil, "bad file" end }
			local ok, err = pcall(Window.run_field_report)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "field check: unreadable declaration: bad file")
		end)
	end)
end)

helpers.describe("field check production services (continued)", function()

	helpers.it("tells the interrupted run of the field run engine", function()
		with_native(function(Window, world, calls)
			helpers.assert_eq(Window.show_interrupted_run(), true)
			helpers.assert_not_nil(named(calls, "alert"))
			helpers.assert_eq(named(calls, "open")[2], "/d")
		end)
	end)
end)
