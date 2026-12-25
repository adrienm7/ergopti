--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_behaviour.lua

--- ==============================================================================
--- MODULE: Error Window Behaviour (macOS)
--- DESCRIPTION:
--- The policy and the native window of diagnostics/ui/error_dialog.lua: the
--- presentation delay, the window budget, the native calls and every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")
local with_dialog, fire, open, messages = Fixture.with_dialog, Fixture.fire, Fixture.open, Fixture.messages
local logged, logged_prefix = Fixture.logged, Fixture.logged_prefix

helpers.describe("error window behaviour: policy", function()
	helpers.it("keeps quiet before init, then presents after the shared delay", function()
		with_dialog({}, function(Dialog, world)
			helpers.assert_eq(Dialog.on_error("m", "t", "t"), true)
			helpers.assert_eq(#world.timers, 0)
			Dialog.init()
			Dialog.on_error("m", "t", "t")
			helpers.assert_eq(world.timers[1].delay, 0.25)
		end)
	end)

	helpers.it("opens three windows an hour on the monotonic clock", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			local function raise(name, at)
				world.now = at
				Dialog.on_error(name, "t", "t")
				local scheduled = #world.timers
				fire(world)
				if scheduled > 0 then world.page({ body = { action = "close" } }) end
				return scheduled
			end
			helpers.assert_eq(raise("a", 10), 1)
			helpers.assert_eq(raise("b", 20), 1)
			helpers.assert_eq(raise("c", 30), 1)
			helpers.assert_eq(raise("d", 3609), 0)
			helpers.assert_eq(raise("d", 3610), 1)
		end)
	end)

	helpers.it("frees the policy when the window cannot be scheduled", function()
		with_dialog({ uncommitted = { [0.25] = true } }, function(Dialog, world)
			Dialog.init()
			Dialog.on_error("a", "t", "t")
			helpers.assert_true(logged(world, "error|The error window could not be scheduled."))
			local stale = world.timers[1].fn
			world.timers = {}
			stale()
			helpers.assert_eq(world.windows, 0, "an uncommitted timer opens nothing")
			Dialog.on_error("b", "t", "t")
			helpers.assert_eq(#world.timers, 1, "the slot is free")
		end)
	end)

	helpers.it("logs a dropped window when a reload began before it opened", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			Dialog.on_error("a", "t", "t")
			world.terminal = true
			fire(world)
			helpers.assert_eq(world.windows, 0)
			helpers.assert_true(logged(world, "info|A reload or quit is under way; the error window stays closed."))
		end)
	end)

	helpers.it("restarts the folded count with each window", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world, "a")
			Dialog.on_error("b", "t", "t")
			world.page({ body = { action = "close" } })
			Dialog.on_error("c", "t", "t")
			fire(world)
			world.page({ body = "ready" })
			local all = messages(world)
			helpers.assert_eq(all[#all].more, 0)
		end)
	end)
end)

helpers.describe("error window behaviour: policy (continued)", function()

	helpers.it("admits a change only for a boolean the config file and the store accept", function()
		for _, case in ipairs({ { value = "no" }, { value = false, rewrite_refused = true },
			{ value = false, save_refused = true } }) do
			with_dialog({ rewrite_refused = case.rewrite_refused, save_refused = case.save_refused },
				function(Dialog, world)
					Dialog.init()
					helpers.assert_eq(Dialog.set_enabled(case.value), false)
					helpers.assert_eq(Dialog.is_enabled(), true, "unchanged")
					helpers.assert_eq(next(world.stored), nil)
					if case.value == "no" then helpers.assert_nil(world.rewritten) end
				end)
		end
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			helpers.assert_eq(Dialog.set_enabled(false), true)
			helpers.assert_eq(Dialog.is_enabled(), false)
			helpers.assert_eq(world.stored, { ["script.show_error_dialog"] = false })
		end)
	end)

	helpers.it("forgets everything on reset", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world, "a")
			Dialog._reset()
			helpers.assert_eq(world.released, 1)
			helpers.assert_eq(Dialog.on_error("b", "t", "t"), true)
			helpers.assert_eq(#world.timers, 0, "no policy after a reset")
			helpers.assert_eq(Dialog.init(), true)
			Dialog.on_error("a", "t %s", "t x")
			helpers.assert_eq(#world.timers, 1, "the seen signatures are forgotten")
		end)
	end)
end)

