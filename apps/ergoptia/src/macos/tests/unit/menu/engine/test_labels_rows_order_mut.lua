--- tests/unit/menu/engine/test_labels_rows_order_mut.lua

--- ==============================================================================
--- MODULE: Menu Labels, Row Order, Separators, References And Shortcut Hints
--- DESCRIPTION:
--- Exact outputs of the small pure menu helpers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Labels = require("menu.engine.labels")
local RowOrder = require("menu.engine.row_order")
local OrderData = require("menu.engine._generated.row_order_data")
local SectionData = require("menu.engine._generated.section_header_data")
local Separators = require("menu.engine.separators")
local RowRefs = require("menu.engine.rows.row_refs")
local Hints = require("menu.engine.tray_shortcut_hints")






--- An assertion message, whole: the interpreter may put a position before it.
local function assert_message(err, text)
	helpers.assert_true(err == text or err:sub(-#text - 2) == ": " .. text, err)
end

-- ==============================
-- ==============================
-- ======= 1/ Labels ============
-- ==============================
-- ==============================

helpers.describe("menu labels", function()

	helpers.it("groups thousands with spaces", function()
		for input, expected in pairs({
			[0] = "0", [7] = "7", [42] = "42", [999] = "999", [1000] = "1 000",
			[1234] = "1 234", [12345] = "12 345", [123456] = "123 456",
			[1234567] = "1 234 567", [1000000000] = "1 000 000 000",
		}) do
			helpers.assert_eq(Labels.fmt_count(input), expected, "count " .. input)
		end
	end)

	helpers.it("rounds half up and accepts numeric text and junk", function()
		helpers.assert_eq(Labels.fmt_count(999.5), "1 000")
		helpers.assert_eq(Labels.fmt_count(999.4), "999")
		helpers.assert_eq(Labels.fmt_count(2.5), "3")
		helpers.assert_eq(Labels.fmt_count("1500"), "1 500")
		helpers.assert_eq(Labels.fmt_count(nil), "0")
		helpers.assert_eq(Labels.fmt_count("none"), "0")
	end)

	helpers.it("checks a family only when its gate is open and something is active", function()
		helpers.assert_eq(Labels.family_checked(true, 1), true)
		helpers.assert_eq(Labels.family_checked(true, "2"), true)
		helpers.assert_eq(Labels.family_checked(true, 0), false)
		helpers.assert_eq(Labels.family_checked(true, -1), false)
		helpers.assert_eq(Labels.family_checked(true, nil), false)
		helpers.assert_eq(Labels.family_checked(true, "x"), false)
		helpers.assert_eq(Labels.family_checked(false, 3), false)
		helpers.assert_eq(Labels.family_checked("true", 3), false)
		helpers.assert_eq(Labels.family_checked(nil, 3), false)
	end)

	helpers.it("frames a section title with the generated prefix and suffix", function()
		helpers.assert_true(SectionData.prefix ~= "" or SectionData.suffix ~= "", "the frame is not empty")
		helpers.assert_eq(Labels.decorate_section("Title"), SectionData.prefix .. "Title" .. SectionData.suffix)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Row Order ==========
-- ===============================
-- ===============================

helpers.describe("menu row order", function()

	local RULE = "__mut_rule"

	local function with_rule(order, body)
		OrderData[RULE] = order
		local ok, err = pcall(body)
		OrderData[RULE] = nil
		if not ok then error(err, 0) end
	end

	helpers.it("lists a detached copy in order", function()
		with_rule({ "c", "a", "b" }, function()
			local first = RowOrder.list(RULE)
			helpers.assert_eq(first, { "c", "a", "b" })
			first[1] = "changed"
			helpers.assert_eq(RowOrder.list(RULE), { "c", "a", "b" })
		end)
	end)

	helpers.it("ranks every name by its 1-based position", function()
		with_rule({ "c", "a", "b" }, function()
			helpers.assert_eq(RowOrder.rank(RULE), { c = 1, a = 2, b = 3 })
		end)
	end)

	helpers.it("orders listed names first and unlisted names by text", function()
		with_rule({ "c", "a", "b" }, function()
			local before = RowOrder.comparator(RULE)
			local names = { "zz", "b", "aa", "a", "c", "mm" }
			table.sort(names, before)
			helpers.assert_eq(names, { "c", "a", "b", "aa", "mm", "zz" })
			helpers.assert_eq(before("b", "zz"), true)
			helpers.assert_eq(before("zz", "b"), false)
			helpers.assert_eq(before("aa", "aa"), false)
			helpers.assert_eq(before("c", "c"), false)
			helpers.assert_eq(before("zz", "aa"), false)
		end)
	end)

	helpers.it("puts the last listed name before any unlisted one, even a smaller text", function()
		with_rule({ "x", "y" }, function()
			local before = RowOrder.comparator(RULE)
			helpers.assert_eq(before("y", "a"), true)
			helpers.assert_eq(before("a", "y"), false)
		end)
	end)

	helpers.it("uses the rank it is given", function()
		with_rule({ "a", "b" }, function()
			local before = RowOrder.comparator(RULE, { b = 1, a = 2 })
			helpers.assert_eq(before("b", "a"), true)
			helpers.assert_eq(before("a", "b"), false)
		end)
	end)

	helpers.it("raises on an unknown rule from every entry point", function()
		for _, call in ipairs({ RowOrder.list, RowOrder.rank, RowOrder.comparator }) do
			local ok, err = pcall(function() call("no_such_rule") end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, ": unknown menu row order rule: no_such_rule")
			-- The comparator reaches the check through rank, so it is blamed itself.
			if call ~= RowOrder.comparator then helpers.assert_contains(err, "test_labels_rows_order_mut.lua") end
		end
		local ok = pcall(RowOrder.list, nil)
		helpers.assert_eq(ok, false)
	end)

	helpers.it("refuses a non-string key even when the data holds it", function()
		OrderData[1] = { "a" }
		local ok, err = pcall(RowOrder.list, 1)
		OrderData[1] = nil
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "unknown menu row order rule: 1")
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Separators =========
-- ===============================
-- ===============================

helpers.describe("menu separators", function()

	local function sep() return { title = "-" } end
	local function row(name) return { title = name } end
	local function titles(items)
		local out = {}
		for index, item in ipairs(items) do out[index] = type(item) == "table" and item.title or item end
		return out
	end

	helpers.it("recognizes only a table titled with a dash", function()
		helpers.assert_eq(Separators.SEPARATOR_TITLE, "-")
		helpers.assert_eq(Separators.is_separator({ title = "-" }), true)
		helpers.assert_eq(Separators.is_separator({ title = "--" }), false)
		helpers.assert_eq(Separators.is_separator({}), false)
		helpers.assert_eq(Separators.is_separator("-"), false)
		helpers.assert_eq(Separators.is_separator(nil), false)
	end)

	helpers.it("removes leading, trailing and repeated separators in place", function()
		local items = { sep(), sep(), row("a"), sep(), sep(), row("b"), sep(), sep() }
		local same = Separators.normalize(items)
		helpers.assert_true(same == items)
		helpers.assert_eq(titles(items), { "a", "-", "b" })
		helpers.assert_eq(#items, 3)
		helpers.assert_nil(items[4])
		helpers.assert_nil(items[8])
	end)

	helpers.it("empties a list of separators only", function()
		local items = { sep(), sep() }
		Separators.normalize(items)
		helpers.assert_eq(items, {})
	end)

	helpers.it("normalizes submenus and keeps non-table entries", function()
		local items = { { title = "p", menu = { sep(), row("c"), sep() } }, "raw", { title = "q", menu = "text" } }
		Separators.normalize(items)
		helpers.assert_eq(titles(items[1].menu), { "c" })
		helpers.assert_eq(items[2], "raw")
		helpers.assert_eq(items[3].menu, "text")
		helpers.assert_eq(#items, 3)
	end)
end)





-- =================================================
-- =================================================
-- ======= 4/ Row References And Shortcut Hints ====
-- =================================================
-- =================================================

helpers.describe("menu row references", function()

	helpers.it("keeps tags weakly so a retired row goes with its tag", function()
		helpers.assert_eq(getmetatable(RowRefs).__mode, "k")
		local row = {}
		RowRefs[row] = "menu/id"
		helpers.assert_eq(RowRefs[row], "menu/id")
		local count_before = 0
		for _ in pairs(RowRefs) do count_before = count_before + 1 end
		row = nil
		collectgarbage("collect")
		collectgarbage("collect")
		local count_after = 0
		for _ in pairs(RowRefs) do count_after = count_after + 1 end
		helpers.assert_eq(count_after, count_before - 1)
	end)
end)

helpers.describe("tray shortcut hints", function()

	local function t(key) return "c:" .. key end

	helpers.it("maps the three hinted rows of the platform to their actions", function()
		helpers.assert_eq(Hints.ACTIONS, { suspend = "script_pause_toggle", reload = "script_reload", quit = "script_quit" })
		local captions = Hints.captions({
			{ id = "suspend", i18n = "s" },
			{ id = "reload", i18n = "r", platforms = { "hs", "linux" } },
			{ id = "quit", i18n = "q", platforms = { "ahk" } },
			{ id = "other", i18n = "o" },
			{ id = "quit" },
			{ i18n = "n" },
			"junk",
		}, "linux", t)
		helpers.assert_eq(captions, { ["c:s"] = "script_pause_toggle", ["c:r"] = "script_reload" })
	end)

	helpers.it("keeps a row whose platform list names the platform anywhere", function()
		local rows = { { id = "quit", i18n = "q", platforms = { "linux", "hs" } } }
		helpers.assert_eq(Hints.captions(rows, "hs", t), { ["c:q"] = "script_quit" })
		helpers.assert_eq(Hints.captions(rows, "linux", t), { ["c:q"] = "script_quit" })
		helpers.assert_eq(Hints.captions(rows, "ahk", t), {})
		helpers.assert_eq(Hints.captions({ { id = "quit", i18n = "q", platforms = {} } }, "hs", t), {})
	end)

	helpers.it("ignores a non-string caption key", function()
		helpers.assert_eq(Hints.captions({ { id = "quit", i18n = 3 } }, "hs", t), {})
	end)

	helpers.it("keeps a hinted caption that an unhinted row shares", function()
		local rows = { { id = "quit", i18n = "q" }, { id = "other", i18n = "q" } }
		helpers.assert_eq(Hints.captions(rows, "hs", t), { ["c:q"] = "script_quit" })
	end)

	helpers.it("requires the declaration", function()
		local ok, err = pcall(Hints.captions, nil, "hs", t)
		helpers.assert_eq(ok, false)
		assert_message(err, "tray shortcut hints: the top-level declaration is required")
	end)

	helpers.it("redraws only hinted rows and counts them", function()
		local rows = {
			{ title = "Quit" }, { title = "Reload" }, { title = "Other" }, { title = 3 }, "raw", { title = "Suspend" },
		}
		local asked, drawn = {}, {}
		local count = Hints.decorate(rows, { Quit = "quit_action", Reload = "reload_action", Suspend = "pause_action", [3] = "no" },
			function(action)
				asked[#asked + 1] = action
				if action == "reload_action" then return nil end
				return "H-" .. action
			end,
			function(row, hint)
				drawn[#drawn + 1] = row
				return row.title .. " " .. hint
			end)
		helpers.assert_eq(count, 2)
		helpers.assert_eq(asked, { "quit_action", "reload_action", "pause_action" })
		helpers.assert_true(drawn[1] == rows[1] and drawn[2] == rows[6])
		helpers.assert_eq(rows[1].title, "Quit H-quit_action")
		helpers.assert_eq(rows[2].title, "Reload")
		helpers.assert_eq(rows[3].title, "Other")
		helpers.assert_eq(rows[4].title, 3)
		helpers.assert_eq(rows[6].title, "Suspend H-pause_action")
	end)

	helpers.it("returns zero for an empty root", function()
		helpers.assert_eq(Hints.decorate({}, {}, function() return "h" end, function() return "x" end), 0)
	end)
end)
