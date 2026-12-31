--- tests/unit/ai/engine/prediction/test_parser_work_limits_mutation.lua

--- ==============================================================================
--- MODULE: The Work One Prediction May Cost
--- DESCRIPTION:
--- The parser runs on the event loop, so a reply may cost only a bounded amount of
--- work: a byte limit and a grid limit, then one budget spent by every comparison of
--- the alignment. Each case sits on the last accepted size or on the first refused
--- one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local reply = Report.reply
local Parser, outcome = Report.new()





-- =================================
-- =================================
-- ======= 1/ Size Of A Text =======
-- =================================
-- =================================

helpers.describe("parser limits: bytes of one text", function()
	local FULL_SIZE = ("b"):rep(4096)

	helpers.it("accepts 4096 bytes of next words and refuses one more", function()
		local result = Parser.process_prediction("a", "a", reply("a", FULL_SIZE))
		helpers.assert_eq(result.to_type, " " .. FULL_SIZE)
		helpers.assert_eq(outcome("a", reply("a", FULL_SIZE .. "b")),
			"refused | warning: Prediction refused: model text exceeds the shared parser resource limits.")
	end)

	helpers.it("accepts 4096 bytes of correction and refuses one more", function()
		local result = Parser.process_prediction("", "", reply(FULL_SIZE, "a"))
		helpers.assert_eq(result.to_type, FULL_SIZE .. " a")
		helpers.assert_eq(outcome("", reply(FULL_SIZE .. "b", "a")),
			"refused | warning: Prediction refused: model text exceeds the shared parser resource limits.")
	end)

	helpers.it("answers after a text of any size, tagged or not", function()
		for _, size in ipairs({ 2047, 2048, 20000 }) do
			local typed = ("b "):rep(size) .. "je"
			helpers.assert_eq(outcome(typed, reply("je", "fin")), "delete 0, type [ fin], new [ fin], corrected=false, regular=false, rewrite=false, chunks {}")
			helpers.assert_eq(Parser.process_prediction(typed, "je", "je fin").to_type, " fin")
		end
	end)

	-- The end that is kept starts on a whole letter: a cut one would be no UTF-8, and
	-- the alignment refuses that.
	helpers.it("keeps whole letters at the end of a long text", function()
		for _, letter in ipairs({ "é", "漢", "😀" }) do
			for shift = 0, 3 do
				local typed = letter:rep(4096) .. ("b"):rep(shift) .. " je vai"
				local result = Parser.process_prediction(typed, "je vai", reply("je vais", "là"))
				helpers.assert_eq(result.to_type, "s là", letter .. " " .. shift)
			end
		end
	end)

	helpers.it("compares a long rewritten span whole, or not at all", function()
		local span = ("b "):rep(2100) .. "x"
		helpers.assert_eq(Parser.process_prediction(span, span, "REWRITE: b"), nil)
		helpers.assert_eq(outcome(span, "REWRITE: b", nil, span), "refused | warning: Prediction refused: correction exceeds the shared diff resource limits.")
	end)

	helpers.it("accepts 4096 bytes of untagged reply and refuses one more", function()
		local result = Parser.process_prediction("", "", FULL_SIZE)
		helpers.assert_eq(result.to_type, FULL_SIZE)
		helpers.assert_eq(outcome("", FULL_SIZE .. "b"),
			"refused | warning: Prediction refused: raw text exceeds the shared parser resource limits.")
	end)

	helpers.it("measures the next words again once the typography has lengthened them", function()
		helpers.assert_eq(outcome("a", reply("a", ("b"):rep(4092) .. " : c")), "refused | warning: Prediction refused: correction exceeds the shared diff resource limits.")
		local result = Parser.process_prediction("a", "a", reply("a", ("b"):rep(4091) .. " : c"))
		helpers.assert_eq(result.to_type, " " .. ("b"):rep(4091) .. Report.NBSP .. ": c")
	end)
end)

