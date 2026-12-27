--- tests/unit/gestures/engine/actions/test_window_switch_worker.lua

--- ==============================================================================
--- MODULE: Window Switch Worker Stages
--- DESCRIPTION:
--- What the child process of the cursor-screen window switch reports: the
--- snapshot it records, the permit it waits for before touching a window, and
--- the activation it only asks for while everything it captured still holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.unit.gestures.engine.actions.window_switch_worker_rig")
local Packets = require("tests.unit.gestures.engine.actions.window_switch_packets")
local Timings = require("core.timing.engine.timings")

local SLEEP_MS = Timings.ms("adapters", "window_switch_worker_sleep_ms")

local function snapshot(change)
	local rig = Rig.new("snapshot")
	if change then change(rig) end
	return rig, rig.run()
end

local function focus(change)
	local rig = Rig.new("focus")
	if change then change(rig) end
	return rig, rig.run()
end

helpers.describe("Window switch worker: the snapshot stage", function()
	helpers.it("records the desktop and an empty configuration digest, then succeeds", function()
		local rig, status = snapshot()
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.text("initial"), Packets.INITIAL)
		helpers.assert_eq(rig.text("digest"), "NONE\n")
		helpers.assert_eq(rig.ran("digest"), 0)
		helpers.assert_eq(rig.ran("activate"), 0)
		helpers.assert_eq(rig.initialised, { "production dependencies" })
		helpers.assert_eq(rig.utf8_installs, 1, "LuaJIT has no utf8 of its own")
		helpers.assert_eq(rig.fs.held(), 0)
	end)

	helpers.it("runs the whole query under a time limit with every program at its trusted path", function()
		local rig = snapshot()
		local command = rig.commands[1].text
		helpers.assert_true(command:find("/trusted/timeout --foreground 1 /bin/sh -c ", 1, true) == 1)
		helpers.assert_true(command:sub(-12) == " 2>/dev/null")
		for _, name in ipairs({ "xwininfo", "sed", "xdotool", "xrandr", "xprop" }) do
			helpers.assert_true(command:find("tool_" .. name .. "=", 1, true) ~= nil, name)
			helpers.assert_true(command:find("/trusted/" .. name, 1, true) ~= nil, name)
		end
	end)

	helpers.it("records the digest of the configuration it was given", function()
		local rig, status = snapshot(function(rig) rig.args[8] = "/home/u/my config.toml" end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.text("digest"), Rig.DIGEST .. "\n")
		local command = rig.commands[2].text
		helpers.assert_true(command:find("/trusted/timeout --foreground 1 /bin/sh -c ", 1, true) == 1)
		helpers.assert_true(command:find("/trusted/sha256sum", 1, true) ~= nil)
		helpers.assert_true(command:find("sh '/home/u/my config.toml' 2>/dev/null", 1, true) ~= nil)
	end)

	for _, case in ipairs({
		{ "the program failed", false, Rig.DIGEST .. "  -\n" },
		{ "the runner answered something else than true", 0, Rig.DIGEST .. "  -\n" },
		{ "63 digits", true, Rig.DIGEST:sub(2) .. "  -\n" },
		{ "65 digits", true, Rig.DIGEST .. "0  -\n" },
		{ "text before the digest", true, "x " .. Rig.DIGEST .. "  -\n" },
		{ "a named file instead of the input", true, Rig.DIGEST .. "  /etc/x\n" },
	}) do
		helpers.it("fails without a record when the digest is refused: " .. case[1], function()
			local rig, status = snapshot(function(rig)
				rig.args[8] = "/home/u/config.toml"
				rig.digest_answer = function() return case[2], case[3] end
			end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.text("digest"), "")
			helpers.assert_eq(rig.text("initial"), "")
		end)
	end
end)

