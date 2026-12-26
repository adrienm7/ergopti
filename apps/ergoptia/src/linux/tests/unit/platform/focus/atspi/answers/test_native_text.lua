--- tests/unit/platform/focus/atspi/answers/test_native_text.lua

--- ==============================================================================
--- MODULE: Native Selection and Caret Text Tests
--- DESCRIPTION:
--- The text of a native field is read only for an explicit action, from an
--- exact range that must still be the same once the text was copied. Everything
--- the library hands out is freed, whatever fails in between.
--- ==============================================================================

local helpers = require("tests.helpers")
local Library = require("tests.support.platform.atspi_answers_library")

local UNAVAILABLE = "selection_unavailable"
-- The largest text one capture may carry (the shared process limit).
local LARGEST = require("ai.engine.policy.process_limits").defaults().max_output_bytes

--- Reads something of a field.
--- @param text table|nil { content, caret, selections } of the field.
--- @param read function Receives the reader, the field and the stand-in.
--- @return table answers Everything the read returned.
local function reading(text, read)
	local answers
	Library.with_field({ text = text }, function(reader, field, native) answers = { read(reader, field, native) } end)
	return answers
end

--- Reads the selection of "The quick fox" after some preparation.
local function selection(text, prepare, span)
	text.content = text.content or "The quick fox"
	return reading(text, function(reader, field, native)
		if prepare then prepare(native, field.text) end
		return reader.selection(field, span)
	end)
end

