--- tests/unit/onboarding/privacy_settings/test_relaunch_wait_path.lua

--- ==============================================================================
--- MODULE: Restart after a permission, whatever the user's PATH (relaunch-wait-path)
--- DESCRIPTION:
--- Runs the real reopen shell with a PATH that holds nothing. The app must be
--- reopened only once the old launcher has left, else macOS brings the old
--- instance forward and the permission stays without effect.
---
--- ROOT CAUSE ENCODED:
--- The shell called a bare sleep: when the PATH had none, or one that ended at
--- once, every look at the launcher was spent in an instant and the app was
--- reopened while the old one still ran.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("onboarding.adapters.privacy_settings_probe")
local quote = require("core.text.engine.utils_core").shell_quote

local OPEN = "/usr/bin/open"

--- Runs a shell text and returns what it printed.
--- @param text string Shell text.
--- @return string output
local function shell(text)
	local pipe = assert(io.popen("/bin/sh -c " .. quote(text), "r"))
	local output = pipe:read("*a")
	pipe:close()
	return output
end

--- Reopens the app beside a launcher that leaves after half a second. A double
--- stands for the opener and says whether the launcher was still there.
--- @param launcher_pid string|nil What the reopen shell is told of the launcher.
--- @param look string Shell text that prints the answer.
--- @return string output
local function reopen(launcher_pid, look)
	local opened = os.tmpname()
	local opener = opened .. ".open"
	local handle = assert(io.open(opener, "w"))
	handle:write("#!/bin/sh\nif kill -0 $LAUNCHER 2>/dev/null; then echo early; else echo after; fi > "
		.. quote(opened) .. "\n")
	handle:close()
	local argv = Probe.relaunch_argv("/My.app", launcher_pid)
	local text, replaced = argv[2]:gsub(OPEN, function() return "/bin/sh " .. opener end)
	helpers.assert_eq(replaced, 1, "the shell must end with one opener")
	local output = shell("/bin/sleep 0.5 & export LAUNCHER=$!; OPENED=" .. quote(opened) .. "; "
		.. "PATH=/nonexistent /bin/sh -c " .. quote(text) .. " /My.app; " .. look)
	os.remove(opener)
	os.remove(opened)
	return output
end

helpers.describe("restart after a permission (relaunch-wait-path)", function()
	helpers.it("reopens the app only once the launcher has left", function()
		local output = reopen("$LAUNCHER",
			"wait $LAUNCHER; i=0; while [ ! -s \"$OPENED\" ] && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i+1)); done; "
				.. "/bin/cat \"$OPENED\"")
		helpers.assert_eq(output, "after\n")
	end)

	helpers.it("leaves an unknown launcher the time to go", function()
		local output = reopen(nil, "wait $LAUNCHER; [ -s \"$OPENED\" ] && echo reopened || echo waiting")
		helpers.assert_eq(output, "waiting\n")
	end)
end)
