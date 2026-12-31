--- tests/unit/hotstrings/engine/matcher/test_typed_sums_refusals.lua

--- ==============================================================================
--- MODULE: Typed Sums and the Keymap Ports (macOS)
--- DESCRIPTION:
--- When the keymap refuses to send the result of a sum, the « = » the user typed
--- goes through and nothing is recorded for Backspace. When it sends it, the
--- buffer, the AI context and the undo record all read what is on screen. A
--- setting that is no boolean changes nothing. The log tells each outcome without
--- the figures of the sum.
--- ==============================================================================

local helpers = require("tests.helpers")
local TypedSums = require("hotstrings.engine.matcher.typed_sums")
local Logger = require("core.logger.engine.logger")

--- The shared data file the rule reads, below common/.
local SHARED_FILE = "hotstrings/data/typed_sum.json"

--- Runs `body` and returns the lines the typed sums logged, "level tag text" each.
--- @param body function
--- @return table
local function logged(body)
	local lines, originals = {}, {}
	for _, level in ipairs({ "debug", "warn", "error" }) do
		originals[level] = Logger[level]
		Logger[level] = function(tag, format, ...)
			lines[#lines + 1] = level .. " " .. tostring(tag) .. " " .. string.format(format, ...)
		end
	end
	local ok, raised = pcall(body)
	for level, original in pairs(originals) do Logger[level] = original end
	if not ok then error(raised, 0) end
	return lines
end

--- Types « = » after « 12+30 » through ports that send everything.
--- @param context string|nil The AI context before the « = ».
--- @return table state, table replaced, table remembered: the arguments of each port.
local function sent(context)
	local state = { typed_sums_enabled = true, buffer = "12+30=", start_is_word_boundary = "before", llm_context_text = context }
	local replaced, remembered
	helpers.assert_eq(TypedSums.typed(state, {
		replace = function(deletes, _, commit, ...)
			replaced = { n = select("#", ...), deletes, ... }
			commit()
			return true
		end,
		remember_undo = function(...) remembered = { n = select("#", ...), ... } end,
	}, "="), true)
	return state, replaced, remembered
end

helpers.describe("typed sums, refused (macOS)", function()
	helpers.it("lets the key through when the result cannot be sent", function()
		for _, answer in ipairs({ { false }, {} }) do
			local state = { typed_sums_enabled = true, buffer = "12+30=" }
			local asked, remembered = 0, 0
			local consumed = TypedSums.typed(state, {
				replace = function(deletes)
					asked = asked + 1
					helpers.assert_eq(deletes, 0)
					return answer[1]
				end,
				remember_undo = function() remembered = remembered + 1 end,
			}, "=")
			helpers.assert_eq(asked, 1, "the result was offered")
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(remembered, 0)
			helpers.assert_eq(state.buffer, "12+30=", "the buffer is what the user typed")
		end
	end)

	helpers.it("logs that the result could not be typed", function()
		local lines = logged(function()
			TypedSums.typed({ typed_sums_enabled = true, buffer = "12+30=" },
				{ replace = function() return false end, remember_undo = error }, "=")
		end)
		helpers.assert_eq(lines, { "warn keymap.typed_sums The result of the sum could not be typed; the key goes through." })
	end)

	helpers.it("logs a setting it refuses and one it takes", function()
		local keymap = {}
		TypedSums.install(keymap, {}, false)
		helpers.assert_eq(logged(function() keymap.set_typed_sums_enabled("yes") end),
			{ "error keymap.typed_sums Typed sums refused: 'yes' is not a boolean." })
		helpers.assert_eq(logged(function() keymap.set_typed_sums_enabled(true) end),
			{ "debug keymap.typed_sums Result written after a typed sum: true." })
	end)

	helpers.it("names the shared file that is not JSON", function()
		local Rule = require("hotstrings.engine.matcher.typed_sum")
		local json = require("core.text.engine.json")
		local comma, decode = Rule.decimal_comma, json.decode
		Rule.decimal_comma = function(_, read) return read(SHARED_FILE) end
		json.decode = function() return nil end
		local ok, raised = pcall(TypedSums.written, { typed_sums_enabled = true, buffer = "1+1=" }, "=")
		Rule.decimal_comma, json.decode = comma, decode
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(raised), SHARED_FILE .. " is not JSON")
	end)

	helpers.it("refuses a setting that is no boolean and keeps the one before", function()
		local keymap, state = {}, {}
		TypedSums.install(keymap, state, true)
		helpers.assert_eq(keymap.is_typed_sums_enabled(), true)
		for _, value in ipairs({ "false", 0, {} }) do
			helpers.assert_eq(keymap.set_typed_sums_enabled(value), false)
			helpers.assert_eq(keymap.is_typed_sums_enabled(), true)
		end
		helpers.assert_eq(keymap.set_typed_sums_enabled(nil), false)
		helpers.assert_eq(keymap.set_typed_sums_enabled(false), true)
		helpers.assert_eq(keymap.is_typed_sums_enabled(), false)
	end)
end)

helpers.describe("typed sums, sent (macOS)", function()
	helpers.it("puts the « = » and the result in the buffer, once", function()
		local state = sent()
		helpers.assert_eq(state.buffer, "12+30=42")
	end)

	helpers.it("asks for an immediate hotstring that erases nothing", function()
		local _, replaced = sent()
		helpers.assert_eq(replaced, { n = 5, 0, false, false, "hotstring", "typed_sum", false })
	end)

	helpers.it("records what Backspace puts back", function()
		local _, _, remembered = sent()
		helpers.assert_eq(remembered, { n = 8, true, "=", "=42", nil, false, true, "12+30", "before" })
	end)

	helpers.it("gives the AI context the result, and starts none for a user without it", function()
		helpers.assert_eq((sent("so 12+30=")).llm_context_text, "so 12+30=42")
		helpers.assert_nil((sent(nil)).llm_context_text)
	end)

	helpers.it("logs the length of the result, never the figures", function()
		helpers.assert_eq(logged(function() sent() end),
			{ "debug keymap.typed_sums Typed the result of a sum (2 character(s))." })
	end)
end)
