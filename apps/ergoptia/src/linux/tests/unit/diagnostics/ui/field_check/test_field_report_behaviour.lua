--- tests/unit/diagnostics/ui/field_check/test_field_report_behaviour.lua

--- ==============================================================================
--- MODULE: In-App Field Report Behaviour (Linux)
--- DESCRIPTION:
--- The paths the window contract does not walk: the native services, the
--- refused and failing page actions, the closing rules and the report of an
--- interrupted run.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_report_world")

local with_report, make_world, finish =
	World.with_report, World.make_world, World.finish
local last_message, interrupted = World.last_message, World.interrupted

helpers.describe("field report behaviour: identity and native services", function()
	helpers.it("names its bridge, its row's title and each step's title key", function()
		with_report(nil, function(Ui)
			helpers.assert_eq(Ui.bridge_name, "field_report")
			helpers.assert_eq(Ui.ROW, require("settings._generated.keys").COMMAND.FIELD_REPORT)
			helpers.assert_eq(Ui.TITLE_KEY, "menu.debug." .. Ui.ROW)
			helpers.assert_eq(Ui.step_title_key("abc"), "field_report.step_title.abc")
			helpers.assert_eq(Ui.is_running(), false)
		end)
	end)

	helpers.it("builds its native services from the field run, the window and the opener", function()
		local world = {}
		local env = { translate = function(key) return key end }
		env.dialog = function() return true end
		env.notify = function(message) world.note = message end
		env.defer = function(fn) fn() end
		with_report({
			["diagnostics.engine.field_run.field_run"] = {
				current = function() return nil end,
				read_declaration = function(path) world.declaration = path; return { points = {} } end,
				take_interrupted_in_app = function()
					return { dir = "/run/d", index = 1, total = 2, step = "s", kind = "k", reason = "r" }
				end,
			},
			["diagnostics.ui.field_check.window"] = { native_services = function(spec)
				world.spec_arg = spec
				return env
			end },
			["core.ui.ui.webview_manager"] = { is = "manager" },
			["apps.adapters.desktop_opener"] = { open = function(dir, done, guard)
				world.open_args = { dir, done, guard }
				return "request"
			end },
			["core.i18n.engine.i18n"] = { get_locale = function() return "de" end },
			["diagnostics.ui.healthcheck.report"] = { report_field_run = function(...)
				world.issue_args = { n = select("#", ...), ... }
				return "issued"
			end },
		}, function(Ui)
			helpers.assert_eq(Ui.show_interrupted_run(), true)
			helpers.assert_nil(world.spec_arg)
			helpers.assert_nil(env.session())
			env.coverage()
			helpers.assert_contains(world.declaration, "/diagnostics/data/field_todo_coverage.json")
			helpers.assert_eq(env.window, { is = "manager" })
			helpers.assert_eq(env.locale(), "de")
			local done = function() end
			helpers.assert_eq(env.open_folder("/d", done), "request")
			helpers.assert_eq({ world.open_args[1], world.open_args[2] }, { "/d", done })
			helpers.assert_eq(world.open_args[3](), true)
			helpers.assert_eq(env.issue("l", "t", done), "issued")
			helpers.assert_eq(world.issue_args, { n = 4, "l", "t", nil, done })
			helpers.assert_eq(Ui.run(), false, "the daemon has no session")
			helpers.assert_eq(world.note, "field_check.all.unavailable")
		end)
	end)
end)

