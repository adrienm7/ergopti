--- tests/unit/platform/system/test_portal_screenshot_step.lua

--- ==============================================================================
--- MODULE: The Portal Step, Request By Request
--- DESCRIPTION:
--- What the step asks of the desktop's screenshot portal and in which order,
--- what it leaves behind however it ends, and the answers it does not take for
--- a picture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Box = require("tests.support.platform.system_shell_box")
local Portal = require("platform.system.portal_screenshot")
local Timings = require("core.timing.engine.timings")
local uv = require("luv")

local WAYLAND = { WAYLAND_DISPLAY = "wayland-0" }

-- The stand-in programs. The monitor notes its process, says its lines after
-- the call was made, then waits as the real one does.
local MONITOR = 'case "$1" in monitor) echo $$ > "$BOX/monitor"; [ -n "$SILENT" ] || { until [ -e "$BOX/called" ]; do sleep 0.02; done; '
	.. 'printf "%s\\n" %s; }; exec sleep 30 ;; call) : > "$BOX/called"; exit ${REFUSED:-0} ;; esac'
local GIO = 'case "$1" in copy) [ ! -e "$4" ] || exit 1; [ -z "$EMPTY" ] || { : > "$4"; exit 0; }; printf png > "$4"; exit ${COPY:-0} ;; esac'

--- A Response line for a token, `$PPID` being the step that asked.
local function response(token, code, results)
	return '"/org/freedesktop/portal/desktop/request/1_9/' .. token .. ": org.freedesktop.portal.Request.Response (uint32 " .. code
		.. ", {" .. results .. '})"'
end

local PICTURE = "'uri': <'file:///home/me/shot%20one.png'>"
local ANSWER = response("ergopti_$PPID", 0, PICTURE)

--- The step with a wait of seconds in place of the minutes a user is given, so
--- that an answer never heard fails its case instead of holding the suite.
local function command(interactive)
	return (Portal.command(interactive):gsub("%-lt " .. Portal.WAIT_STEPS, "-lt 50"))
end

--- Whether the box's monitor still runs, once a stopped one had the time to end.
local function monitor_runs(box)
	local process = Box.read(box.root .. "/monitor")
	if not process then return false end
	for _ = 1, 100 do
		local state = (Box.read("/proc/" .. process:match("%d+") .. "/stat") or ""):match("^%d+ %b() (%a)")
		-- Z: ended, and waiting for the parent it was left to.
		if not state or state == "Z" then return false end
		uv.sleep(20)
	end
	return true
end

--- Runs the step over an empty reserved destination.
--- @param lines string The monitor's lines, as quoted shell words.
--- @param variables table|nil Beside the Wayland display.
--- @param others table|nil Other stand-in programs.
--- @return table outcome { code, picture, calls, left = names left in the temporary folder, monitor = still running }
local function step(lines, variables, others)
	local environment = { WAYLAND_DISPLAY = "wayland-0" }
	for name, value in pairs(variables or {}) do environment[name] = value end
	local outcome = {}
	-- The words go through gsub's replacement: a percent sign is escaped.
	local programs = { gdbus = (MONITOR:gsub(" %%s;", function() return " " .. lines .. ";" end)), gio = GIO }
	for name, script in pairs(others or {}) do programs[name] = script end
	Box.open(programs, function(box)
		Box.write(box.out, "")
		outcome.code = box:run(command(true) .. ' "$1"', { box.out }, environment)
		outcome.calls, outcome.picture, outcome.left = box.calls(), Box.read(box.out), Box.entries(box.tmp)
		for index, line in ipairs(outcome.calls) do outcome.calls[index] = line:gsub(box.out:gsub("%p", "%%%0"), "OUT") end
		outcome.monitor = monitor_runs(box)
	end)
	return outcome
end

