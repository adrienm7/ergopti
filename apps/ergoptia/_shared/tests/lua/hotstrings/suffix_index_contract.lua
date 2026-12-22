--- _shared/tests/lua/hotstrings/suffix_index_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Suffix Index Contract
--- DESCRIPTION:
--- The shared engine meets only the triggers the typed text can still end with
--- (matcher/suffix_index.lua). The winner must be the one a scan of the whole
--- tail bucket elects, for every match mode, casing and character width, and a
--- key must meet a few triggers instead of the bucket (hs-perf-tail-scan). Both
--- drivers replay these cases.
--- ==============================================================================

local M = {}

-- The « minimal standard » generator: exact in a double, so the corpus is the
-- same under Lua 5.4 and LuaJIT.
local GENERATOR_MULTIPLIER, GENERATOR_MODULUS = 16807, 2147483647
local TRIGGERS = 1200
local TEXTS = 3000
local LETTERS = { "a", "b", "c", "e", "é", "É", "E", "s", "S", "ς", "σ", "★", " ", "'", "œ" }
local TAIL = "e"
local UTF8_CHARACTER = "[%z\1-\127\194-\244][\128-\191]*"

--- A generator of one bucket and of texts that reach it.
--- @return table corpus { draw, bucket, text }
local function new_corpus()
	local text_utils = require("core.text.engine.utils_core")
	local seed = 42
	local corpus = {}

	function corpus.draw(limit)
		seed = seed * GENERATOR_MULTIPLIER % GENERATOR_MODULUS
		return seed % limit + 1
	end
	local draw = corpus.draw

	--- One tail bucket in collision order, every match mode in it.
	function corpus.bucket()
		local bucket = {}
		for position = 1, TRIGGERS do
			local characters = {}
			for _ = 1, draw(4) do characters[#characters + 1] = LETTERS[draw(#LETTERS)] end
			characters[#characters + 1] = TAIL
			local mode = ({ "exact", "fold", "conform" })[draw(3)]
			local trigger = table.concat(characters)
			if mode == "conform" then trigger = text_utils.trig_lower(trigger) end
			bucket[position] = {
				trigger = trigger, trigger_folded = mode == "fold" and text_utils.trig_fold(trigger) or nil,
				replacement = draw(20) == 1 and trigger or "R" .. position, tlen = #characters, match_mode = mode,
				is_word = draw(4) == 1, auto_expand = draw(2) == 1, final_result = draw(6) == 1,
				priority = 100 - math.floor(position / 100),
			}
		end
		return bucket
	end

	--- A text that often ends with a trigger, in any casing, after other text.
	function corpus.text(bucket)
		local characters = {}
		for _ = 1, draw(4) - 1 do characters[#characters + 1] = LETTERS[draw(#LETTERS)] end
		local ending = draw(3) == 1 and "nothing" .. TAIL or bucket[draw(#bucket)].trigger
		if draw(4) == 1 then ending = text_utils.trig_upper(ending)[1] end
		for character in ending:gmatch(UTF8_CHARACTER) do characters[#characters + 1] = character end
		return characters
	end
	return corpus
end

--- The first mapping of a bucket that fires, found by scanning all of it.
--- @return table|nil mapping, string|nil text, boolean|nil mask
local function scan(Matcher, bucket, characters, auto, boundary)
	for _, mapping in ipairs(bucket) do
		if mapping.auto_expand == auto then
			local text, _, mask = Matcher.mapping_fires(mapping, characters, #characters, boundary)
			if text or mask then return mapping, text, mask == true end
		end
	end
	return nil
end

--- The winner of every text, against the scan.
local function register_winner_case(helpers, Matcher)
	helpers.it("(suffix-index-contract) elects the winner a scan of the whole bucket elects", function()
		local corpus = new_corpus()
		local bucket = corpus.bucket()
		local buckets = { [TAIL] = bucket }
		local won, masked = 0, 0
		for _ = 1, TEXTS do
			local characters = corpus.text(bucket)
			local boundary, auto = corpus.draw(2) == 1, corpus.draw(2) == 1
			local expected, expected_text, expected_mask = scan(Matcher, bucket, characters, auto, boundary)
			local winner, _, text, mask = Matcher.best_match_at(characters, buckets, #characters, auto, boundary)
			local label = table.concat(characters)
			helpers.assert_eq(winner and winner.trigger, expected and expected.trigger, "winner of " .. label)
			helpers.assert_eq(winner == expected, true, "another rule of the same trigger for " .. label)
			helpers.assert_eq(text, expected_text, "text of " .. label)
			if expected then
				won = won + 1
				helpers.assert_eq(mask, expected_mask)
				if expected_mask then masked = masked + 1 end
			end
		end
		helpers.assert_eq(won > TEXTS / 4 and masked > 0, true, "the texts must reach winners and masks")
	end)
end

--- Both representations of a text, the kept order and the narrowness.
local function register_candidates_case(helpers, SuffixIndex)
	helpers.it("(suffix-index-contract) answers a string and an array of characters alike, and narrowly", function()
		local corpus = new_corpus()
		local bucket = corpus.bucket()
		local rank = {}
		for position, mapping in ipairs(bucket) do rank[mapping] = position end
		local index, returned = SuffixIndex.new(bucket), 0
		for _ = 1, TEXTS do
			local characters = corpus.text(bucket)
			local from_array = SuffixIndex.candidates_before(index, characters, #characters) or {}
			local from_string = SuffixIndex.candidates(index, table.concat(characters)) or {}
			helpers.assert_eq(#from_string, #from_array)
			local last = 0
			for position, mapping in ipairs(from_array) do
				helpers.assert_eq(from_string[position] == mapping, true)
				helpers.assert_eq(rank[mapping] > last, true, "the bucket's order must be kept")
				last = rank[mapping]
			end
			returned = returned + #from_array
		end
		helpers.assert_eq(returned / TEXTS < TRIGGERS / 20, true,
			"a key must not meet the bucket: " .. returned / TEXTS .. " triggers on average")
	end)
end

--- An index never outlives the catalogue it was built from.
local function register_reload_case(helpers, Matcher)
	helpers.it("(suffix-index-contract) follows the catalogue an engine loads next", function()
		local engine = Matcher.new()
		local function answer(text)
			engine:reset()
			local result
			for character in text:gmatch(UTF8_CHARACTER) do result = engine:on_char(character) end
			return result and result.replacement
		end
		helpers.assert_eq(engine:load_mappings({ { trigger = "abe", replacement = "one", auto_expand = true } }), true)
		helpers.assert_eq(answer("abe"), "one")
		helpers.assert_eq(engine:load_mappings({ { trigger = "cbe", replacement = "two", auto_expand = true } }), true)
		helpers.assert_eq(answer("abe"), nil, "an unloaded rule must not fire")
		helpers.assert_eq(answer("cbe"), "two")
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Matcher = require("hotstrings.engine.matcher")
	local SuffixIndex = require("hotstrings.engine.matcher.suffix_index")
	helpers.describe("shared matcher: suffix index", function()
		register_winner_case(helpers, Matcher)
		register_candidates_case(helpers, SuffixIndex)
		register_reload_case(helpers, Matcher)
	end)
end

return M
