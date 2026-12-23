--- hotstrings/engine/expander/insertion_tokens.lua

--- ==============================================================================
--- MODULE: Insertion Tokens (macOS)
--- DESCRIPTION:
--- Turns what an expansion emits into the tokens the insertion policy plans for
--- an application (matcher/insertion_policy.lua): which text is typed,
--- which is pasted, and what a line break presses. It decides and never emits:
--- hotstrings/engine/expander/utils.lua plays the tokens.
---
--- FEATURES & RATIONALE:
--- 1. A pasted token carries the typed ones to play when the clipboard is borrowed,
---    so a paste that cannot happen loses no text and sends no message.
--- ==============================================================================

local InsertionPolicy = require("hotstrings.engine.matcher.insertion_policy")
local text_utils = require("core.text.engine.utils")

local M = {}

--- Whether keystrokes carry the text: an application may ignore the Unicode string
--- of a key event outside the Basic Multilingual Plane.
--- @param text string
--- @return boolean
local function typable(text)
	local ok_high, has_high = pcall(text_utils.contains_high_unicode, text)
	return not (ok_high and has_high)
end

--- Returns true when an ordinary application gets the text by clipboard-paste
--- rather than simulated keystrokes: its length, a line break, or a character
--- keystrokes do not carry (matcher/insertion_policy.lua).
--- @param text string The text to evaluate.
--- @return boolean
function M.should_paste(text)
	if type(text) ~= "string" then return false end
	local steps = InsertionPolicy.shipped("macos").plan(nil, { { text = text } }, typable)
	return steps[1] ~= nil and steps[1].route == InsertionPolicy.PASTE
end

--- Turns policy steps into the tokens emit_tokens plays.
--- @param steps table
--- @return table tokens
local function tokens_of(steps)
	local tokens = {}
	for _, step in ipairs(steps) do
		if step.key then
			tokens[#tokens + 1] = step.key
		elseif step.line_break then
			local modifier = InsertionPolicy.BREAK_MODIFIERS[step.line_break]
			tokens[#tokens + 1] = modifier
				and { kind = "chord", modifiers = { modifier }, value = "return", line_break = true }
				or { kind = "key", value = "return" }
		else
			tokens[#tokens + 1] = {
				kind = "text", value = step.text, paste = step.route == InsertionPolicy.PASTE,
				typed = step.typed and tokens_of(step.typed) or nil,
			}
		end
	end
	return tokens
end

--- Plans tokens for the application in front: which text is pasted, and what a
--- line break presses. A token that is neither text nor a line break stays.
--- @param rule table The insertion rule of the application.
--- @param tokens table
--- @return table planned
function M.plan(rule, tokens)
	local parts = {}
	for _, token in ipairs(tokens) do
		if type(token) == "table" then
			if token.kind == "text" and token.paste ~= true then
				parts[#parts + 1] = { text = token.value }
			elseif token.kind == "key" and token.value == "return" and token.pressed ~= true then
				parts[#parts + 1] = { line_break = true }
			else
				parts[#parts + 1] = { key = token }
			end
		end
	end
	return tokens_of(InsertionPolicy.plan(rule, parts, typable))
end

--- Plans a text that is no token output (an AI prediction, a transformed selection).
--- A terminal keeps its own route for one with line breaks: no text that the user
--- did not write as an output presses Enter there.
--- @param rule table The insertion rule of the application.
--- @param text string
--- @return boolean pasted Whether the text goes through the clipboard.
--- @return table|nil tokens The planned tokens of a paste or of line breaks alone;
---   nil for a text typed as it is, or pasted by its length in a terminal.
function M.plan_text(rule, text)
	local steps = InsertionPolicy.plan_text(rule, text, typable)
	if not steps then return M.should_paste(text), nil end
	local first = steps[1]
	local pasted = first ~= nil and first.route == InsertionPolicy.PASTE
	if pasted or (first ~= nil and first.line_break) then return pasted, tokens_of(steps) end
	return false, nil
end

return M
