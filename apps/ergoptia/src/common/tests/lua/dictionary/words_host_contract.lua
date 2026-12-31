--- common/tests/lua/dictionary/words_host_contract.lua

--- ==============================================================================
--- MODULE: Word Engine Host, Its Other Requests (Shared Tests)
--- DESCRIPTION:
--- What the host of the word engine answers beyond the shared vectors: keys that
--- change while it runs, a missing file told by its reason, a request that is no
--- request, and the replay of the shared questions. A small language stands for
--- the published words; the small next-word model of the shared cases
--- (next_word_vectors.json) stands for a downloaded model, with its words.
--- ==============================================================================

local M = {}

local Language = require("tests.lua.dictionary.words_language")

local DICTIONARY, CONTEXT = Language.files({ { 60, "je" }, { 58, "pour" }, { 55, "suis" } })

--- The catalog, with one small language and one layout.
local FILES = {
	["common/charset.txt"] = Language.data("charset.txt"),
	["languages/context.toml"] = Language.data("context.toml"),
	["common/dictionaries/fr.txt"] = DICTIONARY,
	["languages/french/context.txt"] = CONTEXT,
	["keyboards.json"] = '{ "layouts": { "near": [["u", "", 0, 0, 1, 1], [".", "", 1, 0, 1, 1], ["r", "", 2, 0, 1, 1]] },'
		.. ' "board": [["KeyU", 0, 0, 1, 1], ["Period", 1, 0, 1, 1], ["KeyR", 2, 0, 1, 1]] }',
}

local APART = "u,0,0,1,1;.,5,0,1,1;r,10,0,1,1"
local BESIDE = "u,0,0,1,1;.,1,0,1,1;r,2,0,1,1"

local function handler()
	return require("dictionary.engine.words.host").new(function(name)
		if FILES[name] then return FILES[name] end
		return nil, "no file " .. name
	end, function(name) return nil, "no words " .. name end)
end

--- A host that writes the small language, its keys far from each other.
local function opened()
	local ask = handler()
	for _, line in ipairs({ "open\t" .. APART .. "\t\tcommon/charset.txt\tlanguages/context.toml",
		"load\tfr\tcommon/dictionaries/fr.txt\tlanguages/french/context.txt", "languages\tfr\t" }) do
		assert(ask(line) == "ok", line)
	end
	return ask
end

local Json = require("core.text.engine.json")
local NativePath = require("core.fs.engine.native_path")

local SHARED = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do SHARED = assert(NativePath.dirname(SHARED)) end
local handle = assert(io.open(SHARED .. "/tests/corpus/dictionary/next_word_vectors.json", "rb"))
local VECTORS = assert(Json.decode(handle:read("*a")))
handle:close()
local MODEL = VECTORS.model:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)
local DIGEST = ("ab"):rep(32)

