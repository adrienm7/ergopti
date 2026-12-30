--- _shared/tests/lua/menu_renderer/renderer_mut_a_rows.lua

--- ==============================================================================
--- MODULE: Renderer Row Data Contract
--- DESCRIPTION:
--- Pins the two boundaries where row data changes shape: render_rows(), which
--- turns a provider's rows into menu rows and reports the wrong dialect, and
--- native_child_rows(), which admits a finished native tree as provider rows.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local RowFaults = require("tests.lua.menu_renderer.renderer_mut_row_faults")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local with = Fixture.with

local function noop() end

--- Nests a row under parents until the tree holds `levels` levels.
--- @param levels number
--- @param field string The field a parent hangs its rows on.
--- @param name string The field a row is named by.
--- @return table rows
local function nested(levels, field, name)
	local rows = { { [name] = "level " .. levels } }
	for level = levels - 1, 1, -1 do rows = { { [name] = "level " .. level, [field] = rows } } end
	return rows
end

local function render(rows, options)
	local renderer, lines = Fixture.bind({}, options)
	return renderer.render_rows(rows, "files"), lines, renderer
end


local function cases_provider_data_to_menu_rows()
	h.it("draws a plain row with nothing it was not given", function()
		local rows, lines = render({ { label = "One", action = noop }, { label = "Two" }, { label = "Three", action = "text" } })
		h.assert_eq(rows, { { title = "One", fn = noop }, { title = "Two" }, { title = "Three" } })
		h.assert_eq(lines, {})
	end)

	h.it("carries each optional field in its admitted form", function()
		local image = {}
		local rows, lines = render({
			{ label = "Tick", checked = "yes", radio = true, image = image, joins_reload = true, bypasses_reload = true },
			{ label = "Bare", checked = false, radio = "yes", joins_reload = 1, bypasses_reload = 1, disabled = false },
			{ label = "No state", radio = true, tooltip = "unused" },
			{ label = "Grey", disabled = true, tooltip = "why", action = noop },
			{ label = "Word", disabled = "yes", tooltip = "why" },
			{ label = "Number", disabled = true, tooltip = 5 },
		})
		h.assert_eq(rows, {
			{ title = "Tick", checked = true, radio = true, image = image, joins_reload = true, bypasses_reload = true },
			{ title = "Bare", checked = false },
			{ title = "No state" },
			{ title = "Grey", disabled = true, tooltip = "why", fn = noop },
			{ title = "Word", disabled = "yes" },
			{ title = "Number", disabled = true },
		})
		h.assert_true(rawequal(rows[1].image, image))
		h.assert_eq(lines, {})
	end)

	h.it("names a greyed row's reason by its head and gives it nothing to run", function()
		local texts = { why = "Off: turn it on", wide = " 关：开 ", plain = "Off" , late = "a：b:c", early = "a: b：c", empty = ": b" }
		local function greyed(key)
			return render({ { label = "Row", disabled = true, disabled_reason_key = key, action = noop, tooltip = "old" } },
				{ texts = texts })
		end
		h.assert_eq(greyed("why"), { { title = "Row — Off", disabled = true, tooltip = "Off: turn it on" } })
		h.assert_eq(greyed("wide"), { { title = "Row — 关", disabled = true, tooltip = " 关：开 " } })
		h.assert_eq(greyed("plain"), { { title = "Row — Off", disabled = true, tooltip = "Off" } })
		h.assert_eq(greyed("late"), { { title = "Row — a", disabled = true, tooltip = "a：b:c" } })
		h.assert_eq(greyed("early"), { { title = "Row — a", disabled = true, tooltip = "a: b：c" } })
		h.assert_eq(greyed("empty"), { { title = "Row — ", disabled = true, tooltip = ": b" } })
		h.assert_eq(render({ { label = "Row", disabled = "yes", disabled_reason_key = "why", action = noop } },
			{ texts = texts }), { { title = "Row", disabled = "yes", fn = noop } })
		h.assert_eq(render({ { label = "Row", disabled = true, disabled_reason_key = 5, action = noop } }),
			{ { title = "Row", disabled = true, fn = noop } })
		h.assert_eq(render({ { label = "Row", disabled_reason_key = "why" } }), { { title = "Row" } })
	end)

	h.it("draws nested rows, or a finished subtree as it is", function()
		local submenu = { { title = "Native" } }
		local rows, lines = render({
			{ label = "Data", items = { { label = "Inner", action = noop } }, submenu = submenu },
			{ label = "Tree", submenu = submenu },
			{ label = "Empty", items = {} },
			{ label = "Bad", items = "text", action = nil },
		})
		h.assert_eq(rows, { { title = "Data", menu = { { title = "Inner", fn = noop } } },
			{ title = "Tree", menu = submenu }, { title = "Empty", menu = {} }, { title = "Bad" } })
		h.assert_true(rawequal(rows[2].menu, submenu))
		h.assert_eq(lines, {})
	end)

	h.it("draws separators only between rows", function()
		local bar = { separator = true }
		local rows = render({ bar, { label = "A" }, bar, bar, { label = "B", items = { { label = "C" }, bar } }, bar })
		h.assert_eq(rows, { { title = "A" }, { title = "-" }, { title = "B", menu = { { title = "C" } } } })
	end)

	h.it("skips what is not a named row and says so", function()
		local rows, lines = render({ 5, { label = "" }, { label = 7 }, { label = "Kept" } })
		h.assert_eq(rows, { { title = "Kept" } })
		h.assert_eq(lines, {
			"warn|List 'files' produced a number where a row was expected — skipped.",
			"warn|List 'files' produced a row with no label — skipped.",
			"warn|List 'files' produced a row with no label — skipped.",
		})
	end)
