--- tests/unit/dictionary/test_word_waiting.lua

--- ==============================================================================
--- MODULE: Languages That Wait For Their Words
--- DESCRIPTION:
--- What the menu shows while the words of a language come, and what brings them
--- to a computer that started without a network: the owner of the word engine
--- (word_owner.lua) over the real files transaction (word_files.lua), with the
--- downloads, the later turns and the engine itself answered by the test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local OWNER = "dictionary.engine.word_owner"
local WORD_FILES = "dictionary.engine.word_files"
local Packed = require("dictionary.engine.words.packed")
local SERVICE = "dictionary.engine.words.service"
local INFLATE = "dictionary.engine.words.data.inflate"
local LOGGER = "core.logger.engine.shim"
local DIR = "/data/dictionary/words"

--- The offer of one language, its digest its own.
local function offer(code)
	return { code = code, url = "https://example.org/" .. code, bytes = 4, sha256 = "digest " .. code,
		name = "words-" .. code .. "-abababababababab.txt" }
end

--- The word engine, answering once every language it was given is loaded.
local function service_double()
	local held, wanted = {}, {}
	return {
		learned = function() return {} end,
		set_keys = function() end,
		set_languages = function(_, offered, typed) wanted = { offered, typed } end,
		add_packed = function(_, code) held[code] = true end,
		remove_language = function(_, code) held[code] = nil end,
		save = function() return "" end,
		engine_now = function()
			for _, list in ipairs(wanted) do
				for _, code in ipairs(list) do if not held[code] then return nil end end
			end
			if #wanted[1] == 0 then return nil end
			return {}
		end,
	}
end

