--- tests/unit/platform/focus/compositor_focus/test_desktop_endings.lua

--- ==============================================================================
--- MODULE: Desktop focus worker, its endings
--- DESCRIPTION:
--- A focus worker that cannot serve its name stops with the reason the daemon
--- logs: a start that lacks something is refused, a lost bus or a closed output
--- ends it, and the daemon's own exit is no failure.
--- ==============================================================================

-- The worker is LuaJIT FFI: plain Lua has nothing to run it with.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local GDBus = require("tests.support.platform.compositor_focus_gdbus")
local Focus = helpers.fresh_module("platform.focus.compositor_focus")

local GNOME, KDE = "org.gnome.Shell", "org.kde.KWin"
local SHELL = ":1.5"
local LIVENESS_MS, SILENCE_MS = 1000, 5000
local STOPPED = "Compositor focus worker stopped: "




-- ======================================
-- ======================================
-- ======= 1/ Refused Starts ============
-- ======================================
-- ======================================

--- Answers the name request with a reply code of the D-Bus specification.
local function name_reply(code) return { RequestName = function() if code then return "(u)", { code } end end } end

helpers.describe("desktop focus worker: a start that cannot work is refused", function()
	for _, case in ipairs({
		{ "another service than a desktop", "unsupported desktop service", { service = "org.example.Shell" } },
		{ "no silence bound", "silence bound unavailable", { silence = "5000" } },
		{ "a zero silence bound", "silence bound unavailable", { silence = 0 } },
		{ "a fractional silence bound", "silence bound unavailable", { silence = 1.5 } },
		{ "a kernel that binds no parent lifetime", "parent lifetime binding failed", {},
			function(world) world.native.prctl_status = -1 end },
		{ "a daemon already gone", "compositor focus worker parent already exited", { daemon_pid = 99 } },
		{ "no session bus", "session bus unavailable: no session bus", { refuses = "bus" } },
		{ "a bus library that gives no reason", "session bus unavailable", { refuses = "connection" } },
		{ "a refused name", "bus name request refused", { services = name_reply(nil) } },
		{ "a name in another daemon's hands", "bus name " .. Focus.BUS_NAME .. " already owned",
			{ services = name_reply(3) } },
		{ "a name it would own twice", "bus name " .. Focus.BUS_NAME .. " already owned", { services = name_reply(4) } },
		{ "no main loop", "main loop unavailable", { refuses = "loop" } },
		{ "a refused description", "interface description refused: bad XML", { refuses = "xml" } },
		{ "a description without the interface", "interface description incomplete", { refuses = "interface" } },
		{ "an object already exported", "object registration refused: already exported", { refuses = "object" } },
		{ "an object refused without a reason", "object registration refused", { refuses = "registration" } },
	}) do
		helpers.it("(wayland-desktop-focus) " .. case[1], function()
			case[3].service = case[3].service or KDE
			local world = GDBus.new(case[3])
			if case[4] then case[4](world) end
			world.run()
			local reason = tostring(world.result):gsub("^[^:]+:%d+: ", "")
			if case[2]:find(": ", 1, true) then helpers.assert_eq(world.result, case[2], "the library's own words, without a place in this file") end
			helpers.assert_eq({ world.ok, reason }, { false, case[2] })
			helpers.assert_eq(world.records, {}, "no readiness is printed")
			helpers.assert_eq(world.unfreed_errors, 0, "the bus library's error is freed")
		end)
	end
end)




-- ======================================
-- ======================================
-- ======= 2/ Endings ===================
-- ======================================
-- ======================================

--- Runs a worker through one step after its readiness.
--- @param service string
--- @param step function
--- @param options table|nil
--- @return table world
local function run(service, step, options)
	options = options or {}
	options.service, options.owner, options.steps = service, SHELL, { function() end, step }
	return GDBus.new(options).run()
end

helpers.describe("desktop focus worker: a running worker stops with its reason", function()
	helpers.it("(wayland-desktop-focus) while the daemon and the bus are there it goes on", function()
		local beats = {}
		local world = run(KDE, function(world)
			for index = 1, 3 do beats[index] = GDBus.elapse(world, LIVENESS_MS) end
			helpers.assert_true(world.loop.running, "nothing stopped it")
			world.native.parent_pid = 1
			beats[4], beats[5] = GDBus.elapse(world, LIVENESS_MS), GDBus.elapse(world, LIVENESS_MS)
		end, { silence = 1 })
		helpers.assert_eq({ world.ok, world.result, world.native.stderr }, { true, true, "" })
		helpers.assert_eq(beats, { 1, 1, 1, 1, 0 }, "it looks every second until it stops")
		helpers.assert_eq(world.native.prctl, { { 1, 9, 0, 0, 0 } }, "PR_SET_PDEATHSIG with SIGKILL, the rest zero")
		helpers.assert_eq(world.native.compiler_off, 1, "no compiled trace may host a callback")
	end)

	helpers.it("(wayland-desktop-focus) a lost bus is a failure, looked for once", function()
		local beats = {}
		local world = run(KDE, function(world)
			world.bus_closed = true
			beats[1], beats[2] = GDBus.elapse(world, LIVENESS_MS), GDBus.elapse(world, LIVENESS_MS)
			world.native.parent_pid = 1
		end)
		helpers.assert_eq({ world.ok, world.result, world.native.stderr }, { true, false, STOPPED .. "session bus closed\n" })
		helpers.assert_eq(beats, { 1, 0 })
		helpers.assert_eq({ world.leaked, world.native.unfreed_callbacks }, { {}, 0 }, "it still gives all back")
	end)

	helpers.it("(wayland-desktop-focus) a closed output stops it, at readiness or later", function()
		for _, how in ipairs({ "write", "flush" }) do
			local early = GDBus.new({ service = KDE, steps = { function() error("the loop ran", 0) end } })
			early.native.stdout_refuses = how
			early.run()
			helpers.assert_eq({ early.ok, early.result, early.native.stderr }, { true, false, STOPPED .. "stdout closed\n" }, how)

			local late = run(KDE, function(world)
				world.native.stdout_refuses = how
				GDBus.report(world, SHELL, "Cleared")
				-- The first reason is the one that is logged.
				world.native.parent_pid = 1
				GDBus.elapse(world, LIVENESS_MS)
			end)
			helpers.assert_eq({ late.ok, late.result, late.native.stderr }, { true, false, STOPPED .. "stdout closed\n" }, how)
			helpers.assert_eq(#late.records, 2, "readiness and the script's state were printed")
		end
	end)

	helpers.it("(wayland-desktop-focus) a failure inside a bus callback is named, never swallowed", function()
		local broken = { GetNameOwner = function() error("the bus library failed", 0) end }
		local call = run(KDE, function(world) GDBus.report(world, SHELL, "Cleared") end, { services = broken })
		helpers.assert_eq({ call.result, call.native.stderr }, { false, STOPPED .. "the bus library failed\n" })

		local asked = 0
		local timer = run(GNOME, function(world) GDBus.elapse(world, SILENCE_MS) end, { services = {
			GetExtensionInfo = function()
				asked = asked + 1
				if asked == 2 then error("the Shell library failed", 0) end
			end,
		} })
		helpers.assert_eq({ timer.result, timer.native.stderr }, { false, STOPPED .. "the Shell library failed\n" })
	end)
end)