helpers.describe("portal step: the request", function()
	helpers.it("listens first, asks once, then copies and removes the desktop's picture", function()
		local outcome = step(ANSWER)
		helpers.assert_eq({ outcome.code, outcome.picture }, { 0, "png" })
		local bus = " --session --dest org.freedesktop.portal.Desktop"
		helpers.assert_eq(outcome.calls[1], "gdbus monitor" .. bus, "the portal may answer at once")
		helpers.assert_eq((outcome.calls[2]:gsub("ergopti_%d+", "TOKEN")), "gdbus call" .. bus .. " --object-path /org/freedesktop/portal/desktop"
			.. ' --method org.freedesktop.portal.Screenshot.Screenshot  {"handle_token": <"TOKEN">, "interactive": <true>}')
		helpers.assert_eq({ outcome.calls[3], outcome.calls[4], #outcome.calls }, { "gio copy -- file:///home/me/shot%20one.png OUT",
			"gio remove -- file:///home/me/shot%20one.png", 4 })
	end)

	helpers.it("gives its listener the time to listen before it asks", function()
		local outcome = step(ANSWER, nil, { sleep = 'exec /bin/sleep "$@"' })
		local waited, asked
		for index, call in ipairs(outcome.calls) do
			if call == "sleep " .. Portal.POLL_SECONDS then waited = waited or index end
			if call:find("^gdbus call") then asked = index end
		end
		helpers.assert_true(waited ~= nil and waited < asked, "one wait comes before the request")
	end)

	helpers.it("waits as long as the registry says, and names its answers", function()
		helpers.assert_eq(tonumber(Portal.POLL_SECONDS), Timings.ms("adapters", "portal_screenshot_poll_ms") / 1000)
		helpers.assert_eq(Portal.WAIT_STEPS * Timings.ms("adapters", "portal_screenshot_poll_ms"),
			Timings.ms("adapters", "portal_screenshot_wait_ms"))
		helpers.assert_eq({ Portal.RESPONSE_OK, Portal.RESPONSE_CANCELLED }, { 0, 1 }, "the portal's own codes")
	end)

	helpers.it("is interactive or not, nothing else", function()
		local refusal = helpers.assert_throws(function() Portal.command("yes") end, "no mode")
		helpers.assert_contains(tostring(refusal), "the portal step is interactive or not")
	end)
end)

helpers.describe("portal step: the answer", function()
	helpers.it("reads only the answer to its own request", function()
		local other = response("other_1", 1, "")
		local outcome = step(other .. " " .. ANSWER .. " " .. response("ergopti_$PPID", 1, ""))
		helpers.assert_eq({ outcome.code, outcome.picture }, { 0, "png" }, "another application's cancellation, and a second answer")
	end)

	helpers.it("tells a cancellation from a failure, and copies nothing for either", function()
		local cases = {
			{ response("ergopti_$PPID", 1, ""), 3 }, { response("ergopti_$PPID", 2, PICTURE), 1 }, { response("ergopti_$PPID", 0, ""), 1 },
			{ response("ergopti_$PPID", 0, "'uri': <'https://example.org/shot.png'>"), 1 },
		}
		for index, case in ipairs(cases) do
			local outcome = step(case[1])
			helpers.assert_eq({ outcome.code, outcome.picture, #outcome.calls }, { case[2], "", 2 }, "answer " .. index)
		end
	end)

	helpers.it("fails when the picture did not reach the destination", function()
		helpers.assert_eq(step(ANSWER, { COPY = "1" }).code, 1, "the copy failed part-way")
		local empty = step(ANSWER, { EMPTY = "1" })
		helpers.assert_eq({ empty.code, empty.calls[4] and empty.calls[4]:match("^gio %a+") }, { 1, "gio remove" }, "an empty picture")
	end)
end)

helpers.describe("portal step: what it leaves", function()
	helpers.it("ends its monitor and removes its notes however it ends", function()
		for promise, outcome in pairs({ ["a capture"] = step(ANSWER), ["a refused call"] = step(ANSWER, { REFUSED = "1" }) }) do
			helpers.assert_eq(outcome.left, {}, promise)
			helpers.assert_eq(outcome.monitor, false, promise .. ": the monitor is gone")
		end
	end)

	helpers.it("cleans up too when it is stopped while it waits", function()
		for _, signal in ipairs({ "HUP", "TERM" }) do
			local code, left, runs
			Box.open({ gdbus = MONITOR, gio = GIO }, function(box)
				local run = command(true) .. ' "$1" & step=$!; until [ -e "$BOX/called" ]; do sleep 0.02; done; '
					.. "kill -" .. signal .. " $step; wait $step; echo $?"
				local _, output = box:run(run, { box.out }, { WAYLAND_DISPLAY = "wayland-0", SILENT = "1" })
				code, left, runs = tonumber(output:match("(%d+)%s*$")), Box.entries(box.tmp), monitor_runs(box)
			end)
			helpers.assert_eq({ code, left }, { 1, {} }, "stopped by " .. signal)
			helpers.assert_eq(runs, false, "its monitor is gone after " .. signal)
		end
	end)

	helpers.it("runs nothing without Wayland or without a portal client", function()
		for index, case in ipairs({ { { gdbus = MONITOR, gio = GIO }, {} }, { { gio = GIO }, WAYLAND }, { { gdbus = MONITOR }, WAYLAND } }) do
			Box.open(case[1], function(box)
				helpers.assert_eq((box:run(command(true) .. ' "$1"', { box.out }, case[2])), 1, "session " .. index)
				helpers.assert_eq({ box.calls(), Box.entries(box.tmp) }, { {}, {} }, "session " .. index)
			end)
		end
	end)
end)
