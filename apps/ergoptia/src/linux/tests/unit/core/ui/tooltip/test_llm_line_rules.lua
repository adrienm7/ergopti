--- tests/unit/core/ui/tooltip/test_llm_line_rules.lua

--- ==============================================================================
--- MODULE: LLM Prediction Line Rules (Linux)
--- DESCRIPTION:
--- Exact prefixes, segments, shortcut labels and column geometry of the shared
--- prediction line, at the boundaries its corpora do not reach.
--- ==============================================================================

local helpers = require("tests.helpers")
local Line = require("core.ui.engine.tooltip.llm_line")

local function prefixes(indent, count)
	local selected, unselected = Line.prefixes(indent, count, ">", "_")
	return selected .. "|" .. unselected
end

local function seg(text, role, bold) return { text = text, role = role, bold = bold } end

helpers.describe("llm line prefixes", function()
	helpers.it("pushes the selected line only when two lines can align", function()
		helpers.assert_eq(prefixes(1, 2), " >|_")
		helpers.assert_eq(prefixes(2, 3), "  >|_")
		helpers.assert_eq(prefixes(2, 1), ">|_")
		helpers.assert_eq(prefixes(2, 0), ">|_")
	end)

	helpers.it("follows the signed indentation", function()
		helpers.assert_eq(prefixes(0, 2), ">|_")
		helpers.assert_eq(prefixes(-1, 2), ">| _")
		helpers.assert_eq(prefixes(-2, 2), ">|  _")
		helpers.assert_eq(prefixes(-3, 2), ">|>")
		helpers.assert_eq(prefixes(-5, 2), ">|>  ")
		helpers.assert_eq(prefixes(nil, 2), ">|_")
		helpers.assert_eq(prefixes("x", 2), ">|_")
		helpers.assert_eq(prefixes("2", 2), "  >|_")
		helpers.assert_eq(prefixes(1.9, 2), " >|_")
	end)
end)