helpers.describe("field report behaviour: the page", function()
	helpers.it("answers nothing without a run, and refuses what is not an action", function()
		with_report(nil, function(Ui, lines)
			helpers.assert_nil(Ui.on_message("ready"))
			helpers.assert_eq(lines, { "warn: A field report window message arrived with no run on screen." })
			local world = make_world()
			Ui.run(world.services)
			for _, payload in ipairs({ "other", {}, { action = 4 }, { action = "delete" } }) do
				helpers.assert_nil(Ui.on_message(payload))
				helpers.assert_eq(lines[#lines], "warn: Refused a field report window message that is not one of its actions.")
			end
			helpers.assert_eq(world.session.cancelled, 0)
		end)
	end)

	helpers.it("refuses copy, open_folder and issue while the run goes on", function()
		with_report(nil, function(Ui)
			local world = make_world()
			Ui.run(world.services)
			for _, name in ipairs({ "copy", "open_folder", "issue" }) do
				helpers.assert_eq(Ui.on_message({ action = name }), { type = "action", action = name, ok = false })
			end
			helpers.assert_eq({ #world.copies, #world.opened }, { 0, 0 })
			helpers.assert_nil(world.issued)
		end)
	end)

	helpers.it("answers each action's outcome, success only for true", function()
		with_report(nil, function(Ui)
			local world = make_world({ copy_answer = "yes" })
			Ui.run(world.services)
			finish(world)
			helpers.assert_eq(Ui.on_message({ action = "copy" }), { type = "action", action = "copy", ok = false })
			world.copy_answer = true
			helpers.assert_eq(Ui.on_message({ action = "copy" }).ok, true)
			Ui.on_message({ action = "open_folder" })
			world.open_done({ ok = false })
			helpers.assert_eq(last_message(world), { type = "action", action = "open_folder", ok = false })
			world.open_done("junk")
			helpers.assert_eq(last_message(world).ok, false)
			world.open_refused = true
			Ui.on_message({ action = "open_folder" })
			helpers.assert_eq(last_message(world), { type = "action", action = "open_folder", ok = false })
			Ui.on_message({ action = "issue" })
			world.issue_done("yes")
			helpers.assert_eq(last_message(world), { type = "action", action = "issue", ok = false })
			world.issue_done(true)
			helpers.assert_eq(last_message(world).ok, true)
		end)
	end)

	helpers.it("turns a raising action into a refusal", function()
		with_report(nil, function(Ui, lines)
			local world = make_world()
			world.services.copy = function() error("clipboard gone", 0) end
			Ui.run(world.services)
			finish(world)
			helpers.assert_eq(Ui.on_message({ action = "copy" }), { type = "action", action = "copy", ok = false })
			helpers.assert_contains(lines[#lines], "error: The field report window action 'copy' failed: clipboard gone")
		end)
	end)

	helpers.it("closes through the window's own closer when it has one", function()
		with_report(nil, function(Ui)
			local world = make_world()
			Ui.run(world.services)
			finish(world)
			local closed = 0
			Ui.on_message({ action = "close" }, nil, { close_owned_window = function() closed = closed + 1; return true end })
			helpers.assert_eq({ closed, world.hidden }, { 1, 0 })
			helpers.assert_nil(Ui.on_message("ready"), "the finished run was forgotten")
			helpers.assert_eq(Ui.run(world.services), true)
		end)
	end)
end)

helpers.describe("field report behaviour: the page", function()
	helpers.it("keeps the finished run when its window did not close", function()
		with_report(nil, function(Ui)
			local world = make_world()
			Ui.run(world.services)
			finish(world)
			world.services.window.hide = function() return false end
			Ui.on_message({ action = "close" })
			Ui.on_message({ action = "copy" })
			helpers.assert_eq(#world.copies, 1, "the run is still on screen")
		end)
	end)

	helpers.it("stops the run after a confirmed close, hiding the window", function()
		for _, owned in ipairs({ true, false }) do
			with_report(nil, function(Ui)
				local world = make_world({ answer = false })
				Ui.run(world.services)
				local context = owned and { close_owned_window = function() world.owned_closed = true; return true end } or nil
				Ui.on_message({ action = "close" }, nil, context)
				world.deferred[1]()
				helpers.assert_eq(world.session.cancelled, 1)
				helpers.assert_eq(world.hidden, owned and 0 or 1)
				helpers.assert_eq(world.owned_closed, owned or nil)
			end)
		end
	end)

	helpers.it("does not cancel when the run ended while the person was asked", function()
		with_report(nil, function(Ui)
			local world = make_world()
			Ui.run(world.services)
			Ui.on_message({ action = "close" })
			world.services.dialog = function()
				finish(world)
				return false
			end
			world.deferred[1]()
			helpers.assert_eq(world.session.cancelled, 0)
			helpers.assert_eq(world.hidden, 0)
		end)
	end)

	helpers.it("does not ask at all once the run ended", function()
		with_report(nil, function(Ui)
			local world = make_world()
			Ui.run(world.services)
			Ui.on_message({ action = "close" })
			Ui.on_window_closed()
			finish(world)
			for _, fn in ipairs(world.deferred) do fn() end
			for _, shown in ipairs(world.dialogs) do
				helpers.assert_eq(shown[1], "[menu.debug.field_report]")
				helpers.assert_true(shown[2] ~= "[field_report.confirm_stop.body]", "no question after the end")
			end
			helpers.assert_eq(world.session.cancelled, 0)
		end)
	end)
end)

helpers.describe("field report behaviour: the run", function()
	helpers.it("shows its window in the current locale and hides a finished one before a new run", function()
		with_report(nil, function(Ui, lines)
			local world = make_world()
			helpers.assert_eq(Ui.run(world.services), true)
			helpers.assert_eq(world.show_args, { "field_report", "fr" })
			helpers.assert_eq(Ui.is_running(), true)
			finish(world)
			helpers.assert_eq(world.hidden, 0)
			Ui.run(world.services)
			helpers.assert_eq(world.hidden, 1)
			helpers.assert_eq(world.hid, "field_report")
			helpers.assert_eq(lines[1], "start: In-app field report started…")
		end)
	end)

	helpers.it("says busy when the running window cannot come to the front", function()
		with_report(nil, function(Ui)
			local world = make_world({ front = false })
			Ui.run(world.services)
			helpers.assert_eq(Ui.run(world.services), false)
			helpers.assert_eq(world.notes, { "[field_check.busy]" })
		end)
	end)

	helpers.it("says unavailable for a session that refuses for another reason", function()
		with_report(nil, function(Ui)
			local world = make_world()
			world.session.submit_in_app = function() return nil, "stopped" end
			helpers.assert_eq(Ui.run(world.services), false)
			helpers.assert_eq(world.notes, { "[field_check.all.unavailable]" })
			helpers.assert_eq(Ui.is_running(), false)
		end)
	end)

	helpers.it("logs the verdict of the summary", function()
		for _, case in ipairs({ { false, "pass" }, { true, "interrupted" } }) do
			with_report(nil, function(Ui, lines)
				local world = make_world()
				Ui.run(world.services)
				finish(world, case[1])
				local found
				for _, line in ipairs(lines) do
					if line == "success: In-app field report finished: " .. case[2] .. "." then found = true end
				end
				helpers.assert_true(found, case[2])
			end)
		end
	end)

	helpers.it("warns when the folder of a windowless report cannot be revealed", function()
		with_report({ ["diagnostics.ui.field_check.window"] = { show_report = function() end } }, function(Ui, lines)
			local world = make_world({ windowed = false, open_refused = true })
			world.session.cancel_in_app = function() finish(world, true); return true end
			Ui.run(world.services)
			helpers.assert_eq(world.opened, { "/fr" })
			helpers.assert_eq(lines[#lines], "warn: The field report folder could not be revealed.")
			world.open_done({ ok = false, error = "no manager" })
			helpers.assert_eq(lines[#lines], "warn: The field report folder could not be revealed (no manager).")
			local before = #lines
			world.open_done({ ok = true })
			helpers.assert_eq(#lines, before)
		end)
	end)
end)

helpers.describe("field report behaviour: the run", function()
	helpers.it("stops the run when the window cannot open again after its close box", function()
		with_report(nil, function(Ui, lines)
			local world = make_world({ answer = true })
			Ui.run(world.services)
			Ui.on_window_closed()
			world.windowed = false
			world.deferred[1]()
			helpers.assert_eq(world.session.cancelled, 1)
			local found
			for _, line in ipairs(lines) do
				if line == "error: The field report window could not open again; the run stops." then found = true end
			end
			helpers.assert_true(found)
		end)
	end)

	helpers.it("forgets a finished run whose window was closed", function()
		with_report(nil, function(Ui)
			local world = make_world()
			Ui.run(world.services)
			finish(world)
			Ui.on_window_closed()
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_nil(Ui.on_message("ready"))
			Ui.on_window_closed()
		end)
	end)
end)

helpers.describe("field report behaviour: the interrupted run", function()
	helpers.it("fills its text with the index, total, step, cause and folder", function()
		with_report(nil, function(Ui)
			local world = interrupted({ dir = "/d", index = 2, total = 5, step = "field_tray", kind = "lost", reason = "why" },
				"field_report.interrupted.cause.lost")
			helpers.assert_eq(Ui.show_interrupted_run(world.services), true)
			helpers.assert_eq(#world.dialogs, 0, "the dialog waits for a fresh turn")
			world.deferred[1]()
			helpers.assert_eq(world.dialogs[1], { "[field_report.interrupted.title]",
				"2/5 [field_report.step_title.field_tray] | KNOWN (why) | /d",
				"[field_report.open_files]", "[field_check.close]" })
			helpers.assert_eq(world.opened, {}, "Close opens nothing")
		end)
	end)

	helpers.it("names the unknowns and opens the folder on request, warning on refusal", function()
		with_report(nil, function(Ui, lines)
			local world = interrupted({ dir = "/d", reason = "r", kind = "odd" })
			world.answer, world.open_refused = true, true
			Ui.show_interrupted_run(world.services)
			world.deferred[1]()
			helpers.assert_eq(world.dialogs[1][2], "?/? NOSTEP | UNKNOWN (r) | /d")
			helpers.assert_eq(world.opened, { "/d" })
			helpers.assert_eq(lines[#lines], "warn: The interrupted field report folder could not be revealed.")
			local before = #lines
			world.open_done({ ok = false })
			helpers.assert_eq(#lines, before + 1)
			world.open_done({ ok = true })
			helpers.assert_eq(#lines, before + 1)
		end)
	end)

	helpers.it("answers false when nothing was interrupted or it cannot be read", function()
		with_report(nil, function(Ui, lines)
			local world = interrupted(nil)
			helpers.assert_eq(Ui.show_interrupted_run(world.services), false)
			world.services.interrupted_run = function() error("unreadable", 0) end
			helpers.assert_eq(Ui.show_interrupted_run(world.services), false)
			helpers.assert_eq(lines, { "error: The interrupted field report could not be read: unreadable." })
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)
end)
