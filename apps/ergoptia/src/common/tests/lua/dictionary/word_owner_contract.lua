--- common/tests/lua/dictionary/word_owner_contract.lua

--- ==============================================================================
--- MODULE: Word Engine Owner Contract (Shared)
--- DESCRIPTION:
--- What macOS and Linux tell the word engine (common/dictionary/engine/
--- word_owner.lua): the keys the user types on, taken from the layout Ergopti
--- types or from the system's own and drawn again when it changes, and the
--- choices of the user that the engine itself holds. The service is a recorder.
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")

local OWNER = "dictionary.engine.word_owner"
local SERVICE = "dictionary.engine.words.service"
local LOGGER = "core.logger.engine.shim"
-- Loaded now with the runner's own logger, so no dependency keeps a case's.
require(OWNER)

local COARSE = { fr = { "gros" } }
-- Two keys beside each other and one apart; « known » is a layout of Ergopti, listed with its keys the other way round.
local KEYBOARDS = {
	board = { { "KeyQ", 0, 0, 1, 1 }, { "KeyW", 1, 0, 1, 1 }, { "KeyP", 9, 0, 1, 1 }, { "Space", 0, 1, 4, 1 } },
	layouts = { known = { { "p", "", 0, 0, 1, 1 }, { "a", "", 1, 0, 1, 1 }, { "z", "", 9, 0, 1, 1 } } },
}
local FILES = { ["word_keyboards.json"] = KEYBOARDS, ["coarse_words.json"] = { languages = COARSE },
	["word_downloads.json"] = { languages = { { code = "de" }, { code = "en" }, { code = "fr" } } } }

-- No word of any language is on this computer, nor comes.
local NO_FILES = { sync = function() end, stored = function() end, expects = function() return false end, stop = function() end,
	failed = function() return false end, follow_failures = function() end }

