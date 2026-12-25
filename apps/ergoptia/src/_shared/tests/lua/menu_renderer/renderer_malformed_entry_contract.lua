--- _shared/tests/lua/menu_renderer/renderer_malformed_entry_contract.lua

--- ==============================================================================
--- MODULE: Renderer Malformed Entry Contract
--- DESCRIPTION:
--- A manifest entry that is not a record costs its own row, never the menu
--- around it: the renderer logged « row refused », then read a field of the
--- number and raised, so every valid row was lost with it.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local M = {}

local ENTRIES = { { name = "a number", value = 5 }, { name = "a boolean", value = true }, { name = "a text", value = "row" } }

--- @param h table The driver's test helpers.
function M.register(h)
	h.describe("renderer: a manifest entry that is not a record", function()
		for _, case in ipairs(ENTRIES) do
			h.it("(renderer-malformed-entry) refuses only that row for " .. case.name, function()
				local first = { type = "command", id = "first", i18n = "First" }
				local last = { type = "command", id = "last", i18n = "Last" }
				local calls = {}
				local ctx = { commands = {
					first = function() calls[#calls + 1] = "first" end,
					last = function() calls[#calls + 1] = "last" end,
				} }
				for _, entries in ipairs({ { case.value, first, last }, { first, case.value, last }, { first, last, case.value } }) do
					local renderer, lines = Fixture.bind({ menu = entries })
					local rows = renderer.build("menu", "", {}, {}, ctx, {})
					h.assert_eq(#rows, 2)
					h.assert_eq({ rows[1].title, rows[2].title }, { "First", "Last" })
					h.assert_eq(lines, { "error|Invalid literal command prefix in 'menu' — row refused." })
					calls = {}
					rows[1].fn()
					rows[2].fn()
					h.assert_eq(calls, { "first", "last" })
				end
			end)

			h.it("(renderer-malformed-entry) still finds a declared parent beside " .. case.name, function()
				local renderer, lines = Fixture.bind({ menu = { case.value, { type = "group", id = "tools", i18n = "Tools" } } })
				h.assert_eq(renderer.group_row("menu", "tools", {}, {}), { label = "Tools", submenu = {} })
				h.assert_eq(lines, {})
			end)

			h.it("(renderer-malformed-entry) still finds a template row beside " .. case.name, function()
				local renderer, lines = Fixture.bind({
					menu = { { type = "include", section = "parts", row_id = "note" } },
					parts = { case.value, { type = "label", id = "note", i18n = "Note" } },
				})
				local rows = renderer.template_rows("menu", {}, {}, {})
				h.assert_eq(lines, {})
				h.assert_eq(#rows, 1)
				h.assert_eq(rows[1].label, "Note")
			end)
		end
	end)
end

return M
