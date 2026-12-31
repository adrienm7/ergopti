--- tests/unit/hotstrings/engine/expander/replacement/test_waiting_and_magic.lua

--- ==============================================================================
--- MODULE: Waiting Entries, Letters Under a Screen and the Magic Key
--- DESCRIPTION:
--- A key or template entry that waited for a longer one, letters read under a
--- shorter hotstring's text, and what the magic key answers in each case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count, STAR = Ledger.count, Ledger.STAR
local eq = helpers.assert_eq
local AUTO = { auto_expand = true }

--- A world holding `entries` ({ trigger, output, flags }); `w.played` collects the
--- tokens of key outputs as one string.
local function holding(entries, body)
	Ledger.with(function(w)
		local Utils = require("hotstrings.engine.expander.utils")
		w.played = ""
		Utils.emit_tokens = function(tokens)
			for _, token in ipairs(tokens) do w.played = w.played .. "[" .. tostring(token.value) .. "]" end
			return 1, "", "", 0
		end
		Ledger.add_all(w, entries)
		body(w)
	end)
end

helpers.describe("key output that waited", function()
	helpers.it("types the keys that ruled the longer one out after it, braces included", function()
		for _, typed in ipairs({ "d", "{", "}" }) do
			holding({ { "ab", "x{Left}", AUTO }, { "abc", "long", AUTO } }, function(w)
				eq(w.type("ab"), false)
				eq(w.type(typed), true)
				eq(w.played, "[x][left][" .. typed .. "]", typed)
			end)
		end
	end)

	helpers.it("types braces typed while it waited as braces", function()
		holding({ { "ab", "x{Left}", AUTO }, { "ab{up}z", "long", AUTO } }, function(w)
			w.type("ab{up}")
			eq(w.type("q"), true)
			eq(w.played, "[x][left][{up}q]")
		end)
	end)

	helpers.it("fires inside a word", function()
		holding({ { "ab", "x{Left}", AUTO }, { "abc", "long", AUTO } }, function(w)
			eq(w.type("zab"), false)
			eq(w.type("d"), true)
		end)
	end)

	helpers.it("keeps waiting while the longer one is still possible", function()
		holding({ { "ab", "x{Left}", AUTO }, { "abcd", "long", AUTO } }, function(w)
			w.type("ab")
			w.state.buffer = "abc"
			local fired, reason = w.expander.expand_typed("c", 1, false)
			eq(fired, false)
			eq(reason, "waiting")
		end)
	end)
end)

