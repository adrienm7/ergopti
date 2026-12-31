--- common/tests/lua/dictionary/word_owner_mutation_contract.lua

--- ==============================================================================
--- MODULE: Words Owner Contract (Shared)
--- DESCRIPTION:
--- What macOS and Linux hold of the word engine (dictionary/engine/word_owner.lua),
--- over a recorded engine, disk and loop: which languages load and in which
--- order, what a newer choice drops, and what the engine is told of the typing.
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.lua.dictionary.word_owner_fixture")

local INITIALIZED = Fixture.INITIALIZED
local new_owner, initialized, run_loop, calls_of = Fixture.new_owner, Fixture.initialized, Fixture.run_loop,
	Fixture.calls_of





-- =================================
-- =================================
-- ======= 1/ Initialization =======
-- =================================
-- =================================

local function register_initialization(helpers)
	local eq = helpers.assert_eq
	helpers.it("needs each of its ports, and is started once", function()
		for _, name in ipairs({ "read", "decode_json", "defer", "now_ms", "files", "keyboard", "key_text", "changed", "statistics",
			"locales" }) do
			local owner, world = new_owner()
			world.ports[name] = nil
			eq(Recorder.refusal_at_caller(function() owner.init(world.ports) end), "the words owner needs the " .. name .. " port")
		end
		local owner, world = new_owner()
		eq(Recorder.refusal_at_caller(function() owner.set_languages({}, {}) end), "the words owner is not initialized")
		eq(owner.init(world.ports), true)
		eq(Recorder.refusal_at_caller(function() owner.init(world.ports) end), "the words owner is already initialized")
	end)

	helpers.it("names the data it does not find, and can be started again", function()
		for _, name in ipairs({ "word_keyboards.json", "coarse_words.json", "word_downloads.json", "charset.txt", "context.toml" }) do
			local owner, world = new_owner()
			local text = world.files["/shared/" .. name]
			world.files["/shared/" .. name] = nil
			local failure = tostring(helpers.assert_throws(function() owner.init(world.ports) end))
			eq(failure:sub(-#("the dictionary data has no " .. name)), "the dictionary data has no " .. name)
			world.files["/shared/" .. name] = text
			eq(owner.init(world.ports), true)
		end
	end)

	helpers.it("gives the engine its data and the keys in use: those of the layout typed, else those of the system", function()
		local function given(change)
			local owner, world = new_owner()
			world.system_letter = "q"
			change(world)
			owner.init(world.ports)
			return world.given, world.lines
		end
		local data, lines = given(function() end)
		eq(data, { charset = "charset", rules = "rules", keys = { keys_of = "azerty rows" } })
		eq(lines, { "start dictionary.words Words in context initializing…", INITIALIZED })
		eq(given(function(world) world.layout = "unheard of" end).keys, { typed = { Space = " " } },
			"a layout whose keys are not listed: the letters of the system are not the ones read")
		eq(given(function(world) world.layout = nil end).keys, { typed = { KeyA = "q", Space = " " } })
	end)

	helpers.it("weighs the keys of another layout once it is in use", function()
		local owner, world = new_owner()
		owner.refresh_keys()
		owner.init(world.ports)
		Recorder.take(world.lines)
		owner.refresh_keys()
		eq({ world.calls, world.lines }, { {}, {} }, "the same layout changes nothing")
		world.layout = "qwerty"
		owner.refresh_keys()
		owner.refresh_keys()
		eq(world.calls, { { "set_keys", { keys_of = "qwerty rows" } } })
		eq(world.lines, { "info dictionary.words The keys of the layout in use changed: weighed again." })
	end)

	helpers.it("answers once its engine does, and forgets everything for the next suite", function()
		local owner, world = new_owner()
		eq(owner.is_ready(), false)
		owner.init(world.ports)
		eq(owner.is_ready(), false)
		world.engine = {}
		eq(owner.is_ready(), true)
		owner._reset_for_tests()
		eq(owner.is_ready(), false)
		eq(owner.init(world.ports), true)
	end)
end





-- ==========================
-- ==========================
-- ======= 2/ Loading =======
-- ==========================
-- ==========================

local function register_loading(helpers)
	local eq = helpers.assert_eq
	helpers.it("follows the languages chosen, then those typed besides, each once", function()
		local owner, world = initialized()
		owner.follow({ "fr", "en", "fr" }, { { "en", "de" }, false, { "de", "es" } }, { "de", "en" })
		eq(world.synced, { { "fr", "en", "de", "es" } })
		eq(world.models_synced, { { "en" } }, "the models kept of the languages offered only")
		eq(world.calls, { { "set_languages", { "fr", "en" }, { "de", "es" } } })
		eq({ world.deferred, world.lines }, { {}, {} }, "no words are here yet")
		local ok, failure = pcall(owner.follow, { "fr" }, {})
		helpers.assert_true(not ok and tostring(failure):find("next-word models kept too", 1, true) ~= nil,
			tostring(failure))
	end)

	helpers.it("loads the languages one after the other, the chosen first, a slice per turn", function()
		local owner, world = initialized({ "de", "fr", "en" })
		world.slices = 2
		owner.set_languages({ "xx", "fr", "en" }, { "yy", "de" })
		eq({ #world.deferred, calls_of(world, "add_packed") }, { 1, {} }, "nothing loads in the turn that asks")
		table.remove(world.deferred, 1)()
		eq({ #world.deferred, calls_of(world, "add_packed") }, { 1, { { "fr", "fr words" } } })
		owner.set_languages({ "fr", "en" }, { "de" })
		eq(#world.deferred, 1, "one load at a time")
		run_loop(world)
		eq(calls_of(world, "add_packed"), { { "fr", "fr words" }, { "en", "en words" }, { "de", "de words" } })
		eq(#calls_of(world, "set_languages"), 5, "the engine is told after each load")
		eq(calls_of(world, "set_languages")[5], { { "fr", "en" }, { "de" } })
		eq({ world.lines[1], world.lines[2], #world.lines },
			{ "start dictionary.words Loading the words of fr…", "success dictionary.words Words of fr loaded in 7 ms.", 6 })
		Recorder.take(world.lines)
		owner.set_languages({ "fr", "en" }, { "de" })
		eq({ world.deferred, world.lines }, { {}, {} }, "words loaded are not loaded again")
	end)

	helpers.it("names the words it cannot read or load, and lets a better file come", function()
		local owner, world = initialized({ "fr" })
		world.files["/words/fr"] = nil
		owner.set_languages({ "fr" }, {})
		owner.load("zz")
		eq({ world.lines, world.deferred }, { { "error dictionary.words The words of fr cannot be read.",
			"error dictionary.words The words of zz cannot be read." }, {} })
		Recorder.take(world.lines)
		world.files["/words/fr"], world.load_failure = "damaged", "cut short"
		world.arrived("fr")
		run_loop(world)
		eq(world.lines, { "start dictionary.words Loading the words of fr…",
			"error dictionary.words The words of fr were not loaded: cut short." })
		world.load_failure = nil
		world.arrived("zz")
		eq(world.deferred, {}, "nobody writes this one")
		world.arrived("fr")
		run_loop(world)
		eq({ #calls_of(world, "add_packed"), calls_of(world, "remove_language") }, { 2, {} })
		eq(world.lines[#world.lines], "success dictionary.words Words of fr loaded in 7 ms.")
	end)

	helpers.it("lets another language load after one that failed", function()
		local owner, world = initialized({ "fr" })
		world.load_failure = "cut short"
		owner.set_languages({ "fr", "en" }, {})
		run_loop(world)
		world.stored.fr, world.stored.en, world.files["/words/en"], world.load_failure = nil, "/words/en", "en words", nil
		world.arrived("en")
		run_loop(world)
		eq(world.lines[#world.lines], "success dictionary.words Words of en loaded in 7 ms.")
	end)
end

local function register_newer_words(helpers)
	local eq = helpers.assert_eq
	helpers.it("loads words that came in place of the earlier ones, for a language still written", function()
		local owner, world = initialized({ "fr", "de" })
		owner.set_languages({ "fr" }, { "de" })
		run_loop(world)
		Recorder.take(world.calls)
		world.arrived("es")
		eq({ world.calls, world.deferred }, { {}, {} }, "nobody writes this one")
		world.files["/words/fr"] = "newer words"
		world.arrived("fr")
		run_loop(world)
		eq(world.calls, { { "remove_language", "fr" }, { "add_packed", "fr", "newer words" }, { "set_languages", { "fr" }, { "de" } } })
		Recorder.take(world.calls)
		world.arrived("de")
		eq(world.calls, { { "remove_language", "de" } }, "a language only typed counts too")
	end)

	helpers.it("starts a load again when newer words come during it", function()
		local owner, world = initialized({ "fr", "en" })
		world.slices = 1
		owner.set_languages({ "fr", "en" }, {})
		table.remove(world.deferred, 1)()
		world.arrived("en")
		eq(#world.deferred, 1, "the load of another language goes on")
		world.files["/words/fr"] = "newer words"
		world.arrived("fr")
		eq(#world.deferred, 2)
		run_loop(world)
		eq(calls_of(world, "add_packed"), { { "fr", "fr words" }, { "fr", "newer words" }, { "en", "en words" } })
		eq(#calls_of(world, "set_languages"), 3, "the load replaced never counts as done")
	end)

	helpers.it("drops the languages no longer written, loaded or loading", function()
		local owner, world = initialized({ "fr", "en", "de" })
		world.slices = 1
		owner.set_languages({ "fr", "en" }, {})
		for _ = 1, 3 do table.remove(world.deferred, 1)() end
		Recorder.take(world.calls)
		owner.set_languages({ "de" }, {})
		eq(calls_of(world, "remove_language"), { { "fr" } }, "the one that was loading never came in")
		run_loop(world)
		eq(calls_of(world, "add_packed"), { { "de", "de words" } })
		eq(calls_of(world, "set_languages"), { { { "de" }, {} }, { { "de" }, {} } })
		owner.set_languages({ "fr" }, {})
		run_loop(world)
		eq(calls_of(world, "add_packed")[2], { "fr", "fr words" }, "a language written again loads again")
	end)

	helpers.it("unloads every language when the layer goes off, and loads them again after", function()
		local owner, world = new_owner()
		owner.release()
		owner, world = initialized({ "fr", "en" })
		owner.set_languages({ "fr", "en" }, {})
		table.remove(world.deferred, 1)()
		Recorder.take(world.calls)
		owner.release()
		eq({ world.calls, world.stopped }, { { { "remove_language", "fr" } }, 1 }, "their files stay, and no more come")
		run_loop(world)
		eq(calls_of(world, "add_packed"), {}, "a load in progress stops")
		owner.set_languages({ "fr", "en" }, {})
		run_loop(world)
		eq(calls_of(world, "add_packed"), { { "fr", "fr words" }, { "en", "en words" } })
	end)
end





-- ========================
-- ========================
-- ======= 3/ Words =======
-- ========================
-- ========================

local function register_words(helpers)
	local eq = helpers.assert_eq
	helpers.it("offers the best ending unless it is the word typed", function()
		local owner, world = initialized()
		for _, case in ipairs({ { { "peux" }, "peux" }, { { "pe", "peux" }, nil }, { {}, nil } }) do
			world.suggest = case[1]
			eq(owner.best_ending("pe", "je pe", "normal"), case[2])
		end
		eq(world.calls[1], { "suggest", "je pe", "normal", 1 })
	end)

	helpers.it("answers the engine's correction", function()
		local owner, world = initialized()
		world.correct = { text = "suis" }
		helpers.assert_true(rawequal(owner.correct("je sius", "normal", " "), world.correct))
		eq(world.calls, { { "correct", "je sius", "normal", " " } })
	end)

	helpers.it("tells the engine what was typed, erased, kept and forgotten", function()
		local owner, world = initialized()
		world.learn, world.next_words, world.offer = false, { "mot", "autre" }, { text = "suis" }
		eq(owner.learn("user@example", "."), false, "a part of an address teaches nothing")
		owner.erased("le m")
		owner.keep("sius")
		owner.forget("sius")
		owner.forget()
		eq({ owner.next_word("le "), owner.offer("je sius", "bold") }, { "mot", { text = "suis" } })
		eq(world.calls, { { "learn", "user@example", "." }, { "erased", "le m" }, { "keep", "sius" }, { "forget", "sius" },
			{ "forget" }, { "next_words", "le ", 1 }, { "offer", "je sius", "bold" } })
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("words owner: initialization", function() register_initialization(helpers) end)
	helpers.describe("words owner: loading", function()
		register_loading(helpers)
		register_newer_words(helpers)
	end)
	helpers.describe("words owner: words", function() register_words(helpers) end)
end
