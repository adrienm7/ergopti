--- _shared/tests/lua/menu_renderer/renderer_mut_row_entries.lua

--- ==============================================================================
--- MODULE: Renderer Row Entry Contract
--- DESCRIPTION:
--- Pins how the renderer keeps the entry of a provider row at each boundary
--- that rebuilds it, and when a row of a declared list is named by its list.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")
local Entries = require("menu.engine.rows.row_entries")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local function noop() end

--- A renderer whose menu holds one command and one list drawing the given rows.
--- @param rows_of function (renderer) -> provider rows
--- @return table renderer
--- @return table drawn The rows built for the list.
local function build_list(rows_of)
	local renderer, lines = Fixture.bind({ menu = {
		{ type = "command", id = "go", i18n = "Go" }, { type = "list", id = "files" },
	} })
	local ctx = { commands = { go = noop } }
	local command = renderer.command_row("menu", "go", ctx.commands, {})
	local drawn = renderer.build("menu", "Menu", nil, nil, ctx,
		{ files = function() return rows_of(command) end })
	h.assert_eq(lines, {})
	table.remove(drawn, 1)
	return renderer, drawn
end

local function cases_lists()
	h.it("names the marked rows of a declared list by the list, at every depth", function()
		local renderer, drawn = build_list(function()
			return {
				Entries.switch({ label = "A", action = noop }, "a"),
				Entries.mark({ label = "B", items = {
					{ label = "Plain", action = noop }, Entries.mark({ label = "Deep", action = noop }, "deep"),
				} }, "b"),
				{ label = "Unmarked", action = noop },
			}
		end)
		local first, second = drawn[#drawn - 2], drawn[#drawn - 1]
		h.assert_eq(first.title, "A")
		h.assert_eq(renderer.row_ref(first), "menu/files")
		h.assert_eq(Entries.of(first), "a")
		h.assert_eq(Entries.is_switch(first), true)
		h.assert_eq(renderer.row_ref(second), "menu/files")
		h.assert_eq(Entries.is_switch(second), false)
		h.assert_eq(second.menu[1].title, "Plain")
		h.assert_nil(renderer.row_ref(second.menu[1]))
		h.assert_eq(renderer.row_ref(second.menu[2]), "menu/files")
		h.assert_eq(Entries.of(second.menu[2]), "deep")
		h.assert_nil(renderer.row_ref(drawn[#drawn]), "without an entry the list cannot say which row")
	end)

	h.it("keeps the own name of a declared row a list draws, marked or not", function()
		for _, key in ipairs({ false, "a" }) do
			local renderer, drawn = build_list(function(command)
				if key then Entries.mark(command, key) end
				return { command }
			end)
			local row = drawn[#drawn]
			h.assert_eq(row.title, "Go")
			h.assert_eq(renderer.row_ref(row), "menu/go")
			h.assert_eq(Entries.of(row), key or nil)
		end
	end)
end

local function cases_rebuilt_rows()
	h.it("names no list for rows rendered outside one, and keeps their entry", function()
		local renderer = Fixture.bind({})
		local rows = renderer.render_rows({ Entries.switch({ label = "A" }, "a"), { label = "B" } }, "files")
		h.assert_nil(renderer.row_ref(rows[1]))
		h.assert_eq(Entries.of(rows[1]), "a")
		h.assert_eq(Entries.is_switch(rows[1]), true)
		h.assert_nil(Entries.of(rows[2]))
	end)

	h.it("keeps the name and the entry of a native child, at every depth", function()
		local renderer = Fixture.bind({ menu = { { type = "command", id = "go", i18n = "Go" } } })
		local command = renderer.command_row("menu", "go", { go = noop }, {})
		local child = Entries.switch(renderer.render_rows({ command }, "files")[1], "x")
		local rows = renderer.native_child_rows({ { title = "Top", menu = { child } }, { title = "Bare", fn = noop } })
		h.assert_eq(renderer.row_ref(rows[1].items[1]), "menu/go")
		h.assert_eq(Entries.of(rows[1].items[1]), "x")
		h.assert_eq(Entries.is_switch(rows[1].items[1]), true)
		h.assert_nil(Entries.of(rows[1]))
		h.assert_nil(renderer.row_ref(rows[2]))
	end)

	h.it("carries the entry with the name to a row a driver rebuilt", function()
		local renderer = Fixture.bind({})
		local source, target = Entries.switch({}, "a"), {}
		renderer.carry_row_ref(target, source)
		h.assert_eq(Entries.of(target), "a")
		h.assert_eq(Entries.is_switch(target), true)
		renderer.carry_row_ref("text", source)
		local leaked = Entries.of("text")
		Entries.carry("text", {})
		h.assert_nil(leaked, "a target that is no row takes no entry")
		renderer.carry_row_ref(target, "text")
		h.assert_eq(Entries.of(target), "a", "a source that is no row changes nothing")
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer row entries: declared lists", cases_lists)
	h.describe("renderer row entries: rebuilt rows", cases_rebuilt_rows)
end

return M
