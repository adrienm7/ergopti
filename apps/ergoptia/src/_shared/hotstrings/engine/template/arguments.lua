--- _shared/hotstrings/engine/template/arguments.lua

--- ==============================================================================
--- MODULE: Hotstring Template Arguments
--- DESCRIPTION:
--- Reads the argument of one tag for the template parser: durations, key chords, date
--- offsets, formats and styles, number options, paths, addresses and lists. Each
--- reader returns a checked value or refuses with the position of its tag.
---
--- FEATURES & RATIONALE:
--- 1. One refusal path: `fail` raises the refusal the parser catches, so a reader
---    never returns a half-read argument.
--- 2. No default is typed here: an omitted argument is the registry's `arg_default`,
---    which the parser hands over as if the user had written it.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Datetime = require("hotstrings.engine.template.datetime")
local Numbers = require("hotstrings.engine.template.numbers")
local NumberWords = require("hotstrings.engine.template.number_words")

local M = {}

local NAME_PATTERN = "^[A-Za-z0-9_]+$"
local INTEGER_PATTERN = "^%d+$"
local LANGUAGE_PATTERN = "^%a%a%-?%a*$"
local OFFSET_MAX_DIGITS = 6
local MILLISECONDS_PER_SECOND = 1000
local DURATION_UNITS = { ms = 1, s = MILLISECONDS_PER_SECOND }





-- =============================================
-- =============================================
-- ======= 1/ Refusals =========================
-- =============================================
-- =============================================

--- Aborts the parse with one refusal (caught by the parser).
function M.fail(reason, position, name)
	error({ refusal = { ok = false, reason = reason, pos = position, name = name } }, 0)
end

--- Reads a bounded decimal integer, or refuses.
function M.integer(text, low, high, position, reason)
	if not text or not text:match(INTEGER_PATTERN) or #text > 9 then M.fail(reason or "bad_argument", position) end
	local value = tonumber(text)
	if value < low or value > high then M.fail(reason or "bad_argument", position) end
	return value
end

--- Reads a name (`counter` and local variable names).
function M.name_of(registry, text, position)
	if not text or not text:match(NAME_PATTERN) or #text > registry.limits.name_max_chars then M.fail("bad_argument", position) end
	return text
end





-- =============================================
-- =============================================
-- ======= 2/ Arguments ========================
-- =============================================
-- =============================================

--- Parses a duration: `500`, `500ms`, `2s`, `1.5s`; returns milliseconds.
function M.duration(text, position)
	local number, unit = text:match("^(%d+%.?%d*)(%a*)$")
	if not number or number:sub(-1) == "." then M.fail("bad_duration", position) end
	if unit == "" then unit = "ms" end
	if not DURATION_UNITS[unit] or (unit == "ms" and number:find(".", 1, true)) then M.fail("bad_duration", position) end
	local value = math.floor(tonumber(number) * DURATION_UNITS[unit] + 0.5)
	if value < 1 then M.fail("bad_duration", position) end
	return value
end

