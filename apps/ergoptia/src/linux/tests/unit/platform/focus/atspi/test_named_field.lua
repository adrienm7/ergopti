--- tests/unit/platform/focus/atspi/test_named_field.lua

--- ==============================================================================
--- MODULE: Field Named By Its Focus Event Tests
--- DESCRIPTION:
--- The trees of a real Chromium 159: the address bar over a page whose field stays
--- focused, a page too large for a walk, and what must never be taken for the field.
--- ==============================================================================

local helpers = require("tests.helpers")

local ENTRY, PASSWORD, FRAME, PAGE = 79, 40, 23, 95

--- Gives each node its parent.
local function grow(node)
	for _, child in ipairs(node.children or {}) do
		child.parent = node
		grow(child)
	end
	return node
end

--- Reads a window of Chrome, the event having named one of its nodes.
local function read(window, named, change)
	local AtspiFocus = helpers.load_module("platform.focus.atspi_focus")
	local owned, visited = 0, 0
	local function lend(node)
		owned = owned + (node and 1 or 0)
		return node
	end
	local desktop = grow({ children = { { children = { window } } } })
	local backend = {
		root = function() return lend(desktop) end,
		clear_tree = function() end,
		active = function(node) return node.active == true end,
		focused = function(node)
			visited = visited + 1
			if node.unreadable then return nil end
			return node.focused == true
		end,
		role = function(node) return node.role end,
		identity = function(node) return { name = "", attributes = {}, native_object_path = node.id } end,
		toolkit = function(node) return node.toolkit or "Chromium" end,
		parent = function(node) return lend(node.parent) end,
		children = function(node)
			for _, child in ipairs(node.children or {}) do lend(child) end
			return node.children or {}
		end,
		retain = lend,
		release = function() owned = owned - 1 end,
	}
	for key, value in pairs(change or {}) do backend[key] = value end
	AtspiFocus._set_backend_for_test(backend)
	local snapshot, conclusive, handles = AtspiFocus._get_native_watch_snapshot(named)
	local kept = handles and handles.focus
	AtspiFocus._release_native_watch_focus(handles)
	AtspiFocus._set_backend_for_test(nil)
	helpers.assert_eq(owned, 0, "each reference is given back")
	helpers.assert_eq(kept ~= nil, conclusive)
	helpers.assert_true(not conclusive or kept.id == snapshot.native_object_path)
	return { snapshot and snapshot.role, snapshot and snapshot.native_object_path }, visited
end

--- A window whose page keeps its field focused, under a focused address bar.
local function browser(fields)
	local bar = { id = "bar", role = ENTRY, focused = true }
	local field = { id = "field", role = fields and fields.role or ENTRY, focused = true }
	local page = { id = "page", role = PAGE, children = { field } }
	return { id = "window", role = FRAME, active = true, children = { bar, page } }, bar, field, page
end

helpers.describe("field named by its focus event", function()
	helpers.it("is told apart from the field its page keeps focused", function()
		local window, bar, field = browser()
		helpers.assert_eq(read(window, bar), { ENTRY, "bar" })
		helpers.assert_eq(read(window, field), { ENTRY, "field" })
		helpers.assert_eq(read(window, nil), {}, "without an event two fields say nothing")
		window, bar, field = browser({ role = PASSWORD })
		helpers.assert_eq(read(window, field), { PASSWORD, "field" })
		helpers.assert_eq(read(window, bar), { ENTRY, "bar" })
	end)

	helpers.it("is found in a page too large for a walk, without one", function()
		local window, bar, field, page = browser()
		bar.focused = false
		for index = 1, 5000 do page.children[index + 1] = { id = "line " .. index } end
		helpers.assert_eq(read(window, nil), {})
		local found, visited = read(window, field)
		helpers.assert_eq({ found, visited }, { { ENTRY, "field" }, 1 })
	end)

	helpers.it("is not trusted from another toolkit, which names containers too", function()
		local window, bar = browser()
		window.toolkit = "gtk"
		helpers.assert_eq(read(window, bar), {})
	end)

	helpers.it("leaves its place to the walk when it is no longer the field", function()
		local window, bar, field, page = browser()
		bar.focused = false
		helpers.assert_eq(read(window, bar), { ENTRY, "field" }, "it lost the focus")
		page.focused = true
		helpers.assert_eq(read(window, page), { ENTRY, "field" }, "it holds the field")
		local elsewhere = grow({ id = "background", role = FRAME, children = { { id = "other", role = ENTRY, focused = true } } })
		helpers.assert_eq(read(window, elsewhere.children[1]), { ENTRY, "field" }, "it is in another window")
		local deep = { id = "deep", focused = true, children = { { id = "wrapper", children = { { id = "inner", role = PASSWORD, focused = true } } } } }
		window = { id = "window", role = FRAME, active = true, children = { deep } }
		deep.role = ENTRY
		helpers.assert_eq(read(window, deep), { PASSWORD, "inner" }, "however deep it holds it")
	end)

	helpers.it("never stands for a password field around it", function()
		local inner = { id = "inner", role = ENTRY, focused = true }
		local window = { id = "window", role = FRAME, active = true,
			children = { { id = "password", role = PASSWORD, focused = true, children = { inner } } } }
		helpers.assert_eq(read(window, inner), {})
	end)

	helpers.it("says nothing when a part of it cannot be read", function()
		local window, bar = browser()
		helpers.assert_eq(read(window, bar, { role = function(node) return node.id ~= "bar" and node.role or nil end }), {})
		helpers.assert_eq(read(window, bar, { parent = function() return nil end }), {})
		helpers.assert_eq(read(window, bar, { identity = function() return nil end }), {})
		bar.children = { { id = "part", unreadable = true } }
		helpers.assert_eq(read(window, bar), {})
		bar.children = {}
		for index = 1, 4097 do bar.children[index] = { id = "part " .. index } end
		helpers.assert_eq(read(window, bar), {}, "nor when it is itself too large")
	end)
end)
