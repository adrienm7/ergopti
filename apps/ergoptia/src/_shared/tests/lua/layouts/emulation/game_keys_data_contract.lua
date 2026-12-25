--- _shared/tests/lua/layouts/emulation/game_keys_data_contract.lua

--- ==============================================================================
--- MODULE: Game Keys Names Contract
--- DESCRIPTION:
--- The generated layouts/engine/emulation/game_keys_data.lua holds exactly the
--- names of layouts/data/game_keys.json, the single source the Windows names are
--- generated from too: a name drifting in one projection would make a driver
--- store, show or compare a value the others do not know.
--- ==============================================================================

local Data = require("layouts.engine.emulation.game_keys_data")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

local M = {}

local function read(relative)
	local handle = assert(io.open(Paths.shared(relative), "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text), text
end

--- A { NAME = "name" } table for a list of names.
local function by_upper(names)
	local result = {}
	for _, name in ipairs(names) do result[name:upper()] = name end
	return result
end

local function same_map(helpers, actual, expected, label)
	for key, value in pairs(expected) do helpers.assert_eq(actual[key], value, label .. "." .. key) end
	for key in pairs(actual) do helpers.assert_true(expected[key] ~= nil, label .. " adds " .. tostring(key)) end
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("game keys names (shared contract)", function()
		helpers.it("names the choices, modes, strategies and reasons of the shared source", function()
			local source = read("layouts/data/game_keys.json")
			local schema = read("settings/data/config_schema/config.schema.json")
			same_map(helpers, Data.choices, by_upper(schema["$defs"].layout.properties.game_keys.enum), "choices")
			same_map(helpers, Data.modes, by_upper(source.modes), "modes")
			same_map(helpers, Data.strategies, by_upper(source.strategies), "strategies")
			same_map(helpers, Data.chat_states, by_upper(source.chat.states), "chat_states")
			same_map(helpers, Data.reasons, source.reasons, "reasons")
		end)

		helpers.it("lists the chat keys of the shared source, in its order", function()
			local source, text = read("layouts/data/game_keys.json")
			same_map(helpers, Data.chat_send, source.chat.send, "chat_send")
			same_map(helpers, Data.chat_cancel, source.chat.cancel, "chat_cancel")
			local listed, count, previous = {}, 0, 0
			local start = assert(text:find('"keys"', 1, true))
			for _, pair in ipairs(Data.chat_keys) do
				helpers.assert_eq(#pair, 2)
				listed[pair[1]] = pair[2]
				count = count + 1
				local at = assert(text:find('"' .. pair[1] .. '":', start, true), pair[1])
				helpers.assert_true(at > previous, pair[1] .. " is out of order")
				previous = at
			end
			same_map(helpers, listed, source.chat.keys, "chat_keys")
			local expected = 0
			for _ in pairs(source.chat.keys) do expected = expected + 1 end
			helpers.assert_eq(count, expected)
		end)
	end)
end

return M