helpers.describe("llm line segments", function()
	local function segments(prediction, selected) return Line.segments(prediction, selected) end

	helpers.it("is empty without a prediction table", function()
		helpers.assert_eq(segments(nil, false), {})
		helpers.assert_eq(segments("text", false), {})
		helpers.assert_eq(segments(5, false), {})
		helpers.assert_eq(segments({}, false), {})
		helpers.assert_eq(segments({ chunks = "x", nw = "a" }, false), { seg("a", "next", false) })
	end)

	helpers.it("maps typed, corrected and next pieces and skips what it cannot read", function()
		local prediction = { has_corrections = true, nw = "end", chunks = {
			7, "text", { type = "equal", text = "the " }, { type = "delete", text = "zz" },
			{ type = "insert", text = "cat" }, { type = "insert" },
		} }
		helpers.assert_eq(segments(prediction, false), {
			seg("the ", "typed", false), seg("cat", "corrected", true), seg(" end", "next", true) })
		helpers.assert_eq(segments(prediction, true), {
			seg("the ", "typed", false), seg("cat", "corrected", false), seg(" end", "next", false) })
	end)

	helpers.it("bolds only a correcting line that shows typed text to compare with", function()
		local function bold(extra, typed)
			local chunks = { typed, { type = "insert", text = "a" } }
			local prediction = { chunks = chunks, has_corrections = true }
			for k, v in pairs(extra or {}) do prediction[k] = v end
			local out = segments(prediction, false)
			return out[#out].bold
		end
		local typed = { type = "equal", text = "x" }
		helpers.assert_eq(bold(nil, typed), true)
		helpers.assert_eq(bold({ disable_bold = true }, typed), false)
		helpers.assert_eq(bold({ has_corrections = false }, typed), false)
		helpers.assert_eq(bold({ has_corrections = "yes" }, typed), false)
		helpers.assert_eq(bold(nil, { type = "equal", text = "   " }), false)
		helpers.assert_eq(bold(nil, { type = "equal" }), false)
		helpers.assert_eq(bold(nil, { type = "insert", text = "x" }), false)
		helpers.assert_eq(bold(nil, { type = "equal", text = 12 }), true)
	end)

	helpers.it("drops the leading spacing of the line, once", function()
		local out = segments({ chunks = { { type = "equal", text = "  \n" }, { type = "equal", text = "  a" },
			{ type = "insert", text = " b" } } }, false)
		helpers.assert_eq(out, { seg("a", "typed", false), seg(" b", "corrected", false) })
		out = segments({ chunks = { { type = "equal", text = "~" }, { type = "insert", text = " b" } } }, false)
		helpers.assert_eq(out, { seg("~", "typed", false), seg(" b", "corrected", false) })
		helpers.assert_eq(segments({ nw = "  next" }, true), { seg("next", "next", false) })
	end)

	helpers.it("restores one space between the tail and the next words", function()
		local function nw(tail, words)
			local out = segments({ chunks = { { type = "equal", text = tail } }, nw = words }, true)
			return out[#out].text
		end
		helpers.assert_eq(nw("ab", "cd"), " cd")
		helpers.assert_eq(nw("x y", "z"), " z")
		helpers.assert_eq(nw("ab ", "cd"), "cd")
		helpers.assert_eq(nw("ab", " cd"), " cd")
		helpers.assert_eq(segments({ nw = "cd" }, true), { seg("cd", "next", false) })
		helpers.assert_eq(segments({ chunks = { { type = "equal", text = "a" } } }, true), { seg("a", "typed", false) })
	end)
end)

helpers.describe("llm shortcut column", function()
	local function label(name) return name:upper() end

	helpers.it("builds a spec only from a list, a joiner and a naming function", function()
		local spec = Line.shortcut_spec("ctrl,alt", "+", label)
		helpers.assert_eq(spec.order, { "ctrl", "alt" })
		helpers.assert_eq(spec.joiner, "+")
		helpers.assert_true(spec.label == label)
		helpers.assert_eq(Line.shortcut_spec("ctrl", "", label).joiner, "")
		helpers.assert_nil(Line.shortcut_spec("", "+", label))
		helpers.assert_nil(Line.shortcut_spec(nil, "+", label))
		helpers.assert_nil(Line.shortcut_spec("ctrl", nil, label))
		helpers.assert_nil(Line.shortcut_spec("ctrl", 1, label))
		helpers.assert_nil(Line.shortcut_spec("ctrl", "+", "label"))
	end)

	helpers.it("labels rows one to ten in the spec's order", function()
		local spec = Line.shortcut_spec("ctrl,alt,shift", "+", label)
		helpers.assert_eq(Line.shortcut_label(1, { "shift", "ctrl" }, spec), "CTRL+SHIFT+1")
		helpers.assert_eq(Line.shortcut_label(9, {}, spec), "9")
		helpers.assert_eq(Line.shortcut_label(10, { "alt" }, spec), "ALT+0")
		helpers.assert_eq(Line.shortcut_label(2, nil, spec), "2")
		helpers.assert_eq(Line.shortcut_label(2, "ctrl", spec), "2")
	end)

	helpers.it("shows nothing for a row without a digit", function()
		local spec = Line.shortcut_spec("ctrl", "+", label)
		for _, index in ipairs({ 0, -1, 11, 1.5 }) do
			helpers.assert_eq(Line.shortcut_label(index, { "ctrl" }, spec), "", "index " .. index)
		end
		helpers.assert_eq(Line.shortcut_label("1", { "ctrl" }, spec), "")
		helpers.assert_eq(Line.shortcut_label(nil, { "ctrl" }, spec), "")
	end)

	helpers.it("adds the column and its gap, capped at the maximum width", function()
		helpers.assert_eq(Line.shortcut_column(100, 30, 16, 500), { zone_w = 46, preds_w = 146 })
		helpers.assert_eq(Line.shortcut_column(100, 0, 16, 500), { zone_w = 0, preds_w = 100 })
		helpers.assert_eq(Line.shortcut_column(100, 0.5, 16, 500), { zone_w = 16.5, preds_w = 116.5 })
		helpers.assert_eq(Line.shortcut_column(480, 30, 16, 500), { zone_w = 46, preds_w = 500 })
	end)

	helpers.it("hangs the label from the right edge and truncates only past the limit", function()
		helpers.assert_eq(Line.column_placement(200, 46, 30, 154), { label_x = 170, line_limit = 154, truncated = false })
		helpers.assert_eq(Line.column_placement(200, 46, 30, 155), { label_x = 170, line_limit = 154, truncated = true })
		helpers.assert_eq(Line.column_placement(200, 46, 30, 10).truncated, false)
	end)
end)
