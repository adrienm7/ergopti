--- tests/unit/hotstrings/engine/expander/owners/test_insertion_tokens.lua

--- ==============================================================================
--- MODULE: Insertion Tokens
--- DESCRIPTION:
--- What an expansion emits, as the tokens played in the application in front:
--- which text is typed or pasted, and what each line break presses.
--- ==============================================================================

local helpers = require("tests.helpers")

local Tokens = require("hotstrings.engine.expander.insertion_tokens")

local EMOJI = "\240\159\152\128"
local RETURN = { kind = "key", value = "return" }

local function rule(line_breaks, typed_break)
	return { id = "t", paste_above = 20, line_breaks = line_breaks, typed_break = typed_break,
		paced = false, key_delay_ms = 0, pre_paste_ms = 0 }
end

local function typed(value)
	return { kind = "text", value = value, paste = false }
end

local function chord(modifier)
	return { kind = "chord", modifiers = { modifier }, value = "return", line_break = true }
end

helpers.describe("insertion tokens: what goes by the clipboard", function()
	helpers.it("types a short text and pastes a long one, an emoji or a line break", function()
		helpers.assert_eq(Tokens.should_paste("abc"), false)
		helpers.assert_eq(Tokens.should_paste(string.rep("a", 2000)), true)
		helpers.assert_eq(Tokens.should_paste("a" .. EMOJI), true)
		helpers.assert_eq(Tokens.should_paste("a\nb"), true)
	end)

	helpers.it("pastes nothing for no text", function()
		helpers.assert_eq(Tokens.should_paste(""), false)
		helpers.assert_eq(Tokens.should_paste(nil), false)
		helpers.assert_eq(Tokens.should_paste(7), false)
	end)
end)

helpers.describe("insertion tokens: the plan of an output", function()
	helpers.it("breaks a line with the application's chord and keeps the other tokens", function()
		local left = { kind = "key", value = "left" }
		local pasted = { kind = "text", value = "p", paste = true }
		local pressed = { kind = "key", value = "return", pressed = true }
		helpers.assert_eq(Tokens.plan(rule("enter", "shift_enter"),
			{ typed("a"), RETURN, typed("b"), left, pasted, pressed, "not a token" }),
			{ typed("a"), chord("shift"), typed("b"), left, pasted, pressed })
	end)

	helpers.it("presses a plain Return where the application has no chord", function()
		helpers.assert_eq(Tokens.plan(rule("enter", "enter"), { typed("a"), RETURN, typed("b") }),
			{ typed("a"), RETURN, typed("b") })
	end)

	helpers.it("carries the typed tokens with a paste", function()
		helpers.assert_eq(Tokens.plan(rule("soft", "alt_enter"), { typed("a"), RETURN, typed("b") }),
			{ { kind = "text", value = "a\nb", paste = true, typed = { typed("a"), chord("alt"), typed("b") } } })
	end)
end)

helpers.describe("insertion tokens: a text that is no output", function()
	helpers.it("leaves a short text to be typed as it is", function()
		helpers.assert_eq({ Tokens.plan_text(rule("paste", "shift_enter"), "abc") }, { false })
		helpers.assert_eq({ Tokens.plan_text(rule("paste", "shift_enter"), "") }, { false })
	end)

	helpers.it("plans the paste of a long text", function()
		local long = string.rep("a", 30)
		helpers.assert_eq({ Tokens.plan_text(rule("paste", "shift_enter"), long) },
			{ true, { { kind = "text", value = long, paste = true, typed = { typed(long) } } } })
	end)

	helpers.it("types line breaks alone with the chord", function()
		helpers.assert_eq({ Tokens.plan_text(rule("paste", "ctrl_enter"), "\n") }, { false, { chord("ctrl") } })
	end)

	helpers.it("keeps a terminal's own route for a text with line breaks", function()
		helpers.assert_eq({ Tokens.plan_text(rule("enter", "enter"), "a\nb") }, { true })
		helpers.assert_eq({ Tokens.plan_text(rule("enter", "enter"), "ab") }, { false })
	end)
end)
