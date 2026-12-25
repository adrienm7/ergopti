--- tests/unit/platform/focus/compositor_focus/test_cosmic_connection.lua

--- ==============================================================================
--- MODULE: COSMIC toplevel worker, connected
--- DESCRIPTION:
--- The worker's connection from the registry to the last line, against a
--- compositor the test drives through a libwayland double: which protocol
--- generation it binds, the interfaces it describes to the library, the lines
--- it prints for each change and the objects it gives back.
--- ==============================================================================

-- The worker is LuaJIT FFI: plain Lua has nothing to run it with.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Wayland = require("tests.support.platform.compositor_focus_wayland")

local INFO, LIST = Wayland.INFO, Wayland.LIST
local HANDLE, FOREIGN = "zcosmic_toplevel_handle_v1", "ext_foreign_toplevel_handle_v1"
local EDIT, TERM = "com.system76.CosmicEdit", "com.system76.CosmicTerm"
local ACTIVATED = 2

-- What each generation's compositor offers, among globals the worker ignores.
local OFFERS = {
	{ { 1, "wl_compositor", 6 }, { 7, INFO, 1 }, { 9, "wl_seat", 8 } },
	{ { 1, "wl_compositor", 6 }, { 8, LIST, 1 }, { 7, INFO, 3 }, { 9, "wl_seat", 8 } },
}

--- The object that commits a window's states, and its batch's event.
local function commit(world, handle)
	if world.objects[LIST] then
		Wayland.send(world, world.objects[INFO], "done")
	else
		Wayland.send(world, handle, "done")
	end
end

--- Runs a compositor whose first batch holds an activated editor.
--- @param generation number 1 or 2.
--- @param steps table What it does next, each step given (world, editor, editor_states).
--- @param options table|nil More options of the double.
--- @return table world
local function run_with_editor(generation, steps, options)
	options = options or {}
	local editor, states
	options.globals = options.globals or OFFERS[generation]
	options.first = { function(world)
		editor, states = Wayland.announce(world, "notes", EDIT, { ACTIVATED })
		Wayland.send(world, editor, "done")
		if generation == 2 then commit(world) end
	end }
	options.dispatches = {}
	for index, step in ipairs(steps) do
		options.dispatches[index] = function(world) return step(world, editor, states) end
	end
	return Wayland.new(options).run()
end

local function focus(class, title, id)
	return { kind = "focus", class = class, title = title, id = id }
end




-- ======================================
-- ======================================
-- ======= 1/ Interfaces ================
-- ======================================
-- ======================================

-- cosmic-toplevel-info-unstable-v1.xml and ext-foreign-toplevel-list-v1.xml:
-- name, signature and object types of every request and event, in order. An
-- object of an interface the worker does not describe is untyped.
local OPAQUE = "-"
local INFO_METHODS = { { "stop", "", "" }, { "get_cosmic_toplevel", "2no", HANDLE .. "," .. FOREIGN } }
local INFO_EVENTS = { { "toplevel", "n", HANDLE }, { "finished", "", "" }, { "done", "2", "" } }
local HANDLE_EVENTS = {
	{ "closed", "", "" }, { "done", "", "" }, { "title", "s", OPAQUE }, { "app_id", "s", OPAQUE },
	{ "output_enter", "o", OPAQUE }, { "output_leave", "o", OPAQUE }, { "workspace_enter", "o", OPAQUE },
	{ "workspace_leave", "o", OPAQUE }, { "state", "a", OPAQUE }, { "geometry", "2oiiii", "-,-,-,-,-" },
	{ "ext_workspace_enter", "3o", OPAQUE }, { "ext_workspace_leave", "3o", OPAQUE },
}
local DESTROY = { { "destroy", "", "" } }