helpers.describe("Window switch worker: an answer it cannot record", function()
	for _, case in ipairs({
		{ "the query failed", function() return false, Packets.INITIAL end },
		{ "the query answered something else than true", function() return 0, Packets.INITIAL end },
		{ "the answer is cut short", function() return true, Packets.INITIAL:sub(1, -2) end },
		{ "the answer names no root window", function()
			return true, (Packets.INITIAL:gsub("source\nROOT=100\n", "", 1):gsub("focus\n101\n100\nend_focus\n", "", 1))
		end },
		{ "the answer is over 64 KiB", function() return true, Packets.sized(65537) end },
	}) do
		helpers.it("fails without a record when " .. case[1], function()
			local rig, status = snapshot(function(rig) rig.queries = { case[2] } end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.text("initial"), "")
			helpers.assert_eq(rig.text("digest"), "")
		end)
	end

	helpers.it("accepts an answer of exactly 64 KiB", function()
		local packet = Packets.sized(65536)
		helpers.assert_eq(#packet, 65536)
		local rig, status = snapshot(function(rig) rig.queries = { packet } end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.text("initial"), packet)
	end)

	for _, case in ipairs({
		{ "a short write", "fs_write", function(call, fd, data, offset) return call(fd, data, offset) - 1 end },
		{ "a refused truncation", "fs_ftruncate", function() return false end },
		{ "a truncation answering something else than true", "fs_ftruncate", function() return 0 end },
		{ "a raising write", "fs_write", function() error("controlled write refusal") end },
	}) do
		helpers.it("fails when the record meets " .. case[1], function()
			local rig, status = snapshot(function(rig) rig.fs.hooks[case[2]] = case[3] end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.fs.held(), 0)
		end)
	end

	helpers.it("shortens a longer earlier record to the new one", function()
		local rig = snapshot(function(rig) rig.put_text("initial", string.rep("z", 4000)) end)
		helpers.assert_eq(rig.text("initial"), Packets.INITIAL)
	end)
end)

helpers.describe("Window switch worker: the programs it runs", function()
	local Shell = require("core.process.adapters.shell_runner")
	local Commands = require("core.process.engine.system_commands")
	local Policy = require("core.ui.engine.cursor_window_policy")

	--- Stand-in X11 programs: window 101 active, window 102 under the pointer.
	local PROGRAMS = {
		xwininfo = [==[case "$*" in
"-root -int") echo 'xwininfo: Window id: 100 (the root window)';;
*) echo '  Parent window id: 100 (the root window)';;
esac]==],
		xdotool = [==[case "$1" in
getmouselocation) printf 'X=1500\nY=200\nSCREEN=0\nWINDOW=101\n';;
getactivewindow|getwindowfocus) echo 101;;
get_desktop|get_desktop_for_window) echo 0;;
getwindowgeometry)
	x=100; [ "$3" != 0x66 ] || x=1100
	printf 'WINDOW=%d\nX=%s\nY=100\nWIDTH=500\nHEIGHT=400\nSCREEN=0\n' "$3" "$x";;
getwindowname) echo title;;
esac]==],
		xrandr = [==[printf 'Monitors: 2\n 0: +*L 1000/300x800/240+0+0 L\n 1: +R 1000/300x800/240+1000+0 R\n']==],
		xprop = [==[case "$1" in
-root) echo '_NET_CLIENT_LIST_STACKING(WINDOW): window id # 0x65, 0x66';;
*) echo 'window state: Normal';;
esac]==],
	}

	local function write_file(path, text)
		local file = assert(io.open(path, "w"))
		assert(file:write(text))
		assert(file:close())
	end

	--- Runs the snapshot stage with its real command texts over those programs.
	local function real(config_text, body)
		local root = os.tmpname()
		os.remove(root)
		assert(Shell.run("/bin/mkdir -p " .. Shell.quote(root)) == true)
		local ok, failure = pcall(function()
			for name, script in pairs(PROGRAMS) do
				write_file(root .. "/" .. name, "#!/bin/sh\n" .. script .. "\n")
				assert(Shell.run("/bin/chmod 700 " .. Shell.quote(root .. "/" .. name)) == true)
			end
			write_file(root .. "/config file", config_text)
			local rig = Rig.new("snapshot")
			rig.args[8] = root .. "/config file"
			rig.program_path = function(name)
				return PROGRAMS[name] and root .. "/" .. name or Commands.path(name)
			end
			rig.execute = function(command) return Shell.exec_checked(command) end
			body(rig, rig.run())
		end)
		Shell.run("/bin/rm -rf " .. Shell.quote(root))
		if not ok then error(failure, 0) end
	end

	helpers.it("turns what the X11 programs answer into a snapshot and hashes the configuration", function()
		-- The SHA-256 of the three bytes "abc".
		local abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
		real("abc", function(rig, status)
			helpers.assert_eq(status, 0)
			helpers.assert_eq(rig.text("digest"), abc .. "\n")
			local snapshot = Policy.parse_snapshot(rig.text("initial"))
			helpers.assert_eq(snapshot.active, 101)
			helpers.assert_eq(snapshot.root, 100)
			helpers.assert_eq(Policy.candidate(snapshot), 102)
		end)
	end)
end)

