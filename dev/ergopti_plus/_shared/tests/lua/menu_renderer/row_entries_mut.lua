--- _shared/tests/lua/menu_renderer/row_entries_mut.lua

--- ==============================================================================
--- MODULE: Menu Row Entries Contract
--- DESCRIPTION:
--- Pins the side table that gives a row drawn once per entry its stable key:
--- how the key is spelled, which rows are switches, how a rebuilt row takes
--- the entry of its source, and that a retired row is let go.
--- ==============================================================================

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Entries = require("menu.engine.rows.row_entries")

local function cases_marks()
	h.it("answers the marked row itself, with its key and no switch", function()
		local row = {}
		h.assert_true(rawequal(Entries.mark(row, "rolls"), row))
		h.assert_eq(Entries.of(row), "rolls")
		h.assert_eq(Entries.is_switch(row), false)
		h.assert_eq(row, {}, "the row shape is untouched")
	end)

	h.it("says a row is a switch only when told so exactly", function()
		local row = {}
		h.assert_true(rawequal(Entries.switch(row, "hc"), row))
		h.assert_eq(Entries.of(row), "hc")
		h.assert_eq(Entries.is_switch(row), true)
		h.assert_eq(Entries.is_switch(Entries.mark({}, "a", true)), true)
		h.assert_eq(Entries.is_switch(Entries.mark({}, "a", false)), false)
		h.assert_eq(Entries.is_switch(Entries.mark({}, "a", "yes")), false)
	end)

	h.it("reads no entry of an unmarked row", function()
		h.assert_nil(Entries.of({}))
		h.assert_eq(Entries.is_switch({}), false)
	end)

	h.it("spells a key with the characters a reference holds", function()
		h.assert_eq(Entries.of(Entries.mark({}, "~a~/b c")), "%7Ea%7E%2Fb%20c")
		h.assert_eq(Entries.of(Entries.mark({}, "A-z_0.toml")), "A-z_0.toml")
		h.assert_eq(Entries.of(Entries.mark({}, "50%=@")), "50%25%3D%40")
		h.assert_eq(Entries.SEPARATOR, "/")
	end)

	h.it("leaves a value that is no row alone", function()
		h.assert_nil(Entries.mark(nil, "rolls"))
		h.assert_nil(Entries.switch(nil, "rolls"))
		h.assert_eq(Entries.mark("text", "rolls"), "text")
		h.assert_nil(Entries.of("text"))
	end)

	h.it("refuses a missing key, even for no row", function()
		for _, key in ipairs({ "", 5, false, {} }) do
			for _, mark in ipairs({ Entries.mark, Entries.switch }) do
				local row = {}
				local ok, err = pcall(mark, row, key)
				h.assert_eq(ok, false)
				h.assert_eq((err:gsub("^.-:%d+: ", "")), "a menu row entry needs its stable key")
				h.assert_nil(Entries.of(row))
			end
		end
		h.assert_eq(pcall(Entries.mark, nil, nil), false)
	end)
end

local function cases_carry()
	h.it("gives a rebuilt row the key and the switch of its source", function()
		local source, target = Entries.switch({}, "a b"), {}
		Entries.carry(target, source)
		h.assert_eq(Entries.of(target), "a%20b", "the key is not spelled twice")
		h.assert_eq(Entries.is_switch(target), true)
		h.assert_eq(Entries.of(source), "a%20b")
		Entries.carry(target, {})
		h.assert_nil(Entries.of(target), "an unmarked source leaves no entry")
		h.assert_eq(Entries.is_switch(target), false)
	end)

	h.it("lets a retired row go", function()
		local watch = setmetatable({}, { __mode = "v" })
		local kept = Entries.mark({}, "kept")
		watch[1], watch[2] = Entries.mark({}, "retired"), kept
		collectgarbage("collect")
		collectgarbage("collect")
		h.assert_nil(watch[1])
		h.assert_true(rawequal(watch[2], kept))
		h.assert_eq(Entries.of(kept), "kept")
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("menu row entries: marks", cases_marks)
	h.describe("menu row entries: rebuilt and retired rows", cases_carry)
end

return M