--- A host that writes the words of the small model, which its folder of words holds whole and cut short.
local function with_model()
	local scored = {}
	for i, word in ipairs(VECTORS.words) do scored[i] = { 70 - i, word } end
	local dictionary, context = Language.files(scored)
	local data = { ["charset.txt"] = FILES["common/charset.txt"], ["context.toml"] = FILES["languages/context.toml"],
		["fr.txt"] = dictionary, ["context.txt"] = context, ["word_downloads.json"] = Json.encode({
			release_download = "https://example.org/{tag}/{asset}",
			languages = { { code = "en", asset = "en.gz", bytes = 1, sha256 = DIGEST },
				{ code = "fr", asset = "fr.gz", bytes = 1, sha256 = DIGEST,
					next_word = { asset = "fr.bin", bytes = #MODEL, sha256 = DIGEST } } } }) }
	local words = { ["next-word-fr.bin"] = MODEL, ["next-word-fr-cut.bin"] = MODEL:sub(1, -2) }
	local ask = require("dictionary.engine.words.host").new(function(name) return data[name], "no file " .. name end,
		function(name) return words[name], "no words " .. name end)
	for _, line in ipairs({ "open\t" .. APART .. "\t\tcharset.txt\tcontext.toml", "load\tfr\tfr.txt\tcontext.txt",
		"languages\tfr\t" }) do
		assert(ask(line) == "ok", line)
	end
	return ask
end

local QUESTION = "correct\tnormal\tje pou.\t "
local MADE = "ok\tpour\t4\tedit\tpou."

--- Registers the cases.
--- @param helpers table The suite's helpers.
function M.register(helpers)
	helpers.describe("word engine host", function()
		helpers.it("reads a sign beside the letter missed as that letter, once the keys say so", function()
			local ask = opened()
			helpers.assert_true(ask(QUESTION) ~= MADE, "the keys are far from each other")
			helpers.assert_eq(ask("keys\t" .. BESIDE), "ok")
			helpers.assert_eq(ask(QUESTION), MADE)
			helpers.assert_eq(ask("keys\t" .. APART), "ok")
			helpers.assert_eq(ask("keyboard\tnear\tkeyboards.json"), "ok")
			helpers.assert_eq(ask(QUESTION), MADE, "a layout by its id")
			helpers.assert_eq(ask("keyboard\tunknown\tkeyboards.json"), "ok")
			helpers.assert_true(ask(QUESTION) ~= MADE, "no key is known")
			helpers.assert_eq(ask("typed-keys\tkeyboards.json\tKeyU=u\tPeriod=.\tKeyR=r"), "ok")
			helpers.assert_eq(ask(QUESTION), MADE, "the keys of the system's own layout")
		end)

		helpers.it("refuses a request it cannot read, with the reason", function()
			local ask = opened()
			for line, reason in pairs({
				["keys\tu,0,0"] = "a key that is no key: u,0,0",
				["typed-keys\tkeyboards.json\tKeyU"] = "a key that is no key: KeyU",
				["load\tfr\tnowhere.txt\tlanguages/french/context.txt"] = "no file nowhere.txt",
				["load-packed\tfr\tnowhere.gz"] = "no words nowhere.gz",
				["keep\ta\\qb"] = "an unknown escape in a request: \\\\q",
				["replay\twords"] = "no replay-open yet",
			}) do
				helpers.assert_eq(ask(line), "refused\t" .. reason)
			end
			helpers.assert_eq(ask("languages\tfr\t"), "ok", "a refusal changes nothing")
		end)

		helpers.it("offers the words the user types after another, the most typed first, then by letter", function()
			local ask = opened()
			for word, times in pairs({ wibbly = 2, zorblax = 8, abrax = 2 }) do
				for _ = 1, times do helpers.assert_eq(ask("learn\tje " .. word), "ok") end
			end
			helpers.assert_eq(ask("next\t3\tje "), "ok\tzorblax\tabrax\twibbly")
		end)

		helpers.it("offers the next-word models of a release, beside the words of their languages", function()
			local ask = with_model()
			helpers.assert_eq(ask("model-offers\t1.2.3\tword_downloads.json"), "ok\t"
				.. table.concat({ "fr", "https://example.org/v1.2.3/fr.bin", tostring(#MODEL), DIGEST,
					"next-word-fr-" .. DIGEST:sub(1, 16) .. ".bin" }, "\\t"))
			helpers.assert_eq(ask("model-offers\t\tword_downloads.json"), "ok", "a build no release publishes")
		end)

		helpers.it("weighs the words again once a model read the sentence, after a word, and the counts without it", function()
			local ask = with_model()
			local question = "suggest\teager\t5\tLe "
			local counts = ask(question)
			helpers.assert_eq(ask("prepare\tLe "), "none", "no model yet")
			helpers.assert_eq(ask("load-model\tfr\tnext-word-fr-cut.bin"),
				"refused\ta next-word model cut short or of other sizes")
			helpers.assert_eq(ask("load-model\tfr\tnowhere.bin"), "refused\tno words nowhere.bin")
			helpers.assert_eq(ask("load-model\tfr\tnext-word-fr.bin"), "ok")
			helpers.assert_eq(ask(question), counts, "a sentence not read yet keeps the counts")
			helpers.assert_eq(ask("prepare\tLe "), "ok")
			helpers.assert_eq(ask("prepare\tLe "), "none", "read once")
			local weighed = ask(question)
			helpers.assert_true(weighed ~= counts and weighed:match("^ok\t") ~= nil, weighed)
			helpers.assert_eq(ask("unload-model\tfr"), "ok")
			helpers.assert_eq(ask(question), counts, "the counts again")
		end)

		helpers.it("replays the shared questions over the catalog it is given", function()
			local ask = handler()
			helpers.assert_eq(ask("replay-open\tfr=french"), "ok")
			helpers.assert_eq(ask("replay\tcontext\tfr\til dit je pou"), "dit|je|pou")
			helpers.assert_eq(ask("replay\teach\tfr\tpour,zorblax"), "3|pour 58|zorblax null")
			helpers.assert_eq(ask("replay\tkeep\tzorblax"), "")
			helpers.assert_eq(ask("replay\twords"), "zorblax")
			helpers.assert_true(ask("replay\tunknown"):find("unknown operation unknown", 1, true) ~= nil)
		end)
	end)
end

return M
