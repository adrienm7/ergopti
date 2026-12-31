--- tests/unit/hotstrings/engine/engine/test_sentence_language_texts.lua

--- ==============================================================================
--- MODULE: The Sentence's Language On Real Texts
--- DESCRIPTION:
--- An entry kept out for English fires again in a sentence of another language
--- (common/hotstrings/engine/matcher/sentence_language.lua). This test runs the
--- shared rule on every word of the corpus texts that a shipped entry would
--- change:
---   - in English texts it must release nothing, but for the foreign quotations
---     listed below, each read in its sentence;
---   - in French texts it must give back most of the corrections that protecting
---     English takes from a French writer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reader = require("core.text.engine.toml_codec.reader")
local SentenceLanguage = require("hotstrings.engine.matcher.sentence_language")
local TextUtils = require("core.text.engine.utils_core")

local SHARED = helpers.driver_root() .. "/../common"
local TEXTS = helpers.driver_root() .. "/../../../../" .. require("core.text._generated.repo_paths").ids["corpus.languages"] .. "/"
local PACKS = { "autocorrection.toml", "magickey.toml", "french/autocorrection.toml", "french/magickey.toml" }

local ENGLISH = {
	"austen_pride_and_prejudice.txt", "carroll_alice_in_wonderland.txt", "don_quixote_ormsby.txt",
	"doyle_adventures_of_sherlock_holmes.txt", "tatoeba_eng_30k.tsv", "wikipedia_en_20_articles.txt",
}
-- One sentence a line, so the lines are what a writer types.
local FRENCH = {
	"tatoeba_fra_30k.tsv", "leipzig_fra_news_2023_10K-sentences.txt",
	"leipzig_fra_wikipedia_2021_10K-sentences.txt", "wikipedia_fr_20_articles.txt",
}
local QUOTATIONS = { "Le Surrealisme au service de la revolution" }
-- Measured: 77 % of the corrections.
local RESTORED_FLOOR = 0.75

local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- The whole-word entries tagged English, by their trigger and by their output.
local function tagged_entries()
	local by_trigger, by_output = {}, {}
	for _, pack in ipairs(PACKS) do
		local document = Reader.parse_text(read_all(SHARED .. "/hotstrings/data/catalogue/" .. pack))
		for _, section in pairs(document.sections) do
			for _, entry in ipairs(section.entries or {}) do
				if entry.is_word and table.concat(entry.conflicts or {}, ","):find("en", 1, true) then
					by_trigger[TextUtils.trig_lower(entry.trigger)] = entry.conflicts
					by_output[TextUtils.trig_lower(entry.output)] = entry.conflicts
				end
			end
		end
	end
	return by_trigger, by_output
end

--- Calls visit(before, word) for each word of the texts found in `entries`.
local function each_match(folder, files, entries, visit)
	for _, file in ipairs(files) do
		for line in read_all(TEXTS .. folder .. "/original/" .. file):gmatch("[^\r\n]+") do
			for start, word in line:gmatch("()([%a\195-\223][%a\195-\223\128-\191]*)") do
				local conflicts = entries[TextUtils.trig_lower(word)]
				if conflicts then visit(line:sub(1, start - 1), word, conflicts) end
			end
		end
	end
end

helpers.describe("the sentence's language on real texts", function()
	local by_trigger, by_output = tagged_entries()

	helpers.it("(sentence-language-english) no English sentence loses its protection", function()
		local met, released = 0, {}
		each_match("english", ENGLISH, by_trigger, function(before, word, conflicts)
			met = met + 1
			if SentenceLanguage.releases(before, conflicts) then
				local text = before:sub(-60) .. word
				local quoted = false
				for _, quotation in ipairs(QUOTATIONS) do quoted = quoted or text:find(quotation, 1, true) ~= nil end
				if not quoted then released[#released + 1] = text end
			end
		end)
		helpers.assert_true(met > 50000, "words met: " .. met)
		helpers.assert_eq(table.concat(released, "\n"), "")
	end)

	helpers.it("(sentence-language-french) a French sentence gets most of its corrections back", function()
		local met, released = 0, 0
		each_match("french", FRENCH, by_output, function(before, _, conflicts)
			met = met + 1
			if SentenceLanguage.releases(before, conflicts) then released = released + 1 end
		end)
		helpers.assert_true(met > 5000, "words met: " .. met)
		helpers.assert_true(released / met >= RESTORED_FLOOR, string.format("%d of %d corrections are back", released, met))
	end)
end)
