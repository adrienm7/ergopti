--- _shared/tests/lua/platform/keycodes_key_names_data_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Key Name Table Behaviour
--- DESCRIPTION:
--- Joins the generated Lua key name table to its owner, key_names.json, entry by
--- entry in both directions, and to the physical-key registry its legends name.
--- ==============================================================================

return function(helpers)
	local Data = require("platform.input.keycodes.key_names_data")
	local Json = require("core.text.engine.json")
	local Paths = require("core.fs.engine.paths")

	--- Decodes one shared JSON file.
	--- @param path string Path under the shared root.
	--- @return table
	local function shared(path)
		local handle = assert(io.open(Paths.shared(path), "r"))
		local raw = handle:read("*a")
		handle:close()
		return Json.decode(raw)
	end

	local SOURCE = shared("layouts/data/keycodes/key_names.json")

	helpers.describe("generated key name table", function()
		helpers.it("names every key of the source on every platform, and no other", function()
			local keys, symbols = {}, {}
			for id, entry in pairs(SOURCE.keys) do
				keys[id] = {}
				for _, platform in ipairs(SOURCE.platforms) do
					keys[id][platform] = entry.platforms and entry.platforms[platform] or entry.i18n
				end
				symbols[id] = entry.macos_symbol
			end
			helpers.assert_eq(Data.platforms, { "windows", "macos", "linux" })
			helpers.assert_eq(Data.platforms, SOURCE.platforms)
			helpers.assert_eq(Data.keys, keys)
			helpers.assert_eq(Data.macos_symbols, symbols)
		end)

		helpers.it("holds the aliases and the physical names of the source", function()
			helpers.assert_eq(Data.aliases, SOURCE.aliases)
			helpers.assert_eq(Data.physical.numpad, SOURCE.physical.numpad)
			helpers.assert_eq(Data.physical.legends, SOURCE.physical.legends)
		end)

		helpers.it("each alias names a key and each legend a registered position", function()
			local registry = shared("layouts/data/keycodes/physical_keys.json").keys
			for alias, id in pairs(Data.aliases) do
				helpers.assert_true(Data.keys[id] ~= nil, alias .. " names no key")
				helpers.assert_eq(Data.keys[alias], nil, alias .. " shadows a key")
			end
			for code in pairs(Data.physical.legends) do
				helpers.assert_true(registry[code] ~= nil, code .. " is no physical position")
			end
		end)
	end)
end
