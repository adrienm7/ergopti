--- tests/unit/platform/focus/atspi/answers/test_native_walk.lua

--- ==============================================================================
--- MODULE: Native Accessibility Walk Tests
--- DESCRIPTION:
--- The focused field is found through the library's own calls: its role, name,
--- chosen attributes and native identity. One failed answer anywhere leaves the
--- walk without a verdict, and every native reference is given back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Library = require("tests.support.platform.atspi_answers_library")
local Native = require("tests.support.platform.atspi_answers_native")

local ACTIVE, FOCUSED = 2 ^ 1, 2 ^ 12

--- A focused field with everything the walk reads.
local function field(changes)
	local fields = { role = 61, focused = true, name = "Search", bus = ":1.9", path = "/field",
		attributes = { id = "q", class = "box", ["placeholder-text"] = "Find", ["xml-roles"] = "searchbox", tag = "input", secret = "no" } }
	for key, value in pairs(changes or {}) do fields[key] = value end
	return Library.node(fields)
end

--- The snapshot of a desktop and its verdict.
--- @param prepare function|nil Receives the stand-in before the walk.
local function walk(desktop, prepare)
	local snapshot, conclusive, calls
	Library.with_focus(desktop, function(Focus, native)
		if prepare then prepare(native) end
		snapshot, conclusive = Focus._get_native_snapshot()
		calls = native.calls
	end)
	return snapshot, conclusive, calls
end

helpers.describe("native accessibility walk", function()
	helpers.it("describes the one focused field of the active window", function()
		local snapshot, conclusive = walk((Library.desktop(field())))
		helpers.assert_eq(conclusive, true)
		helpers.assert_eq(snapshot, { role = 61, name = "Search", active_scope = true, native_bus_name = ":1.9",
			native_object_path = "/field", attributes = { id = "q", class = "box", ["placeholder-text"] = "Find",
				["xml-roles"] = "searchbox", tag = "input" } })
	end)

	helpers.it("describes a field without a name, attributes or identity", function()
		local plain = Library.node({ role = 0, focused = true, bus = "not unique" })
		local desktop = Library.node({ plain })
		local snapshot, conclusive = walk(desktop)
		helpers.assert_eq({ snapshot, conclusive }, { { role = 0, name = "", attributes = {}, active_scope = false }, true })
	end)

	helpers.it("copies the attributes a field states, whichever they are", function()
		local snapshot = walk((Library.desktop(field({ attributes = { class = "box" } }))))
		helpers.assert_eq(snapshot.attributes, { class = "box" })
	end)

	helpers.it("names a process only by a positive number that came without an error", function()
		for _, case in ipairs({ { 77, nil, 77 }, { 1, nil, 1 }, { 0 }, { -1 }, { 77, { keep = true } } }) do
			Library.with_field({ pid = case[1] }, function(reader, node, native)
				native.faults.atspi_accessible_get_process_id = case[2]
				helpers.assert_eq(reader.process_id(node), case[3], "process " .. case[1])
			end)
		end
	end)

	helpers.it("answers the role alone", function()
		Library.with_focus((Library.desktop(field({ role = 40 }))), function(Focus)
			helpers.assert_eq({ (Focus._get_native_role()), (select(2, Focus._get_native_role())) }, { 40, true })
		end)
		Library.with_focus(nil, function(Focus)
			helpers.assert_eq({ Focus._get_native_role() }, { nil, false }, "no desktop")
		end)
	end)

	helpers.it("starts the library only when nothing did", function()
		for _, case in ipairs({ { 1, 0, true, nil }, { 0, 0, true, 1 }, { 0, 1, false, 1 }, { 0, -1, false, 1 } }) do
			local _, conclusive, calls = walk((Library.desktop(field())), function(native)
				native.initialized, native.init_code = case[1], case[2]
			end)
			helpers.assert_eq(conclusive, case[3])
			helpers.assert_eq(calls.atspi_init, case[4])
			helpers.assert_eq(calls.atspi_get_desktop, case[3] and 1 or nil)
		end
		helpers.assert_eq({ (walk(nil)), (select(2, walk(nil))) }, { nil, false }, "no desktop")
	end)

	helpers.it("reads a state alone, by the library where the set has another layout", function()
		for _, opaque in ipairs({ false, true }) do
			for _, case in ipairs({ { FOCUSED, true }, { 2 ^ 40 + FOCUSED, true }, { FOCUSED - 1, false }, { FOCUSED * 2, false }, { 0, false } }) do
				local target = Library.node({ role = 61, states = case[1], opaque_states = opaque })
				helpers.assert_eq(select(2, walk((Library.desktop(target)))), case[2], "focused in " .. case[1])
			end
			for _, case in ipairs({ { ACTIVE, true }, { ACTIVE + 1, true }, { 1, false }, { ACTIVE * 2, false } }) do
				local desktop = Library.desktop(field(), { active = false, states = case[1], opaque_states = opaque })
				helpers.assert_eq(walk(desktop).active_scope, case[2], "active in " .. case[1])
			end
		end
	end)
end)

