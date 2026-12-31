--- tests/unit/diagnostics/ui/field_check/test_field_check_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Window Behaviour (macOS)
--- DESCRIPTION:
--- The exact behaviour of diagnostics/ui/field_check/init.lua beyond
--- test_window.lua and test_field_report.lua: the row table, the report dialog,
--- the progress banner's life, the refusals of the field report run, and the
--- production services it builds when none are given.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.unit.diagnostics.ui.field_check.field_check_fixture")
local with_window, logged = Fixture.with_window, Fixture.logged
local session_of, handoff = Fixture.session_of, Fixture.handoff

helpers.describe("field check rows", function()
	helpers.it("names each row's check and title", function()
		with_window(function(Window)
			local seen = {}
			for _, rows in ipairs({ Window.ROWS, Window.SHARED_ROWS }) do
				for id, row in pairs(rows) do
					seen[id] = row.check .. " " .. row.title .. (row.watches_keys and " keys" or "")
				end
			end
			helpers.assert_eq(seen, {
				field_check_lease = "lease menu.debug.field_check_lease",
				field_check_owned_runtime = "owned_runtime menu.debug.field_check_owned_runtime",
				field_check_toolchain = "toolchain menu.debug.field_check_toolchain",
				field_check_login_items = "login_items menu.debug.field_check_login_items",
				field_check_key_accounting = "key_accounting menu.debug.field_check_key_accounting keys",
				field_check_network = "network menu.debug.field_check_network",
				composer_check = "composer menu.debug.composer_check",
			})
			local Checks = require("diagnostics.engine.field_check.checks")
			helpers.assert_eq(Window.ROWS.field_check_key_accounting.planned_ms(),
				{ Checks.KEY_ACCOUNTING_SECONDS * 1000 })
			helpers.assert_eq(Window.FIELD_REPORT_ROW, "field_report")
			helpers.assert_eq(Window.FIELD_REPORT_TITLE, "menu.debug.field_report")
			helpers.assert_eq(Window.step_title_key("x"), "field_report.step_title.x")
			helpers.assert_eq(Window.TYPING_CHECKS,
				{ typing_selftest = true, hotstring_roundtrip = true, prediction_tooltip = true })
		end)
	end)
end)

