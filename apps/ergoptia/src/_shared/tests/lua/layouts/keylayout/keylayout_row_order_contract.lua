--- _shared/tests/lua/layouts/keylayout/keylayout_row_order_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Row Order Contract
--- DESCRIPTION:
--- The keyMaps `layouts.engine.composer.keylayout_rows` copies for the shortcut
--- presses, in files that number their keyMaps or write their keyMapSets in any
--- order: the copies follow the keyMaps' numbers, and each lands in its own set.
--- ==============================================================================

local M = {}

local Rows = require("layouts.engine.composer.keylayout_rows")
local Fixture = require("tests.lua.layouts.keylayout.keylayout_rows_fixture")

--- Every order of the items of `list`.
local function orders(list)
	if #list <= 1 then return { list } end
	local found = {}
	for position, first in ipairs(list) do
		local others = {}
		for index, item in ipairs(list) do if index ~= position then others[#others + 1] = item end end
		for _, rest in ipairs(orders(others)) do
			table.insert(rest, 1, first)
			found[#found + 1] = rest
		end
	end
	return found
end

local function applied(helpers, text)
	local result, err = Rows.apply(text, { order = "digits", edges = false }, Fixture.CODES)
	helpers.assert_nil(err)
	return result.text
end

--- A file whose four plain levels, each shared with Command, use the keyMaps of `numbers`.
local function numbered(numbers)
	local contents, maps, selects = Fixture.maps(), { [4] = Fixture.maps()[4] }, {}
	for position, keys in ipairs({ "", "anyShift", "caps", "anyShift caps" }) do
		maps[numbers[position]] = contents[position - 1]
		selects[position] = '<keyMapSelect mapIndex="' .. numbers[position] .. '"><modifier keys="' .. keys
			.. '"/><modifier keys="' .. keys .. ' command"/></keyMapSelect>'
	end
	selects[5] = '<keyMapSelect mapIndex="4"><modifier keys="anyOption anyShift? caps? command? anyControl?"/>'
		.. '<modifier keys="anyControl anyShift? caps? command?"/></keyMapSelect>'
	return Fixture.file({ selects = table.concat(selects), maps = maps, default_index = numbers[1] }), maps
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	helpers.describe("keylayout row order (shared contract)", function()
		helpers.it("copies four shared keyMaps in the order of their numbers, whatever the levels they serve", function()
			local every = orders({ 0, 1, 2, 3 })
			helpers.assert_eq(#every, 24)
			for _, numbers in ipairs(every) do
				local text, maps = numbered(numbers)
				local copies = {}
				for index = 0, 3 do copies[index + 1] = '\n    <keyMap index="' .. (index + 5) .. '">' .. maps[index] .. "</keyMap>" end
				helpers.assert_contains(applied(helpers, text), table.concat(copies) .. "\n  </keyMapSet>", table.concat(numbers, " "))
			end
		end)

		helpers.it("gives each keyMapSet its own copy, whatever the order the sets are written in", function()
			for _, ids in ipairs(orders({ "a", "b", "t", "u" })) do
				local before, after = {}, {}
				for position, id in ipairs(ids) do
					local open, map = '<keyMapSet id="' .. id .. '">', '">' .. id:upper() .. "</keyMap>"
					before[position] = open .. '<keyMap index="0' .. map .. "</keyMapSet>"
					after[position] = open .. '<keyMap index="0' .. map .. '\n    <keyMap index="5' .. map .. "\n  </keyMapSet>"
				end
				helpers.assert_contains(applied(helpers, Fixture.file({ after = table.concat(before) })), table.concat(after) .. "</keyboard>",
					table.concat(ids, " "))
			end
		end)
	end)
end

return M
