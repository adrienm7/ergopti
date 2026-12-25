--- tests/unit/platform/system/test_region_capture_steps.lua

--- ==============================================================================
--- MODULE: One Region Tool At A Time
--- DESCRIPTION:
--- Each step of the region cascade keeps one protocol whatever its tool does: a
--- picture is 0, the user's Escape 3, an absent tool 127 and a failure any
--- other code. The cascade turns those into one answer, and its log says what
--- happened at every step.
--- ==============================================================================

local helpers = require("tests.helpers")
local Box = require("tests.support.platform.system_shell_box")
local Region = require("platform.system.region_capture")
local SystemCommands = require("core.process.engine.system_commands")

local WAYLAND, X11 = { WAYLAND_DISPLAY = "wayland-0" }, { DISPLAY = ":0" }
-- A stand-in that writes the picture to its last argument, as the tools do,
-- and refuses to write over a file left there.
local DRAWS = 'for file; do :; done; [ ! -e "$file" ] || exit 9; printf png > "$file"'

--- One step by its name.
local function step(name)
	for _, candidate in ipairs(Region.STEPS) do
		if candidate.name == name then return candidate end
	end
	error("no step named " .. name)
end

--- Runs one step over an empty reserved destination.
--- @return integer code, table calls, string|nil picture
local function run_step(name, programs, variables)
	local code, calls, picture
	Box.open(programs, function(box)
		Box.write(box.out, "")
		code = box:run(step(name).script, { box.out }, variables)
		calls, picture = box.calls(), Box.read(box.out)
		for index, line in ipairs(calls) do calls[index] = line:gsub(box.out:gsub("%p", "%%%0"), "OUT") end
	end)
	return code, calls, picture
end

