--- tests/unit/ai/engine/prediction/test_parser_alignment_mutation.lua

--- ==============================================================================
--- MODULE: Prediction Parser Alignment Edges
--- DESCRIPTION:
--- Pins the operations the word alignment returns where the correction cannot
--- start on any typed token, where it leaves out a part of the text, and what the
--- thinking filter keeps once a block opens.
--- ==============================================================================

local helpers = require("tests.helpers")

local Report = require("tests.support.ai.engine.parser_report")

local Diff = require("ai.engine.api.parser_diff")
local Parser = require("ai.engine.api.parser_core")

--- @return number deletes Characters the reply erases.
--- @return string|nil shift The alignment shift the parser logged.
local function shift_of(typed, block)
	local recorder = helpers.make_logger_stub()
	local shift
	recorder.debug = function(_, format, ...)
		if format:find("alignment shift", 1, true) then shift = format:format(...) end
	end
	local cached = package.loaded["ai.engine.api.parser_core"]
	local parser = helpers.load_module_with_dependency("ai.engine.api.parser_core", "core.logger.engine.shim", recorder)
	package.loaded["ai.engine.api.parser_core"] = cached
	return parser.process_prediction(typed, typed, block, nil).deletes, shift
end

--- Aligns a text with its correction and spells the answer on one line.
--- @return string report
local function aligned(text, correction, tail, is_rewrite, work)
	local ops, kept, ambiguous = Diff.token_diff_ops(text, correction, { remaining = work or 1e9 }, tail or "",
		is_rewrite == true)
	if not ops then return "refused" end
	local spelled = {}
	for index, op in ipairs(ops) do
		spelled[index] = op.type .. "(" .. tostring(op.t1) .. ">" .. tostring(op.t2) .. ")"
	end
	return ("%s kept[%s] ambiguous=%s"):format(table.concat(spelled, " "), table.concat(kept or {}, "|"),
		tostring(ambiguous))
end

helpers.describe("word alignment edges", function()
	helpers.it("erases the typed words no correction can start on", function()
		helpers.assert_eq(aligned("ba a.  chats", "é 1"),
			"del(a>nil) sub(.>é) sub(  > ) ins(nil>1) del(chats>nil) kept[ba| ] ambiguous=true")
	end)

	helpers.it("erases a word before the blanks it pairs", function()
		helpers.assert_eq(aligned("a ", "  ’"), "del(a>nil) sub( >  ) ins(nil>’) kept[] ambiguous=false")
	end)

	helpers.it("calls a start on a blank ambiguous when it leaves a word out", function()
		helpers.assert_eq(aligned("chat\194\160b", " ", "", false, 41), "sub(\194\160> ) del(b>nil) kept[chat] ambiguous=true")
	end)

	helpers.it("calls a correction ambiguous when it only leaves out a leading blank", function()
		helpers.assert_eq(aligned(" x  -", "chat ba a"),
			"ins(nil>chat) ins(nil> ) ins(nil>ba) del(x>nil) sub(  > ) ins(nil>a) del(->nil) kept[ ] ambiguous=true")
	end)

	helpers.it("does not anchor a correction on a word unrelated to the typed one", function()
		-- Words long enough for one substitution to cost less than erasing and typing
		local typed, corrected = ("x"):rep(600), ("y"):rep(600)
		local ops, kept, ambiguous = Diff.token_diff_ops("ab " .. typed, corrected, { remaining = 1e9 }, "", false)
		helpers.assert_eq(#ops, 1)
		helpers.assert_eq(ops[1].type, "sub")
		helpers.assert_eq(kept, { "ab", " " })
		helpers.assert_eq(ambiguous, true)
	end)

	helpers.it("refuses a text or a correction that is not UTF-8", function()
		helpers.assert_eq(aligned("a", "\255"), "refused")
		helpers.assert_eq(aligned("\255", "a"), "refused")
	end)
end)

helpers.describe("thinking filter memory", function()
	helpers.it("forgets what it emitted once a block opens", function()
		local filter = Parser.new_thinking_filter()
		helpers.assert_eq(filter:feed("a</think>b<think>hidden</think>c"), "a</think>bc")
		helpers.assert_eq(filter:flush(), "")
	end)
end)

helpers.describe("alignment shift log", function()
	helpers.it("says nothing when the continuation erases nothing", function()
		local deletes, shift = shift_of("go", Report.reply("go", "now"))
		helpers.assert_eq(deletes, 0)
		helpers.assert_eq(shift, nil)
	end)

	helpers.it("reports a single erased character", function()
		local deletes, shift = shift_of("gos", Report.reply("go", "now"))
		helpers.assert_eq(deletes, 1)
		helpers.assert_eq(shift, "Minor alignment shift (1 del, 4 append) — allowed.")
	end)
end)
