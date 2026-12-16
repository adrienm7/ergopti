--- tests/unit/platform/focus/atspi/test_text_automation_status.lua

--- ==============================================================================
--- MODULE: Text Automation Status Tests (Linux)
--- DESCRIPTION:
--- Field report, KDE Plasma 6.8 Wayland, 2026-11-25: hotstrings were withheld
--- with no log line, no tray row and no diagnostics fact. These tests pin each
--- surface: the summary the diagnostics page shows, the one log line per
--- reason, and the red component_status row of a lasting condition only.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads a fresh status module with a recording component_status double.
--- @return table Status, table reports, table logger
local function fresh()
	local logger = helpers.make_logger_stub()
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["platform.focus.text_automation_status"] = nil
	local Status = require("platform.focus.text_automation_status")
	local reports = {}
	Status._set_dependencies_for_test({
		report = function(problem) reports[#reports + 1] = problem; return true end,
	}, function(key) return "<" .. key .. ">" end)
	return Status, reports
end

helpers.describe("text automation status", function()
	local previous_logger = package.loaded["core.logger.engine.shim"]

	helpers.it("(text-automation-visible) summarises open and closed with the guard's reason", function()
		local Status = fresh()
		helpers.assert_nil(Status.summary(), "unbound reads unknown")
		helpers.assert_nil(Status.mode(), "unbound names no mode")
		local state = { mode = "window", reason = "no_accessible_window" }
		Status.bind(function() return state end)
		helpers.assert_eq({ Status.summary() }, { "open", "no_accessible_window" })
		-- The field run's session check names the mode itself, not only open or closed.
		helpers.assert_eq({ Status.mode() }, { "window", "no_accessible_window" })
		state = { mode = "field", reason = "field_admitted" }
		helpers.assert_eq({ Status.summary() }, { "open", "field_admitted" })
		state = { mode = "closed", reason = "password_field" }
		helpers.assert_eq({ Status.summary() }, { "closed", "password_field" })
		helpers.assert_eq(pcall(Status.bind, function() return state end), false, "a second bind is refused")
	end)

	-- Field report 2026-12-08 (macOS, same contract): the expected window mode
	-- filled the errors log; it is named once per reason, at INFO.
	helpers.it("(text-automation-visible) names a window-mode reason once, at INFO", function()
		local Status = fresh()
		local logger = package.loaded["core.logger.engine.shim"]
		local warnings, notes = 0, 0
		logger.warn = function(_, message)
			if message:find("without a password-field check", 1, true) then warnings = warnings + 1 end
		end
		logger.info = function(_, message)
			if message:find("without a password-field check", 1, true) then notes = notes + 1 end
		end
		Status.publish("window", "no_accessible_window")
		Status.publish("field", "field_admitted")
		Status.publish("window", "no_accessible_window")
		helpers.assert_eq(notes, 1)
		helpers.assert_eq(warnings, 0)
	end)

	helpers.it("(text-automation-visible) a lasting window-mode reason becomes one degraded tray row", function()
		local Status, reports = fresh()
		local rebuilt = 0
		Status.set_notice_listener(function() rebuilt = rebuilt + 1 end)
		Status.publish("window", "no_accessible_window")
		helpers.assert_eq(Status.tick(0), false, "not yet lasting")
		helpers.assert_true(Status.tick(1e12), "five seconds later it is named")
		helpers.assert_eq(#reports, 1)
		helpers.assert_eq(reports[1].code, "text_automation_no_accessible_window")
		helpers.assert_eq(reports[1].label, "<startup.linux_text_unchecked_label>")
		helpers.assert_eq(reports[1].body, "<startup.linux_text_reason_no_accessible_window>")
		helpers.assert_eq(reports[1].degraded, true, "hotstrings still expand: the row draws no red dot")
		helpers.assert_eq(rebuilt, 1)
		helpers.assert_eq(Status.tick(2e12), false, "named once")
		helpers.assert_true(reports[1].active(), "shown while it holds")
		Status.publish("field", "field_admitted")
		helpers.assert_eq(reports[1].active(), false, "hidden once a field verdict is back")
	end)

	helpers.it("(text-automation-visible) the tray waits the registry's notice delay, not a typed one", function()
		local previous_clock = package.loaded["core.logger.engine.monotonic"]
		package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return 1000 end }
		local loaded, Status, reports = pcall(fresh)
		package.loaded["core.logger.engine.monotonic"] = previous_clock
		helpers.assert_true(loaded, tostring(Status))
		local after_ms = require("core.timing.engine.timings").ms("privacy", "text_automation_notice_after_ms")
		helpers.assert_true(after_ms > 0, "the registry holds a positive delay")
		Status.publish("window", "no_accessible_window")
		helpers.assert_eq(Status.tick(1000 + after_ms - 1), false, "one millisecond short of the delay")
		helpers.assert_true(Status.tick(1000 + after_ms), "named once the delay has passed")
		helpers.assert_eq(#reports, 1)
	end)

	helpers.it("(text-automation-visible) a closed condition that withholds everything is named", function()
		local Status, reports = fresh()
		Status.publish("closed", "no_detector")
		helpers.assert_true(Status.tick(1e12))
		helpers.assert_eq(reports[1].label, "<startup.linux_text_closed_label>")
		helpers.assert_eq(reports[1].degraded, false, "withheld hotstrings keep the red dot")
	end)

	helpers.it("(text-automation-visible) transient and by-design reasons never reach the tray", function()
		local Status, reports = fresh()
		for _, reason in ipairs({ "password_field", "protected_context", "settling", "context_pending" }) do
			Status.publish("closed", reason)
			helpers.assert_eq(Status.tick(1e12), false, reason)
		end
		helpers.assert_eq(#reports, 0)
	end)

	helpers.it("(text-automation-visible) a KWin that does not run the focus script is one red row", function()
		local Status, reports = fresh()
		helpers.assert_eq(Status.check_desktop_focus(nil), false, "unknown yet")
		helpers.assert_eq(Status.check_desktop_focus("loaded"), false)
		helpers.assert_true(Status.check_desktop_focus("not_loaded"))
		helpers.assert_eq(Status.check_desktop_focus("unanswered"), false, "named once")
		helpers.assert_eq(#reports, 1)
		helpers.assert_eq(reports[1].code, "kwin_focus_script")
		helpers.assert_eq(reports[1].body, "<startup.linux_kwin_script_body>")
	end)

	helpers.it("(gnome-focus-extension) a GNOME Shell without a reporting extension is a red row until it reports", function()
		local Status, reports = fresh()
		local redraws = 0
		Status.set_notice_listener(function() redraws = redraws + 1 end)
		local problem = nil
		local reader = function() return problem end
		helpers.assert_eq(Status.check_focus_extension(reader), false, "nothing to name yet")
		problem = "inactive"
		helpers.assert_true(Status.check_focus_extension(reader))
		helpers.assert_eq(Status.check_focus_extension(reader), false, "named once")
		helpers.assert_eq(#reports, 1)
		helpers.assert_eq(reports[1].code, "gnome_focus_extension")
		helpers.assert_eq(reports[1].title, "<startup.linux_gnome_extension_label>")
		helpers.assert_eq(reports[1].body, "<startup.linux_gnome_extension_body_inactive>", "what to do for this state")
		helpers.assert_true(reports[1].active(), "the row holds while the problem does")
		problem = nil
		helpers.assert_eq(reports[1].active(), false, "reports arrived: the row leaves the tray")
		helpers.assert_true(Status.check_focus_extension(reader), "the recovery redraws the tray")
		helpers.assert_eq(redraws, 2)
		helpers.assert_eq(Status.check_focus_extension(reader), false)
		helpers.assert_eq(#reports, 1)
	end)

	helpers.it("(gnome-focus-extension) every problem has its own localized advice", function()
		local Focus = helpers.load_module("platform.focus.compositor_focus")
		local Status = fresh()
		local I18n = require("core.i18n.engine.i18n")
		for problem in pairs(Focus.EXTENSION_HINTS) do
			local key = Status.EXTENSION_BODIES[problem]
			helpers.assert_true(type(key) == "string", problem .. " has a body")
			helpers.assert_true(I18n.get(key) ~= key, key .. " is translated")
		end
		for problem in pairs(Status.EXTENSION_BODIES) do
			helpers.assert_true(Focus.EXTENSION_HINTS[problem] ~= nil, problem .. " has a log hint")
		end
		helpers.assert_true(I18n.get("startup.linux_gnome_extension_label") ~= "startup.linux_gnome_extension_label")
	end)

	package.loaded["core.logger.engine.shim"] = previous_logger
	package.loaded["platform.focus.text_automation_status"] = nil
end)