--- Starts the owner for French and English, then runs body(owner, state).
local function with_owner(body)
	local logger, lines = Recorder.logger()
	local state = { locales = { "fr_FR.UTF-8" }, names = {}, fetches = {}, laters = {}, changes = 0, lines = lines, files = {} }
	local double = service_double()
	Recorder.with_modules({
		[OWNER] = false, [WORD_FILES] = false, [LOGGER] = logger,
		[SERVICE] = { new = function() return double end },
		[INFLATE] = { gunzip = function(packed) return packed end },
	}, function()
		local owner = require(OWNER)
		owner.init({
			shared_dir = "/shared", read = function() return "text" end, write = function() return true end,
			decode_json = function() return { layouts = {}, board = {}, languages = { { code = "en" }, { code = "fr" } } } end, defer = function(fn) fn() end,
			now_ms = function() return 0 end, keyboard = function() return nil end,
			key_text = function() return nil end,
			statistics = function() return { follow = function() end } end,
			locales = function() return state.locales end,
			changed = function() state.changes = state.changes + 1 end,
			files = function(arrived, kind)
				-- No language has a next-word model here.
				if kind == Packed.MODELS then return { stored = function() return nil end, sync = function() end, stop = function() end } end
				local coming
				return require(WORD_FILES).new({
					dir = DIR, kind = kind, offers = { offer("en"), offer("fr") }, list = function() return state.names end,
					ensure_dir = function() return true end,
					fetch = function(url, _, _, done) coming = url:match("%l%l$"); state.fetches[#state.fetches + 1] = { coming, done } end,
					size = function() return 4 end, sha256 = function(_, done) done("digest " .. coming) end,
					read = function() return "mots" end, write = function() return true end,
					defer = function(fn) fn() end, later = function(fn) state.laters[#state.laters + 1] = fn end,
					rename = function(_, to) state.names[#state.names + 1] = to:match("[^/]+$"); return true end,
					delete = function() return true end, arrived = arrived,
				})
			end,
		})
		body(owner, state)
	end)
end

--- What is wanted, and what the menu is told of it.
local function waiting_cases()
	helpers.it("says which words come, which are in no version, and tells the menu at each change", function()
		with_owner(function(owner, state)
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = {}, missing = {} }, "nothing is wanted yet")
			owner.follow({ "fr" }, { { "sv", "en" } }, {})
			helpers.assert_eq(owner.waiting(), { coming = { "fr", "en" }, failed = {}, missing = { "sv" } })
			helpers.assert_eq(state.changes, 1)
			owner.follow({ "fr" }, { { "sv", "en" } }, {})
			helpers.assert_eq(state.changes, 1, "the same languages change nothing in the menu")
			state.fetches[1][2](true)
			helpers.assert_eq(owner.waiting(), { coming = { "en" }, failed = {}, missing = { "sv" } }, "French is here")
			helpers.assert_eq(state.changes, 2)
			owner.follow({ "fr" }, { { "en" } }, {})
			state.fetches[2][2](true)
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = {}, missing = {} })
			helpers.assert_eq(owner.is_ready(), true)
			owner.release()
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = {}, missing = {} }, "a layer that is off waits for nothing")
		end)
	end)

	helpers.it("wants the words of the computer's languages when the user chose none, and corrects nothing before", function()
		with_owner(function(owner, state)
			state.locales = { "sv_SE.UTF-8", "fr_FR.UTF-8" }
			owner.follow({ "system" }, {}, {})
			helpers.assert_eq(owner.waiting(), { coming = { "fr" }, failed = {}, missing = {} }, "Swedish has no words: it is not asked for")
			helpers.assert_eq(#state.fetches, 1, "the download starts by itself")
			helpers.assert_eq(owner.is_ready(), false, "nothing corrects without its words")
			state.fetches[1][2](true)
			helpers.assert_eq(owner.is_ready(), true)
		end)
	end)

	helpers.it("stays silent on a computer in a language without words", function()
		with_owner(function(owner, state)
			state.locales = { "sv_SE.UTF-8" }
			owner.follow({ "system" }, {}, {})
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = {}, missing = {} })
			helpers.assert_eq({ #state.fetches, state.changes }, { 0, 0 })
			helpers.assert_eq(owner.is_ready(), false, "nothing is corrected")
		end)
	end)

	helpers.it("leaves the menu alone when the layer is off at the start", function()
		with_owner(function(owner, state)
			owner.release()
			helpers.assert_eq(state.changes, 0, "nothing waited before, nothing waits now")
		end)
	end)
end

--- What a download that fails, or a layer that is off, leaves to do.
local function retry_cases()
	helpers.it("asks again later for what failed, once however many downloads fail, and tells the reason once", function()
		with_owner(function(owner, state)
			owner.follow({ "fr", "en" }, {}, {})
			state.fetches[1][2](false, "no network")
			state.fetches[2][2](false, "no network")
			helpers.assert_eq(#state.fetches, 2, "nothing is asked again at once")
			helpers.assert_eq(#state.laters, 1, "one retry for both")
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = { "fr", "en" }, missing = {} }, "the menu says so")
			helpers.assert_eq(state.changes, 3, "it is told at each failure")
			local function errors()
				local count = 0
				for _, line in ipairs(state.lines) do if line:match("^error") then count = count + 1 end end
				return count
			end
			helpers.assert_eq(errors(), 2)
			state.laters[1]()
			state.fetches[3][2](false, "no network")
			helpers.assert_eq(errors(), 2, "the same reason is not an error again")
			helpers.assert_eq(state.changes, 3, "nor a change of the menu")
			state.fetches[4][2](true)
			helpers.assert_eq(owner.waiting(), { coming = {}, failed = { "fr" }, missing = {} })
			helpers.assert_eq(#state.laters, 2, "French is asked for again")
			state.laters[2]()
			state.fetches[5][2](true)
			helpers.assert_eq(owner.is_ready(), true, "the computer got its network back")
		end)
	end)

	helpers.it("asks for nothing more once the layer is off", function()
		with_owner(function(owner, state)
			owner.follow({ "fr", "en" }, {}, {})
			owner.release()
			state.fetches[1][2](false, "no network")
			helpers.assert_eq(#state.fetches, 1, "English was waiting and is dropped")
			state.laters[1]()
			helpers.assert_eq(#state.fetches, 1)
		end)
	end)
end

helpers.describe("languages that wait for their words", function()
	waiting_cases()
	retry_cases()
end)