end

local function cases_provider_data_to_menu_rows_2()
	h.it("refuses a value that is not a list", function()
		local renderer, lines = Fixture.bind({})
		h.assert_eq(renderer.render_rows("text", "files"), {})
		h.assert_eq(renderer.render_rows(nil, nil), {})
		h.assert_eq(lines, {
			"warn|List 'files' got no row array to render — nothing built.",
			"warn|List 'nil' got no row array to render — nothing built.",
		})
	end)

	h.it("names every field a row wrote in the menu dialect", function()
		local TITLE = "error|List 'files' row '%s' uses `title` — a provider row says `label`, so this row is dropped."
		local MENU = "error|List 'files' row '%s' hangs its subtree on `menu` — a provider row says `items` (or "
			.. "`submenu` for a tree already built), so the row renders with nothing under it."
		local FN = "error|List 'files' row '%s' carries `fn` — a provider row says `action`, so the row does "
			.. "nothing when clicked."
		local BOTH = "error|List 'files' row '%s' carries both an `action` and a subtree — a row that opens a "
			.. "submenu is never clicked, so the action can never run."
		local NONE = "warn|List 'files' produced a row with no label — skipped."
		local function lines_of(row) return select(2, render({ row })) end
		h.assert_eq(lines_of({ title = "T", menu = {}, fn = noop }),
			{ (TITLE:gsub("%%s", "T")), (MENU:gsub("%%s", "T")), (FN:gsub("%%s", "T")), NONE })
		h.assert_eq(lines_of({ fn = noop }), { (FN:gsub("%%s", "?")), NONE })
		h.assert_eq(lines_of({ label = "L", title = "T" }), {})
		h.assert_eq(lines_of({ label = "L", menu = {}, items = {} }), {})
		h.assert_eq(lines_of({ label = "L", menu = {}, submenu = {} }), {})
		h.assert_eq(lines_of({ label = "L", title = "T", menu = {} }), { (MENU:gsub("%%s", "L")) })
		h.assert_eq(lines_of({ label = "L", fn = noop, action = noop }), {})
		h.assert_eq(lines_of({ label = "L", action = noop, items = {} }), { (BOTH:gsub("%%s", "L")) })
		h.assert_eq(lines_of({ label = "L", action = noop, submenu = {} }), { (BOTH:gsub("%%s", "L")) })
		h.assert_eq(lines_of({ label = "L", items = {}, submenu = {} }), {})
		local renderer, lines = Fixture.bind({})
		renderer.render_rows({ { title = "T", menu = {}, fn = noop }, { label = "L", action = noop, items = {} }, 5 }, nil)
		h.assert_eq(#lines, 6)
		for _, text in ipairs(lines) do h.assert_eq(text:match("|List '(.-)'"), "nil") end
	end)

	h.it("draws eight levels and truncates the ninth", function()
		local rows, lines = render(nested(8, "items", "label"))
		h.assert_eq(rows, nested(8, "menu", "title"))
		h.assert_eq(lines, {})
		local cut, reported = render(nested(9, "items", "label"))
		local expected = nested(8, "menu", "title")
		local deepest = expected
		for _ = 1, 7 do deepest = deepest[1].menu end
		deepest[1].menu = {}
		h.assert_eq(cut, expected)
		h.assert_eq(reported, { "error|List 'files' nests deeper than 8 level(s) — truncated." })
		local renderer, unnamed = Fixture.bind({})
		renderer.render_rows(nested(9, "items", "label"), nil)
		h.assert_eq(unnamed, { "error|List 'nil' nests deeper than 8 level(s) — truncated." })
	end)

	h.it("keeps the reference of a declared row", function()
		local renderer = Fixture.bind({ menu = { { type = "command", id = "go", i18n = "Go" } } })
		local row = renderer.command_row("menu", "go", { go = noop }, {})
		local rows = renderer.render_rows({ row, { label = "Other" } }, "files")
		h.assert_eq(renderer.row_ref(rows[1]), "menu/go")
		h.assert_nil(renderer.row_ref(rows[2]))
	end)
end


local function admit(children) return (Fixture.bind({})).native_child_rows(children) end

local function cases_a_finished_native_tree()
	h.it("answers detached provider rows with every admitted field", function()
		local child = { title = "Inner", fn = noop }
		local source = {
			{ title = "All", fn = noop, checked = true, disabled = false, image = "icon.png", joins_reload = true,
				bypasses_reload = true, radio = true, tooltip = "why" },
			{ title = "-" },
			{ title = "Tree", menu = { child }, checked = false, disabled = true },
		}
		local rows = admit(source)
		h.assert_eq(rows, {
			{ label = "All", action = noop, checked = true, disabled = false, image = "icon.png", joins_reload = true,
				bypasses_reload = true, radio = true, tooltip = "why" },
			{ separator = true },
			{ label = "Tree", items = { { label = "Inner", action = noop } }, checked = false, disabled = true },
		})
		h.assert_eq(source[3].menu, { child })
		h.assert_eq(admit({}), {})
		h.assert_eq(admit({ { title = "Handle", image = io.stdout } })[1].image, io.stdout)
	end)

	h.it("refuses a list that is not one dense plain array", function()
		local row = { title = "A" }
		local bad = { "text", 5, setmetatable({ row }, {}), { row, x = row }, { [0] = row, [2] = row },
			{ [1] = row, [3] = row }, { [1] = row, [1.5] = row, [3] = row }, { [0] = row }, { [2] = row }, { [1.5] = row } }
		for index, children in ipairs(bad) do h.assert_nil(admit(children), "list " .. index) end
		h.assert_nil(admit(nil))
	end)

	h.it("refuses the whole tree for one malformed row", function()
		local good = { title = "Good", fn = noop }
		h.assert_eq(#admit({ good, { title = "Row" } }), 2)
		for index, row in ipairs(RowFaults.rows(noop, {
			{ title = "A", radio = 1, checked = true }, { title = "A", image = {} },
		})) do
			h.assert_nil(admit({ good, row }), "row " .. index)
		end
	end)

	h.it("refuses a cycle but admits one list hung twice", function()
		local cycle = { { title = "A" } }
		cycle[1].menu = cycle
		h.assert_nil(admit(cycle))
		local shared = { { title = "B" } }
		h.assert_eq(admit({ { title = "One", menu = shared }, { title = "Two", menu = shared } }), {
			{ label = "One", items = { { label = "B" } } }, { label = "Two", items = { { label = "B" } } },
		})
	end)

	h.it("admits eight levels and refuses nine", function()
		h.assert_eq(admit(nested(8, "menu", "title")), nested(8, "items", "label"))
		h.assert_nil(admit(nested(9, "menu", "title")))
	end)

	h.it("keeps the reference of a declared row", function()
		local renderer = Fixture.bind({ menu = { { type = "command", id = "go", i18n = "Go" } } })
		local built = renderer.render_rows({ renderer.command_row("menu", "go", { go = noop }, {}) }, "files")
		local rows = renderer.native_child_rows({ built[1], with(built[1]) })
		h.assert_eq(renderer.row_ref(rows[1]), "menu/go")
		h.assert_nil(renderer.row_ref(rows[2]))
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer rows: provider data to menu rows", cases_provider_data_to_menu_rows)
	h.describe("renderer rows: provider data to menu rows", cases_provider_data_to_menu_rows_2)
	h.describe("renderer rows: a finished native tree", cases_a_finished_native_tree)
end

return M