helpers.describe("region steps: each tool's own protocol", function()
	helpers.it("leaves the picture at the destination and exits 0", function()
		local cases = {
			{ "grim_slurp", { slurp = "echo '1,2 3x4'", grim = DRAWS }, WAYLAND, { "slurp ", "grim -g 1,2 3x4 OUT" } },
			{ "gnome_screenshot", { ["gnome-screenshot"] = DRAWS }, {}, { "gnome-screenshot -a -f OUT" } },
			{ "spectacle", { spectacle = DRAWS }, {}, { "spectacle -b -n -r -o OUT" } },
			{ "maim", { maim = DRAWS }, X11, { "maim -s OUT" } },
		}
		for _, case in ipairs(cases) do
			local code, calls, picture = run_step(case[1], case[2], case[3])
			helpers.assert_eq(code, 0, case[1])
			helpers.assert_eq(picture, "png", case[1])
			helpers.assert_eq(calls, case[4], case[1] .. " is asked for a drawn region")
		end
	end)

	helpers.it("answers 3 when the user gave the selection up", function()
		local cases = {
			{ "grim_slurp", { slurp = "exit 1", grim = DRAWS }, WAYLAND },
			{ "grim_slurp", { slurp = "exit 0", grim = DRAWS }, WAYLAND },
			{ "gnome_screenshot", { ["gnome-screenshot"] = "exit 0" }, {} },
			{ "spectacle", { spectacle = "exit 0" }, {} },
			{ "maim", { maim = "echo 'Selection was cancelled by keystroke' >&2; exit 1" }, X11 },
			{ "maim", { maim = "echo 'Cancelled' >&2; exit 1" }, X11 },
		}
		for index, case in ipairs(cases) do
			local code, _, picture = run_step(case[1], case[2], case[3])
			helpers.assert_eq(code, Region.EXIT_CANCELLED, case[1] .. ", case " .. index)
			helpers.assert_eq((picture or ""):find("png", 1, true), nil, case[1] .. " leaves no picture")
		end
	end)

	helpers.it("answers 127 for a tool this session does not have, without running another", function()
		local cases = {
			{ "portal", { gio = "exit 0" }, WAYLAND }, { "portal", { gdbus = "exit 0" }, WAYLAND },
			{ "portal", { gio = "exit 0", gdbus = "exit 0" }, X11 },
			{ "grim_slurp", { slurp = "echo 1" }, WAYLAND }, { "grim_slurp", { grim = DRAWS }, WAYLAND },
			{ "grim_slurp", { slurp = "echo 1", grim = DRAWS }, X11 },
			{ "gnome_screenshot", {}, {} }, { "spectacle", {}, {} },
			{ "maim", {}, X11 }, { "maim", { maim = DRAWS }, WAYLAND },
		}
		for index, case in ipairs(cases) do
			local code, calls = run_step(case[1], case[2], case[3])
			helpers.assert_eq(code, Region.EXIT_ABSENT, case[1] .. ", case " .. index)
			helpers.assert_eq(#calls, 0, case[1] .. " runs nothing")
		end
	end)

	helpers.it("answers 1 for a tool that failed", function()
		local cases = {
			{ "grim_slurp", { slurp = "echo 1", grim = "exit 1" }, WAYLAND },
			{ "grim_slurp", { slurp = "echo 1", grim = "exit 0" }, WAYLAND },
			{ "gnome_screenshot", { ["gnome-screenshot"] = "exit 5" }, {} },
			{ "spectacle", { spectacle = "exit 5" }, {} },
			{ "maim", { maim = "echo 'Failed to open the display' >&2; exit 5" }, X11 },
			{ "maim", { maim = "exit 0" }, X11 },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq((run_step(case[1], case[2], case[3])), 1, case[1] .. ", case " .. index)
		end
	end)

	helpers.it("draws the portal's region interactively into the destination", function()
		local portal = 'case "$1" in monitor) sleep 0.1; printf "%s\\n" "/request/ergopti_$PPID: org.freedesktop.portal.Request.Response'
			.. ' (uint32 0, {\'uri\': <\'file://$BOX/shot.png\'>})"; exec sleep 5 ;; esac'
		local gio = 'case "$1" in copy) printf png > "$4" ;; esac'
		local code, calls, picture = run_step("portal", { gdbus = portal, gio = gio }, WAYLAND)
		helpers.assert_eq(code, 0)
		helpers.assert_eq(picture, "png")
		helpers.assert_contains(table.concat(calls, "\n"), '"interactive": <true>')
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ The cascade ==================
-- =========================================
-- =========================================

--- Runs the cascade over scripted step results.
--- @param wayland boolean|nil
--- @param results table step name -> result; a step without one is absent.
--- @return table outcome { path, reason, answers, log = levels, last = the last line, said = every line, destinations }
local function cascade(wayland, results)
	local outcome = { answers = 0, destinations = {}, said = {} }
	local levels = {}
	Region.select({
		wayland = wayland, destination = "/run/x/capture.png",
		run = function(script, destination, callback)
			outcome.destinations[#outcome.destinations + 1] = destination
			for _, candidate in ipairs(Region.STEPS) do
				if SystemCommands.fill(candidate.script) == script then
					return callback(results[candidate.name] or { ok = false, code = 127, error = "exit code 127" })
				end
			end
			error("a script that is no step")
		end,
		log = function(level, wording, ...)
			levels[#levels + 1], outcome.last = level, string.format(wording, ...)
			outcome.first = outcome.first or outcome.last
			outcome.said[#outcome.said + 1] = outcome.last
		end,
	}, function(path, reason) outcome.path, outcome.reason, outcome.answers = path, reason, outcome.answers + 1 end)
	outcome.log = table.concat(levels, ",")
	return outcome
end

helpers.describe("region cascade: one answer, every step logged", function()
	helpers.it("logs the capture, the Escape and the timeout that end it", function()
		local captured = cascade(true, { portal = { ok = true, code = 0 } })
		helpers.assert_eq(captured.path, "/run/x/capture.png")
		helpers.assert_eq(captured.destinations, { "/run/x/capture.png" }, "each step writes to the one destination")
		helpers.assert_eq(captured.log, "info,info")
		helpers.assert_contains(captured.first, "Wayland session, 4 tool(s)", "the session is named")
		local cancelled = cascade(false, { gnome_screenshot = { ok = false, code = 3 } })
		helpers.assert_eq(cancelled.reason, "cancelled")
		helpers.assert_eq(cancelled.log, "info,info")
		helpers.assert_contains(cancelled.first, "X11 session, 3 tool(s)", "the session is named")
		local hung = cascade(false, { spectacle = { ok = false, timed_out = true, error = "timeout" } })
		helpers.assert_eq(hung.reason, "capture_timed_out")
		helpers.assert_eq(hung.log, "info,debug,warn", "an absent tool is a detail, a hung one a warning")
		for _, outcome in ipairs({ captured, cancelled, hung }) do helpers.assert_eq(outcome.answers, 1, "one answer") end
	end)

	helpers.it("names in the log which tools were absent and which failed", function()
		local none = cascade(false, {})
		helpers.assert_eq(none.reason, "capture_tool_missing")
		helpers.assert_eq(none.log, "info,debug,debug,debug,warn")
		helpers.assert_contains(none.last, "absent gnome_screenshot, spectacle, maim; failed none")
		local failed = cascade(false, {
			gnome_screenshot = { ok = false, code = 1, error = "exit code 1" }, spectacle = { ok = false, error = "spawn failed" },
			maim = { ok = false, code = 2, error = "exit code 2" },
		})
		helpers.assert_eq(failed.reason, "capture_failed")
		helpers.assert_eq(failed.log, "info,warn,warn,warn,warn")
		helpers.assert_contains(failed.last, "absent none; failed gnome_screenshot (1), spectacle (spawn failed), maim (2)")
		helpers.assert_eq(failed.answers, 1)
		helpers.assert_eq(failed.said[2], "Region capture with gnome_screenshot failed: exit code 1; trying the next tool.")
		local one = cascade(false, { spectacle = { ok = false, code = 1 }, maim = { ok = false, code = 2 } })
		helpers.assert_contains(one.last, "absent gnome_screenshot; failed spectacle (1), maim (2)")
		one = cascade(false, { maim = { ok = false, code = 2 } })
		helpers.assert_contains(one.last, "absent gnome_screenshot, spectacle; failed maim (2)")
	end)

	helpers.it("needs its ports and a destination", function()
		local function log() end
		local function run() end
		for expected, ports in pairs({
			["needs the port run"] = { log = log, destination = "/x" }, ["needs the port log"] = { run = run, destination = "/x" },
			["needs a destination"] = { run = run, log = log, destination = "" },
		}) do
			local refusal = helpers.assert_throws(function() Region.select(ports, function() end) end, expected)
			helpers.assert_contains(tostring(refusal), expected)
		end
		local refusal = helpers.assert_throws(function() Region.select({ run = run, log = log }, function() end) end, "no destination")
		helpers.assert_contains(tostring(refusal), "needs a destination")
	end)
end)

helpers.describe("region cascade: which session it runs in", function()
	helpers.it("reads the session's type, else its Wayland socket", function()
		local cases = {
			{ {}, false }, { { XDG_SESSION_TYPE = "wayland" }, true }, { { XDG_SESSION_TYPE = "x11" }, false },
			{ { WAYLAND_DISPLAY = "wayland-0" }, true }, { { WAYLAND_DISPLAY = "" }, false },
			{ { DISPLAY = ":0", XDG_SESSION_TYPE = "x11", WAYLAND_DISPLAY = "wayland-1" }, true },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(Region.is_wayland(function(name) return case[1][name] end), case[2], "session " .. index)
		end
		local Session = require("tests.support.platform.system_session")
		Session.with_environment({ XDG_SESSION_TYPE = "wayland", WAYLAND_DISPLAY = false }, function()
			helpers.assert_eq(Region.is_wayland(), true, "the daemon's own environment by default")
		end)
	end)
end)
