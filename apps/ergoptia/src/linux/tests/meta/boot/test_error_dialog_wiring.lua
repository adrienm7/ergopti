--- tests/meta/boot/test_error_dialog_wiring.lua

--- ==============================================================================
--- MODULE: The Daemon Hands Its Errors To The Error Window
--- DESCRIPTION:
--- The error window learns of a logged ERROR only through the shared logger
--- core's error observer, and the daemon is the one place that installs it:
--- 1. the observer is installed, with the bridge's on_error, and only after
---    the bridge initialised (an uninitialised bridge has no policy);
--- 2. both happen before main() runs, so the boot's own errors count;
--- 3. no crash dialog is queued at the next start: a crash is announced by the
---    crash reporter's immediate notification only, as on macOS.
---
--- WHY A SOURCE-ORDER SCAN: the daemon's entry point cannot run headless, and
--- both halves of a wrong wiring succeed on their own: a bridge that is never
--- installed, or installed before it has a policy, logs nothing and opens
--- nothing. Only the order in this one file tells them apart.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The daemon entry point's source, comment lines removed so prose cannot
--- stand in for code.
--- @return string
local function daemon_code()
	local handle = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
	local lines = {}
	for line in handle:lines() do
		if not line:match("^%s*%-%-") then lines[#lines + 1] = line end
	end
	handle:close()
	return table.concat(lines, "\n")
end

helpers.describe("daemon wiring: the error window observes logged errors (error-dialog-linux)", function()
	helpers.it("installs the observer after the bridge initialised, before main() (error-dialog-linux)", function()
		local src = daemon_code()
		local init_pos = src:find("ErrorDialog.init()", 1, true)
		local observer_pos = src:find("Logger.set_error_observer(ErrorDialog.on_error)", 1, true)
		local main_pos = src:find("local function main()", 1, true)
		helpers.assert_true(init_pos ~= nil, "the daemon must initialise the error window")
		helpers.assert_true(observer_pos ~= nil, "the daemon must install the error window as the logger's error observer")
		helpers.assert_true(main_pos ~= nil, "main() must still be findable, or this test compares nothing")
		helpers.assert_true(init_pos < observer_pos, "the observer must be installed once the bridge has its policy")
		helpers.assert_true(observer_pos < main_pos, "the observer must be installed before main(), so boot errors count")
	end)

	helpers.it("(error-dialog-ending) gives the window the shutdown owner's answer", function()
		helpers.assert_contains(daemon_code(), "ErrorDialog.shutdown_requested = shutdown.is_requested")
	end)

	helpers.it("queues no crash dialog at the next start, the immediate notification being the only notice (error-dialog-linux)", function()
		local src = daemon_code()
		helpers.assert_eq(src:find("notify_last_crash", 1, true), nil, "the next-start crash dialog is gone")
		helpers.assert_true(src:find("CrashReporter", 1, true) ~= nil, "the crash reporter must still be wired")
	end)

	helpers.it("removes the legacy text dumps once at startup (legacy-crash-cleanup)", function()
		local src = daemon_code()
		local call = "CrashReporter.remove_legacy_dumps()"
		local first = src:find(call, 1, true)
		helpers.assert_true(first ~= nil, "the daemon must clean the legacy crash dumps at startup")
		helpers.assert_eq(src:find(call, first + 1, true), nil, "the cleanup runs once per start")
	end)
end)