helpers.describe("parser limits: cells of one comparison", function()
	helpers.it("accepts a grid of 512 by 512 and refuses 512 by 513", function()
		local word = ("a"):rep(511)
		helpers.assert_eq(outcome(word, reply(word, "fin")), "delete 0, type [ fin], new [ fin], corrected=false, regular=false, rewrite=false, chunks {}")
		helpers.assert_eq(outcome(word, reply(word .. "a", "fin")), "refused | warning: Prediction refused: correction exceeds the shared diff resource limits.")
	end)

	helpers.it("measures the correction again with the spaces copied from the text", function()
		helpers.assert_eq(outcome("a" .. (" "):rep(510), reply("a", "fin")), "delete 0, type [fin], new [fin], corrected=false, regular=false, rewrite=false, chunks {}")
		helpers.assert_eq(outcome("a" .. (" "):rep(511), reply("a", "fin")), "refused | warning: Prediction refused: normalized correction exceeds the shared diff resource limits.")
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Alignment Work =======
-- =================================
-- =================================

helpers.describe("parser limits: alignment work", function()
	helpers.it("accepts 65536 token pairs and refuses 66049", function()
		local marks = ("!"):rep(256)
		helpers.assert_eq(outcome(marks, reply(marks, "fin")), "delete 0, type [ fin], new [ fin], corrected=false, regular=false, rewrite=false, chunks {}")
		helpers.assert_eq(outcome(marks .. "!", reply(marks .. "!", "fin")), "refused | error: Prediction parser refused invalid UTF-8 or excessive work during token alignment.")
	end)

	-- One word against another costs the product of their differing middles three
	-- times (the stale guard, the alignment and its walk back), both lengths
	-- twice and one token pair.
	helpers.it("accepts a correction that costs exactly the budget", function()
		local result = Parser.process_prediction(("a"):rep(273) .. ("x"):rep(129), "",
			reply(("a"):rep(273) .. ("y"):rep(165), "fin"))
		helpers.assert_eq(result.deletes, 129)
		helpers.assert_eq(result.to_type, ("y"):rep(165) .. " fin")
	end)

	helpers.it("refuses a correction that costs one more than the budget", function()
		helpers.assert_eq(outcome(("a"):rep(251) .. ("x"):rep(146), reply(("a"):rep(251) .. ("y"):rep(146), "fin")), "refused | error: Prediction parser refused invalid UTF-8 or excessive work during token alignment.")
	end)

	-- Here the last expense is the reading of both words, not their product.
	helpers.it("accepts a longer word whose reading spends the last unit", function()
		local start = "b" .. ("!"):rep(69) .. ("a"):rep(396)
		local result = Parser.process_prediction(start, "", reply(start .. ("y"):rep(31), "fin"))
		helpers.assert_eq(result.deletes, 0)
		helpers.assert_eq(result.to_type, ("y"):rep(31) .. " fin")
	end)

	helpers.it("refuses a longer word whose reading goes one unit over", function()
		local start = ("!"):rep(111) .. ("a"):rep(233)
		helpers.assert_eq(outcome(start, reply(start .. "y", "fin")), "refused | error: Prediction parser refused invalid UTF-8 or excessive work during token alignment.")
	end)

	helpers.it("refuses when the last pair of the table goes over", function()
		local typed = ("!"):rep(151) .. ("a"):rep(135) .. "?"
		helpers.assert_eq(outcome(typed, reply(typed, "fin")), "refused | error: Prediction parser refused invalid UTF-8 or excessive work during token alignment.")
	end)

	helpers.it("spends nothing on the letters two long words share at their end", function()
		local ending = ("a"):rep(400)
		local result = Parser.process_prediction("x" .. ending, "", reply("y" .. ending, "fin"))
		helpers.assert_eq(result.deletes, 401)
		helpers.assert_eq(result.to_type, "y" .. ending .. " fin")
	end)

	helpers.it("tells a stale text from one too long to compare", function()
		local typed = ("x"):rep(256)
		helpers.assert_eq(outcome(typed, reply(("y"):rep(256), "fin")), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding.")
		helpers.assert_eq(outcome(typed, reply(("y"):rep(257), "fin")), "refused | warning: Prediction refused: correction exceeds alignment work budget.")
	end)
end)

helpers.describe("parser limits: aligned window", function()
	helpers.it("compares thirty characters more than the correction", function()
		local typed = ("!"):rep(1000)
		helpers.assert_eq(outcome(typed, reply(("!"):rep(241), "fin")), "delete 0, type [ fin], new [ fin], corrected=false, regular=false, rewrite=false, chunks {}")
		helpers.assert_eq(outcome(typed, reply(("!"):rep(242), "fin")), "refused | error: Prediction parser refused invalid UTF-8 or excessive work during token alignment.")
	end)

	-- The word before the correction is shown as its anchor, unless the window
	-- starts inside it.
	helpers.it("reads sixty characters for a short correction", function()
		helpers.assert_eq(outcome("ab " .. ("z"):rep(54) .. " xhat", reply("chat", "dort")), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz |insert:c|equal:hat}")
		helpers.assert_eq(outcome("ab " .. ("z"):rep(55) .. " xhat", reply("chat", "dort")), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal: |insert:c|equal:hat}")
	end)

	helpers.it("drops the last letter of a word the window cuts", function()
		helpers.assert_eq(outcome("abz" .. (" "):rep(55) .. "xhat", reply("chat", "dort")), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:                                                       |insert:c|equal:hat}")
	end)

	helpers.it("reads thirty characters before a longer correction", function()
		local ending = "hat noir et blanc dort sur le lit de Paul"
		helpers.assert_eq(outcome("ab " .. ("z"):rep(28) .. " x" .. ending, reply("c" .. ending, "fin")), "delete 42, type [chat noir et blanc dort sur le lit de Paul fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {equal:zzzzzzzzzzzzzzzzzzzzzzzzzzzz |insert:c|equal:hat noir et blanc dort sur le lit de Paul}")
		helpers.assert_eq(outcome("ab " .. ("z"):rep(29) .. " x" .. ending, reply("c" .. ending, "fin")), "delete 42, type [chat noir et blanc dort sur le lit de Paul fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {equal: |insert:c|equal:hat noir et blanc dort sur le lit de Paul}")
	end)
end)