helpers.describe("error window behaviour: the native window", function()
	helpers.it("builds a centred, titled, focusable window over the shared page", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(world.geometry_id, "error_dialog")
			helpers.assert_eq(world.frame, { x = 399, y = 299, w = 401, h = 301 })
			helpers.assert_eq(world.options, { developerExtrasEnabled = false })
			helpers.assert_eq(world.handler_name, "error_dialog")
			helpers.assert_eq(world.controller_given, world.controller)
			helpers.assert_contains(world.html_dir, "ui/error_dialog/")
			helpers.assert_eq(world.chrome[1], world.view)
			helpers.assert_eq(world.chrome[2], { style_masks = 112 })
			helpers.assert_eq(world.view.children, false)
			helpers.assert_eq(world.calls.windowTitle, "App [common.error_title]")
			helpers.assert_eq(world.calls.allowTextEntry, true)
			helpers.assert_eq(world.calls.allowGestures, false)
			helpers.assert_eq(world.calls.html, "<page>")
			helpers.assert_eq(world.calls.shown, true)
			helpers.assert_eq(world.tracked, world.view)
			helpers.assert_eq(world.focus[1], world.view)
			helpers.assert_eq(world.focus[2], true)
			helpers.assert_eq(world.focus[3](), true)
			helpers.assert_true(logged(world, "success|Error window opened."))
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.focus[3](), false)
			helpers.assert_true(logged(world, "info|Error window action: close."))
		end)
	end)

	helpers.it("falls back to the AppKit mask values", function()
		with_dialog({ masks = {} }, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(world.chrome[2], { style_masks = 11 })
		end)
	end)

	helpers.it("keeps opening when one chrome step fails", function()
		with_dialog({ chrome_fails = true }, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_true(logged(world, "warn|shadow() failed: nope."))
			helpers.assert_eq(world.second_step, true)
			helpers.assert_true(logged(world, "success|Error window opened."))
		end)
	end)
end)

helpers.describe("error window behaviour: the native window (continued)", function()

	local refusals = {
		{ "report_error", { report_error = true }, "error|The error report could not be built: ", 0 },
		{ "html_error", { html_error = true }, "error|The error window page could not be built: no page.", 0 },
		{ "html_type", { html_type = 5 }, "error|The error window page could not be built: 5.", 0 },
		{ "no_geometry", { no_geometry = true },
			"error|No geometry for 'error_dialog' in apps.manifest.json; the window cannot open.", 0 },
		{ "no_controller", { no_controller = true }, "error|The error window message handler could not be created: nil.", 0 },
		{ "no_webview", { no_webview = true }, "error|The error window could not be created: nil.", 0 },
		{ "policy_other", { policy_other = true }, "error|The error window native policy was refused: ", 1 },
		{ "children_stay", { children_stay = true }, "error|The error window native policy was refused: ", 1 },
		{ "callback_error", { callback_error = true }, "error|The error window message handler was refused: callback refused.", 1 },
		{ "no_close_owner", { no_close_owner = true }, "error|The error window close owner was refused: ", 1 },
		{ "html_nil", { html = false }, "error|The error window page could not be loaded: false.", 1 },
		{ "show_false", { show = false }, "error|The error window could not be shown: false.", 1 },
	}
	for _, case in ipairs(refusals) do
		helpers.it("tells the user and frees the policy after " .. case[1], function()
			with_dialog(case[2], function(Dialog, world)
				open(Dialog, world, "a")
				helpers.assert_true(logged_prefix(world, case[3]), "missing log: " .. case[3])
				helpers.assert_eq(world.deleted, case[4])
				helpers.assert_eq(#world.alerts, 1)
				helpers.assert_eq(world.alerts[1][1], "error_dialog")
				helpers.assert_eq(world.alerts[1][2], "dialog.window_unavailable.error_body|/logs/errors.log")
				helpers.assert_true(not logged(world, "success|Error window opened."))
				Dialog.on_error("b", "t", "t")
				helpers.assert_eq(#world.timers, 1, "the policy is free for the next error")
			end)
		end)
	end

	helpers.it("names the fallback path when today's errors file is unknown, and survives a failing alert", function()
		with_dialog({ no_webview = true, no_errors_path = true }, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(world.alerts[1][2], "dialog.window_unavailable.error_body|/alert/path")
		end)
		with_dialog({ no_webview = true, alert_error = true }, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_true(logged_prefix(world, "warn|The error window failure could not be shown: "))
		end)
	end)

	helpers.it("sends the catalogue once the page has loaded, and only then", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.navigation("didStartNavigation")
			helpers.assert_eq(#world.scripts, 0)
			world.navigation("didFinishNavigation")
			helpers.assert_eq(world.scripts, { 'if(window.i18n_apply){window.i18n_apply({"hello":"world"});}' })
			world.page({ body = { action = "close" } })
			world.navigation("didFinishNavigation")
			helpers.assert_eq(#world.scripts, 1, "a closed window gets nothing")
		end)
	end)

	helpers.it("logs a catalogue it cannot prepare", function()
		with_dialog({ no_strings = true }, function(Dialog, world)
			open(Dialog, world)
			world.navigation("didFinishNavigation")
			helpers.assert_eq(#world.scripts, 0)
			helpers.assert_true(logged(world, "error|The error window's strings could not be prepared."))
		end)
	end)
end)

helpers.describe("error window behaviour: the native window (continued again)", function()

	helpers.it("keeps the owner of a window that refuses to be deleted", function()
		with_dialog({ delete_answer = false }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "close" } })
			helpers.assert_true(logged_prefix(world,
				"error|The error window could not be closed; exact owner retained: false."))
			helpers.assert_eq(world.released, 0, "the session is retained")
		end)
	end)

	helpers.it("waits for the closing notification after a deferred delete", function()
		with_dialog({ delete_answer = true }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "close" } })
			helpers.assert_true(logged(world, "info|Error window native close requested."))
			helpers.assert_eq(world.released, 0)
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.deleted, 1, "never deleted twice")
			world.window_callback("closing")
			helpers.assert_eq(world.released, 1)
		end)
	end)
end)
