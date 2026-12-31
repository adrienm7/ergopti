--- common/tests/lua/dictionary/words_data_contract.lua

--- ==============================================================================
--- MODULE: What The Word Engine Reads And Answers (Shared)
--- DESCRIPTION:
--- The word engine over a small language: the characters outside the ones a
--- language writes, the files and the rules it refuses with the reason, and what
--- it answers when a language is missing, the keys change, the text is long or
--- the apostrophe is the curly one.
--- ==============================================================================

local Language = require("tests.lua.dictionary.words_language")

local WORDS = { { 60, "je" }, { 58, "pour" }, { 55, "suis" } }
--- « ' » typed beside « r », then away from it.
local BESIDE = { { "r", "", 0, 0, 1, 1 }, { "'", "", 1, 0, 1, 1 } }
local APART = { { "r", "", 0, 0, 1, 1 }, { "'", "", 9, 0, 1, 1 } }

local function engine(name) return require("dictionary.engine.words." .. name) end





-- ===================================
-- ===================================
-- ======= 1/ Characters =============
-- ===================================
-- ===================================

local function text_cases(helpers)
	local Text = engine("text")

	helpers.it("cuts an emoji into the two units a phone counts, and writes it back", function()
		local units = Text.units("a😀é")
		helpers.assert_eq(units, { 0x61, 0xD83D, 0xDE00, 0xE9 })
		helpers.assert_eq(Text.from_units(units, 1, #units), "a😀é")
		helpers.assert_eq(Text.code("😀"), 0x1F600)
		helpers.assert_eq(Text.utf8(0x1F600), "😀")
	end)

	helpers.it("reads bytes that are no character as the replacement character", function()
		for _, bytes in ipairs({ "\128", "\245\128\128\128", "\240\159\152" }) do
			helpers.assert_eq(Text.code(bytes), 0xFFFD)
		end
	end)
end





-- ===================================
-- ===================================
-- ======= 2/ Refused files ==========
-- ===================================
-- ===================================

local function refusal(helpers, call, why)
	local ok, raised = pcall(call)
	helpers.assert_eq(ok, false)
	helpers.assert_eq((tostring(raised):gsub("^[^:]*:%d+: ", "")), why)
end

local function file_cases(helpers)
	helpers.it("refuses a line of the letters that gives no upper case or base", function()
		for _, line in ipairs({ "a A", "ab A a", "a AB a" }) do
			refusal(helpers, function() engine("data.letters").new("# letters\nb B b\n" .. line .. "\n") end,
				"charset.txt: malformed line « " .. line .. " »")
		end
	end)

	for _, case in ipairs({
		{ "of two languages", { context_language = "en" }, "the context of en beside the words of fr" },
		{ "of another format", { format = 9 }, "word data of another format" },
		{ "whose words have no kind", { classes = 2 }, "2 classes for 3 words of fr" },
	}) do
		helpers.it("refuses word files " .. case[1], function()
			local letters = engine("data.letters").new(Language.data("charset.txt"))
			local dictionary, context = Language.files(WORDS, case[2])
			refusal(helpers, function() engine("data.vocabulary").new(dictionary, context, letters) end, case[3])
		end)
	end
end

--- The rules of one language, written as context.toml does.
local function rules(lines)
	return engine("data.rules").new("[correction]\nmin_stem = 2\nsubject_reach = 3\nsubject_words = 4\n[languages.fr]\n" .. table.concat(lines, "\n"))
end

local function rule_cases(helpers)
	local fr = { { language = "fr" } }

	helpers.it("refuses a conjugation that leaves a person out", function()
		refusal(helpers, function()
			engine("grammar.conjugations").new(rules({ 'conjugation_persons = ["je", "tu", "il"]',
				'conjugation_verbs = ["suis es"]' }), fr, function(word) return #word end)
		end, "conjugation « suis es »: one form for each of 3 persons")
	end)

	helpers.it("refuses endings that no word asks for", function()
		refusal(helpers, function()
			engine("homophones").new(rules({ 'agreed_endings = ["s", "nt"]', 'agreed_by = ["les"]' }), fr,
				function(word) return #word end)
		end, "languages.fr.agreed: as many endings as words")
	end)

	helpers.it("refuses a rule of a class of nouns the words lack", function()
		local nouns = { { language = "fr", has_noun_class = function(_, class) return class == "m" end } }
		helpers.assert_type(engine("grammar.genders").new(rules({ 'noun_articles = ["la m le"]' }), nouns), "table")
		refusal(helpers, function()
			engine("grammar.genders").new(rules({ 'noun_articles = ["le f la"]' }), nouns)
		end, "fr: no noun of class « f »")
	end)
end





-- ===================================
-- ===================================
-- ======= 3/ Answers ================
-- ===================================
-- ===================================

local function corrected(service, before)
	local made = service:correct(before, "normal")
	return made and made.text or nil
end

local function answer_cases(helpers)
	helpers.it("corrects nothing while the words of a language the user types are missing", function()
		local service = Language.service(WORDS)
		helpers.assert_eq(corrected(service, "je sius"), "suis")
		service:set_languages({ "fr" }, { "en" })
		helpers.assert_nil(corrected(service, "je sius"))
		service:add_language("en", Language.files({ { 50, "sius" } }, { language = "en" }))
		helpers.assert_nil(corrected(service, "je sius"), "a word of a typed language is no mistake")
		service:set_languages({ "fr" }, {})
		helpers.assert_eq(corrected(service, "je sius"), "suis")
	end)

	helpers.it("weighs a mistake by the keys of the layout once it changes", function()
		local service = Language.service(WORDS, APART)
		helpers.assert_nil(corrected(service, "je pou'"))
		service:set_keys(engine("data.keys").of_rows(BESIDE))
		helpers.assert_eq(corrected(service, "je pou'"), "pour")
		service:set_languages({ "fr" }, {})
		helpers.assert_eq(corrected(service, "je pou'"), "pour", "the keys outlive a change of languages")
	end)

	helpers.it("takes a curly apostrophe for the letter beside it as it does a straight one", function()
		local service = Language.service(WORDS, BESIDE)
		for _, before in ipairs({ "je pou'", "je pou’" }) do
			helpers.assert_eq(service:correct(before, "normal"),
				{ text = "pour", erase = 4, kind = "edit", word = before:sub(4) })
		end
	end)

	helpers.it("corrects at the end of a long text, wherever its limit falls in a character", function()
		local service = Language.service(WORDS)
		for _, before in ipairs({ ("é "):rep(80) .. "je sius", ("é "):rep(80) .. " je sius", ("é "):rep(80) .. "  je sius" }) do
			helpers.assert_eq(corrected(service, before), "suis")
		end
	end)

	helpers.it("answers a word asked again as the first time, and keeps no more answers than it may", function()
		local listed = Language.service({ { 60, "je" }, { 50, "coeur" } }):engine_now()
		for _ = 1, 2 do
			helpers.assert_eq(listed:is_listed("cœur"), true, "« cœur » is « coeur » better written")
			helpers.assert_eq(listed:is_listed("coeur"), true)
			helpers.assert_eq(listed:is_listed("cxur"), false)
		end
		local kept = engine("engine").LISTED_KEPT
		for i = 1, kept + 1 do listed:is_listed("x" .. i) end
		helpers.assert_true(listed.listed_count <= kept, "answers kept: " .. listed.listed_count)
		helpers.assert_eq(listed:is_listed("cœur"), true)
	end)
end

--- What decides between the verb that agrees and what the words around say, over an engine that knows only this:
--- « a » and « à » are mixed up, and « les » stands before a verb.
local function agreement_cases(helpers)
	local Agree, U = engine("grammar.agree"), engine("util")
	local doubled = {
		languages = { "fr" },
		letters = { to_lower = function(_, word) return word:lower() end },
		homophones = { mixed = function(_, _, word) return { has = word == "a" and { ["à"] = true } or {} } end },
		conjugations = { is_between = function(_, _, word) return word == "les" end },
	}
	local function agrees(typed, alone, agreed) return Agree.is_agreed(doubled, typed, alone, agreed) end

	helpers.it("keeps the form of the verb unless the words around tell more", function()
		local form = { text = "as" }
		helpers.assert_eq(agrees("a", nil, nil), false, "no form agrees")
		helpers.assert_eq(agrees("a", nil, form), true, "nothing else is said")
		helpers.assert_eq(agrees("es", { text = "les", kind = "edit" }, { text = "est", is_sure = true }), false)
		helpers.assert_eq(agrees("vois", { text = "vous", kind = "edit" }, { text = "voit" }), false)
		helpers.assert_eq(agrees("vois", { text = "Voit", kind = "edit" }, { text = "voit" }), true, "both say the same")
		helpers.assert_eq(agrees("vois", { text = "vous", kind = "edit" }, { text = "voit", is_sure = true }), true)
		helpers.assert_eq(agrees("ai", { text = "ait", kind = "edit" }, { text = "a", is_firm = true }), true)
	end)

	helpers.it("takes a missing accent for the verb unless the two words are mixed up", function()
		helpers.assert_eq(agrees("a", { text = "à", kind = U.ACCENT }, { text = "as", is_firm = true }), false)
		helpers.assert_eq(agrees("mange", { text = "mangé", kind = U.ACCENT }, { text = "manges" }), true)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("characters of the word engine", function() text_cases(helpers) end)
	helpers.describe("word files and rules refused", function()
		file_cases(helpers)
		rule_cases(helpers)
	end)
	helpers.describe("word engine over a small language", function() answer_cases(helpers) end)
	helpers.describe("the verb that agrees and the words around", function() agreement_cases(helpers) end)
end
