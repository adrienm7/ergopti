--- _shared/hotstrings/engine/template/encodings.lua

--- ==============================================================================
--- MODULE: Hotstring Template Encodings
--- DESCRIPTION:
--- The text functions that move a text between formats: HTML to plain text,
--- Base64 both ways and the escapes of a JSON string.
---
--- FEATURES & RATIONALE:
--- 1. HTML is read as a browser lays it out: runs of white space are one space,
---    blocks and `<br>` make the line breaks, scripts and styles disappear.
--- 2. Decoding refuses what is not text: an invalid Base64 value, or bytes that
---    are not UTF-8, cancels the expansion instead of typing rubbish.
--- 3. The entity names and the block elements are data of the registry.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Utf8 = require("core.lifecycle.engine.compat.utf8")

local M = {}

local JSON_ESCAPES = {
	['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}
-- Control characters no text holds, used as marks while the HTML is read.
local PARAGRAPH_MARK, BLOCK_MARK, BREAK_MARK = "\1", "\2", "\3"
local BREAK_MARKS = { paragraph = PARAGRAPH_MARK, block = BLOCK_MARK }
local HIDDEN_ELEMENTS = { "script", "style", "head" }
local CODEPOINT_MAX = 0x10FFFF
local NO_BREAK_SPACE = 0xA0




-- =============================================
-- =============================================
-- ======= 1/ HTML =============================
-- =============================================
-- =============================================

--- The end of the tag that starts at `<`, quoted attributes respected.
local function tag_end(html, start)
	local quote
	for index = start + 1, #html do
		local character = html:sub(index, index)
		if quote then
			if character == quote then quote = nil end
		elseif character == '"' or character == "'" then
			quote = character
		elseif character == ">" then
			return index
		end
	end
	return nil
end

--- The mark an element leaves in the text.
local function mark_of(registry, tag)
	local name = tag:match("^</?([%a][%w]*)")
	if not name then return "" end
	name = name:lower()
	if name == "br" then return BREAK_MARK end
	if name == "td" or name == "th" then return tag:sub(2, 2) == "/" and "\t" or "" end
	return BREAK_MARKS[registry.html_break[name]] or ""
end

--- Drops an element and everything in it.
local function without_element(html, lowered, name)
	local out, index = {}, 1
	while true do
		local first, opened = lowered:find("<" .. name .. "[%s>/]", index)
		if not first then break end
		out[#out + 1] = html:sub(index, first - 1)
		local _, closed = lowered:find("</" .. name .. "%s*>", opened)
		if not closed then return table.concat(out) end
		index = closed + 1
	end
	out[#out + 1] = html:sub(index)
	return table.concat(out)
end

--- Replaces every tag and comment by its mark.
local function without_tags(registry, html)
	local out, index = {}, 1
	while true do
		local first = html:find("<[%a/!?]", index)
		if not first then break end
		out[#out + 1] = html:sub(index, first - 1)
		local last
		if html:sub(first, first + 3) == "<!--" then
			local _, closed = html:find("-->", first + 4, true)
			last = closed or #html
		else
			last = tag_end(html, first)
		end
		if not last then
			index = first
			break
		end
		out[#out + 1] = mark_of(registry, html:sub(first, last))
		index = last + 1
	end
	out[#out + 1] = html:sub(index)
	return table.concat(out)
end

--- The character of a numeric entity, or nil when it names none.
local function numeric_entity(body)
	local hex = body:match("^#[xX](%x+)$")
	local code = hex and #hex <= 6 and tonumber(hex, 16) or (body:match("^#%d+$") and #body <= 8 and tonumber(body:sub(2)))
	if not code or code == 0 or code > CODEPOINT_MAX or (code >= 0xD800 and code <= 0xDFFF) then return nil end
	return code == NO_BREAK_SPACE and " " or Utf8.char(code)
end

--- Replaces the entities; one the registry does not know stays as written.
local function decode_entities(registry, value)
	return (value:gsub("&(#?%w+);", function(body)
		return registry.data.html_entities[body] or numeric_entity(body)
	end))
end

--- The line break a run of marks and spaces stands for.
local function break_of(run)
	if run:find(PARAGRAPH_MARK, 1, true) then return "\n\n" end
	local _, count = run:gsub(BREAK_MARK, "")
	return string.rep("\n", math.max(1, math.min(2, count)))
end

local function strip_html(registry, value)
	local html = value:gsub("[\1\2\3]", "")
	for _, name in ipairs(HIDDEN_ELEMENTS) do html = without_element(html, html:lower(), name) end
	local text = Util.squash(html)
	text = without_tags(registry, text)
	text = text:gsub("[ \t]*[\1\2\3][ \t\1\2\3]*", break_of):gsub(" +", " ")
	return Util.trim(decode_entities(registry, text))
end




-- =============================================
-- =============================================
-- ======= 2/ Base64 and JSON ==================
-- =============================================
-- =============================================

--- Decodes Base64 (the URL alphabet too, spaces ignored, padding optional) into a text.
local function base64_decode(value)
	local compact = value:gsub("[ \t\r\n\f\v]+", ""):gsub("-", "+"):gsub("_", "/")
	local body, padding = compact:match("^([^=]*)(=*)$")
	if not body or (padding ~= "" and #compact % 4 ~= 0) then return nil, "bad_base64" end
	local padded = body .. string.rep("=", -#body % 4)
	-- Padding that is written must be the one the body asks for, as in the other ports.
	if padding ~= "" and padded ~= compact then return nil, "bad_base64" end
	local text = Base64.decode(padded)
	if not text or text:find("%z") or not Utf8.len(text) then return nil, "bad_base64" end
	return text
end

local function json_escape(value)
	return (value:gsub('[%c"\\]', function(character)
		if JSON_ESCAPES[character] then return JSON_ESCAPES[character] end
		local code = character:byte()
		return code < 32 and string.format("\\u%04x", code) or character
	end))
end

--- The filters of this module: name -> fn(registry, filter, value) -> value, reason.
M.FILTERS = {
	strip_html = function(registry, _, value) return strip_html(registry, value) end,
	base64 = function(_, _, value) return Base64.encode(value) end,
	base64_decode = function(_, _, value) return base64_decode(value) end,
	json_escape = function(_, _, value) return json_escape(value) end,
}

return M
