--- common/tests/lua/dictionary/word_owner_mutation_contract.lua

--- ==============================================================================
--- MODULE: Words Owner Contract (Shared)
--- DESCRIPTION:
--- What macOS and Linux hold of the word engine (dictionary/engine/word_owner.lua),
--- over a recorded engine, disk and loop: which languages load and in which
--- order, what a newer choice drops, and when what typing taught is written.
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")

local OWNER = "dictionary.engine.word_owner"
local LEARNED = "/private/learned.txt"
local INITIALIZED = "success dictionary.words Words in context initialized (2 learned word(s))."

--- The engine double: every call recorded, a load made of world.slices pauses.
local function service_double(world)
	local service = {}
	for _, name in ipairs({ "remove_language", "set_languages", "set_keys", "learn", "keep", "correct", "suggest" }) do
		service[name] = function(_, ...)
			world.calls[#world.calls + 1] = { name, ... }
			return world[name]
		end
	end
	function service.remember(_, saved) world.remembered = saved end
	function service.learned() return { "a", "b" } end
	function service.engine_now() return world.engine end
	function service.save() return "learned words" end
	function service.add_packed(_, code, text, step)
		world.calls[#world.calls + 1] = { "add_packed", code, text }
		for _ = 1, world.slices do step() end
		if world.load_failure then error(world.load_failure, 0) end
	end
	return service
end

--- A private copy of the owner and the world it acts on, not initialized.
local function new_owner()
	local logger, lines = Recorder.logger()
	local world = { lines = lines, calls = {}, deferred = {}, stored = {}, synced = {}, written = {}, write_answer = true,
		slices = 0, clock = 1000, layout = "azerty", files = {
			["/shared/word_keyboards.json"] = "keyboards", ["/shared/charset.txt"] = "charset", ["/shared/context.toml"] = "rules",
			[LEARNED] = "saved" } }
	local owner = Recorder.with_modules({
		[OWNER] = false, ["core.logger.engine.shim"] = logger,
		["dictionary.engine.words.service"] = { new = function(given) world.given = given; return service_double(world) end },
		["dictionary.engine.words.data.keys"] = { of_rows = function(rows) return { keys_of = rows } end },
	}, function() return require(OWNER) end)
	world.ports = {
		shared_dir = "/shared", learned_path = LEARNED,
		read = function(path) return world.files[assert(path, "a path to read")] end,
		write = function(path, text) world.written[#world.written + 1] = { path, text }; return world.write_answer end,
		put_aside = function(path) return path .. ".corrupt" end,
		decode_json = function(text) return { layouts = { azerty = text .. " azerty", qwerty = text .. " qwerty" } } end,
		defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
		now_ms = function() world.clock = world.clock + 7; return world.clock end,
		keyboard = function() return world.layout end,
		files = function(arrived)
			world.arrived = arrived
			return {
				stored = function(_, code) return world.stored[code] end,
				sync = function(_, codes) world.synced[#world.synced + 1] = codes end,
			}
		end,
	}
	return owner, world
end

--- An initialized owner; `codes` have their words on this computer.
local function initialized(codes)
	local owner, world = new_owner()
	for _, code in ipairs(codes or {}) do
		world.stored[code] = "/words/" .. code
		world.files["/words/" .. code] = code .. " words"
	end
	owner.init(world.ports)
	Recorder.take(world.lines)
	return owner, world
end

--- Runs the loop turns asked for, those they ask for included.
local function run_loop(world)
	while #world.deferred > 0 do table.remove(world.deferred, 1)() end
end

--- The calls of one name, in order.
local function calls_of(world, name)
	local out = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then out[#out + 1] = { (table.unpack or unpack)(call, 2) } end
	end
	return out
end





-- =================================
-- =================================
-- ======= 1/ Initialization =======
-- =================================
-- =================================

local function register_initialization(helpers)
	local eq = helpers.assert_eq
	helpers.it("needs each of its ports, and is started once", function()
		for _, name in ipairs({ "read", "write", "put_aside", "decode_json", "defer", "now_ms", "files", "keyboard" }) do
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
		for _, name in ipairs({ "word_keyboards.json", "charset.txt", "context.toml" }) do
			local owner, world = new_owner()
			local text = world.files["/shared/" .. name]
			world.files["/shared/" .. name] = nil
			local failure = tostring(helpers.assert_throws(function() owner.init(world.ports) end))
			eq(failure:sub(-#("the dictionary data has no " .. name)), "the dictionary data has no " .. name)
			world.files["/shared/" .. name] = text
			eq(owner.init(world.ports), true)
		end
	end)

	helpers.it("gives the engine its data, the keys of the layout and what typing taught", function()
		local owner, world = new_owner()
		owner.init(world.ports)
		eq(world.given, { charset = "charset", rules = "rules", keys = { keys_of = "keyboards azerty" } })
		eq(world.remembered, "saved")
		eq(world.lines, { "start dictionary.words Words in context initializing…", INITIALIZED })
		owner, world = new_owner()
		world.layout, world.ports.learned_path = "unheard of", nil
		owner.init(world.ports)
		eq(world.given, { charset = "charset", rules = "rules", keys = { keys_of = {} } })
		eq(world.remembered, nil)
		owner, world = new_owner()
		world.layout, world.files[LEARNED] = nil, nil
		owner.init(world.ports)
		eq(world.given.keys, { keys_of = {} })
		eq(world.remembered, nil)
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
		eq(world.calls, { { "set_keys", { keys_of = "keyboards qwerty" } } })
		eq(world.lines, { "info dictionary.words Keys of the layout qwerty weighed." })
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
		owner.save()
		eq(world.written, {}, "nothing was taught since")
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
		owner.follow({ "fr", "en", "fr" }, { { "en", "de" }, false, { "de", "es" } })
		eq(world.synced, { { "fr", "en", "de", "es" } })
		eq(world.calls, { { "set_languages", { "fr", "en" }, { "de", "es" } } })
		eq({ world.deferred, world.lines }, { {}, {} }, "no words are here yet")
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
		eq({ world.calls, world.written }, { { { "remove_language", "fr" } }, {} }, "nothing new was taught")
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
		helpers.assert_true(rawequal(owner.correct("je sius", "normal"), world.correct))
		eq(world.calls, { { "correct", "je sius", "normal" } })
	end)

	helpers.it("writes what typing taught every twenty words, again after a refusal", function()
		local owner, world = initialized()
		for _ = 1, 19 do owner.learn("le mot") end
		eq({ world.calls[1], world.written }, { { "learn", "le mot" }, {} })
		world.write_answer = false
		owner.learn("le mot")
		eq(world.written, { { LEARNED, "learned words" } })
		eq(world.lines, { "error dictionary.words The learned words could not be written." })
		world.write_answer = true
		owner.learn("le mot")
		eq(#world.written, 2)
		owner.learn("le mot")
		eq(#world.written, 2, "twenty more are awaited")
		owner.release()
		eq(#world.written, 3, "the layer going off writes the rest")
		owner.save()
		eq(#world.written, 3)
	end)

	helpers.it("writes a word kept at once, or at the next occasion", function()
		local owner, world = initialized()
		world.write_answer = false
		owner.keep("sius")
		eq({ world.calls, #world.written }, { { { "keep", "sius" } }, 1 })
		world.write_answer = true
		owner.learn("le mot")
		eq(#world.written, 2)
	end)

	helpers.it("writes nothing without a file for it, nor before it is started", function()
		local owner, world = new_owner()
		owner.save()
		world.ports.learned_path = nil
		owner.init(world.ports)
		owner.keep("sius")
		eq(world.written, {})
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
