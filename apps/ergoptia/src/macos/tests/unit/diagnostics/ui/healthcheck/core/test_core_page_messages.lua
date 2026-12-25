--- tests/unit/diagnostics/ui/healthcheck/core/test_core_page_messages.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Page Messages (macOS)
--- DESCRIPTION:
--- The messages between the window and its page: ready, probes, validation,
--- export, today's log and closing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local with_window = Fixture.with_window
local logged = Fixture.logged
local has_log = Fixture.has_log
local post = Fixture.post
local last_message = Fixture.last_message
local native_count = Fixture.native_count





-- ====================================
-- ====================================
-- ======= 1/ The Page Messages =======
-- ====================================
-- ====================================

helpers.describe("healthcheck core: page messages", function()
	helpers.it("answers ready with the first snapshot and starts local probes", function()
		with_window(function(_, w)
			post(w, "ready")
			local message = last_message(w)
			helpers.assert_eq(w.scripts[1], "if(window.receiveDiagnostics)window.receiveDiagnostics(J1)")
			helpers.assert_eq(message.type, "init")
			helpers.assert_eq(message.schema_is_config, true)
			helpers.assert_eq(message.context, "redaction-context")
			helpers.assert_eq(w.events, { "archive", "refresh", "probes" })
			local run = w.probes[1]
			helpers.assert_true(run.schema == w.schema and run.snapshot == message.snapshot)
			helpers.assert_eq(run.options, { local_only = true })
			helpers.assert_eq(w.archived.detailed, false, "a new window starts without details")
			helpers.assert_true(has_log(w, "info", "Diagnostics page ready."))
			helpers.assert_nil(w.validated, "ready is not an action")
		end)
	end)

	helpers.it("logs a page that cannot be initialised", function()
		with_window(function(_, w)
			w.on_refresh = function() error("cleanup broken", 0) end
			post(w, "ready")
			helpers.assert_true(has_log(w, "error", "The diagnostics page could not be initialised: cleanup broken"))
		end)
	end)

	helpers.it("merges a probe answer and pushes it, ignoring a replaced snapshot", function()
		with_window(function(core, w)
			post(w, "ready")
			local run = w.probes[1]
			local sections = { system = { extra = "x" } }
			run.answer("net", { state = "ok" }, sections)
			helpers.assert_eq(run.snapshot.probes.net, { state = "ok" })
			helpers.assert_eq(run.snapshot.sections.system, { os = "mac", extra = "x" })
			local message = last_message(w)
			helpers.assert_eq(message, { type = "probe", id = "net", result = { state = "ok" }, sections = sections })
			run.answer("bare", { state = "ok" })
			helpers.assert_eq(last_message(w).id, "bare")
			post(w, { action = "refresh" })
			local scripts = #w.scripts
			run.answer("late", { state = "ok" })
			helpers.assert_eq(#w.scripts, scripts)
			helpers.assert_nil(run.snapshot.probes.late)
			helpers.assert_nil(w.probes[2].snapshot.probes.late)
			local fresh = w.probes[2]
			core.close_window()
			fresh.answer("closed", { state = "ok" })
			helpers.assert_nil(fresh.snapshot.probes.closed)
		end)
	end)

	helpers.it("logs a message that cannot be encoded, refused or delivered", function()
		for _, case in ipairs({
			{ "encode_error", true, "A diagnostics message could not be encoded: cycle.", 0 },
			{ "encode_result", false, "A diagnostics message could not be encoded: false.", 0 },
			{ "evaluate_error", true, "The diagnostics page could not be reached: no page.", 0 },
			{ "script_error", "bad", "The diagnostics page refused a 'action' message.", 1 },
		}) do
			with_window(function(_, w)
				w[case[1]] = case[2]
				post(w, { action = "cancel" })
				helpers.assert_eq(#w.scripts, case[4])
				helpers.assert_eq(logged(w, "error"), { case[3] })
			end)
		end
	end)
end)

helpers.describe("healthcheck core: page exports", function()
	helpers.it("validates against the documents and refuses what they do not allow", function()
		with_window(function(_, w)
			local body = { action = "close", refuse = "unknown_action" }
			post(w, body)
			helpers.assert_true(w.validated[1] == body)
			helpers.assert_true(w.validated[2].schema == w.schema)
			helpers.assert_eq(w.validated[2].templates, { "t" })
			helpers.assert_eq(w.validated[2].driver, "macos")
			helpers.assert_eq(logged(w, "warn"), { "Refused a diagnostics page action (unknown_action)." })
			helpers.assert_eq(w.events, {})
			helpers.assert_eq(native_count(w, "delete"), 0)
		end)
	end)

	helpers.it("shares the captured page checks, or says the export failed", function()
		with_window(function(_, w)
			local action = { action = "export_snapshot", export_sequence = 4, day_log = true }
			post(w, action)
			local message = last_message(w)
			local snapshot = w.captured[1]
			helpers.assert_true(w.captured[2] == action)
			helpers.assert_eq(message, { type = "action", action = "export_snapshot", ok = true,
				export_sequence = 4, snapshot = snapshot, share_text = "shared text" })
			helpers.assert_true(w.documented[1] == snapshot and w.documented[2] == w.schema)
			helpers.assert_eq(w.documented[3], "tr:notice.key")
			helpers.assert_eq(w.documented[4], true)
			helpers.assert_true(has_log(w, "info", "Diagnostics page action: export_snapshot."))
			post(w, { action = "export_snapshot", export_sequence = 5 })
			helpers.assert_eq(w.documented[4], false)
			w.capture = false
			w.documented = nil
			post(w, { action = "export_snapshot", export_sequence = 6 })
			helpers.assert_eq(last_message(w),
				{ type = "action", action = "export_snapshot", ok = false, export_sequence = 6 })
			helpers.assert_nil(w.documented)
		end)
	end)
end)

helpers.describe("healthcheck core: today's log and closing", function()
	helpers.it("discards today's log when unticked", function()
		with_window(function(_, w)
			post(w, { action = "day_log", enabled = false })
			helpers.assert_eq(last_message(w), { type = "action", action = "day_log", ok = true, state = "off" })
			helpers.assert_eq(w.discarded.driver, "macos")
			helpers.assert_nil(w.prepared)
			helpers.assert_eq(w.events, { "refresh" })
		end)
	end)

	helpers.it("prepares today's log when ticked and says whether it attaches", function()
		with_window(function(_, w)
			w.day_reply = { type = "action", state = "ready", lines = 3, bytes = 90 }
			post(w, { action = "day_log", enabled = true })
			helpers.assert_eq(w.events, { "refresh", "flush:true" })
			helpers.assert_eq(w.prepared[1].driver, "macos")
			helpers.assert_true(w.prepared[2].schema == w.schema)
			helpers.assert_eq(w.prepared[3], "redaction-context")
			helpers.assert_eq(w.prepared[4], "/logs/today.log:42")
			helpers.assert_eq(logged(w, "start"), { "Collecting today's log for the report…" })
			helpers.assert_eq(logged(w, "success"), { "Today's log is ready: 3 lines, 90 bytes." })
			helpers.assert_eq(logged(w, "warn"), {})
			helpers.assert_eq(last_message(w), w.day_reply)
			helpers.assert_nil(w.discarded)
			w.day_reply = { type = "action", state = "too_big" }
			post(w, { action = "day_log", enabled = true })
			helpers.assert_eq(logged(w, "warn"), { "Today's log is not attachable: too_big." })
			helpers.assert_eq(last_message(w), w.day_reply)
		end)
	end)

	helpers.it("closes on the page's request", function()
		with_window(function(core, w)
			w.delete = function() return false end
			post(w, { action = "close" })
			helpers.assert_true(has_log(w, "error", "Healthcheck page close did not commit; exact WebView retained: false."))
			helpers.assert_true(core.window() == w.view)
		end)
		with_window(function(core, w)
			post(w, { action = "close" })
			helpers.assert_nil(core.window())
		end)
	end)
end)