helpers.describe("Window switch worker: the focus stage", function()
	helpers.it("waits for both permits, activates the window under the pointer and records it", function()
		local seen = {}
		local rig, status = focus(function(rig)
			local parent = rig.parent
			rig.parent = function(request) seen[#seen + 1] = request; return parent(request) end
		end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(seen, { "READY 1\n", "READY 2\n" })
		helpers.assert_eq(rig.text("acknowledged"), Packets.FINAL)
		helpers.assert_eq(rig.ran("activate"), 1)
		helpers.assert_eq(rig.commands[#rig.commands - 1].text,
			"/trusted/timeout --foreground 1 /trusted/xdotool windowactivate --sync 102 >/dev/null 2>&1")
		helpers.assert_eq(rig.fs.held(), 0)
	end)

	helpers.it("polls at its configured pace until the permit arrives", function()
		local rig, status = focus(function(rig)
			rig.parent = function(request, polls)
				if polls >= 5 then return "PERMIT " .. request:match("%d") .. "\n" end
			end
		end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.sleeps[1], SLEEP_MS)
		helpers.assert_true(#rig.sleeps >= 5)
	end)

	helpers.it("gives up two seconds after asking when nobody answers", function()
		local rig, status = focus(function(rig)
			rig.clock = 7000000000
			rig.parent = function() return nil end
		end)
		helpers.assert_eq(status, 1)
		local waited = (rig.clock - 7000000000) / 1000000
		helpers.assert_true(waited >= 2000 and waited < 2000 + SLEEP_MS, "waited " .. waited)
		helpers.assert_eq(rig.ran("activate"), 0)
	end)

	helpers.it("stops at once when the permit is revoked", function()
		local rig, status = focus(function(rig) rig.parent = function() return "REVOKED\n" end end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(#rig.sleeps, 1)
		helpers.assert_eq(rig.ran("query"), 1, "a revoked permit ends the worker there")
		helpers.assert_eq(rig.ran("activate"), 0)
	end)

	helpers.it("does not take the first permit for the second", function()
		local rig, status = focus(function(rig) rig.parent = function() return "PERMIT 1\n" end end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(rig.ran("activate"), 0)
		helpers.assert_eq(rig.ran("query"), 2)
	end)

	helpers.it("never asks for a permit it cannot write", function()
		local rig, status = focus(function(rig)
			rig.fs.hooks.fs_write = function() return 0 end
			rig.put_text("permit", "PERMIT 1\n")
		end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(#rig.sleeps, 0)
		helpers.assert_eq(rig.ran("query"), 1)
	end)
end)

helpers.describe("Window switch worker: what it checks before activating", function()
	local CHANGED = Packets.build({ active = 103 })
	for _, case in ipairs({
		{ "before the first permit", 1, 0 },
		{ "between the two permits", 2, 1 },
	}) do
		helpers.it("refuses a desktop that changed " .. case[1], function()
			local permits = 0
			local rig, status = focus(function(rig)
				rig.queries[case[2]] = CHANGED
				local parent = rig.parent
				rig.parent = function(request) permits = permits + 1; return parent(request) end
			end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(permits, case[3])
			helpers.assert_eq(rig.ran("activate"), 0)
		end)
	end

	helpers.it("asks nothing when no window lies under the pointer", function()
		local alone = Packets.INITIAL:gsub("X=1100", "X=100", 1)
		local rig, status = focus(function(rig)
			rig.put_text("initial", alone)
			rig.queries = { alone, alone, alone }
		end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(#rig.sleeps, 0)
		helpers.assert_eq(rig.ran("activate"), 0)
	end)

	helpers.it("refuses a configuration edited since the snapshot", function()
		local rig, status = focus(function(rig)
			rig.args[8] = "/home/u/config.toml"
			rig.put_text("digest", string.rep("f", 64) .. "\n")
		end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(rig.ran("activate"), 0)
	end)

	helpers.it("activates when the configuration is the one of the snapshot", function()
		local rig, status = focus(function(rig)
			rig.args[8] = "/home/u/config.toml"
			rig.put_text("digest", Rig.DIGEST .. "\n")
		end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.ran("activate"), 1)
	end)

	helpers.it("refuses a digest it can neither read nor compute", function()
		local rig, status = focus(function(rig)
			rig.args[8] = "/home/u/config.toml"
			rig.digest_answer = function() return false, "" end
			rig.fs.nodes[rig.path("digest")].size = 70000
		end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(rig.ran("activate"), 0)
	end)
end)

helpers.describe("Window switch worker: the last checks", function()
	-- Each happens while the configuration is hashed, after both permits.
	for _, case in ipairs({
		{ "the permit was withdrawn", function(rig) rig.put_text("permit", "REVOKED\n") end },
		{ "the display changed", function(rig) rig.env.DISPLAY = ":112.0" end },
		{ "a shared file was replaced", function(rig) rig.fs.put(rig.path("acknowledged")) end },
	}) do
		helpers.it("does not activate once " .. case[1], function()
			local rig, status = focus(function(rig)
				rig.args[8] = "/home/u/config.toml"
				rig.put_text("digest", Rig.DIGEST .. "\n")
				rig.digest_answer = function()
					case[2](rig)
					return true, Rig.DIGEST .. "  -\n"
				end
			end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.ran("activate"), 0)
		end)
	end

	for _, case in ipairs({
		{ "the activation is refused", function(rig) rig.activate_answer = function() return false, "" end end, 2 },
		{ "the activation answers something else than true",
			function(rig) rig.activate_answer = function() return 0, "" end end, 2 },
		{ "the focus did not move", function(rig) rig.queries[3] = Packets.INITIAL end, 3 },
		{ "the final query fails", function(rig) rig.queries[3] = nil end, 3 },
		{ "the display changes during the final query", function(rig)
			rig.queries[3] = function() rig.env.DISPLAY = ":112.0"; return true, Packets.FINAL end
		end, 3 },
	}) do
		helpers.it("records no acknowledgment when " .. case[1], function()
			local rig, status = focus(case[2])
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.text("acknowledged"), "")
			helpers.assert_eq(rig.ran("query"), case[3])
		end)
	end
end)
