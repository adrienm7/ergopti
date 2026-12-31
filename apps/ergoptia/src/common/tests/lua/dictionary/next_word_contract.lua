--- common/tests/lua/dictionary/next_word_contract.lua

--- The reader of a next-word model answers every case of
--- common/tests/corpus/dictionary/next_word_vectors.json, which torch computed:
--- the order of the words after a sentence, the counts alone without a model,
--- and each model it refuses with its line. Java and Swift replay the same file.
--- Then the word engine of the computers, which weighs its completions again.

local Json = require("core.text.engine.json")
local NextWord = require("dictionary.engine.words.data.next_word")
local NativePath = require("core.fs.engine.native_path")

local SHARED = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do SHARED = assert(NativePath.dirname(SHARED)) end

local function read(path)
	local handle = assert(io.open(path, "rb"), "missing " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

local function bytes(hex) return (hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)) end

local DOCUMENT = assert(Json.decode(read(SHARED .. "/tests/corpus/dictionary/next_word_vectors.json")))
local MODEL = bytes(DOCUMENT.model)

local function places(words)
	local index = {}
	for i, word in ipairs(words) do index[word] = i - 1 end
	return function(word) return index[word] or -1 end
end

local function read_model(data, words)
	return NextWord.read(data, words, #words, places(words), { mixed = DOCUMENT.mixed })
end

local function order_of(weighed)
	local out = {}
	for i, entry in ipairs(weighed) do out[i] = entry[1] end
	return table.concat(out, " ")
end

--- The order and the shares of each sentence, and the counts' order without a model.
local function weighed_cases(helpers)
	helpers.it("next word: the cases are all there", function()
		helpers.assert_true(#DOCUMENT.weighed >= 6 and #DOCUMENT.refused >= 9, "weighed and refused")
	end)
	helpers.it("next word: the hash of the words is the one the trainer wrote", function()
		local a, b, c, d = MODEL:byte(4 + 32 + 16 + 1, 4 + 32 + 16 + 4)
		helpers.assert_eq(NextWord.hash(DOCUMENT.words, #DOCUMENT.words), ((d * 256 + c) * 256 + b) * 256 + a)
	end)
	for _, case in ipairs(DOCUMENT.weighed) do
		helpers.it("next word weighs " .. case.name, function()
			local got = NextWord.weigh(assert(read_model(MODEL, DOCUMENT.words)), case.tokens, case.candidates)
			helpers.assert_eq(order_of(got), order_of(case.expected), "order")
			for i, entry in ipairs(case.expected) do
				helpers.assert_true(math.abs(got[i][2] - entry[2]) < 1e-9,
					("%s: %.12f, not %.12f"):format(entry[1], got[i][2], entry[2]))
			end
		end)
		helpers.it("next word without a model keeps the counts for " .. case.name, function()
			helpers.assert_eq(order_of(NextWord.weigh(nil, case.tokens, case.candidates)), order_of(case.candidates))
		end)
	end
	helpers.it("next word: a share of the counts must be above 0", function()
		local ok, failure = pcall(NextWord.weigh, nil, { "^" }, { { "le", 0 } })
		helpers.assert_true(not ok and tostring(failure):find("a share above 0", 1, true) ~= nil, tostring(failure))
	end)
end

--- The states of a sentence are kept: one more word costs one step, the same sentence none.
local function step_cases(helpers)
	helpers.it("next word: one more word costs one step, the same sentence none", function()
		local model = assert(read_model(MODEL, DOCUMENT.words))
		local steps, step = 0, model.step
		model.step = function(...) steps = steps + 1; return step(...) end
		local case = DOCUMENT.weighed[3]
		NextWord.weigh(model, case.tokens, case.candidates)
		helpers.assert_eq(steps, #case.tokens, "the first time, a step per token")
		helpers.assert_true(model:is_ready(case.tokens), "kept")
		NextWord.weigh(model, case.tokens, case.candidates)
		helpers.assert_eq(steps, #case.tokens, "asked again, none")
		local longer = { case.tokens[1], case.tokens[2], case.tokens[3], "mange" }
		helpers.assert_true(not model:is_ready(longer), "one more word is not ready")
		model:prepare(longer)
		helpers.assert_eq(steps, #case.tokens + 1, "one more word, one step")
		model:prepare({ "#", "une" })
		helpers.assert_eq(steps, #case.tokens + 3, "another sentence, from its start")
		local fresh = assert(read_model(MODEL, DOCUMENT.words))
		helpers.assert_eq(order_of(NextWord.weigh(model, case.tokens, case.candidates)),
			order_of(NextWord.weigh(fresh, case.tokens, case.candidates)), "a state kept answers as a fresh one")
	end)
end

--- The bytes and the words of a case of refusal.
local function changed(change)
	local data = MODEL
	if change.keep then data = data:sub(1, #data + change.keep) end
	if change.append then data = data .. bytes(change.append) end
	if change.write then
		local at, hex = change.write[1], bytes(change.write[2])
		if at < 0 then at = #data + at end
		data = data:sub(1, at) .. hex .. data:sub(at + #hex + 1)
	end
	return data, change.words or DOCUMENT.words
end

--- Each model refused, with its line.
local function refused_cases(helpers)
	for _, case in ipairs(DOCUMENT.refused) do
		helpers.it("next word refuses " .. case.name, function()
			local model, why = read_model(changed(case.change))
			helpers.assert_eq(model, nil, "refused")
			helpers.assert_eq(why, case.line, "its line")
		end)
	end
end

-- The words of the cases as a language of their own, the likeliest first, so that the model fits it.
local Language = require("tests.lua.dictionary.words_language")
local BEFORE, STRENGTH, COUNT = "Le ", "eager", 5
-- Where the header holds the hash of its words: after the magic, the pin of 32 bytes and four sizes.
local HASH_AT = 4 + 32 + 4 * 4

local function service()
	local scored = {}
	for i, word in ipairs(DOCUMENT.words) do scored[i] = { 70 - i, word } end
	return Language.service(scored)
end

--- The order the reader gives the words the counts offer after BEFORE, each with the share its score stands for.
local function expected_order(words)
	local engine = words:engine_now()
	local model = engine.next_word
	engine:set_next_word(nil)
	local candidates = {}
	for i, offer in ipairs(engine:suggest(words:context_of(BEFORE), STRENGTH, #DOCUMENT.words)) do
		candidates[i] = { offer.text:lower(), 10 ^ (offer.score / 10) }
	end
	engine:set_next_word(model)
	local expected = {}
	for i, entry in ipairs(NextWord.weigh(model, { "^", "le" }, candidates)) do
		if i <= COUNT then expected[i] = entry[1] end
	end
	return table.concat(expected, " ")
end

--- The engine of the computers: its completions weighed again once the sentence is read, and the counts otherwise.
local function engine_cases(helpers)
	helpers.it("next word: the engine weighs the words offered again once the sentence is read", function()
		local words = service()
		local counts = table.concat(words:suggest(BEFORE, STRENGTH, COUNT), " ")
		helpers.assert_eq(#words:suggest(BEFORE, STRENGTH, COUNT), COUNT, "the counts offer enough words")
		helpers.assert_eq(words:prepare_next(BEFORE), false, "without a model, nothing to read")
		helpers.assert_eq(words:add_model("fr", MODEL), true, "the model fits the words")
		helpers.assert_eq(table.concat(words:suggest(BEFORE, STRENGTH, COUNT), " "), counts,
			"a sentence not read yet keeps the counts: a key press never waits for a step")
		helpers.assert_eq(words:prepare_next(BEFORE), true, "read after the word")
		helpers.assert_eq(words:prepare_next(BEFORE), false, "and once only")
		local weighed = table.concat(words:suggest(BEFORE, STRENGTH, COUNT), " ")
		helpers.assert_true(weighed ~= counts, "the model changed the order")
		helpers.assert_eq(weighed, expected_order(words), "the order of the reader")
		words:remove_model("fr")
		helpers.assert_eq(table.concat(words:suggest(BEFORE, STRENGTH, COUNT), " "), counts,
			"without its model, the counts again")
	end)
	helpers.it("next word: the engine keeps the counts when a model is refused, and says why", function()
		local words = service()
		local counts = table.concat(words:suggest(BEFORE, STRENGTH, COUNT), " ")
		local done, why = words:add_model("fr", MODEL:sub(1, -2))
		helpers.assert_eq(done, nil, "refused")
		helpers.assert_eq(why, "a next-word model cut short or of other sizes", "its line")
		helpers.assert_eq(words:prepare_next(BEFORE), false, "no model to read with")
		helpers.assert_eq(table.concat(words:suggest(BEFORE, STRENGTH, COUNT), " "), counts, "the counts")
	end)
	helpers.it("next word: the words the statistics counted are weighed by the model with the others", function()
		local words = service()
		helpers.assert_eq(words:add_model("fr", MODEL), true)
		local typed = BEFORE .. "c"
		words:prepare_next(typed)
		local alone = table.concat(words:suggest(typed, STRENGTH, COUNT), " ")
		words:count_day("2026-12-31", { { "chienne", 40 } })
		local counted = table.concat(words:suggest(typed, STRENGTH, COUNT), " ")
		-- The statistics add to the counts first; the model then weighs every word offered, theirs included.
		local engine = words:engine_now()
		local model = engine.next_word
		engine:set_next_word(nil)
		local candidates = {}
		for i, offer in ipairs(engine:suggest(words:context_of(typed), STRENGTH, #DOCUMENT.words)) do
			candidates[i] = { offer.text:lower(), 10 ^ (offer.score / 10) }
		end
		engine:set_next_word(model)
		local expected = {}
		for i, entry in ipairs(NextWord.weigh(model, { "^", "le" }, candidates)) do
			if i <= COUNT then expected[i] = entry[1] end
		end
		helpers.assert_eq(counted, table.concat(expected, " "), "the gain of the statistics, then the model")
		helpers.assert_true(candidates[1][1] == "chienne", "the statistics put chienne first in the counts")
		helpers.assert_eq(counted:match("^%S+"), "chat", "the model weighs last: what the statistics raised stays under it")
		helpers.assert_eq(alone, counted, "the model read the sentence: the same words, in its order")
	end)

	helpers.it("next word: a model numbers the words as context.txt writes them, capitals included", function()
		-- The words of a language are kept in lower case; the model hashes them as written, « Dieu » and « PR » too.
		local written, scored = {}, {}
		for i, word in ipairs(DOCUMENT.words) do
			written[i] = word == "souris" and "Souris" or word
			scored[i] = { 70 - i, written[i] }
		end
		local hash, field = NextWord.hash(written, #written), {}
		for i = 1, 4 do field[i] = string.char(math.floor(hash / 256 ^ (i - 1)) % 256) end
		local model = MODEL:sub(1, HASH_AT) .. table.concat(field) .. MODEL:sub(HASH_AT + 5)
		helpers.assert_eq(Language.service(scored):add_model("fr", model), true, "the words as written")
		local done, why = service():add_model("fr", model)
		helpers.assert_eq({ done, why }, { nil, "a next-word model of other words than this language's" },
			"the same words, one of them in lower case, are other words")
	end)

	helpers.it("next word: a model needs the words of its language loaded", function()
		local ok, failure = pcall(function() return service():add_model("en", MODEL) end)
		helpers.assert_true(not ok and tostring(failure):find("whose words are not loaded", 1, true) ~= nil,
			tostring(failure))
	end)
end

return function(helpers)
	weighed_cases(helpers)
	step_cases(helpers)
	refused_cases(helpers)
	engine_cases(helpers)
end
