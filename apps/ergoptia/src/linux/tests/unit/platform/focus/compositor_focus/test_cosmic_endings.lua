--- tests/unit/platform/focus/compositor_focus/test_cosmic_endings.lua

--- ==============================================================================
--- MODULE: COSMIC toplevel worker, its endings
--- DESCRIPTION:
--- The worker answers for the focus only while its library, its display, its
--- daemon and its output are there. Each one missing ends it, with the reason
--- the daemon logs, and a daemon that has gone is no failure.
--- ==============================================================================

-- The worker is LuaJIT FFI: plain Lua has nothing to run it with.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Wayland = require("tests.support.platform.compositor_focus_wayland")

local INFO, LIST = Wayland.INFO, Wayland.LIST
local HANDLE, FOREIGN = "zcosmic_toplevel_handle_v1", "ext_foreign_toplevel_handle_v1"
local OFFERS = { { { 7, INFO, 1 } }, { { 7, INFO, 2 }, { 8, LIST, 1 } } }
local ACTIVATED = 2
local LOST = "Wayland connection lost"

local function announce(world)
	local handle = Wayland.announce(world, "notes", "com.system76.CosmicEdit", { ACTIVATED })
	Wayland.send(world, handle, "done")
	return handle
end

--- Runs one compositor.
--- @param generation number
--- @param options table
--- @param prepare function|nil Changes the world before the run.
--- @return table world
local function run(generation, options, prepare)
	options.globals = options.globals or OFFERS[generation]
	local world = Wayland.new(options)
	if prepare then prepare(world) end
	return world.run()
end




-- ======================================
-- ======================================
-- ======= 1/ Refused Starts ============
-- ======================================
-- ======================================

helpers.describe("COSMIC endings: a start that cannot work is refused", function()
	for _, case in ipairs({
		{ "a kernel that binds no parent lifetime", "parent lifetime binding failed", 1, {},
			function(world) world.native.prctl_status = -1 end },
		{ "a daemon already gone", "COSMIC toplevel worker parent already exited", 1, { daemon_pid = 99 } },
		{ "a host without the library",
			"libwayland-client unavailable: libwayland-client.so.0: cannot open shared object file", 1, {},
			function(world) world.native.libraries = {} end },
		{ "a session without a display", "no Wayland display", 1, { refuses = "wl_display" } },
		{ "a refused registry", "registry request refused", 1, { refuses = "wl_registry" } },
		{ "a connection lost at once", LOST, 1, {}, function(world) world.first = { function() return -1 end } end },
		{ "a connection lost in the first batch", LOST, 1, { first = { function() return -1 end } } },
		{ "a connection lost with the states", LOST, 2, { first = { function() end, function() end,
			function() return -1 end } } },
		{ "a compositor without toplevel info", "the compositor offers no " .. INFO, 1, { globals = { { 8, LIST, 1 } } } },
		{ "a refused info object", INFO .. " bind refused", 1, { refuses = INFO } },
		{ "a refused window list", LIST .. " bind refused", 2, { refuses = LIST } },
		{ "an info object without a listener", "toplevel info listener refused", 1, { refuses_listener = INFO } },
		{ "a version 2 info object without a listener", "toplevel info listener refused", 2, { refuses_listener = INFO } },
		{ "a window list without a listener", "toplevel list listener refused", 2, { refuses_listener = LIST } },
	}) do
		helpers.it("(wayland-desktop-focus) " .. case[1], function()
			local world = run(case[3], case[4], case[5])
			helpers.assert_eq(world.ok, false, "the worker does not start")
			helpers.assert_true(tostring(world.detail):find(case[2], 1, true) ~= nil, "the reason: " .. tostring(world.detail))
			helpers.assert_eq(world.records, {}, "nothing is printed")
		end)
	end

	helpers.it("(wayland-desktop-focus) a declaration the library cannot take is named, one already made is not", function()
		local refused = run(1, {}, function(world) world.native.refused_declaration = "invalid C type" end)
		helpers.assert_eq({ refused.ok, refused.detail }, { false, "invalid C type" })
		-- Another module of the process declared everything first.
		local known = run(1, {}, function(world)
			world.native.refused_declaration = "redefinition of 'wl_message'"
			world.native.declared = function(symbols) return symbols end
		end)
		helpers.assert_eq({ known.ok, known.detail }, { true, LOST })
	end)

	helpers.it("(wayland-desktop-focus) the kernel ends the worker with its daemon", function()
		local world = run(1, {})
		helpers.assert_eq(world.native.prctl, { { 1, 9, 0, 0, 0 } }, "PR_SET_PDEATHSIG with SIGKILL, the rest zero")
		helpers.assert_eq(world.native.compiler_off, 1, "no compiled trace may host a listener")
	end)
end)




-- ======================================
-- ======================================
-- ======= 2/ Endings ===================
-- ======================================
-- ======================================