helpers.describe("COSMIC connection: the interfaces described to libwayland", function()
	for generation = 1, 2 do
		helpers.it("(wayland-desktop-focus) version " .. generation .. " follows the COSMIC protocol file", function()
			local info, handle
			local world = run_with_editor(generation, { function(world, _, states)
				info, handle = Wayland.describe(world, world.objects[INFO]), Wayland.describe(world, states)
			end })
			helpers.assert_true(world.ok, tostring(world.detail))
			helpers.assert_eq(info, { name = INFO, version = generation, methods = INFO_METHODS, events = INFO_EVENTS },
				"the info object")
			helpers.assert_eq(handle, { name = HANDLE, version = generation, methods = DESTROY, events = HANDLE_EVENTS },
				"a COSMIC window")
		end)
	end

	helpers.it("(wayland-desktop-focus) the window list follows the ext-foreign-toplevel-list file", function()
		local list, window
		local world = run_with_editor(2, { function(world, editor)
			list, window = Wayland.describe(world, world.objects[LIST]), Wayland.describe(world, editor)
		end })
		helpers.assert_true(world.ok, tostring(world.detail))
		helpers.assert_eq(list, { name = LIST, version = 1, methods = { { "stop", "", "" }, { "destroy", "", "" } },
			events = { { "toplevel", "n", FOREIGN }, { "finished", "", "" } } }, "the list")
		helpers.assert_eq(window, { name = FOREIGN, version = 1, methods = DESTROY, events = {
			{ "closed", "", "" }, { "done", "", "" }, { "title", "s", OPAQUE }, { "app_id", "s", OPAQUE },
			{ "identifier", "s", OPAQUE },
		} }, "a listed window")
	end)
end)




-- ======================================
-- ======================================
-- ======= 2/ Generations ===============
-- ======================================
-- ======================================

helpers.describe("COSMIC connection: the generation bound", function()
	for _, case in ipairs({
		{ "version 1 alone", OFFERS[1], 1, { { global = 7, interface = INFO, version = 1, id = 0 } }, 3 },
		{ "a version 3 compositor with the list", OFFERS[2], 2, { { global = 7, interface = INFO, version = 2, id = 0 },
			{ global = 8, interface = LIST, version = 1, id = 0 } }, 4 },
		{ "a version 3 compositor without the list", { { 7, INFO, 3 } }, 1,
			{ { global = 7, interface = INFO, version = 1, id = 0 } }, 3 },
		{ "a global offered twice", { { 7, INFO, 1 }, { 17, INFO, 1 } }, 1,
			{ { global = 7, interface = INFO, version = 1, id = 0 } }, 3 },
	}) do
		helpers.it("(wayland-desktop-focus) " .. case[1], function()
			local world = run_with_editor(case[3], {}, { globals = case[2] })
			helpers.assert_true(world.ok, tostring(world.detail))
			helpers.assert_eq(world.binds, case[4], "the globals bound, by name and version")
			helpers.assert_eq(world.registry.version, world.display_version, "the registry has the display's version")
			helpers.assert_eq(world.records, { { kind = "ready", protocol = case[3] }, focus(EDIT, "notes", "cosmic-1") },
				"readiness names the version bound, then the window of the first batch")
			helpers.assert_eq(world.round_trips, case[5], "readiness waits for no more than the first batch")
		end)
	end

	helpers.it("(wayland-desktop-focus) readiness waits for the states of the first batch", function()
		for generation = 1, 2 do
			local handle, states
			local late = Wayland.new({ globals = OFFERS[generation], first = {
				function(world) handle, states = Wayland.announce(world, "notes", EDIT, {}) end,
				generation == 1 and function(world)
					Wayland.send(world, states, "state", { ACTIVATED })
					commit(world, handle)
				end or function(world) Wayland.send(world, handle, "done") end,
				generation == 2 and function(world)
					Wayland.send(world, states, "state", { ACTIVATED })
					commit(world)
				end or nil,
			} }).run()
			helpers.assert_true(late.ok, tostring(late.detail))
			helpers.assert_eq(late.records, { { kind = "ready", protocol = generation }, focus(EDIT, "notes", "cosmic-1") },
				"no window is printed before readiness, none is missed after it")
		end
	end)

	helpers.it("(wayland-desktop-focus) a desktop with no window is ready, then unknown", function()
		for generation = 1, 2 do
			local world = Wayland.new({ globals = OFFERS[generation] }).run()
			helpers.assert_eq(world.records, { { kind = "ready", protocol = generation }, { kind = "clear" } })
		end
	end)
end)