helpers.describe("native accessibility walk with a failed answer", function()
	--- A walk that meets one fault must end without a verdict.
	local function refuses(symbol, fault, message)
		local desktop = Library.desktop(field(), { Library.node({ role = 5 }), field() })
		helpers.assert_eq(select(2, walk(desktop)), true, "the same walk without the fault")
		local snapshot, conclusive = walk(desktop, function(native) native.faults[symbol] = fault end)
		helpers.assert_eq({ snapshot, conclusive }, { nil, false }, message or symbol)
	end

	helpers.it("gives none either", function()
		refuses("atspi_accessible_get_role", { keep = true }, "the role, though a number came with the error")
		refuses("atspi_accessible_get_name", {})
		refuses("atspi_accessible_get_attributes", {})
		-- Calls 1 to 3 list the applications, their windows and the desktop scope.
		refuses("atspi_accessible_get_child_count", { nth = 3, value = 0 })
		refuses("atspi_accessible_get_child_count", { nth = 3, value = -1, silent = true }, "a negative count")
		refuses("atspi_accessible_get_child_count", { nth = 3, silent = true }, "no count")
		refuses("atspi_accessible_get_child_count", { nth = 4, value = -1, silent = true }, "a negative count beside the field")
		refuses("atspi_accessible_get_child_count", { nth = 4, keep = true }, "a failed count beside the field")
		refuses("atspi_accessible_get_child_at_index", { nth = 4 }, "the second child of the window")
		refuses("atspi_accessible_get_state_set", { nth = 3, silent = true }, "no states of a child")
	end)

	helpers.it("passes over a child that went away without an error", function()
		local desktop = Library.desktop(field(), { false, field() })
		helpers.assert_eq({ (walk(desktop)).role, (select(2, walk(desktop))) }, { 61, true })
	end)
end)

helpers.describe("native accessibility backend without its means", function()
	--- Asks twice and answers what was bound for it.
	local function asked(native)
		local verdicts = {}
		Native.with(native, function()
			local Focus = require("platform.focus.atspi_focus")
			for index = 1, 2 do
				local role, conclusive = Focus._get_native_role()
				helpers.assert_nil(role)
				verdicts[index] = conclusive == false and conclusive
			end
			helpers.assert_eq({ Focus._get_native_watch_snapshot() }, { nil, false, nil, false })
		end)
		return verdicts
	end

	helpers.it("answers nothing, and never asks a half-bound library", function()
		helpers.assert_eq(asked(nil), { false, false }, "no ffi")
		for _, missing in ipairs({ "libatspi.so.0", "libgobject-2.0.so.0", "libglib-2.0.so.0" }) do
			local native = Library.new((Library.desktop(field())))
			native.libraries[missing] = nil
			helpers.assert_eq(asked(native), { false, false }, missing)
			helpers.assert_nil(native.calls.atspi_get_desktop, missing)
		end
		local native = Library.new((Library.desktop(field())))
		native.ffi.cdef = function() error("attempt to redefine") end
		helpers.assert_eq(asked(native), { false, false }, "refused declarations")
		helpers.assert_nil(native.calls.atspi_get_desktop)
	end)

	helpers.it("binds its libraries once for every question", function()
		Library.with_focus((Library.desktop(field())), function(Focus, native)
			helpers.assert_true(select(2, Focus._get_native_role()))
			local bound = #native.loads
			helpers.assert_true(select(2, Focus._get_native_role()))
			helpers.assert_eq(#native.loads, bound)
		end)
	end)
end)
