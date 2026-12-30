--- _shared/tests/lua/menu_renderer/renderer_mut_b_trays.lua

--- ==============================================================================
--- MODULE: Renderer Tray Shapes Contract
--- DESCRIPTION:
--- Pins the two whole-tree passes of the shared renderer: with_reason_rows(),
--- which says a greyed row's reason below it, and fold_tall_menus(), which
--- bounds the height of every submenu.
--- ==============================================================================

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

--- A greyed row carrying its reason.
--- @param title any
--- @param reason any
--- @return table row
local function greyed(title, reason)
	return { title = title, disabled = true, tooltip = reason }
end

--- An inert reason line, as the pass draws it.
--- @param text string
--- @return table row
local function line(text)
	return { title = "    " .. text, disabled = true }
end

--- One plain row per word.
--- @param words string
--- @return table rows
local function rows(words)
	local out = {}
	for word in words:gmatch("%S+") do
		if word == "-" then out[#out + 1] = { title = "-" }
		elseif word:sub(1, 1) == "#" then out[#out + 1] = { title = "— " .. word:sub(2) .. " —", disabled = true }
		else out[#out + 1] = { title = word } end
	end
	return out
end

--- Writes a tree as one line: « title{children} » joined by spaces.
--- @param items table
--- @return string
local function shape(items)
	local parts = {}
	for _, row in ipairs(items) do
		local text = tostring(row.title)
		if row.menu then text = text .. "{" .. shape(row.menu) .. "}" end
		parts[#parts + 1] = text
	end
	return table.concat(parts, " ")
end

local function reasons(items) return require("menu.engine.renderer").with_reason_rows(items) end

local function fold(items, limit) return require("menu.engine.renderer").fold_tall_menus(items, limit) end

--- The lines drawn below one greyed row whose label holds no reason.
local function lines_of(reason)
	local out = {}
	for index, row in ipairs(reasons({ greyed("Row", reason) })) do
		if index > 1 then
			h.assert_eq(row.disabled, true)
			h.assert_eq(row.title:sub(1, 4), "    ")
			out[#out + 1] = row.title:sub(5)
		end
	end
	return out
end


local function cases_reason_rows()
	h.it("says below a greyed row what its label leaves out", function()
		local row = greyed("Row — Unavailable", "Unavailable: needs a window")
		local after = { title = "After" }
		local out = reasons({ row, after })
		h.assert_eq(out, { row, line("needs a window"), after })
		h.assert_true(rawequal(out[1], row))
		h.assert_eq(row, greyed("Row — Unavailable", "Unavailable: needs a window"))
	end)

	h.it("cuts the reason at its first colon, ASCII or full-width", function()
		local cases = {
			{ "R — A", "A: b：c", "b：c" },
			{ "R — A", "A：b: c", "b: c" },
			{ "R — A", "A：b", "b" },
			{ "R — A", "  A : b  ", "b" },
			{ " — A", "A: b", "b" },
			{ "R — ", ": b", "b" },
			{ "R — A", "A:b", "b" },
			{ "R", "A: b", "A: b" },
			{ "R", " A only ", "A only" },
			{ "R — B", "A: b", "A: b" },
			{ "R-A", "A: b", "A: b" },
		}
		for _, case in ipairs(cases) do
			local row = greyed(case[1], case[2])
			h.assert_eq(reasons({ row }), { row, line(case[3]) }, case[1] .. " / " .. case[2])
		end
	end)

	h.it("returns the same list when the labels already say everything", function()
		for _, case in ipairs({ { "R — A", "A" }, { "R — A", "A:" }, { "R — A", "A :  " }, { "R", "   " }, { "R", "" } }) do
			local items = { greyed(case[1], case[2]) }
			h.assert_true(rawequal(reasons(items), items), case[2])
		end
		local plain = { { title = "A" }, { title = "B", menu = { { title = "C" } } }, 5 }
		h.assert_true(rawequal(reasons(plain), plain))
		h.assert_eq(reasons("text"), "text")
		h.assert_nil(reasons(nil))
	end)

	h.it("adds nothing to a live row, a separator or a row without words", function()
		local items = {
			{ title = "Live", tooltip = "A: b" },
			{ title = "Text state", disabled = "true", tooltip = "A: b" },
			greyed("-", "A: b"), greyed(5, "A: b"), greyed("No reason", nil), greyed("Number", 5), 5,
		}
		h.assert_true(rawequal(reasons(items), items))
	end)

	h.it("says a reason once per menu and again in another menu", function()
		local first, second, third = greyed("A", "Off: why"), greyed("B", "Off: why"), greyed("C", "Off: other")
		local inner = greyed("D", "Off: why")
		local parent = { title = "P", checked = true, menu = { inner } }
		local source = { first, second, third, parent }
		h.assert_eq(reasons(source), {
			first, line("Off: why"), second, third, line("Off: other"),
			{ title = "P", checked = true, menu = { inner, line("Off: why") } },
		})
		h.assert_eq(parent.menu, { inner }, "the source tree is left as it was")
		h.assert_eq(#source, 4)
	end)

	h.it("wraps at sixty columns, at a space", function()
		local fifty_nine, sixty = ("a"):rep(59), ("b"):rep(60)
		h.assert_eq(lines_of(sixty), { sixty })
		h.assert_eq(lines_of("c " .. fifty_nine), { "c", fifty_nine })
		h.assert_eq(lines_of(("d"):rep(58) .. " e"), { ("d"):rep(58) .. " e" })
		h.assert_eq(lines_of(("d"):rep(58) .. " ee"), { ("d"):rep(58), "ee" })
		h.assert_eq(lines_of(sixty .. " x " .. ("d"):rep(56) .. " y  z"), { sixty, "x " .. ("d"):rep(56) .. " y", "z" })
		h.assert_eq(lines_of("one two " .. ("f"):rep(52) .. " g"), { "one two " .. ("f"):rep(52), "g" })
	end)
end

local function cases_reason_rows_2()
	h.it("splits a word wider than a line and goes on after its last piece", function()
		h.assert_eq(lines_of(("a"):rep(61)), { ("a"):rep(60), "a" })
		h.assert_eq(lines_of(("a"):rep(120)), { ("a"):rep(60), ("a"):rep(60) })
		h.assert_eq(lines_of("before " .. ("a"):rep(130) .. " after"),
			{ "before", ("a"):rep(60), ("a"):rep(60), ("a"):rep(10) .. " after" })
		h.assert_eq(lines_of(("a"):rep(61) .. " " .. ("b"):rep(58) .. " c"),
			{ ("a"):rep(60), "a " .. ("b"):rep(58), "c" })
		h.assert_eq(lines_of(("a"):rep(61) .. " " .. ("b"):rep(59)), { ("a"):rep(60), "a", ("b"):rep(59) })
	end)

	h.it("counts a wide character as two columns and an accented one as one", function()
		h.assert_eq(lines_of(("é"):rep(60)), { ("é"):rep(60) })
		h.assert_eq(lines_of(("é"):rep(61)), { ("é"):rep(60), "é" })
		h.assert_eq(lines_of(("—"):rep(61)), { ("—"):rep(60), "—" })
		h.assert_eq(lines_of(("漢"):rep(30)), { ("漢"):rep(30) })
		h.assert_eq(lines_of(("漢"):rep(31)), { ("漢"):rep(30), "漢" })
		h.assert_eq(lines_of(("a"):rep(59) .. "漢"), { ("a"):rep(59), "漢" })
		-- U+2E80 opens the wide range, U+2E7F is the last narrow character.
		h.assert_eq(lines_of(("\226\186\128"):rep(31)), { ("\226\186\128"):rep(30), "\226\186\128" })
		h.assert_eq(lines_of(("\226\185\191"):rep(60)), { ("\226\185\191"):rep(60) })
		h.assert_eq(lines_of(("\240\159\152\128"):rep(31)), { ("\240\159\152\128"):rep(30), "\240\159\152\128" })
		h.assert_eq(lines_of("漢 " .. ("b"):rep(57)), { "漢 " .. ("b"):rep(57) })
		h.assert_eq(lines_of("漢 " .. ("b"):rep(58)), { "漢", ("b"):rep(58) })
	end)
end


local function cases_tall_menus()
	h.it("leaves a list within the bound as the same table", function()
		local items = rows("a b c")
		h.assert_true(rawequal(fold(items, 3), items))
		h.assert_eq(fold("text", 3), "text")
		h.assert_nil(fold(nil, nil), "a missing tree needs no bound")
	end)

	h.it("requires a bound of at least two", function()
		for _, limit in ipairs({ 1, "3", false }) do
			local ok, failure = pcall(fold, rows("a"), limit)
			h.assert_eq(ok, false)
			h.assert_contains(tostring(failure), "a submenu bound is required")
		end
		local items = rows("a b")
		h.assert_true(rawequal(fold(items, 2), items))
	end)

	h.it("turns titled sections into submenus and drops the separator between two", function()
		h.assert_eq(shape(fold(rows("#A a1 a2 - #B b1"), 4)), "A{a1 a2} B{b1}")
		h.assert_eq(shape(fold(rows("#A a1 a2 #B b1 b2 - c"), 4)), "A{a1 a2} B{b1 b2} - c")
		h.assert_eq(shape(fold(rows("r - #B b1 b2"), 4)), "r - B{b1 b2}")
		h.assert_eq(shape(fold(rows("- #B b1 b2 b3"), 4)), "- B{b1 b2 b3}")
		h.assert_eq(shape(fold(rows("#A a1 r2 - r #B b1"), 4)), "A{a1 r2} - r B{b1}")
	end)

	h.it("keeps a header without rows, and the separator after it", function()
		h.assert_eq(shape(fold(rows("#A #B b1 b2 b3"), 4)), "— A — B{b1 b2 b3}")
		h.assert_eq(shape(fold(rows("#A - #B b1 b2 b3"), 4)), "— A — - B{b1 b2 b3}")
		h.assert_eq(shape(fold(rows("#B b1 b2 b3 #A"), 4)), "B{b1 b2 b3} — A —")
		h.assert_eq(shape(fold(rows("#A a1 #C #B b1"), 4)), "A{a1} — C — B{b1}")
	end)

	h.it("ends a section at a separator written either way", function()
		local items = rows("#A a1 a2 x r")
		items[4] = { separator = true, title = "bar" }
		h.assert_eq(shape(fold(items, 4)), "A{a1 a2} bar r")
		items[4] = { separator = "yes", title = "bar" }
		h.assert_eq(shape(fold(items, 4)), "A{a1 a2 bar r}")
	end)

	h.it("reads as a header only an inert framed title", function()
		local function headed(header)
			local items = rows("x a b c d")
			items[1] = header
			return shape(fold(items, 4))
		end
		h.assert_eq(headed({ title = "— T —", disabled = true }), "T{a b c d}")
		local plain = { { title = "— T —" }, { title = "— T —", disabled = true, fn = function() end },
			{ title = "—  —", disabled = true }, { title = "— T", disabled = true }, { title = "T —", disabled = true },
			{ title = "— Title", disabled = true }, { title = "Title —", disabled = true },
			{ title = "— T —", disabled = "true" }, { title = "———————————", disabled = true } }
		for _, header in ipairs(plain) do
			h.assert_eq(headed(header), header.title:gsub("^%s+", "") .. " … b{" .. header.title .. " a b} c … d{c d}")
		end
		h.assert_eq(headed({ title = "— T —", disabled = true, menu = { { title = "m" } } }),
			"— T — … b{— T —{m} a b} c … d{c d}")
		h.assert_eq(headed({ title = 7, disabled = true }), "7 … b{7 a b} c … d{c d}")
		h.assert_eq(headed({ title = "— é —", disabled = true }), "é{a b c d}")
	end)

	h.it("bounds the submenu a section became", function()
		h.assert_eq(shape(fold(rows("#A a b c d e"), 4)), "A{a … c{a b c} d … e{d e}}")
	end)

	h.it("splits the longest run into equal submenus named by their ends", function()
		h.assert_eq(shape(fold(rows("a b c d e f g"), 3)), "a … c{a b c} d … f{d e f} g … g{g}")
		h.assert_eq(shape(fold(rows("a b c d - e f"), 5)), "a … b{a b} c … d{c d} - e f")
		h.assert_eq(shape(fold(rows("e f - a b c d"), 5)), "e f - a … b{a b} c … d{c d}")
		h.assert_eq(shape(fold(rows("- - a b c d"), 5)), "- - a … b{a b} c … d{c d}")
		h.assert_eq(shape(fold(rows("a b c - d e f"), 6)), "a … b{a b} c … c{c} - d e f", "the first of two equals")
		h.assert_eq(shape(fold(rows("x - a b c d e f - y"), 8)), "x - a … c{a b c} d … f{d e f} - y")
		h.assert_eq(shape(fold(rows("a b c d - e f g h i j"), 6)),
			"a … b{a b} c … d{c d} - e … g{e f g} h … j{h i j}")
	end)
end

local function cases_tall_menus_2()
	h.it("stops when no run can shrink the list", function()
		for _, words in ipairs({ "a - b - c", "a b - c d", "- - -" }) do
			local items = rows(words)
			h.assert_true(rawequal(fold(items, 2), items), words)
		end
	end)

	h.it("names a submenu without the value or the indent of its rows", function()
		local items = { { title = "Ctrl + A → Copy → x" }, { title = "b" }, { title = "c" }, { title = "  d → e" }, {} }
		local folded = fold(items, 4)
		h.assert_eq(folded[1].title, "Ctrl + A … c")
		h.assert_eq(folded[2].title, "d … ")
		h.assert_eq(#folded, 2)
		h.assert_true(rawequal(folded[1].menu[1], items[1]))
		h.assert_eq(folded[1].menu[1].title, "Ctrl + A → Copy → x", "the row itself keeps its label")
	end)

	h.it("keeps a reason line with the row it explains", function()
		local function chunks(changes)
			local items = rows("a b c d e f")
			items[4] = { title = "    why", disabled = true }
			for key, value in pairs(changes or {}) do items[4][key] = value end
			local sizes = {}
			for _, row in ipairs(fold(items, 5)) do sizes[#sizes + 1] = #row.menu end
			return sizes
		end
		h.assert_eq(chunks(), { 4, 2 })
		h.assert_eq(chunks({ disabled = "true" }), { 3, 3 })
		h.assert_eq(chunks({ fn = function() end }), { 3, 3 })
		h.assert_eq(chunks({ title = "   why" }), { 3, 3 })
		h.assert_eq(chunks({ title = "     why" }), { 3, 3 })
		h.assert_eq(chunks({ title = 5 }), { 3, 3 })
	end)

	h.it("bounds nested menus on copies and leaves the source as built", function()
		local long, short = rows("a b c d"), rows("x y")
		local parent = { title = "P", checked = true, menu = long }
		local other = { title = "Q", menu = short }
		local items = { parent, other, 5 }
		local out = fold(items, 3)
		h.assert_eq(shape({ out[1], out[2] }), "P{a … b{a b} c … d{c d}} Q{x y}")
		h.assert_eq(out[1].checked, true)
		h.assert_eq(out[3], 5)
		h.assert_true(rawequal(out[2], other))
		h.assert_true(rawequal(parent.menu, long))
		h.assert_eq(#long, 4)
		local kept = { other, { title = "z" } }
		h.assert_true(rawequal(fold(kept, 3), kept))
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer trays: reason rows", cases_reason_rows)
	h.describe("renderer trays: reason rows", cases_reason_rows_2)
	h.describe("renderer trays: tall menus", cases_tall_menus)
	h.describe("renderer trays: tall menus", cases_tall_menus_2)
end

return M