-- ======================================
-- ======================================
-- ======= 3/ Changes ===================
-- ======================================
-- ======================================

--- Two windows, the activation moving from the first to the second, one renamed
--- and one closed; the lines printed after the first focus.
local function changes(generation, options)
	local terminal, terminal_states
	local world = run_with_editor(generation, {
		function(world)
			terminal, terminal_states = Wayland.announce(world, "~", TERM, {})
			Wayland.send(world, terminal, "done")
			commit(world, terminal)
		end,
		function(world, editor, editor_states)
			Wayland.send(world, editor_states, "state", { 0, 1 })
			if generation == 1 then commit(world, editor) end
			Wayland.send(world, terminal_states, "state", { 0, ACTIVATED })
			commit(world, terminal)
		end,
		function(world)
			Wayland.send(world, terminal, "app_id", TERM .. ".Beta")
			Wayland.send(world, terminal, "title", "~/notes")
			Wayland.send(world, terminal, "done")
		end,
		function(world) Wayland.send(world, terminal, "closed") end,
	}, options)
	local after = {}
	for index = 3, #world.records do after[#after + 1] = world.records[index] end
	return world, after, terminal, terminal_states
end

helpers.describe("COSMIC connection: each change", function()
	helpers.it("(wayland-desktop-focus) version 1 prints each window's own commit", function()
		local world, after, terminal = changes(1)
		helpers.assert_true(world.ok, tostring(world.detail))
		helpers.assert_eq(after, { { kind = "clear" }, focus(TERM, "~", "cosmic-2"),
			focus(TERM .. ".Beta", "~/notes", "cosmic-2"), { kind = "clear" } })
		helpers.assert_eq({ terminal.requests, terminal.destroyed }, { "destroy", true }, "a closed window is given back")
	end)

	helpers.it("(wayland-desktop-focus) version 2 moves the activation in one batch, with no clear between", function()
		local world, after, terminal, states = changes(2)
		helpers.assert_true(world.ok, tostring(world.detail))
		helpers.assert_eq(after, { focus(TERM, "~", "cosmic-2"), focus(TERM .. ".Beta", "~/notes", "cosmic-2"),
			{ kind = "clear" } })
		helpers.assert_eq({ terminal.requests, terminal.destroyed }, { "destroy", true }, "a closed window is given back")
		helpers.assert_eq({ states.requests, states.destroyed }, { "destroy", true }, "and its COSMIC half with it")
	end)

	helpers.it("(wayland-desktop-focus) the library's tables outlive every collection", function()
		for generation = 1, 2 do
			local world, after = changes(generation, { collects = true })
			helpers.assert_true(world.ok, tostring(world.detail))
			helpers.assert_eq(world.detail, "Wayland connection lost", "no table was let go")
			helpers.assert_eq(after[#after], { kind = "clear" })
		end
	end)

	helpers.it("(wayland-desktop-focus) events the worker has no use for change nothing", function()
		for generation = 1, 2 do
			local world = run_with_editor(generation, { function(world, editor, states)
				for _, name in ipairs({ "output_enter", "output_leave", "workspace_enter", "workspace_leave" }) do
					Wayland.send(world, states, name, editor)
				end
				if generation == 2 then
					Wayland.send(world, states, "geometry", editor, 1, 2, 3, 4)
					Wayland.send(world, editor, "identifier", "window-1")
					Wayland.send(world, states, "title", "another title")
					Wayland.send(world, states, "done")
				end
				Wayland.send(world, world.registry, "global_remove", 9)
				Wayland.send(world, world.registry, "global", 30, "wl_output", 4)
			end })
			helpers.assert_eq(world.detail, "Wayland connection lost", "the worker went on until the connection was lost")
			helpers.assert_eq(#world.records, 2, "nothing but readiness and the focus is printed")
		end
	end)
end)
