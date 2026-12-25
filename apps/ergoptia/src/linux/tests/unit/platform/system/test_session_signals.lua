--- tests/unit/platform/system/test_session_signals.lua

--- ==============================================================================
--- MODULE: Session Lock and Sleep Signals Test (Linux)
--- DESCRIPTION:
--- Which of logind's signals mean that the user leaves the session.
--- ==============================================================================

local helpers = require("tests.helpers")
local Signals = require("platform.system.session_signals")

helpers.describe("logind's lock and sleep signals", function()
	helpers.it("recognizes a lock and a sleep, not their end", function()
		helpers.assert_true(Signals.ends_session("Lock", "()"))
		helpers.assert_true(Signals.ends_session("PrepareForSleep", "(true,)"))
		helpers.assert_eq(Signals.ends_session("PrepareForSleep", "(false,)"), false, "a wake")
		local changed = "('org.freedesktop.login1.Session', {'%s': <%s>}, @as [])"
		helpers.assert_true(Signals.ends_session("PropertiesChanged", changed:format("LockedHint", "true")))
		helpers.assert_eq(Signals.ends_session("PropertiesChanged", changed:format("LockedHint", "false")), false, "an unlock")
		helpers.assert_eq(Signals.ends_session("PropertiesChanged", changed:format("IdleHint", "true")), false, "an idle session")
		helpers.assert_eq(Signals.ends_session("PropertiesChanged", "'LockedHint': <true>"), true, "the bare hint")
	end)
end)