--- Runs a case over an owner whose service records what it is told.
--- @param ports table What the driver answers: keyboard, key_text.
--- @param body function body(Owner, calls, opened)
local function with_owner(ports, body)
	local calls, opened, reading = {}, {}, {}
	--- What the reading of the statistics is told, in order.
	local function told(name)
		return function(_, ...) reading[#reading + 1] = { name, ... } end
	end
	local service = setmetatable({}, { __index = function(_, name)
		return function(_, ...) calls[#calls + 1] = { name, ... }; return {} end
	end })
	local logger = Recorder.logger()
	Recorder.with_modules({
		[OWNER] = false, [LOGGER] = logger,
		[SERVICE] = { new = function(options) opened.options = options; return service end },
	}, function()
		local Owner = require(OWNER)
		Owner.init({ shared_dir = "shared", changed = function() end,
			read = function(path) return path:match("[^/]+$") end,
			decode_json = function(name) return FILES[name] end, defer = function() end, now_ms = function() return 0 end,
			files = function() return NO_FILES end, locales = ports.locales or function() return {} end, keyboard = ports.keyboard, key_text = ports.key_text,
			statistics = function(engine)
				opened.engine = engine
				return { follow = told("follow"), check = told("check"), touched = told("touched") }
			end })
		for index = #calls, 1, -1 do calls[index] = nil end
		body(Owner, calls, opened.options, reading, opened.engine)
	end)
end

--- The keys a call to set_keys drew, or nil.
local function drawn(calls)
	local last = calls[#calls]
	return last and last[1] == "set_keys" and last[2] or nil
end

local function key_cases(helpers)
	helpers.it("weighs mistakes by the keys of the layout Ergopti types", function()
		with_owner({ keyboard = function() return "known" end, key_text = function() error("not asked") end },
			function(_, _, opened)
				helpers.assert_eq(opened.keys:touching("p", "a"), true)
				helpers.assert_eq(opened.keys:touching("a", "z"), false)
			end)
	end)

	helpers.it("weighs them by what each key of the system's own layout types", function()
		local typed = { KeyQ = "a", KeyW = "z", KeyP = "p" }
		with_owner({ keyboard = function() return nil end, key_text = function(code) return typed[code] end },
			function(Owner, calls, opened)
				helpers.assert_eq(opened.keys:touching("a", "z"), true, "an AZERTY top row")
				helpers.assert_eq(opened.keys:touching("a", "p"), false)
				helpers.assert_eq(opened.keys:beside_space("a"), true, "the space bar is a key of every layout")
				Owner.refresh_keys()
				helpers.assert_eq(calls, {}, "the same layout is not drawn again")
				typed = { KeyQ = "q", KeyW = "w", KeyP = nil }
				Owner.correct("je sius", "normal", " ")
				helpers.assert_eq(#calls, 2, "a layout changed since is read at the next end of word")
				helpers.assert_eq(calls[1][1], "set_keys")
				helpers.assert_eq(calls[1][2]:touching("q", "w"), true)
				helpers.assert_eq(calls[1][2]:touching("a", "z"), false)
				helpers.assert_eq(calls[2], { "correct", "je sius", "normal", " " })
			end)
	end)

	helpers.it("knows no neighbor on a layout of Ergopti whose keys are not listed", function()
		with_owner({ keyboard = function() return "unlisted" end, key_text = function() return "a" end },
			function(_, _, opened)
				helpers.assert_eq(opened.keys:around("a"), {}, "the letters of the system are not the ones typed")
			end)
	end)

	helpers.it("follows a switch between the system's layout and Ergopti's", function()
		local id = nil
		with_owner({ keyboard = function() return id end, key_text = function(code) return code == "KeyQ" and "q" or nil end },
			function(Owner, calls)
				id = "known"
				Owner.refresh_keys()
				helpers.assert_eq(drawn(calls):touching("p", "a"), true)
				id = nil
				Owner.refresh_keys()
				helpers.assert_eq(drawn(calls):touching("p", "a"), false)
				helpers.assert_eq(#calls, 2)
			end)
	end)
end

local function choice_cases(helpers)
	helpers.it("tells the engine the choices of the user", function()
		with_owner({ keyboard = function() return "known" end, key_text = function() end }, function(Owner, calls)
			Owner.configure({ grammar = false, words_mild = true, learn_times = 5, completion = true })
			helpers.assert_eq(calls, { { "set_grammar", false }, { "set_coarse", COARSE }, { "set_learn_times", 5 } })
			Owner.configure({ grammar = true, words_mild = false, learn_times = 2, completion = true })
			helpers.assert_eq(calls[5], { "set_coarse", {} }, "no word is hidden unless asked")
		end)
	end)

	helpers.it("reads the words of the statistics while endings are offered (statistics-words)", function()
		with_owner({ keyboard = function() return "known" end, key_text = function() end },
			function(Owner, calls, _, reading, engine)
				helpers.assert_eq(engine, Owner, "the reading counts in this engine")
				Owner.configure({ grammar = true, words_mild = false, learn_times = 2, completion = true })
				Owner.configure({ grammar = true, words_mild = false, learn_times = 2, completion = false })
				Owner.typed()
				Owner.best_ending("pe", "je pe", "normal")
				Owner.release()
				helpers.assert_eq(reading, { { "follow", true }, { "follow", false }, { "touched" }, { "check" },
					{ "follow", false } })
				for index = #calls, 1, -1 do calls[index] = nil end
				Owner.counted_days({ "2026-12-02" })
				Owner.count_day("2026-12-02", { { "alpha", 3 } })
				Owner.forget_counted()
				helpers.assert_eq(calls, { { "counted_days", { "2026-12-02" } },
					{ "count_day", "2026-12-02", { { "alpha", 3 } } }, { "forget_counted" } })
			end)
	end)

	helpers.it("refuses to start without what a key types", function()
		local ok = pcall(with_owner, { keyboard = function() return nil end }, function() end)
		helpers.assert_eq(ok, false)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("word engine owner", function()
		key_cases(helpers)
		choice_cases(helpers)
	end)
end
