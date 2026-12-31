--- tests/unit/hotstrings/engine/common/palette/test_word_at_caret.lua

--- The word a new hotstring starts with: the one at the caret, or the text
--- selected when the editor's shortcut is pressed.
local helpers = require("tests.helpers")
local Caret = require("hotstrings.engine.catalogue.caret_word")
local Selected = require("hotstrings.engine.catalogue.selected_text")

local function find(before, after, cut_before, cut_after)
	return Caret.find({ before = before, after = after, cut_before = cut_before, cut_after = cut_after })
end

helpers.describe("common word at the caret", function()
	helpers.it("takes the word the caret is inside or touches", function()
		helpers.assert_eq(find("un mo", "t ici"), "mot")
		helpers.assert_eq(find("un mot", " ici"), "mot")
		helpers.assert_eq(find("un ", "mot ici"), "mot")
		helpers.assert_eq(find("a_1", ""), "a_1")
		helpers.assert_nil(find("a . ", " b"))
		helpers.assert_nil(find("", ""))
		helpers.assert_eq(find("x\239\191\188ab", ""), "ab")
	end)

	helpers.it("keeps a joiner between two letters and drops it at an edge", function()
		for _, joiner in ipairs({ "'", "\226\128\153", "-", "\226\128\144", "\226\128\145", "\194\183" }) do
			helpers.assert_eq(find("a" .. joiner, "b"), "a" .. joiner .. "b", joiner)
			helpers.assert_eq(find(joiner .. "a", joiner), "a", joiner)
		end
		helpers.assert_eq(find("a--b", ""), "b")
	end)

	helpers.it("refuses a word cut by the end of what was read", function()
		helpers.assert_nil(find("ab", " c", true, false))
		helpers.assert_nil(find("c ", "ab", false, true))
		helpers.assert_eq(find("c ab", " d", true, true), "ab")
	end)

	helpers.it("finds the last word with what surrounds it", function()
		helpers.assert_eq({ Caret.last("un été. ", false) }, { "été", "un ", ". ", 3 })
		helpers.assert_eq({ Caret.last("abc", false) }, { "abc", "", "", 3 })
		helpers.assert_nil(Caret.last(" . ", false))
		helpers.assert_nil(Caret.last("abc ", true))
		helpers.assert_eq(Caret.last("z abc", true), "abc")
	end)
end)

helpers.describe("common selected text of a new hotstring", function()
	local function run(state)
		local opened, toggles = {}, 0
		local result = Selected.open_from_shortcut({
			in_editor = function() return state.in_editor == true end,
			is_open = function() return state.is_open == true end,
			toggle = function() toggles = toggles + 1; return "toggled" end,
			typed_word = function() return state.typed end,
			capture = state.capture or function(done) done(state.text, state.too_long, state.source) end,
			open = function(intent) opened[#opened + 1] = intent; return "opened" end,
		})
		return result, opened, toggles
	end

	local function intent(output, source, too_long)
		return { { kind = "create", trigger = "", output = output, source = source, too_long = too_long } }
	end

	helpers.it("only closes the editor it is pressed in", function()
		local result, opened = run({ in_editor = true, capture = function() error("read") end })
		helpers.assert_eq({ result, opened }, { "toggled", {} })
	end)

	helpers.it("starts from the selection, the word or the last word typed", function()
		local result, opened = run({ text = "sel", typed = "typed" })
		helpers.assert_eq({ result, opened }, { "opened", intent("sel", "selection") })
		helpers.assert_eq(select(2, run({ text = "w", source = "word" })), intent("w", "word"))
		helpers.assert_eq(select(2, run({ typed = "typed" })), intent("typed", "typed"))
		helpers.assert_eq(select(2, run({ too_long = true, typed = "typed" })), intent("", "selection", true))
	end)

	helpers.it("opens empty, or closes an open editor, without any text", function()
		local result, opened = run({})
		helpers.assert_eq({ result, opened }, { "opened", intent("", "none") })
		result, opened = run({ is_open = true })
		helpers.assert_eq({ result, opened }, { "toggled", {} })
		helpers.assert_eq((run({ capture = function() end })), true)
	end)

	local function receiver()
		local reports, done = {}, {}
		local receive, waiting, word = Selected.receiver({ max_chars = 3,
			length = function(text) return text ~= "bad" and #text or nil end,
			report = function(outcome, how) reports[#reports + 1] = outcome .. " " .. how end,
			done = function(...) done[#done + 1] = { select("#", ...), ... } end })
		return receive, waiting, word, reports, done
	end

	helpers.it("judges the first answer only", function()
		local receive, waiting, word, reports, done = receiver()
		helpers.assert_eq(waiting(), true)
		receive("abc", "h")
		receive("x", "h")
		word({ before = "a", after = "" }, "h")
		helpers.assert_eq({ waiting(), reports, done }, { false, { "text h" }, { { 2, "abc" } } })
	end)

	helpers.it("refuses a blank, invalid or over-long text", function()
		for _, case in ipairs({ { "abcd", "too_long", true }, { "  ", "none" }, { "bad", "none" }, { 4, "none" } }) do
			local receive, _, _, reports, done = receiver()
			receive(case[1], "h")
			helpers.assert_eq({ reports[1], done[1][2], done[1][3] }, { case[2] .. " h", nil, case[3] })
		end
		local receive, _, _, reports = receiver()
		receive(nil, "h", true)
		helpers.assert_eq(reports, { "too_long h" })
	end)

	helpers.it("takes the word at the caret when nothing is selected", function()
		local _, waiting, word, reports, done = receiver()
		word({ before = "a b", after = "c" }, "h")
		word({ before = "z", after = "" }, "h")
		helpers.assert_eq({ waiting(), reports, done }, { false, { "word h" }, { { 3, "bc", nil, "word" } } })
		for _, around in ipairs({ false, { before = " ", after = "" } }) do
			local _, _, empty, silent = receiver()
			empty(around or nil, "h")
			helpers.assert_eq(silent, { "none h" })
		end
	end)
end)
