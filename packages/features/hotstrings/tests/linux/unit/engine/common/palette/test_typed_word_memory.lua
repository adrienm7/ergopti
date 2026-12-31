--- tests/unit/hotstrings/engine/common/palette/test_typed_word_memory.lua

--- The last word typed: what survives an emptied buffer, deletions and time.
local helpers = require("tests.helpers")
local TypedWord = require("hotstrings.engine.catalogue.typed_word")
local Timings = require("core.timing.engine.timings")

local KEEP = Timings.ms("hotstrings", "editor_typed_word_keep_ms")
local MAX = Timings.count("hotstrings", "editor_caret_context_chars")

--- A memory over a clock the test moves; `timers` holds what was armed.
local function memory()
	local clock, timers = { now = 1000 }, {}
	local value = TypedWord.new({ now_ms = function() return clock.now end,
		after = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end })
	return value, clock, timers
end

helpers.describe("common typed word: the private part", function()
	helpers.it("leaves a private expansion out of the buffer", function()
		helpers.assert_eq({ TypedWord.public_part("abc", nil, false) }, { "abc", false })
		helpers.assert_eq({ TypedWord.public_part("abc", "", false) }, { "abc", false })
		helpers.assert_eq({ TypedWord.public_part("secret next", "secret", false) }, { " next", true })
		helpers.assert_eq({ TypedWord.public_part("sec", "secret", false) }, { "", true })
		helpers.assert_eq({ TypedWord.public_part("secret", "secret", false) }, { "", true })
		helpers.assert_eq({ TypedWord.public_part("other", "secret", false) }, { "other", false })
	end)

	helpers.it("requires its clock and timer", function()
		for _, options in ipairs({ false, { after = print }, { now_ms = print } }) do
			helpers.assert_contains(helpers.assert_throws(function() TypedWord.new(options or nil) end), "function")
		end
	end)
end)

helpers.describe("common typed word: what is set aside", function()
	helpers.it("continues the word set aside right after the caret only", function()
		local value = memory()
		value:leave("un mo", false, "here", 1000)
		helpers.assert_eq(value:find("", false, nil), "mo")
		helpers.assert_eq(value:find("t", false, 1000), "mot")
		helpers.assert_eq(value:find("t", true, 1000), "mo", "a cut buffer does not continue it")
		value:leave("", false, "elsewhere", nil)
		helpers.assert_eq(value:find("t", false, 1000), "t")
		helpers.assert_eq(value:find(" ", false, 1000), "mo")
		helpers.assert_contains(helpers.assert_throws(function() value:leave("a", false, "there", 1) end), "there")
	end)

	helpers.it("doubts a word something else may have changed", function()
		for _, case in ipairs({ { "", false, "unsure", "t" }, { " . ", false, "here", "t" },
			{ "", true, "here", "t" }, { "", false, "here", "mot" } }) do
			local value = memory()
			value:leave("mo", false, "here", 1000)
			value:leave(case[1], case[2], case[3], 1000)
			helpers.assert_eq(value:find("t", false, 1000), case[4], case[1] .. case[3])
		end
		local value = memory()
		value:leave("mo", false, "elsewhere", 1000)
		value:leave("", false, "unsure", nil)
		value:backspace()
		helpers.assert_eq(value:find("", false, nil), "mo")
	end)

	helpers.it("follows a Backspace and a restored buffer", function()
		local value = memory()
		value:leave("été ", false, "here", 1000)
		value:backspace()
		value:backspace()
		helpers.assert_eq(value:find("", false, nil), "ét")
		value:backspace()
		value:backspace()
		helpers.assert_nil(value:find("", false, nil))
		value:backspace()
		value:leave("mot", false, "unsure", 1000)
		value:restored()
		helpers.assert_eq(value:find("", false, nil), "mot")
		value:backspace()
		helpers.assert_nil(value:find("", false, nil))
		value:leave("mot", false, "here", 1000)
		value:restored()
		helpers.assert_nil(value:find("", false, nil))
	end)

	helpers.it("falls back to the previous word after a word deletion", function()
		local value = memory()
		value:leave("one two", false, "here", 1000)
		value:delete_word("", false, nil)
		helpers.assert_eq(value:find("", false, nil), nil)
		value:delete_word("", false, nil)
		value:leave("one ", false, "here", 1000)
		value:delete_word("two", false, 1000)
		helpers.assert_eq(value:find("x", false, 1000), "x")
		helpers.assert_eq(value:find("", false, nil), "one")
		local apart = memory()
		apart:leave("kept", false, "elsewhere", 1000)
		apart:delete_word("", false, nil)
		helpers.assert_eq(apart:find("", false, nil), "kept")
		apart:delete_word("ab cd", false, 1000)
		helpers.assert_eq(apart:find("", false, nil), "ab")
		local unsure = memory()
		unsure:leave("kept", false, "unsure", 1000)
		unsure:delete_word("", false, nil)
		helpers.assert_nil(unsure:find("", false, nil))
	end)

	helpers.it("proposes no word longer than the caret limit", function()
		local value = memory()
		local longest = string.rep("a", MAX)
		helpers.assert_eq(value:find(longest, false, 1000), longest)
		helpers.assert_nil(value:find(longest .. "a", false, 1000))
	end)
end)

helpers.describe("common typed word: time", function()
	helpers.it("forgets a word once its time is over", function()
		local value, clock = memory()
		value:leave("mot", false, "here", 1000)
		clock.now = 1000 + KEEP - 1
		helpers.assert_eq(value:find("", false, nil), "mot")
		clock.now = 1000 + KEEP
		helpers.assert_nil(value:find("", false, nil))
		helpers.assert_nil(value:find("abc", false, 1000))
	end)

	helpers.it("arms one timer and re-arms it for a newer word", function()
		local value, clock, timers = memory()
		value:leave("one", false, "here", 1000)
		value:leave(" two", false, "here", 1500)
		helpers.assert_eq({ #timers, timers[1].delay }, { 1, KEEP })
		clock.now = 1000 + KEEP
		timers[1].fn()
		helpers.assert_eq({ #timers, timers[2].delay }, { 2, 500 })
		helpers.assert_eq(value:find("", false, nil), "two")
		clock.now = 1500 + KEEP
		timers[2].fn()
		helpers.assert_eq(#timers, 2)
		clock.now = 2000
		helpers.assert_nil(value:find("", false, nil), "the timer erased the word")
		value:leave("late", false, "here", 1900)
		helpers.assert_eq(#timers, 3)
	end)

	helpers.it("forgets everything typed before a secret or a lock", function()
		local value, clock, timers = memory()
		value:leave("mot", false, "here", 1000)
		value:forget()
		helpers.assert_nil(value:find("", false, nil))
		helpers.assert_nil(value:find("old", false, 1000))
		timers[1].fn()
		clock.now = 1001
		helpers.assert_eq(value:find("new", false, 1001), "new")
	end)
end)