helpers.describe("colon after a waiting entry", function()
	helpers.it("takes only an entry covering it, the space before the colon included", function()
		for _, space in ipairs({ "\u{202F}", "\u{00A0}" }) do
			for trigger, fires in pairs({ abc = true, bc = false }) do
				holding({ { "ab", "x{Left}", AUTO }, { "abc" .. space .. "z", "long", AUTO }, { trigger, "Z" } }, function(w)
					w.type("abc" .. space)
					w.type(":")
					eq(w.typed[#w.typed] == "Z", fires, trigger)
				end)
			end
		end
	end)
end)

helpers.describe("letters read under a shorter text", function()
	helpers.it("types a protected word back as it was typed", function()
		holding({ { "ab", "XY", AUTO }, { "abc", "abc", AUTO } }, function(w)
			w.type("ab")
			eq(w.type("c"), true)
			eq(w.typed[#w.typed], "abc")
			eq(w.asked.erase[#w.asked.erase][1], 2)
			eq(w.state.buffer, "abc")
			helpers.assert_nil(w.state.longer_over)
			local told = w.asked.notify[#w.asked.notify]
			eq(told[2], "hotstring")
			eq(told[6], false)
		end)
	end)

	helpers.it("passes a failure on unchanged and leaves the screen's text", function()
		holding({ { "ab", "XY", AUTO }, { "abc", "long", AUTO } }, function(w)
			w.type("ab")
			local filter = require("hotstrings.engine.expander.language_filter")
			local failed = false
			filter.silences = function()
				if failed then return false end
				failed = true
				error("filter unreadable", 0)
			end
			w.state.start_is_word_boundary = false
			w.state.buffer = "XYc"
			local ran, problem = pcall(w.expander.expand_typed, "c", 1, false)
			eq(ran, false)
			eq(problem, "filter unreadable")
			eq(w.state.buffer, "XYc")
			eq(w.state.start_is_word_boundary, false)
		end)
	end)

	helpers.it("are forgotten once no longer hotstring can follow", function()
		holding({ { "ab", "XY", AUTO }, { "abc", "long", AUTO } }, function(w)
			w.type("ab")
			w.type("z")
			helpers.assert_nil(w.state.longer_over)
		end)
	end)

	helpers.it("need the whole shorter hotstring covered by the longer end one", function()
		holding({ { "abc", "X", AUTO }, { "abcd ef", "never", AUTO }, { "bcd", "Z" } }, function(w)
			w.type("abc")
			w.type("d")
			eq(w.type(" "), false)
		end)
	end)

	helpers.it("rank the longer immediate entry over an end one", function()
		holding({ { "a", "X", AUTO }, { "ab,", "auto", AUTO }, { "ab", "end" } }, function(w)
			w.type("a")
			eq(w.type("b,"), true)
			eq(w.typed[#w.typed], "auto")
		end)
	end)
end)

--- Presses the magic key over `buffer`.
local function magic(w, buffer)
	w.state.buffer = buffer .. STAR
	return w.expander.expand_magic(STAR, 1)
end

helpers.describe("what the magic key answers", function()
	helpers.it("fires an end-character entry whose text is already on screen once", function()
		holding({ { "ab", "xyz" } }, function(w)
			local fired, masked = magic(w, "ab")
			eq(fired, true)
			eq(masked, false)
			eq(w.asked.erase[1][1], 2)
			eq(count(w, "hide"), 1)
		end)
	end)

	helpers.it("says a mask won", function()
		holding({ { "ab" .. STAR, "ab" .. STAR, AUTO } }, function(w)
			local fired, masked = magic(w, "ab")
			eq(fired, false)
			eq(masked, true)
		end)
	end)

	helpers.it("says nothing won when the output is refused", function()
		holding({ { "ab" .. STAR, "xyz", AUTO } }, function(w)
			w.fail.seal = true
			local fired, masked = magic(w, "ab")
			eq(fired, false)
			eq(masked, false)
		end)
	end)

	helpers.it("says an entry waits for a longer one", function()
		holding({ { "ab" .. STAR, "x{Left}", AUTO }, { "ab" .. STAR .. "c", "long", AUTO } }, function(w)
			local fired, masked = magic(w, "ab")
			eq(fired, false)
			eq(masked, true)
		end)
	end)

	helpers.it("fires the waiting entry rather than a shorter one of the key", function()
		holding({ { "abc", "x{Left}", AUTO }, { "abcd", "long", AUTO }, { "c" .. STAR, "no", AUTO } }, function(w)
			eq(w.type("abc"), false)
			local fired = magic(w, "abc")
			eq(fired, true)
			helpers.assert_contains(w.played, "[x][left]")
			eq(w.asked.erase[#w.asked.erase][1], 3)
		end)
	end)

	helpers.it("answers nothing before the engine is ready", function()
		Ledger.with(function(w)
			package.loaded["hotstrings.engine.expander.expander"] = nil
			local bare = require("hotstrings.engine.expander.expander")
			local fired, masked = bare.expand_magic(STAR, 1)
			eq(fired, false)
			eq(masked, false)
			helpers.assert_contains(w.errors[1], "'expand_magic' called before")
			eq(bare.expand_typed("a", 1, false), false)
			helpers.assert_contains(w.errors[2], "'expand_typed' called before")
		end)
	end)
end)

helpers.describe("magic key with letters under the screen", function()
	helpers.it("answers that the longer one fired", function()
		holding({ { "ab", "XY", AUTO }, { "abc" .. STAR, "long", AUTO } }, function(w)
			w.type("abc")
			local fired, masked = magic(w, w.state.buffer)
			eq(fired, true)
			eq(masked, false)
			eq(w.typed[#w.typed], "long")
		end)
	end)

	helpers.it("does not retry on the screen a longer one that was refused", function()
		holding({ { "ab", "xab", AUTO }, { "abc" .. STAR, "long", AUTO } }, function(w)
			w.type("abc")
			Ledger.refuse_first_seal(w)
			eq((magic(w, "xabc")), false)
		end)
	end)

	helpers.it("still fires what the screen reads, and forgets the letters", function()
		holding({ { "a", "X", AUTO }, { "abcd", "never", AUTO }, { "Xb" .. STAR, "screen", AUTO } }, function(w)
			w.type("ab")
			local fired = magic(w, "Xb")
			eq(fired, true)
			eq(w.typed[#w.typed], "Screen")
		end)
		holding({ { "a", "X", AUTO }, { "abcd", "never", AUTO } }, function(w)
			w.type("ab")
			eq((magic(w, "Xb")), false)
			helpers.assert_nil(w.state.longer_over)
		end)
	end)
end)