helpers.describe("native selected text", function()
	helpers.it("reads the one selected range", function()
		helpers.assert_eq(selection({ selections = { { 4, 9 } } }), { { first = 4, last = 9, text = "quick" } })
		helpers.assert_eq(selection({ selections = { { 0, 1 } } }), { { first = 0, last = 1, text = "T" } })
	end)

	helpers.it("says that nothing is selected, or that it is too long", function()
		helpers.assert_eq(selection({}), { nil, "no_selection" })
		local long = ("x"):rep(LARGEST + 2)
		helpers.assert_eq(#selection({ content = long, selections = { { 1, LARGEST + 1 } } })[1].text, LARGEST)
		helpers.assert_eq(selection({ content = long, selections = { { 1, LARGEST + 2 } } }), { nil, "too_long" })
	end)

	helpers.it("answers nothing for a range it cannot trust", function()
		helpers.assert_eq(reading(nil, function(reader, field) return reader.selection(field) end), { nil, UNAVAILABLE }, "no text interface")
		for _, ranges in ipairs({ { { 0, 3 }, { 4, 9 } }, { { -1, 3 } }, { { 4, 4 } }, { { 9, 4 } }, { { 40, 50 } } }) do
			helpers.assert_eq(selection({ selections = ranges }), { nil, UNAVAILABLE }, helpers.inspect(ranges))
		end
	end)

	helpers.it("answers nothing when a call fails", function()
		for _, case in ipairs({ { "atspi_text_get_n_selections", { keep = true } }, { "atspi_text_get_selection", { keep = true } },
			{ "atspi_text_get_selection", {} }, { "atspi_text_get_selection", { silent = true } }, { "atspi_text_get_text", { keep = true } },
			{ "atspi_text_get_text", { silent = true } }, { "atspi_text_get_text", {} }, { "atspi_text_get_n_selections", { nth = 2, keep = true } } }) do
			local answer = selection({ selections = { { 4, 9 } } }, function(native) native.faults[case[1]] = case[2] end)
			helpers.assert_eq(answer, { nil, UNAVAILABLE }, case[1])
		end
		local raised = selection({ selections = { { 4, 9 } } }, function(native)
			native.before.atspi_text_get_n_selections = function() error("wrong argument type") end
		end)
		helpers.assert_eq(raised, { nil, UNAVAILABLE })
		local uncounted = selection({}, function(native) native.faults.atspi_text_get_n_selections = { keep = true } end)
		helpers.assert_eq(uncounted, { nil, UNAVAILABLE }, "a failed count of zero is not an empty selection")
	end)

	helpers.it("answers nothing when the selection changed while it was read", function()
		for _, after in ipairs({ { { 3, 9 } }, { { 4, 10 } }, {} }) do
			local answer = selection({ selections = { { 4, 9 } } }, function(native, text)
				native.before.atspi_text_get_text = function() text.selections = after end
			end)
			helpers.assert_eq(answer, { nil, UNAVAILABLE }, helpers.inspect(after))
		end
	end)
end)

helpers.describe("native inserted span", function()
	local SPAN = { first = 4, last = 9 }

	helpers.it("reads the span only while the caret stands at its end, with nothing selected", function()
		helpers.assert_eq(selection({ caret = 9 }, nil, SPAN), { { first = 4, last = 9, text = "quick" } })
		helpers.assert_eq(selection({ caret = 8 }, nil, SPAN), { nil, UNAVAILABLE })
		helpers.assert_eq(selection({ caret = 9, selections = { { 4, 9 } } }, nil, SPAN), { nil, UNAVAILABLE })
	end)

	helpers.it("answers nothing when a call fails or the caret moves", function()
		for _, symbol in ipairs({ "atspi_text_get_n_selections", "atspi_text_get_caret_offset" }) do
			local answer = selection({ caret = 9 }, function(native) native.faults[symbol] = { keep = true } end, SPAN)
			helpers.assert_eq(answer, { nil, UNAVAILABLE }, symbol)
		end
		local moved = selection({ caret = 9 }, function(native, text)
			native.before.atspi_text_get_text = function() text.caret = 10 end
		end, SPAN)
		helpers.assert_eq(moved, { nil, UNAVAILABLE })
	end)
end)

helpers.describe("native selected length", function()
	--- The length the reader answers, and whether it read any text.
	local function length(text, fault, symbol)
		return reading(text, function(reader, field, native)
			if symbol then native.faults[symbol] = fault end
			local answer = reader.selection_length(field)
			helpers.assert_nil(native.calls.atspi_text_get_text, "offsets only, never text")
			return answer
		end)[1]
	end

	helpers.it("counts the characters of the first selection, from offsets alone", function()
		for _, case in ipairs({ { {}, 0 }, { { { 4, 9 } }, 5 }, { { { 0, 1 } }, 1 }, { { { 3, 3 } }, 0 }, { { { 4, 9 }, { 10, 11 } }, 5 } }) do
			helpers.assert_eq(length({ selections = case[1] }), case[2], helpers.inspect(case[1]))
		end
	end)

	helpers.it("answers nothing for a length it cannot trust", function()
		helpers.assert_nil(length(nil), "no text interface")
		helpers.assert_nil(length({ selections = { { -1, 3 } } }))
		helpers.assert_nil(length({ selections = { { 4, 3 } } }))
		helpers.assert_nil(length({ count = -1, selections = { { 4, 9 } } }))
		local one = { selections = { { 4, 9 } } }
		helpers.assert_nil(length({}, { keep = true }, "atspi_text_get_n_selections"))
		helpers.assert_nil(length(one, { silent = true }, "atspi_text_get_n_selections"))
		for _, fault in ipairs({ {}, { keep = true }, { silent = true } }) do
			helpers.assert_nil(length(one, fault, "atspi_text_get_selection"))
		end
	end)

	helpers.it("answers nothing when a call raises", function()
		helpers.assert_eq(reading({}, function(reader, field, native)
			native.before.atspi_text_get_n_selections = function() error("wrong argument type") end
			return reader.selection_length(field)
		end), {})
	end)
end)

helpers.describe("native caret offset", function()
	--- What the reader answers for a field, after some preparation.
	local function offset(text, prepare)
		return reading(text, function(reader, field, native)
			if prepare then prepare(native) end
			local answer = reader.caret_offset(field)
			helpers.assert_nil(native.calls.atspi_text_get_text, "an offset only, never text")
			return answer
		end)
	end

	helpers.it("counts the characters before the caret", function()
		helpers.assert_eq(offset({ content = "abc", caret = 0 }), { 0 })
		helpers.assert_eq(offset({ content = "abc", caret = 3 }), { 3 })
	end)

	helpers.it("answers nothing without a text, a caret or a clean answer", function()
		helpers.assert_eq(offset(nil), {}, "no text interface")
		helpers.assert_eq(offset({ content = "abc", caret = -1 }), {})
		for _, fault in ipairs({ { keep = true }, { nth = 1, keep = true } }) do
			helpers.assert_eq(offset({ content = "abc", caret = 2 }, function(native)
				native.faults.atspi_text_get_caret_offset = fault
			end), {}, "an error came with it")
		end
		helpers.assert_eq(offset({ content = "abc", caret = 2 }, function(native)
			native.before.atspi_text_get_caret_offset = function() error("wrong argument type") end
		end), {}, "the call raised")
	end)
end)

helpers.describe("native text at the caret", function()
	--- The text around the caret of "abcdefghij".
	local function around(caret, limit, prepare)
		return reading({ content = "abcdefghij", caret = caret }, function(reader, field, native)
			if prepare then prepare(native, field.text) end
			return reader.caret_context(field, limit), native.calls.atspi_text_get_text or 0
		end)
	end

	helpers.it("reads at most the limit on each side, and says when more was left", function()
		for _, case in ipairs({ { 5, 3, "cde", "fgh", true, true, 2 }, { 3, 3, "abc", "def", false, true, 2 }, { 4, 3, "bcd", "efg", true, true, 2 }, { 7, 3, "efg", "hij", true, false, 2 },
			{ 0, 4, "", "abcd", false, true, 1 }, { 10, 4, "ghij", "", true, false, 1 }, { 5, 99, "abcde", "fghij", false, false, 2 } }) do
			helpers.assert_eq(around(case[1], case[2]), { { before = case[3], after = case[4], cut_before = case[5], cut_after = case[6] }, case[7] },
				"caret " .. case[1] .. " limit " .. case[2])
		end
	end)

	helpers.it("answers nothing when the field has no text, a call fails or the caret moves", function()
		helpers.assert_eq(reading(nil, function(reader, field) return reader.caret_context(field, 3) end), {})
		helpers.assert_nil(around(-1, 3)[1], "no caret")
		for _, case in ipairs({ { "atspi_text_get_caret_offset", { nth = 1, keep = true } }, { "atspi_text_get_character_count", { keep = true } },
			{ "atspi_text_get_character_count", { value = -1, silent = true } }, { "atspi_text_get_text", { keep = true } },
			{ "atspi_text_get_text", { silent = true } }, { "atspi_text_get_text", { nth = 2 } }, { "atspi_text_get_caret_offset", { nth = 2, keep = true } } }) do
			helpers.assert_nil(around(5, 3, function(native) native.faults[case[1]] = case[2] end)[1], case[1])
		end
		helpers.assert_nil(around(5, 3, function(native, text)
			native.before.atspi_text_get_text = function(nth) if nth == 2 then text.caret = 6 end end
		end)[1], "the caret moved meanwhile")
	end)
end)