helpers.describe("COSMIC endings: a running worker stops with its reason", function()
	for generation = 1, 2 do
		local finished = { "the compositor finished toplevel info", INFO }
		for _, case in ipairs({
			{ "the compositor finishes", finished[1], function(world) Wayland.send(world, world.objects[INFO], "finished") end },
			{ "the connection is lost", LOST, function() return -1 end },
			{ "the connection is lost after a finish", finished[1], function(world)
				Wayland.send(world, world.objects[INFO], "finished")
				return -1
			end },
			{ "the daemon exits", "parent exited", function(world) world.native.parent_pid = 1 end, true },
			{ "the daemon exits after a finish", finished[1], function(world)
				world.native.parent_pid = 1
				Wayland.send(world, world.objects[INFO], "finished")
			end },
		}) do
			helpers.it("(wayland-desktop-focus) version " .. generation .. ": " .. case[1], function()
				local quiet = function() end
				local world = run(generation, { dispatches = { quiet, case[3], quiet } })
				helpers.assert_eq({ world.ok, world.detail, world.parent_gone }, { true, case[2], case[4] == true })
				helpers.assert_eq(#world.dispatches, 1, "the worker reads nothing more")
				helpers.assert_eq(world.disconnected, 1, "and closes its connection")
			end)
		end
	end

	helpers.it("(wayland-desktop-focus) version 2: the list ends the worker too", function()
		local world = run(2, { dispatches = { function(world) Wayland.send(world, world.objects[LIST], "finished") end } })
		helpers.assert_eq({ world.ok, world.detail }, { true, "the compositor finished the toplevel list" })
	end)

	helpers.it("(wayland-desktop-focus) a compositor that finishes in the first batch gives no readiness", function()
		local world = run(1, { first = { function(world) Wayland.send(world, world.objects[INFO], "finished") end } })
		helpers.assert_eq({ world.ok, world.detail, world.parent_gone },
			{ true, "the compositor finished toplevel info", false })
		helpers.assert_eq(world.records, {})
	end)

	helpers.it("(wayland-desktop-focus) a closed output stops the worker at the line it refuses", function()
		for refused = 1, 3 do
			local world = run(1, { stdout_closes_at = refused, first = { announce }, dispatches = {
				function(world) announce(world) end, function() end } })
			helpers.assert_eq({ world.ok, world.detail }, { true, "stdout closed" })
			helpers.assert_true(not world.parent_gone, "the daemon is not known to have exited")
			helpers.assert_eq(#world.records, refused, "no line follows the refused one")
		end
	end)
end)




-- ======================================
-- ======================================
-- ======= 3/ Broken Protocol ===========
-- ======================================
-- ======================================

helpers.describe("COSMIC endings: a broken exchange ends the worker", function()
	for _, case in ipairs({
		{ "an oversized title", 1, "toplevel title exceeds its bound", {}, function(world)
			Wayland.announce(world, ("t"):rep(2049), "app", {})
		end },
		{ "an oversized app_id in version 2", 2, "toplevel app_id exceeds its bound", {}, function(world)
			Wayland.announce(world, "t", ("a"):rep(257), {})
		end },
		{ "a window whose listener is refused", 1, "toplevel listener refused", { refuses_listener = HANDLE }, announce },
		{ "a listed window whose listener is refused", 2, "foreign toplevel listener refused",
			{ refuses_listener = FOREIGN }, announce },
		{ "a COSMIC handle refused", 2, "get_cosmic_toplevel refused", { refuses = HANDLE }, announce },
		{ "a COSMIC handle whose listener is refused", 2, "COSMIC toplevel listener refused",
			{ refuses_listener = HANDLE }, announce },
	}) do
		helpers.it("(wayland-desktop-focus) " .. case[1], function()
			case[4].dispatches = { case[5], function() end }
			local world = run(case[2], case[4])
			helpers.assert_true(world.ok, tostring(world.detail))
			helpers.assert_true(world.detail:find(case[3], 1, true) ~= nil, "the reason: " .. world.detail)
			helpers.assert_eq(world.parent_gone, false)
			helpers.assert_eq(world.records, { { kind = "ready", protocol = case[2] }, { kind = "clear" } },
				"nothing is printed after the failure")
		end)
	end

	helpers.it("(wayland-desktop-focus) nothing of the same batch is read after a failure", function()
		for generation = 1, 2 do
			local world = run(generation, { dispatches = { function(world)
				Wayland.announce(world, ("t"):rep(2049), "app", { ACTIVATED })
				announce(world)
				if generation == 2 then Wayland.send(world, world.objects[INFO], "done") end
			end } })
			helpers.assert_eq(world.records[#world.records], { kind = "clear" })
			helpers.assert_eq(#world.records, 2)
		end
	end)
end)