--- Parses a key chord `ctrl+shift+left*3` into modifiers, key and repeat count.
function M.chord(registry, text, position)
	local body, count = text, 1
	local stem, times = text:match("^(.-)%*(%d+)$")
	if stem then body, count = stem, M.integer(times, 1, registry.limits.repeat_max, position, "bad_key") end
	local parts = Util.split(body, "+")
	local key = registry.data.key_aliases[parts[#parts]:lower()] or parts[#parts]:lower()
	if not registry.key[key] then M.fail("bad_key", position, parts[#parts]) end
	local modifiers = {}
	for index = 1, #parts - 1 do
		local modifier = registry.data.modifiers[parts[index]:lower()]
		if not modifier then M.fail("bad_key", position, parts[index]) end
		modifiers[modifier] = true
	end
	return { modifiers = modifiers, key = key, count = count }
end

--- The weekday an offset such as `+mon` names (0 is Sunday), or nil.
local function offset_weekday(registry, text)
	for index, id in ipairs(registry.data.offset_weekdays) do
		if text:sub(2, 1 + #id) == id and text:match("^[+-]") then return index - 1, #id end
	end
	return nil
end

--- Whether a text starts with a date offset.
local function starts_offset(registry, text)
	return text:match("^[+-]%d") ~= nil or offset_weekday(registry, text) ~= nil
end

--- The style of a whole format such as `long`; a style the variable lacks is refused.
local function date_style(registry, name, format, position)
	local styles = registry.data.date_styles
	for _, style in ipairs(styles.date) do
		if style == format then
			for _, own in ipairs(styles[name]) do if own == format then return style end end
			M.fail("bad_argument", position, name)
		end
	end
	return nil
end

--- Reads one `+7d` or `+mon` offset; returns it and the text after it.
local function read_offset(registry, rest, position)
	if not starts_offset(registry, rest) then M.fail("bad_argument", position) end
	local direction = rest:sub(1, 1) == "-" and -1 or 1
	local weekday, width = offset_weekday(registry, rest)
	if weekday then return { amount = direction, weekday = weekday }, rest:sub(2 + width) end
	local digits = rest:match("^.(%d+)")
	local after = rest:sub(2 + #digits)
	for _, unit in ipairs(registry.data.offset_units) do
		if after:sub(1, #unit) == unit and #digits <= OFFSET_MAX_DIGITS
			and tonumber(digits) <= registry.limits.offset_amount_max then
			return { amount = direction * tonumber(digits), unit = unit }, after:sub(#unit + 1)
		end
	end
	M.fail("bad_argument", position)
end

--- Parses the argument of `date`, `time` and `datetime`: `[OFFSETS,]FORMAT` or `[OFFSETS,]STYLE`.
function M.date_format(registry, name, text, position)
	local offsets, format = {}, text
	if starts_offset(registry, text) then
		local comma = Util.find_unescaped(text, ",")
		local rest = comma and text:sub(1, comma - 1) or text
		format = comma and text:sub(comma + 1) or nil
		while rest ~= "" do offsets[#offsets + 1], rest = read_offset(registry, rest, position) end
	end
	if not format or format == "" then return { offsets = offsets } end
	local style = date_style(registry, name, format, position)
	return { offsets = offsets, style = style,
		tokens = not style and Datetime.parse_format(Util.unescape_tag(format), registry) or nil }
end

--- Whether a list holds a value.
function M.contains(list, value)
	for _, item in ipairs(list) do if item == value then return true end end
	return false
end

--- Which option of a number filter a text is: its slot and value, or nil.
local function number_option(registry, kind, option, position)
	if M.contains(registry.data.number_marks, option) then return "mark", option end
	if kind == "number_format" and option:match(INTEGER_PATTERN) then
		return "decimals", M.integer(option, 0, registry.limits.number_max_decimals, position)
	end
	if not option:match(LANGUAGE_PATTERN) then return nil end
	local known = kind == "number_format" and Numbers.locale(registry, option)
		or kind == "number_words" and NumberWords.words_for(registry, option)
	return known and "language" or nil, option
end

--- Reads the options of the number filters into the node: a language, the mark
--- that writes the decimals (`dot`, `comma`) and, for `number`, a decimal count.
function M.number_options(registry, node, kind, text, position)
	if text == "" then return end
	for _, option in ipairs(Util.split(text, ",")) do
		local slot, value = number_option(registry, kind, option, position)
		if not slot or node[slot] ~= nil then M.fail("bad_argument", position, node.name) end
		node[slot] = value
	end
end

--- Checks a relative path under the personal folder.
function M.relative_path(registry, text, position)
	local clean = Util.unescape_tag(text)
	if clean == "" or Util.length(clean) > registry.limits.relative_path_max_chars or clean:find("[%c\\:]") or clean:sub(1, 1) == "/"
		or clean:sub(1, 1) == "~" then M.fail("bad_argument", position) end
	for _, segment in ipairs(Util.split(clean, "/")) do
		if segment == "" or segment == "." or segment == ".." then M.fail("bad_argument", position) end
	end
	return clean
end

--- Checks an http(s) URL literal.
function M.url(text, position)
	local clean = Util.literal(text)
	if not (clean:match("^https?://[^%s]+$")) then M.fail("bad_argument", position) end
	return clean
end

--- Reads the `#category` of a draw: any text of one line after the `#`.
function M.category_of(registry, text, name, position)
	local category = Util.trim(text:sub(2))
	if text:sub(1, 1) ~= "#" or category == "" or category:find("%c")
		or Util.length(category) > registry.limits.category_max_chars then M.fail("bad_argument", position, name) end
	return category
end

--- Splits a raw list argument into literal options.
function M.choices(text, separator, position)
	local options = {}
	for _, piece in ipairs(Util.split(text, separator)) do options[#options + 1] = Util.literal(piece) end
	if #options < 1 then M.fail("bad_argument", position) end
	return options
end

return M
