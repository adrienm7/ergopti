--- tests/unit/hotstrings/engine/expander/replacement/test_shorter_and_longer.lua

--- ==============================================================================
--- MODULE: Magic Key Over a Shorter Hotstring
--- DESCRIPTION:
--- While a shorter hotstring's text is on screen, the magic key reads the letters
--- as typed: which action it answers, when the longer one covers enough, and
--- what an unreadable catalogue leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local STAR = Ledger.STAR
local eq = helpers.assert_eq

--- "abc" typed, shown as "xyc", `covered` codepoints of it already claimed.
local function under(w, covered)
	w.state.buffer = "xyc"
	w.state.longer_over = { after = "xyc", text = "abc", covered = covered, boundary = true }
	return w.state.longer_over
end

helpers.describe("magic key over a shorter hotstring", function()
	helpers.it("answers the longer one once it covers more than the shorter", function()
		Ledger.with(function(w)
			w.add("abc" .. STAR, "long", { auto_expand = true })
			local record = under(w, 3)
			w.state.start_is_word_boundary = false
			local resolution = w.expander.resolve_magic_action("xyc")
			eq(resolution.over, record)
			eq(#resolution.attempts, 1)
			eq(resolution.winner.eff_plain, "long")
			eq(#resolution.candidates, 1)
			eq(resolution.candidates[1], resolution.winner)
			eq(w.state.start_is_word_boundary, false)
		end)
	end)

	helpers.it("shows only the longer one of two the letters complete", function()
		Ledger.with(function(w)
			w.add("abc" .. STAR, "long", { auto_expand = true })
			w.add("c" .. STAR, "short", { auto_expand = true })
			under(w, 2)
			local resolution = w.expander.resolve_magic_action("xyc")
			eq(#resolution.candidates, 1)
			eq(resolution.candidates[1].eff_plain, "long")
		end)
	end)

	helpers.it("reads the screen when the longer one covers no more", function()
		Ledger.with(function(w)
			w.add("abc" .. STAR, "long", { auto_expand = true })
			w.add("yc" .. STAR, "screen", { auto_expand = true })
			under(w, 4)
			local resolution = w.expander.resolve_magic_action("xyc")
			helpers.assert_nil(resolution.over)
			eq(resolution.winner.eff_plain, "screen")
		end)
	end)

	helpers.it("reads the screen when the letters complete nothing", function()
		Ledger.with(function(w)
			w.add("yc" .. STAR, "screen", { auto_expand = true })
			under(w, 2)
			local resolution = w.expander.resolve_magic_action("xyc")
			helpers.assert_nil(resolution.over)
			eq(resolution.winner.eff_plain, "screen")
		end)
	end)

	helpers.it("offers no winner when the longer one changes nothing", function()
		Ledger.with(function(w)
			w.add("abc" .. STAR, "abc" .. STAR, { auto_expand = true })
			under(w, 2)
			local resolution = w.expander.resolve_magic_action("xyc")
			helpers.assert_nil(resolution.winner)
			eq(#resolution.candidates, 0)
		end)
	end)

	helpers.it("passes a failure on unchanged and keeps the word start", function()
		Ledger.with(function(w)
			under(w, 2)
			w.state.start_is_word_boundary = false
			w.registry.is_terminator = function() error("catalogue unreadable", 0) end
			local ran, problem = pcall(w.expander.resolve_magic_action, "xyc")
			eq(ran, false)
			eq(problem, "catalogue unreadable")
			eq(w.state.start_is_word_boundary, false)
		end)
	end)
end)
