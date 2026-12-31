--- common/tests/lua/dictionary/word_owner_languages_contract.lua

--- ==============================================================================
--- MODULE: Owner Of The Word Engine (Shared Tests)
--- DESCRIPTION:
--- When the owner of the word engine loads, replaces and unloads the words of a
--- language, and what a question of the layer reaches in the engine. The engine
--- and the files are doubles that keep what they are told; the turns of the loop
--- run one at a time, so a language can change while its words load.
--- ==============================================================================

local M = {}

local OWNER = "dictionary.engine.word_owner"
local SERVICE = "dictionary.engine.words.service"
local LOGGER = "core.logger.engine.shim"
local Packed = require("dictionary.engine.words.packed")

--- A word engine that takes two turns to load a language and answers what `answers` holds.
local function engine_double(state)
	local engine = { answers = {}, asked = {} }
	engine.set_languages = function(_, offered, typed) state.wanted = { offered, typed } end
	engine.add_packed = function(_, code, text, rest)
		if text == "broken" then error("not a language", 0) end
		state.begun[#state.begun + 1] = text
		rest()
		state.steps[#state.steps + 1] = "+" .. code
	end
	engine.remove_language = function(_, code) state.steps[#state.steps + 1] = "-" .. code end
	for _, name in ipairs({ "suggest", "offer", "correct", "next_words", "erased", "learn", "keep", "forget" }) do
		engine[name] = function(_, ...)
			engine.asked[#engine.asked + 1] = { name, ... }
			return engine.answers[name]
		end
	end
	engine.set_keys = function() end
	return engine
end

--- Starts the owner, then runs body(owner, state).
local function with_owner(Recorder, body)
	local logger, lines = Recorder.logger()
	local state = { steps = {}, begun = {}, turns = {}, stored = {}, texts = {}, lines = lines, synced = {} }
	state.engine = engine_double(state)
	--- Runs the next turns of the loop, all of them unless told how many.
	function state.run(count)
		while #state.turns > 0 and count ~= 0 do
			table.remove(state.turns, 1)()
			count = count and count - 1
		end
	end
	local files = {
		stored = function(_, code) return state.stored[code] end,
		expects = function() return true end,
		failed = function() return false end,
		follow_failures = function() end,
		sync = function(_, codes) state.synced[#state.synced + 1] = codes end,
		stop = function() state.stopped = true end,
	}
	-- No language keeps a next-word model here.
	local models = { stored = function() return nil end, sync = function() end, stop = function() end }
	Recorder.with_modules({ [OWNER] = false, [LOGGER] = logger, [SERVICE] = { new = function() return state.engine end } }, function()
		local owner = require(OWNER)
		owner.init({
			shared_dir = "/shared", write = function() return true end,
			read = function(path) return path:match("^/shared") and "text" or state.texts[path] end,
			decode_json = function() return { layouts = {}, board = {}, languages = {} } end,
			defer = function(fn) state.turns[#state.turns + 1] = fn end,
			now_ms = function() return 0 end, keyboard = function() return nil end, key_text = function() return nil end,
			changed = function() end, locales = function() return {} end,
			statistics = function() return { follow = function() end, check = function() end, touched = function() end } end,
			files = function(_, kind) return kind == Packed.MODELS and models or files end,
		})
		body(owner, state)
	end)
end

local function loading_cases(helpers, Recorder)
	helpers.it("loads one language at a time, a slice at each turn", function()
		with_owner(Recorder, function(owner, state)
			state.stored, state.texts = { fr = "fr", en = "en" }, { fr = "mots", en = "words" }
			owner.follow({ "fr" }, { { "en" } }, {})
			state.run(1)
			helpers.assert_eq(state.steps, {}, "the first slice ends nothing")
			state.run(1)
			helpers.assert_eq(state.steps, { "+fr" })
			state.run()
			helpers.assert_eq(state.steps, { "+fr", "+en" })
			helpers.assert_eq(owner.waiting().coming, {})
		end)
	end)

	helpers.it("replaces the words of a language by those of a newer version", function()
		with_owner(Recorder, function(owner, state)
			state.stored, state.texts = { fr = "fr" }, { fr = "mots" }
			owner.follow({ "fr" }, {}, {})
			state.run()
			owner.arrived("fr")
			helpers.assert_eq(owner.waiting().coming, { "fr" }, "nothing answers while the new ones load")
			state.run()
			helpers.assert_eq(state.steps, { "+fr", "-fr", "+fr" })
			owner.arrived("sv")
			state.run()
			helpers.assert_eq(#state.steps, 3, "the words of a language no longer wanted are left")
		end)
	end)

	helpers.it("starts again when newer words come while the old ones load", function()
		with_owner(Recorder, function(owner, state)
			state.stored, state.texts = { fr = "fr" }, { fr = "mots" }
			owner.follow({ "fr" }, {}, {})
			state.run(1)
			state.texts.fr = "mots neufs"
			owner.arrived("fr")
			state.run()
			helpers.assert_eq(state.begun, { "mots", "mots neufs" })
			helpers.assert_eq(state.steps, { "+fr" }, "the first load never ends")
		end)
	end)

	helpers.it("goes on loading a language when the words of another come", function()
		with_owner(Recorder, function(owner, state)
			state.stored, state.texts = { fr = "fr" }, { fr = "mots", en = "words" }
			owner.follow({ "fr", "en" }, {}, {})
			state.run(1)
			state.stored.en = "en"
			owner.arrived("en")
			state.run()
			helpers.assert_eq(state.begun, { "mots", "words" }, "French is not started twice")
			helpers.assert_eq(state.steps, { "+fr", "+en" })
		end)
	end)
end

local function leaving_cases(helpers, Recorder)
	helpers.it("drops a language the user no longer writes, loaded or loading", function()
		with_owner(Recorder, function(owner, state)
			state.stored, state.texts = { fr = "fr", en = "en" }, { fr = "mots", en = "words" }
			owner.follow({ "fr", "en" }, {}, {})
			state.run(2)
			helpers.assert_eq(state.steps, { "+fr" })
			owner.follow({}, {}, {})
			state.run()
			helpers.assert_eq(state.steps, { "+fr", "-fr" }, "English was loading and never comes")
			helpers.assert_eq(state.synced, { { "fr", "en" }, {} })
		end)
	end)

	helpers.it("unloads every language when the layer is turned off, and does nothing before it started", function()
		with_owner(Recorder, function(owner, state)
			state.stored, state.texts = { fr = "fr" }, { fr = "mots" }
			owner.follow({ "fr" }, {}, {})
			state.run()
			owner.release()
			helpers.assert_eq(state.steps, { "+fr", "-fr" })
			helpers.assert_eq(state.stopped, true)
			owner._reset_for_tests()
			state.stopped = nil
			owner.release()
			helpers.assert_nil(state.stopped)
			helpers.assert_eq(owner.is_ready(), false)
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = {}, missing = {} })
			local ok = pcall(owner.set_languages, {}, {})
			helpers.assert_eq(ok, false, "languages need a started owner")
		end)
	end)

	helpers.it("says which words it could not read or load", function()
		for _, case in ipairs({
			{ nil, "error dictionary.words The words of fr cannot be read." },
			{ "broken", "error dictionary.words The words of fr were not loaded: not a language." },
		}) do
			with_owner(Recorder, function(owner, state)
				state.stored, state.texts = { fr = "fr" }, { fr = case[1] }
				owner.follow({ "fr" }, {}, {})
				state.run()
				helpers.assert_eq(state.lines[#state.lines], case[2])
				helpers.assert_eq(owner.waiting().coming, { "fr" })
			end)
		end
	end)
end

local function question_cases(helpers, Recorder)
	helpers.it("offers an ending unless the word already is the best one", function()
		with_owner(Recorder, function(owner, state)
			state.engine.answers.suggest = { "bonjour" }
			helpers.assert_eq(owner.best_ending("bonj", "un bonj", "bold"), "bonjour")
			helpers.assert_eq(state.engine.asked, { { "suggest", "un bonj", "bold", 1 } })
			helpers.assert_nil(owner.best_ending("bonjour", "un bonjour", "bold"))
			state.engine.answers.suggest = {}
			helpers.assert_nil(owner.best_ending("zq", "un zq", "bold"))
		end)
	end)

	helpers.it("asks the engine what the layer asks, and gives its answer", function()
		with_owner(Recorder, function(owner, state)
			local fix = { text = "suis", erase = 4 }
			state.engine.answers = { offer = fix, correct = fix, next_words = { "suis", "vais" }, learn = true }
			helpers.assert_true(rawequal(owner.offer("je sius", "mild"), fix))
			helpers.assert_true(rawequal(owner.correct("je sius", "mild", "\n"), fix))
			helpers.assert_eq(owner.next_word("je "), "suis")
			helpers.assert_eq(owner.learn("le zorblax", " "), true)
			owner.erased("je")
			owner.keep("zorblax")
			owner.forget("zorblax")
			owner.forget(nil)
			helpers.assert_eq(state.engine.asked, {
				{ "offer", "je sius", "mild" }, { "correct", "je sius", "mild", "\n" }, { "next_words", "je ", 1 },
				{ "learn", "le zorblax", " " }, { "erased", "je" }, { "keep", "zorblax" }, { "forget", "zorblax" }, { "forget" },
			})
		end)
	end)
end

--- Registers the cases.
--- @param helpers table The suite's helpers.
--- @param Recorder table tests.lua.dictionary.recorder
function M.register(helpers, Recorder)
	helpers.describe("owner of the word engine: languages", function() loading_cases(helpers, Recorder) end)
	helpers.describe("owner of the word engine: languages that leave", function() leaving_cases(helpers, Recorder) end)
	helpers.describe("owner of the word engine: questions", function() question_cases(helpers, Recorder) end)
end

return M
