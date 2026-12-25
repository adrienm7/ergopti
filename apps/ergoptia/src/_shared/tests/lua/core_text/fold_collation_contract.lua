--- _shared/tests/lua/core_text/fold_collation_contract.lua

--- ==============================================================================
--- MODULE: Accent-Folding Collation Contract
--- DESCRIPTION:
--- How _shared/core/text/engine/fold_collation.lua loads the shipped folding map
--- and orders names with it, on both Lua runners. Each order is written by hand;
--- the layout picker's own vectors are replayed by keylayout_emulation_contract.
--- ==============================================================================

local M = {}

local MODULE = "core.text.engine.fold_collation"

--- Reads a whole file.
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A copy of the module that has loaded no map yet.
local function fresh_module()
	return assert(loadfile(assert(package.searchpath and package.searchpath(MODULE, package.path)
		or debug.getinfo(require(MODULE).load, "S").source:sub(2))))()
end

--- How the folding map is read.
local function folding_map(helpers, shared)
	local eq = helpers.assert_eq

	helpers.describe("accent-folding collation: the folding map", function()
		helpers.it("reads the shipped map through the driver's reader, once", function()
			local Collation, asked = fresh_module(), {}
			local function read(path)
				asked[#asked + 1] = path
				return read_all(path)
			end
			local fold = Collation.load(read, shared)
			eq(fold["É"], "e")
			eq(fold["œ"], "oe")
			helpers.assert_true(rawequal(Collation.load(read, shared), fold), "the same map every time")
			eq(asked, { shared("core/text/data/text_fold.json") })
		end)

		helpers.it("raises at its caller when the map is missing or malformed, and reads again after", function()
			local Collation = fresh_module()
			for _, raw in ipairs({ false, "", "{", "[]", "1", '"fold"', "{}", '{"fold":"é"}', '{"fold":null}' }) do
				local failure = helpers.assert_throws(function()
					local loaded = Collation.load(function() return raw or nil end, shared)
					return loaded
				end)
				helpers.assert_contains(failure, "fold_collation_contract.lua")
				helpers.assert_contains(failure, "text_fold.json is unreadable or holds no folding map.")
			end
			eq(Collation.load(function() return '{"fold":{"é":"e"}}' end, shared), { ["é"] = "e" })
		end)
	end)
end

--- How names are ordered with it.
local function order(helpers, shared)
	local eq = helpers.assert_eq

	helpers.describe("accent-folding collation: the order", function()
		local Collation = fresh_module()
		local fold = Collation.load(read_all, shared)
		local function name_of(record) return record.name end
		local function id_of(record) return record.id end

		--- Both answers of the comparator for two names, ids in the given order.
		local function compare(left, right, left_id, right_id)
			local less = Collation.comparator(fold, name_of, id_of)
			local a, b = { name = left, id = left_id or "1" }, { name = right, id = right_id or "1" }
			return { less(a, b), less(b, a) }
		end

		helpers.it("puts each name before the next one, whatever its case and accents", function()
			-- « œ » folds to « oe », a digit and a space keep their own bytes.
			for _, pair in ipairs({
				{ "bépo", "Dvorak" }, { "azerty", "BÉPO" }, { "AZERTY", "bépo" }, { "Éléphant", "ergo" }, { "œuf", "of" },
				{ "Œuf", "oeufs" }, { "a", "ab" }, { "", "a" }, { "a 1", "a1" }, { "z", "漢" },
			}) do
				eq(compare(pair[1], pair[2], "2", "1"), { true, false }, pair[1] .. " < " .. pair[2])
			end
		end)

		helpers.it("puts the plain spelling before the accented one", function()
			eq(compare("bepo", "bépo", "2", "1"), { true, false })
			eq(compare("BEPO", "bépo", "2", "1"), { true, false })
			eq(compare("ete", "été", "2", "1"), { true, false })
			eq(compare("mère", "mére", "2", "1"), { true, false }, "two accents keep their own order")
		end)

		helpers.it("breaks a tie by id, case being no difference", function()
			eq(compare("Bépo", "bépo", "1", "2"), { true, false })
			eq(compare("Bépo", "bépo", "2", "1"), { false, true })
			eq(compare("Bépo", "Bépo", "1", "1"), { false, false })
		end)

		helpers.it("sorts a whole list", function()
			local records = {}
			for index, name in ipairs({ "Ergo-L", "bépo", "QWERTY", "bepo", "Éclair", "azerty", "Bépo" }) do
				records[index] = { name = name, id = tostring(index) }
			end
			table.sort(records, Collation.comparator(fold, name_of, id_of))
			local ids = {}
			for index, record in ipairs(records) do ids[index] = record.id end
			eq(table.concat(ids, " "), "6 4 2 7 5 1 3")
		end)

		helpers.it("folds each distinct name once per sort", function()
			local folded = 0
			local counting = setmetatable({}, { __index = function(_, character)
				folded = folded + 1
				return fold[character]
			end })
			local less = Collation.comparator(counting, name_of, id_of)
			local a, b = { name = "é", id = "1" }, { name = "è", id = "2" }
			for _ = 1, 3 do less(a, b) end
			eq(folded, 2)
		end)

		helpers.it("raises at its caller without a folding map", function()
			local failure = helpers.assert_throws(function()
				local less = Collation.comparator(nil, name_of, id_of)
				return less
			end)
			helpers.assert_contains(failure, "fold_collation_contract.lua")
			helpers.assert_contains(failure, "The accent-folding collation needs the text_fold.json folding map.")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under _shared.
function M.register(helpers, shared)
	folding_map(helpers, shared)
	order(helpers, shared)
end

return M