helpers.describe("field check run", function()
	helpers.it("refuses while a check runs, under the row's title", function()
		with_window(function(Window, world, services)
			world.running = true
			helpers.assert_eq(Window.run("field_check_network", services), false)
			helpers.assert_eq(world.notes,
				{ { "[menu.debug.field_check_network]", "[field_check.busy]", "warn" } })
			helpers.assert_nil(world.check)
		end)
	end)

	helpers.it("shows the result after the hand-off delay, with copy before close", function()
		with_window(function(Window, world, services)
			helpers.assert_eq(Window.run("field_check_toolchain", services), true)
			helpers.assert_eq(world.check, "toolchain")
			helpers.assert_eq(#world.notes, 0, "no key watch is announced")
			helpers.assert_eq(#world.ticks, 0, "no banner without a plan")
			world.click, world.copy_answer = "[field_check.copy]", true
			world.finish("R")
			helpers.assert_eq(world.delays, { handoff() })
			helpers.assert_eq(world.alerts[1], { "[menu.debug.field_check_toolchain]", "report of R",
				"[field_check.copy]", "[field_check.close]" })
			helpers.assert_eq(world.copies, { "report of R" })
			helpers.assert_true(logged(world, "info|Report copy done."))
			helpers.assert_eq(world.notes, { { "[menu.debug.field_check_toolchain]", "[field_check.copied]", "info" } })
		end)
	end)

	helpers.it("says nothing was copied when the clipboard refuses", function()
		with_window(function(Window, world, services)
			Window.run("field_check_lease", services)
			world.click, world.copy_answer = "[field_check.copy]", false
			world.finish("R")
			helpers.assert_true(logged(world, "info|Report copy refused."))
			helpers.assert_eq(#world.notes, 0)
		end)
	end)

	helpers.it("announces the watch time and closes the banner once", function()
		with_window(function(Window, world, services)
			local seconds = require("diagnostics.engine.field_check.checks").KEY_ACCOUNTING_SECONDS
			world.now = 500
			helpers.assert_eq(Window.run("field_check_key_accounting", services), true)
			helpers.assert_eq(world.notes[1], { "[menu.debug.field_check_key_accounting]",
				"watch " .. tostring(seconds) .. " s", "info" })
			world.now = 500 + 4000
			world.ticks[1]()
			helpers.assert_eq(world.shown, { "left " .. seconds, "left " .. (seconds - 4) })
			world.finish("R")
			world.finish("R")
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(world.closes, 1)
		end)
	end)

	helpers.it("closes the banner of a check that did not start", function()
		with_window(function(Window, world, services)
			world.start_answer = false
			helpers.assert_eq(Window.run("field_check_key_accounting", services), false)
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(world.closes, 1)
		end)
	end)

	helpers.it("answers the engine's refusal for a row without a banner", function()
		with_window(function(Window, world, services)
			world.start_answer = false
			helpers.assert_eq(Window.run("field_check_lease", services), false)
			helpers.assert_eq(world.closes, 0)
		end)
	end)
end)

helpers.describe("field report run refusals", function()
	helpers.it("says why there is no session", function()
		with_window(function(Window, world, services)
			services.session = function() return nil, "no folder" end
			helpers.assert_eq(Window.run_field_report(services), false)
			helpers.assert_true(logged(world, "error|The field report cannot run: no field run session (no folder)."))
			helpers.assert_eq(world.notes,
				{ { "[menu.debug.field_report]", "[field_check.all.unavailable]", "warn" } })
		end)
	end)

	for why, key in pairs({ busy = "field_check.busy", other = "field_check.all.unavailable" }) do
		helpers.it("tells a session refusal " .. why .. " and frees the row", function()
			with_window(function(Window, world, services)
				services.session = function() return session_of(world, {}, why) end
				helpers.assert_eq(Window.run_field_report(services), false)
				helpers.assert_true(logged(world, "warn|The field report refused by the field run session: " .. why .. "."))
				helpers.assert_eq(world.notes, { { "[menu.debug.field_report]", "[" .. key .. "]", "warn" } })
				world.window_answer = true
				services.session = function() return session_of(world, {}) end
				helpers.assert_eq(Window.run_field_report(services), true)
			end)
		end)
	end

	helpers.it("notifies a second click when no window can come forward", function()
		for _, case in ipairs({ { windowed = false, front = true, fronts = 0 }, { windowed = true, front = false, fronts = 1 } }) do
			with_window(function(Window, world, services)
				services.session = function() return session_of(world, {}) end
				world.window_answer, world.front_answer = case.windowed, case.front
				Window.run_field_report(services)
				helpers.assert_eq(Window.run_field_report(services), false)
				helpers.assert_eq(world.fronts, case.fronts)
				helpers.assert_eq(world.notes,
					{ { "[menu.debug.field_report]", "[field_check.busy]", "warn" } })
				helpers.assert_true(logged(world, "warn|The field report refused: it is still running."))
			end)
		end
	end)

	helpers.it("starts a run in a fresh module, and again after a reset", function()
		with_window(function(_, world, services)
			package.loaded["diagnostics.ui.field_check"] = nil
			local Window = require("diagnostics.ui.field_check")
			services.session = function() return session_of(world, {}) end
			world.window_answer = true
			helpers.assert_eq(Window.run_field_report(services), true)
			helpers.assert_eq(Window.run_field_report(services), false)
			Window._reset()
			helpers.assert_eq(Window.run_field_report(services), true)
		end)
	end)

	helpers.it("brings no window forward while the first one still opens", function()
		with_window(function(Window, world, services)
			services.session = function() return session_of(world, {}) end
			world.front_answer = true
			local again
			services.window = function()
				again = Window.run_field_report(services)
				return true
			end
			helpers.assert_eq(Window.run_field_report(services), true)
			helpers.assert_eq(again, false)
			helpers.assert_eq(world.fronts, 0)
			helpers.assert_eq(world.notes, { { "[menu.debug.field_report]", "[field_check.busy]", "warn" } })
		end)
	end)

	helpers.it("stops a run whose window does not answer true", function()
		with_window(function(Window, world, services)
			services.session = function() return session_of(world, {}) end
			world.window_answer = "yes"
			helpers.assert_eq(Window.run_field_report(services), true)
			helpers.assert_eq(world.controllers[1].events, { "lost:window_unavailable" })
			helpers.assert_true(logged(world, "error|The field report window could not open; the run stops."))
		end)
	end)
end)

helpers.describe("field report run", function()
	local STEPS = { { id = "s1", check = "lease" }, { id = "s2", check = "hotstring_roundtrip" } }

	helpers.it("wires its controller to the session, the window and the confirmation", function()
		with_window(function(Window, world, services)
			services.session = function() return session_of(world, STEPS) end
			world.window_answer = true
			Window.run_field_report(services)
			local opts = world.controllers[1].opts
			helpers.assert_eq(opts.log, "diagnostics.ui.field_check")
			helpers.assert_eq(opts.logger, package.loaded["core.logger.engine.logger"])
			helpers.assert_true(logged(world, "start|In-app field report started…"))
			helpers.assert_eq(opts.open_key, "field_report.open_finder")
			helpers.assert_eq(opts.title_of({ id = "s1" }), "[field_report.step_title.s1]")
			helpers.assert_eq(opts.cancel(), "cancel-answer")
			helpers.assert_eq(world.cancelled_session, true)
			helpers.assert_eq(opts.effects, services.effects)
			helpers.assert_eq(world.windowed_for, world.controllers[1])
			helpers.assert_eq(opts.reopen(), true)
			world.window_answer = 1
			helpers.assert_eq(opts.reopen(), false)
			opts.raise({ check = "lease" })
			helpers.assert_eq(world.fronts, 1)
			for check in pairs(Window.TYPING_CHECKS) do opts.raise({ check = check }) end
			helpers.assert_eq(world.fronts, 1)
			local answers = {}
			world.click = "[field_report.confirm_stop.stop]"
			opts.confirm_stop(function(stop) answers[#answers + 1] = stop end)
			world.click = "[field_report.confirm_stop.continue]"
			opts.confirm_stop(function(stop) answers[#answers + 1] = stop end)
			helpers.assert_eq(answers, { true, false })
			helpers.assert_eq(world.delays, { handoff(), handoff() })
			helpers.assert_eq(world.alerts[1], { "[menu.debug.field_report]", "[field_report.confirm_stop.body]",
				"[field_report.confirm_stop.continue]", "[field_report.confirm_stop.stop]" })
		end)
	end)

	helpers.it("feeds the report from the observer and frees the row at the end", function()
		with_window(function(Window, world, services)
			services.session = function() return session_of(world, STEPS) end
			world.window_answer = true
			Window.run_field_report(services)
			local controller = world.controllers[1]
			world.observer.step_started(1, STEPS[1])
			world.observer.step_recorded(1, STEPS[1], { verdict = "pass" })
			world.observer.step_recorded(2, STEPS[2], { step = "named", verdict = "fail" })
			helpers.assert_eq(controller.events, { "started:s1", "recorded:s1:pass", "recorded:named:fail" })
			world.observer.finished({ passed = true }, "/dir")
			local opts = world.summary_opts
			helpers.assert_eq(#opts.results, 2)
			helpers.assert_eq(opts.not_run, { "nr" })
			helpers.assert_eq(opts.coverage, "coverage")
			helpers.assert_eq(opts.dir, "/dir")
			helpers.assert_eq(opts.separate, {
				{ row = "field_check_key_accounting" }, { row = "field_check_login_items" },
				{ row = "field_check_owned_runtime" }, { row = "field_check_toolchain" },
			})
			helpers.assert_eq(world.save_opts.driver, "macos")
			helpers.assert_eq(world.save_opts.text, "TEXT")
			helpers.assert_eq(controller.finish_args[2], "TEXT")
			helpers.assert_eq(controller.finish_args[3], "details")
			helpers.assert_eq(controller.finish_args[4], "file")
			helpers.assert_true(logged(world, "evidence|Field report result: LINE"))
			helpers.assert_true(logged(world, "success|In-app field report finished: pass."))
			helpers.assert_eq(#world.alerts, 0, "the window holds the report")
			helpers.assert_eq(Window.run_field_report(services), true, "the row is free again")
		end)
	end)
end)

helpers.describe("field report run (continued)", function()

	for outcome, done in pairs({ fail = {}, interrupted = { interrupted = true, passed = true } }) do
		helpers.it("logs a run that ends " .. outcome, function()
			with_window(function(Window, world, services)
				services.session = function() return session_of(world, {}) end
				world.window_answer = false
				Window.run_field_report(services)
				world.observer.finished(done, "/dir")
				helpers.assert_true(logged(world, "success|In-app field report finished: " .. outcome .. "."))
				helpers.assert_true(logged(world, "warn|The field report window is not open; the report opens in a dialog."))
				helpers.assert_eq(world.alerts[1][1], "[menu.debug.field_report]")
				helpers.assert_eq(world.alerts[1][2], "TEXT")
			end)
		end)
	end
end)

helpers.describe("interrupted field report", function()
	helpers.it("words a run with no step, no counts and an unknown cause", function()
		with_window(function(Window)
			helpers.assert_eq(Window.interrupted_text({ kind = "odd", reason = "r", dir = "/d" }),
				"field_report.interrupted.body|?|?|[field_report.interrupted.no_step]|"
					.. "[field_report.interrupted.cause.unknown] (r)|/d")
		end)
	end)

	helpers.it("logs a run that cannot be read", function()
		with_window(function(Window, world, services)
			services.interrupted_run = function() error("corrupt", 0) end
			helpers.assert_eq(Window.show_interrupted_run(services), false)
			helpers.assert_true(logged(world, "error|The interrupted field report could not be read: corrupt."))
			helpers.assert_eq(#world.delays, 0)
		end)
	end)

	helpers.it("offers Finder first and opens nothing on Close", function()
		with_window(function(Window, world, services)
			world.interrupted = { dir = "/d", reason = "r", kind = "quit" }
			world.click = "[field_check.close]"
			helpers.assert_eq(Window.show_interrupted_run(services), true)
			helpers.assert_eq(world.delays, { handoff() })
			helpers.assert_eq(world.alerts[1][3], "[field_report.open_finder]")
			helpers.assert_eq(world.alerts[1][4], "[field_check.close]")
			helpers.assert_nil(world.folder)
			world.click = "[field_report.open_finder]"
			world.folder_answer = true
			Window.show_interrupted_run(services)
			helpers.assert_eq(world.folder, "/d")
			helpers.assert_true(not logged(world, "error|The interrupted field report folder could not be shown."))
			world.folder_answer = false
			Window.show_interrupted_run(services)
			helpers.assert_true(logged(world, "error|The interrupted field report folder could not be shown."))
		end)
	end)
end)
