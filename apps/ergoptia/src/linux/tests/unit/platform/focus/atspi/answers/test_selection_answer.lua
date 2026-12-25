--- tests/unit/platform/focus/atspi/answers/test_selection_answer.lua

--- ==============================================================================
--- MODULE: Selection Answer Tests
--- DESCRIPTION:
--- The cold helper's answer is admitted only for the field that was asked and
--- the exact range that was asked. A field without a selection gives its reason
--- and the text at its caret instead.
--- ==============================================================================

local helpers = require("tests.helpers")
local Answer = require("platform.focus.atspi_selection_answer")
local CaretText = require("platform.focus.atspi_caret_text")
local Json = require("core.text.engine.json")

local FIELD = { bus = ":1.7", path = "/field", role = 61 }

--- A record of the asked field with some values changed.
local function record(changes)
	local result = { bus = FIELD.bus, path = FIELD.path, role = FIELD.role, first = 3, last = 8, text = "words" }
	for key, value in pairs(changes or {}) do result[key] = value end
	return result
end

--- Admits one frame, given as a table.
local function admit(frame, span) return Answer.admit("SELECTION:" .. Json.encode(frame), FIELD, span) end

helpers.describe("selection answer", function()
	helpers.it("measures an exact range against its limit", function()
		for _, case in ipairs({ { { first = 0, last = 1 }, 1, true }, { { first = 3, last = 8 }, 5, true }, { { first = 3, last = 8 }, 4, false },
			{ { first = 0, last = 0 }, 5, false }, { { first = 4, last = 3 }, 5, false }, { { first = -1, last = 3 }, 5, false },
			{ { first = 0.5, last = 3 }, 5, false }, { { first = 0, last = 2.5 }, 5, false }, { { first = "0", last = 3 }, 5, false },
			{ { first = 0, last = "3" }, 5, false }, { { first = 0 }, 5, false }, { { last = 3 }, 5, false }, { "0-3", 5, false } }) do
			helpers.assert_eq(Answer.is_span(case[1], case[2]), case[3], helpers.inspect(case[1]) .. " of " .. case[2])
		end
	end)

	helpers.it("copies the selected text of the asked field, and nothing else it was given", function()
		helpers.assert_eq({ admit({ field = FIELD, selection = record({ extra = 1 }) }) }, { record() })
		helpers.assert_eq({ admit({ field = FIELD, selection = record() }, { first = 3, last = 8 }) }, { record() }, "the asked range")
	end)

	helpers.it("answers nothing for another field, another range or a broken record", function()
		local cases = { { selection = record() }, { field = "field", selection = record() }, { field = FIELD } }
		for key, other in pairs({ bus = ":1.8", path = "/other", role = 40 }) do
			cases[#cases + 1] = { field = record({ [key] = other }), selection = record() }
			cases[#cases + 1] = { field = FIELD, selection = record({ [key] = other }) }
		end
		for _, change in ipairs({ { text = "" }, { text = 5 }, { first = -1 }, { last = 3 } }) do
			cases[#cases + 1] = { field = FIELD, selection = record(change) }
		end
		for _, frame in ipairs(cases) do helpers.assert_eq({ admit(frame) }, {}, helpers.inspect(frame)) end
		for _, span in ipairs({ { first = 2, last = 8 }, { first = 3, last = 9 } }) do
			helpers.assert_eq({ admit({ field = FIELD, selection = record() }, span) }, {}, helpers.inspect(span))
		end
	end)

	helpers.it("answers nothing for anything but one whole marked frame", function()
		local good = Json.encode({ field = FIELD, selection = record() })
		for _, body in ipairs({ "", good, "noise SELECTION:" .. good, "SELECTION:", "SELECTION:5", "SELECTION:{", "SELECTION:" .. good .. "x" }) do
			helpers.assert_eq({ Answer.admit(body, FIELD) }, {}, body)
		end
	end)

	helpers.it("hands over a known reason with the text at the caret", function()
		local around = { before = "one", after = "two", cut_before = true, cut_after = false }
		for _, reason in ipairs({ "no_selection", "too_long" }) do
			helpers.assert_eq({ admit({ field = FIELD, reason = reason, around = around }) }, { nil, reason, around })
			helpers.assert_eq({ admit({ field = FIELD, reason = reason }) }, { nil, reason })
		end
		helpers.assert_eq({ admit({ field = FIELD, reason = "invented", around = around }) }, {})
	end)
end)

helpers.describe("text at the caret, as a helper answered it", function()
	helpers.it("needs both sides as text, and takes only true as a cut", function()
		helpers.assert_eq(CaretText.admit({ before = "", after = "b", cut_before = false, cut_after = true, more = 1 }),
			{ before = "", after = "b", cut_before = false, cut_after = true })
		helpers.assert_eq(CaretText.admit({ before = "a", after = "", cut_before = "yes" }),
			{ before = "a", after = "", cut_before = false, cut_after = false })
		helpers.assert_eq(CaretText.admit({ before = "a", after = "", cut_before = true, cut_after = 1 }).cut_after, false)
		for _, around in ipairs({ "text", { before = "a" }, { after = "b" }, { before = 1, after = "b" }, { before = "a", after = 2 } }) do
			helpers.assert_nil(CaretText.admit(around), helpers.inspect(around))
		end
		helpers.assert_nil(CaretText.admit(nil))
	end)
end)
