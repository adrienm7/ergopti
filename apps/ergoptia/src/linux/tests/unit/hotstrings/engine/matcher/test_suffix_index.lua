--- tests/unit/hotstrings/engine/matcher/test_suffix_index.lua

--- ==============================================================================
--- MODULE: Hotstring Suffix Index (shared)
--- DESCRIPTION:
--- The index narrows a bucket to the triggers the typed text may end with: a
--- superset of those that can fire, in the bucket's order, from a string or from
--- an array of characters, and nothing when nothing can.
--- ==============================================================================

local helpers = require("tests.helpers")
local Index = require("hotstrings.engine.matcher.suffix_index")

local function chars(text)
	local out = {}
	for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = char end
	return out
end

local function bucket(...)
	local mappings = {}
	for _, trigger in ipairs({ ... }) do mappings[#mappings + 1] = { trigger = trigger } end
	return mappings
end

local function triggers(found)
	if not found then return "" end
	local out = {}
	for _, mapping in ipairs(found) do out[#out + 1] = mapping.trigger end
	return table.concat(out, " ")
end

helpers.describe("shared.suffix_index: what the typed text may end with", function()
	helpers.it("returns a small bucket whole, in its order", function()
		local mappings = bucket("za", "ya", "xa", "wa")
		local index = Index.new(mappings)
		helpers.assert_eq(triggers(Index.candidates(index, "a")), "za ya xa wa")
		helpers.assert_eq(triggers(mappings), "za ya xa wa")
	end)

	helpers.it("narrows a large bucket by the characters before the last one", function()
		local index = Index.new(bucket("za", "ya", "xa", "wa", "va"))
		helpers.assert_eq(triggers(Index.candidates(index, "bya")), "ya")
		helpers.assert_eq(triggers(Index.candidates(index, "va")), "va")
		helpers.assert_nil(Index.candidates(index, "qa"))
		helpers.assert_nil(Index.candidates(index, "a"))
		helpers.assert_nil(Index.candidates(index, ""))
	end)

	helpers.it("keeps the shorter triggers met on the way, merged in bucket order", function()
		local index = Index.new(bucket("xza", "a", "qa", "yza", "za", "wa", "va", "ua", "ta"))
		helpers.assert_eq(triggers(Index.candidates(index, "xza")), "xza a yza za")
		helpers.assert_eq(triggers(Index.candidates(index, "a")), "a")
		helpers.assert_eq(triggers(Index.candidates(index, "wa")), "a wa")
	end)

	helpers.it("folds case and reads whole accented characters", function()
		local index = Index.new(bucket("té", "pé", "ré", "sé", "lé"))
		helpers.assert_eq(triggers(Index.candidates(index, "TÉ")), "té")
		helpers.assert_eq(triggers(Index.candidates(index, "xpé")), "pé")
		helpers.assert_nil(Index.candidates(index, "te"))
		local accented = Index.new(bucket("éa", "èa", "àa", "ça", "ôa"))
		helpers.assert_eq(triggers(Index.candidates(accented, "ça")), "ça")
		helpers.assert_eq(triggers(Index.candidates(accented, "Èa")), "èa")
	end)

	helpers.it("indexes the text the owner names instead of the trigger", function()
		local mappings = bucket("1", "2", "3", "4", "5")
		local index = Index.new(mappings, function(mapping) return "k" .. mapping.trigger end)
		helpers.assert_eq(triggers(Index.candidates(index, "k3")), "3")
		helpers.assert_nil(Index.candidates(index, "k9"))
		helpers.assert_nil(Index.candidates(index, "3x"))
	end)

	helpers.it("answers the same for a text held as an array of characters", function()
		local index = Index.new(bucket("zé", "yé", "xé", "wé", "vé"))
		local typed = chars("ayé!")
		helpers.assert_eq(triggers(Index.candidates_before(index, typed, 3)), "yé")
		helpers.assert_nil(Index.candidates_before(index, typed, 4))
		helpers.assert_nil(Index.candidates_before(index, typed, 0))
	end)

	helpers.it("survives more distinct characters than its fold memory holds", function()
		local triggers_list = {}
		for code = 0, 1500 do
			-- U+4E00 onwards: ideographs, which have no case.
			local point = 0x4E00 + code
			triggers_list[#triggers_list + 1] = string.char(0xE0 + math.floor(point / 4096),
				0x80 + math.floor(point / 64) % 64, 0x80 + point % 64) .. "a"
		end
		local index = Index.new(bucket((table.unpack or unpack)(triggers_list)))
		local last = triggers_list[#triggers_list]
		helpers.assert_eq(triggers(Index.candidates(index, last)), last)
		helpers.assert_eq(triggers(Index.candidates(index, triggers_list[3])), triggers_list[3])
	end)
end)
