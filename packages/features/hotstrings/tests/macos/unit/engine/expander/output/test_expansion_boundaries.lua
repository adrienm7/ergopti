--- tests/unit/hotstrings/engine/expander/output/test_expansion_boundaries.lua

--- ==============================================================================
--- MODULE: Expansion Boundaries
--- DESCRIPTION:
--- Which entry may hold another back, what a switched-off group, an ignored
--- window or an expired delay change, and what the dictionary layer types.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")

local STAR = World.STAR

helpers.describe("expansion boundaries", function()
	helpers.it("never fires an entry whose group is switched off", function()
		World.with(nil, function(w)
			w.add("ab", "xyz", { auto_expand = true, group = "off" })
			w.state.groups.off = { enabled = false }
			helpers.assert_eq(w.type("ab"), false)
			helpers.assert_eq(#w.typed, 0)
		end)
	end)

	helpers.it("lets only a higher priority final end-character entry hold an immediate one", function()
		for priority, fires in pairs({ [1] = true, [2] = false }) do
			World.with(nil, function(w)
				w.add("ab", "now", { auto_expand = true, priority = 1 })
				w.add("ab", "later", { final_result = true, priority = priority })
				helpers.assert_eq(w.type("ab"), fires, "priority " .. priority)
			end)
		end
	end)

	helpers.it("records the bundled entry that fired", function()
		World.with(nil, function(w)
			w.add("ab", "xyz", { auto_expand = true })
			w.state.mappings[1].source_trigger = "ab"
			w.type("ab")
			helpers.assert_eq(w.noted, "ab")
		end)
	end)

	helpers.it("takes a trigger ending in a no-break space as punctuation spacing", function()
		World.with(nil, function(w)
			w.add("x\u{00A0}", "yes", {})
			w.state.buffer = "x\u{00A0}:"
			helpers.assert_eq(w.expander.try_terminator_expand(w.state.mappings[1], ":", 1, false), false)
		end)
	end)

	helpers.it("keeps no Backspace record for an ignored window or an emptied text", function()
		World.with(nil, function(w)
			w.state.backspace_restore_enabled = true
			w.add("ab", "xyz", { auto_expand = true })
			helpers.assert_eq(w.type("ab", true), true)
			helpers.assert_nil(w.state.undoable)
			w.state.buffer = "kept x"
			helpers.assert_eq(w.expander.apply_typography({ erase = "x", insert = "", undoable = true }, "x"), true)
			helpers.assert_nil(w.state.undoable)
		end)
	end)

end)

helpers.describe("expansion boundaries, part 2", function()
	helpers.it("hides the preview for any try_expand flag but true", function()
		World.with(nil, function(w)
			w.add("ab", "xyz", { auto_expand = true })
			w.state.buffer = "a"
			helpers.assert_eq(w.expander.try_expand("b", "yes"), true)
			helpers.assert_eq(w.hidden, 1)
		end)
	end)

	helpers.it("says a winner refused by its delay expired", function()
		World.with(nil, function(w)
			w.add("ab", "xyz", { auto_expand = true })
			w.state.buffer = "ab"
			local fired, reason = w.expander.expand_typed("b", 1, false, function() return false end)
			helpers.assert_eq(fired, false)
			helpers.assert_eq(reason, "expired")
		end)
	end)

	helpers.it("asks the delay of a chained step with the key's multiplier", function()
		World.with(nil, function(w)
			w.add("ab", "cd", { auto_expand = true })
			w.add("xcd", "done", { auto_expand = true })
			w.state.cascade_complex_mult = 3
			local asked = {}
			w.state.mapping_delay_remaining = function(m, _, mult) asked[m.trigger] = mult return true end
			w.state.buffer = "xa"
			w.type("b")
			helpers.assert_eq(asked.xcd, 3)
		end)
	end)

	helpers.it("keeps the untouched start of a chain exactly", function()
		World.with(nil, function(w)
			w.add("btw", "by the way", { auto_expand = true })
			w.add("way", "road", { auto_expand = true })
			w.state.buffer = "so, bt"
			helpers.assert_eq(w.type("w"), true)
			helpers.assert_eq(w.state.buffer, "so, by the road")
			helpers.assert_eq(w.typed[#w.typed], "by the road")
			helpers.assert_eq(w.erased[#w.erased], 2)
		end)
	end)

	helpers.it("takes the word start of the covered letters for the magic key", function()
		World.with(nil, function(w)
			w.add("ab" .. STAR, "xyz", { auto_expand = true, is_word = true })
			w.state.longer_over = { after = "Q", text = "ab", covered = 1, boundary = true, stable = 0, shown = "Q",
				screen = "Q", mapping = w.state.mappings[1] }
			w.state.start_is_word_boundary = false
			local resolution = w.expander.resolve_magic_action("Q")
			helpers.assert_eq(resolution.over, w.state.longer_over)
			helpers.assert_eq(w.state.start_is_word_boundary, false)
		end)
	end)
end)

helpers.describe("dictionary layer output", function()
	local CORRECTION = { word = "teh", output = "the", erase = 3, section = "autocorrect" }

	helpers.it("erases the word only, the held end character not being on screen", function()
		World.with(nil, function(w)
			w.state.buffer, w.state.llm_context_text = "a teh ", "a teh "
			local tails = {}
			package.loaded["ai.engine.api.context"].replace_tail = function(_, count, text)
				tails[#tails + 1] = count .. text
			end
			helpers.assert_eq(w.expander.try_dictionary_correction(CORRECTION, " ", 1), true)
			helpers.assert_eq(w.erased[1], 3)
			helpers.assert_eq(w.state.buffer, "a the ")
			helpers.assert_eq(tails, { "4the " })
		end)
	end)

	helpers.it("types an accepted completion only over the text it was shown for", function()
		World.with(nil, function(w)
			w.state.buffer = "eve"
			helpers.assert_eq(w.expander.apply_dictionary_completion({ suffix = "nt" }, "ev"), false)
			helpers.assert_eq(#w.typed, 0)
			helpers.assert_eq(w.expander.apply_dictionary_completion({ suffix = "nt" }, "eve"), true)
			helpers.assert_eq(w.typed, { "nt" })
			helpers.assert_eq(w.state.buffer, "event")
		end)
	end)
end)
