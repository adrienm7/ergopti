--- tests/unit/menu/engine/test_row_dialect_mut.lua

--- ==============================================================================
--- MODULE: External Menu Row Dialect Behaviour
--- DESCRIPTION:
--- Alias conversion, separators, depth limit and every refusal of a tree.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dialect = require("menu.engine.row_dialect")

local function fa() end
local function fb() end

--- A chain of `levels` nested menus, one row each.
local function nest(levels)
	local rows = { { title = "leaf" } }
	for _ = 2, levels do rows = { { title = "n", menu = rows } } end
	return rows
end

helpers.describe("row dialect: conversion", function()

	helpers.it("maps native aliases to provider fields and keeps payload", function()
		local payload = {}
		local out = Dialect.rows({ { title = "A", fn = fa, checked = true, disabled = false, image = "i.png",
			disabled_reason_key = "why", extra = payload } })
		helpers.assert_eq(#out, 1)
		local row = out[1]
		helpers.assert_eq(row.label, "A")
		helpers.assert_true(row.action == fa)
		helpers.assert_nil(row.title)
		helpers.assert_nil(row.fn)
		helpers.assert_eq({ row.checked, row.disabled, row.image, row.disabled_reason_key }, { true, false, "i.png", "why" })
		helpers.assert_true(row.extra == payload)
		helpers.assert_nil(row.items)
	end)

	helpers.it("accepts provider spelling and agreeing aliases", function()
		local row = Dialect.row({ label = "A", title = "A", action = fa, fn = fa })
		helpers.assert_eq(row.label, "A")
		helpers.assert_true(row.action == fa)
		local child = { { label = "c" } }
		for _, source in ipairs({ { title = "p", menu = child }, { title = "p", submenu = child },
			{ title = "p", items = child }, { title = "p", menu = child, items = child, submenu = child } }) do
			local converted = Dialect.row(source)
			helpers.assert_eq(converted.items, { { label = "c" } })
			helpers.assert_nil(converted.menu)
			helpers.assert_nil(converted.submenu)
		end
	end)

	helpers.it("accepts a row spelled only in provider fields", function()
		local row = Dialect.row({ label = "A", action = fa })
		helpers.assert_eq(row.label, "A")
		helpers.assert_true(row.action == fa)
		helpers.assert_eq(Dialect.row({ label = "p", items = { { title = "c" } } }).items, { { label = "c" } })
	end)

	helpers.it("detaches the tree from its source", function()
		local source = { { title = "A", menu = { { title = "B" } } } }
		local out = Dialect.rows(source)
		out[1].label = "changed"
		out[1].items[1].label = "changed"
		helpers.assert_eq(source[1].title, "A")
		helpers.assert_eq(source[1].menu[1].title, "B")
		helpers.assert_eq(Dialect.rows({}), {})
	end)

	helpers.it("turns both separator spellings into a separator row", function()
		for _, source in ipairs({ { title = "-" }, { label = "-", separator = true }, { separator = true } }) do
			source.tag = 1
			helpers.assert_eq(Dialect.row(source), { separator = true, tag = 1 })
		end
		helpers.assert_eq(Dialect.row({ title = "A", separator = false }), { label = "A", separator = false })
	end)

	helpers.it("converts a submenu shared by two siblings, but never a cycle", function()
		local shared = { { title = "s" } }
		local out = Dialect.rows({ { title = "a", menu = shared }, { title = "b", menu = shared } })
		helpers.assert_eq(out[2].items, { { label = "s" } })
		local cycle = { { title = "a" } }
		cycle[1].menu = cycle
		helpers.assert_nil(Dialect.rows(cycle))
	end)

	helpers.it("admits eight levels and refuses nine", function()
		helpers.assert_not_nil(Dialect.rows(nest(8)))
		helpers.assert_nil(Dialect.rows(nest(9)))
	end)

	helpers.it("accepts a userdata image", function()
		local image = io.stdout
		helpers.assert_true(Dialect.row({ title = "A", image = image }).image == image)
	end)
end)

helpers.describe("row dialect: refusals", function()

	local function refused(tree, label)
		helpers.assert_nil(Dialect.rows(tree), label)
	end

	helpers.it("refuses a non-list, a metatable or a sparse list", function()
		refused("x", "text")
		refused(nil, "nil")
		refused(setmetatable({ { title = "a" } }, {}), "list metatable")
		refused({ [2] = { title = "a" } }, "hole at one")
		refused({ { title = "a" }, [3] = { title = "b" } }, "hole")
		refused({ { title = "a" }, x = 1 }, "string key")
		refused({ { title = "a" }, [1.5] = { title = "b" } }, "fraction")
		refused({ { title = "a" }, [0] = { title = "b" } }, "zero")
		refused({ { title = "a" }, [-1] = { title = "b" } }, "negative")
	end)

	helpers.it("refuses a row that is not a plain table", function()
		refused({ "a" }, "string row")
		refused({ setmetatable({ title = "a" }, {}) }, "row metatable")
		refused({ { title = "ok" }, 3 }, "second row")
		helpers.assert_nil(Dialect.row(5))
	end)

	helpers.it("refuses a wrongly typed field", function()
		for field, value in pairs({ title = 1, label = 1, fn = "f", action = "f", menu = "m", items = "m",
			submenu = "m", separator = 1, checked = 1, disabled = 1, image = 1, disabled_reason_key = 1 }) do
			local row = { title = "a" }
			if field == "label" then row = {} end
			row[field] = value
			refused({ row }, field)
		end
	end)

	helpers.it("refuses a false menu rather than dropping it", function()
		refused({ { title = "a", menu = false } }, "menu false")
	end)

	helpers.it("refuses disagreeing aliases", function()
		refused({ { title = "a", label = "b" } }, "title/label")
		refused({ { title = "a", fn = fa, action = fb } }, "fn/action")
		refused({ { title = "a", menu = {}, items = {} } }, "menu/items")
		refused({ { title = "a", submenu = {}, items = {} } }, "submenu/items")
		refused({ { title = "a", submenu = {}, menu = {} } }, "submenu/menu")
	end)

	helpers.it("refuses an action beside a submenu and a bad label", function()
		refused({ { title = "a", fn = fa, menu = {} } }, "action and items")
		refused({ { title = "" } }, "empty label")
		refused({ {} }, "no label")
		refused({ { title = "a", [1] = true } }, "non-string field")
		refused({ { title = "a", menu = { { title = "" } } } }, "bad child")
	end)

	helpers.it("refuses a separator that carries anything else", function()
		for name, row in pairs({
			label = { separator = true, title = "a" },
			action = { title = "-", fn = fa },
			items = { title = "-", menu = {} },
			checked = { title = "-", checked = false },
			disabled = { title = "-", disabled = false },
			image = { title = "-", image = "i" },
		}) do
			refused({ row }, name)
		end
	end)
end)
