--- _shared/hotstrings/engine/template/parser.lua

--- ==============================================================================
--- MODULE: Hotstring Template Parser
--- DESCRIPTION:
--- Parses the `output` of a `template = true` hotstring into a tree of parts:
--- literal text, variables with their filters, key presses, waits and the block
--- constructs (`{repeat:N}`, `{if:...}`). Every defect (an unknown name, a bad
--- argument, an unbalanced brace, an unclosed block) is returned as a refusal
--- from the closed vocabulary of the registry, with the 1-based code point
--- position of the offending tag, so the editor can show it and the loader can
--- refuse the entry once.
---
--- FEATURES & RATIONALE:
--- 1. Opt-in per entry: `{{` and `}}` are literal braces, and nothing here runs
---    for an entry without `template = true`.
--- 2. Two escape layers: a backslash protects `{ } | , : = ~` inside a tag; the
---    text arguments then decode `\\`, `\n` and `\t`, a regex keeps its own.
--- 3. No nesting of variables inside arguments in v1: an argument is a literal.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Regex = require("hotstrings.engine.template.regex")
local Calc = require("hotstrings.engine.template.calc")
local Datetime = require("hotstrings.engine.template.datetime")
local TableUtil = require("core.text.engine.table_util")

local M = {}

local NAME_PATTERN = "^[A-Za-z0-9_]+$"
local WORKFLOW_ID_PATTERN = "^[A-Za-z0-9_-]+$"
local MILLISECONDS_PER_SECOND = 1000
local INTEGER_PATTERN = "^%d+$"
local FILTERABLE_FAMILY = { text = true, time = true, generators = true }
-- Variables that act on the keyboard, the clipboard or the desktop.
local ACTIONS = {
	key = true, enter = true, tab = true, wait = true, sleep = true, paste = true, notify = true,
	beep = true, open = true, workflow = true, ask = true, click = true,
}
-- Variables whose argument is the rest of the tag, verbatim.
local RAW_ARGUMENT = { text = true, name_value = true, condition = true, choices_pipe = true, url = true }
local DURATION_UNITS = { ms = 1, s = MILLISECONDS_PER_SECOND }





-- =============================================
-- =============================================
-- ======= 1/ Refusals =========================
-- =============================================
-- =============================================

--- Aborts the parse with one refusal (caught by `M.parse`).
local function fail(reason, position, name)
	error({ refusal = { ok = false, reason = reason, pos = position, name = name } }, 0)
end

--- Reads a bounded decimal integer, or refuses.
local function integer(text, low, high, position, reason)
	if not text or not text:match(INTEGER_PATTERN) or #text > 9 then fail(reason or "bad_argument", position) end
	local value = tonumber(text)
	if value < low or value > high then fail(reason or "bad_argument", position) end
	return value
end

--- Reads a name (`counter` and local variable names).
local function name_of(registry, text, position)
	if not text or not text:match(NAME_PATTERN) or #text > registry.limits.name_max_chars then fail("bad_argument", position) end
	return text
end





-- =============================================
-- =============================================
-- ======= 2/ Arguments ========================
-- =============================================
-- =============================================

--- Parses a duration: `500`, `500ms`, `2s`, `1.5s`; returns milliseconds.
local function duration(text, position)
	local number, unit = text:match("^(%d+%.?%d*)(%a*)$")
	if not number or number:sub(-1) == "." then fail("bad_duration", position) end
	if unit == "" then unit = "ms" end
	if not DURATION_UNITS[unit] or (unit == "ms" and number:find(".", 1, true)) then fail("bad_duration", position) end
	local value = math.floor(tonumber(number) * DURATION_UNITS[unit] + 0.5)
	if value < 1 then fail("bad_duration", position) end
	return value
end

--- Parses a key chord `ctrl+shift+left*3` into modifiers, key and repeat count.
local function chord(registry, text, position)
	local body, count = text, 1
	local stem, times = text:match("^(.-)%*(%d+)$")
	if stem then body, count = stem, integer(times, 1, registry.limits.repeat_max, position, "bad_key") end
	local parts = Util.split(body, "+")
	local key = registry.data.key_aliases[parts[#parts]:lower()] or parts[#parts]:lower()
	if not registry.key[key] then fail("bad_key", position, parts[#parts]) end
	local modifiers = {}
	for index = 1, #parts - 1 do
		local modifier = registry.data.modifiers[parts[index]:lower()]
		if not modifier then fail("bad_key", position, parts[index]) end
		modifiers[modifier] = true
	end
	return { modifiers = modifiers, key = key, count = count }
end

--- Parses the argument of `date`, `time` and `datetime`: `[OFFSETS,]FORMAT`.
local function date_format(registry, text, position)
	local offsets, format = {}, text
	if text:match("^[+-]%d") then
		local head, tail = text, nil
		local comma = Util.find_unescaped(text, ",")
		if comma then head, tail = text:sub(1, comma - 1), text:sub(comma + 1) end
		local rest = head
		while rest ~= "" do
			local sign, amount, unit
			local digits_end = rest:find("%D", 2)
			if not digits_end then fail("bad_argument", position) end
			sign, amount = rest:sub(1, 1), rest:sub(2, digits_end - 1)
			local matched
			for _, candidate in ipairs(registry.data.offset_units) do
				if rest:sub(digits_end, digits_end + #candidate - 1) == candidate then matched = candidate; break end
			end
			unit = matched
			if not unit or #amount > 6 then fail("bad_argument", position) end
			local value = tonumber(amount)
			if value > registry.limits.offset_amount_max then fail("bad_argument", position) end
			offsets[#offsets + 1] = { amount = sign == "-" and -value or value, unit = unit }
			rest = rest:sub(digits_end + #unit)
			if rest ~= "" and not rest:match("^[+-]%d") then fail("bad_argument", position) end
		end
		format = tail
	end
	local tokens
	if format and format ~= "" then
		tokens = Datetime.parse_format(Util.unescape_tag(format), registry.data.date_tokens)
	end
	return { offsets = offsets, tokens = tokens }
end

--- Checks a relative path under the personal folder.
local function relative_path(registry, text, position)
	local clean = Util.unescape_tag(text)
	if clean == "" or Util.length(clean) > registry.limits.relative_path_max_chars or clean:find("[%c\\:]") or clean:sub(1, 1) == "/"
		or clean:sub(1, 1) == "~" then fail("bad_argument", position) end
	for _, segment in ipairs(Util.split(clean, "/")) do
		if segment == "" or segment == "." or segment == ".." then fail("bad_argument", position) end
	end
	return clean
end

--- Checks an http(s) URL literal.
local function url(text, position)
	local clean = Util.literal(text)
	if not (clean:match("^https?://[^%s]+$")) then fail("bad_argument", position) end
	return clean
end

--- Splits a raw list argument into literal options.
local function choices(text, separator, position)
	local options = {}
	for _, piece in ipairs(Util.split(text, separator)) do options[#options + 1] = Util.literal(piece) end
	if #options < 1 then fail("bad_argument", position) end
	return options
end





-- =============================================
-- =============================================
-- ======= 3/ Variables and filters ============
-- =============================================
-- =============================================

--- Parses one filter segment `name[:argument]`.
local function parse_filter(registry, segment, position, state)
	local colon = Util.find_unescaped(segment, ":")
	local name = colon and segment:sub(1, colon - 1) or segment
	local argument = colon and segment:sub(colon + 1) or nil
	local filter = registry.filter[name]
	if not filter then fail("unknown_filter", position, name) end
	local kind = filter.arg
	local node = { name = name, sink = filter.sink }
	if kind == "none" then
		if argument ~= nil then fail("unexpected_argument", position, name) end
		return node
	end
	if argument == nil then fail("missing_argument", position, name) end
	if kind:match("^int_") then
		local low, high = kind:match("^int_(%d+)_(%d+)$")
		node.n = integer(argument, tonumber(low), tonumber(high), position)
	elseif kind == "replace" or kind == "between" then
		local pieces = Util.split(argument, ",")
		if #pieces ~= 2 or (kind == "replace" and pieces[1] == "") then fail("bad_argument", position, name) end
		node.first, node.second = Util.literal(pieces[1]), Util.literal(pieces[2])
	elseif kind == "regex" then
		node.program = Regex.compile(Util.unescape_tag(argument), registry.limits.regex_quantifier_max)
		if not node.program or argument == "" then fail("bad_regex", position, name) end
	elseif kind == "text" then
		node.text = Util.literal(argument)
	elseif kind == "pad" then
		local pieces = Util.split(argument, ",")
		node.n = integer(pieces[1], 1, 999, position)
		node.text = "0"
		if #pieces > 2 then fail("bad_argument", position, name) end
		if pieces[2] then
			node.text = Util.literal(pieces[2])
			if Util.length(node.text) ~= 1 then fail("bad_argument", position, name) end
		end
	elseif kind == "name" then
		node.name_arg = name_of(registry, argument, position)
		state.locals[node.name_arg] = true
	end
	return node
end

--- Parses `name[:argument][|filter...]` into a variable node.
--- Blocks and `else` are handled by the caller.
local function parse_variable(registry, body, position, state)
	local limit = Util.find_unescaped(body, ":|")
	local name = limit and body:sub(1, limit - 1) or body
	if name == "" then fail("empty_tag", position) end
	local variable = registry.var[name]
	if not variable or not name:match("^[a-z_]+$") then fail("unknown_variable", position, name) end
	if state.os and variable.os[state.os] == "no" then fail("unavailable_on_os", position, name) end
	local separator = limit and body:sub(limit, limit) or nil
	local rest = limit and body:sub(limit + 1) or nil
	local argument, filters
	if separator == ":" then
		if RAW_ARGUMENT[variable.arg] then argument, filters = rest, {}
		else
			local pieces = Util.split(rest, "|")
			argument, filters = pieces[1], {}
			for position_index = 2, #pieces do filters[#filters + 1] = pieces[position_index] end
		end
	elseif separator == "|" then
		filters = Util.split(rest, "|")
	else
		filters = {}
	end
	local kind = variable.arg
	local node = { t = "var", name = name, pos = position, filters = {} }
	if kind == "none" then
		if argument ~= nil then fail("unexpected_argument", position, name) end
	elseif argument == nil then
		if variable.required then fail("missing_argument", position, name) end
	elseif argument == "" and kind ~= "text" then
		fail(variable.required and "missing_argument" or "bad_argument", position, name)
	end
	if argument ~= nil and kind ~= "none" then
		if kind:match("^int_") then
			local low, high = kind:match("^int_(%d+)_(%d+)$")
			if kind == "int_repeat" then low, high = 1, registry.limits.repeat_max end
			node.n = integer(argument, tonumber(low), tonumber(high), position)
		elseif kind == "pi_field" then
			node.field = Util.unescape_tag(argument)
			if not registry.pi_field[node.field] then fail("bad_argument", position, name) end
		elseif kind == "relpath" then node.path = relative_path(registry, argument, position)
		elseif kind == "date_format" then node.date = date_format(registry, argument, position)
		elseif kind == "random_range" then
			local low, high = argument:match("^(%d+)%-(%d+)$")
			if not low then fail("bad_argument", position, name) end
			node.min = integer(low, 0, 2147483647, position)
			node.max = integer(high, node.min, 2147483647, position)
		elseif kind == "name" then node.name_arg = name_of(registry, argument, position)
		elseif kind == "expression" then
			local clean = Util.unescape_tag(argument)
			if Util.length(clean) > registry.limits.calc_max_chars then fail("bad_expression", position, name) end
			node.expression = Calc.parse(clean)
			if not node.expression then fail("bad_expression", position, name) end
		elseif kind == "choices_pipe" then node.options = choices(argument, "|", position)
		elseif kind == "choices_comma" then node.options = choices(argument, ",", position)
		elseif kind == "chord" then node.chord = chord(registry, Util.unescape_tag(argument), position)
		elseif kind == "text" then node.text = Util.literal(argument)
		elseif kind == "duration" then node.ms = duration(Util.unescape_tag(argument), position)
		elseif kind == "workflow_id" then
			node.workflow = Util.unescape_tag(argument)
			if not node.workflow:match(WORKFLOW_ID_PATTERN) or #node.workflow > registry.limits.workflow_id_max_chars then
				fail("bad_argument", position, name)
			end
		elseif kind == "url" then node.url = url(argument, position)
		elseif kind == "name_value" then
			local equals = Util.find_unescaped(argument, "=")
			if not equals then fail("bad_argument", position, name) end
			node.name_arg = name_of(registry, argument:sub(1, equals - 1), position)
			node.text = Util.literal(argument:sub(equals + 1))
			state.locals[node.name_arg] = true
		end
		if name == "sleep" then node.ms = node.n * MILLISECONDS_PER_SECOND end
	end
	if #filters > 0 then
		if not (FILTERABLE_FAMILY[variable.family] or name == "get") or name == "choose" then
			fail("unexpected_argument", position, name)
		end
		for index, segment in ipairs(filters) do
			local filter = parse_filter(registry, segment, position, state)
			if filter.sink and index ~= #filters then fail("bad_argument", position, filter.name) end
			node.filters[#node.filters + 1] = filter
		end
	end
	return node
end

--- Parses the condition of `{if:...}`: a value, optionally compared.
local function parse_condition(registry, text, position, state)
	local operator_at = Util.find_unescaped(text, "=~")
	local left, operator, value = text, nil, nil
	if operator_at then
		operator = text:sub(operator_at, operator_at)
		left = text:sub(1, operator_at - 1)
		if operator == "=" and left:sub(-1) == "!" then
			operator, left = "!=", left:sub(1, -2)
		end
		value = Util.literal(text:sub(operator_at + 1))
	end
	local subject = parse_variable(registry, left, position, state)
	local variable = registry.var[subject.name]
	if not (FILTERABLE_FAMILY[variable.family] or subject.name == "get") then fail("bad_condition", position, subject.name) end
	for _, filter in ipairs(subject.filters) do
		if filter.sink then fail("bad_condition", position, filter.name) end
	end
	return { subject = subject, operator = operator, value = value }
end





-- =============================================
-- =============================================
-- ======= 4/ Template =========================
-- =============================================
-- =============================================

--- Whether a node acts on the keyboard, the clipboard or the desktop.
local function is_action(node)
	if node.t ~= "var" then return false end
	if ACTIONS[node.name] then return true end
	for _, filter in ipairs(node.filters) do if filter.sink then return true end end
	return false
end

--- Parses a template.
--- @param registry table From `registry.index`.
--- @param template string The entry's `output`.
--- @param options table|nil { os = "windows"|"macos"|"linux" } checks availability when given.
--- @return table result { ok = true, nodes } or { ok = false, reason, pos, name }
function M.parse(registry, template, options)
	local state = { os = options and options.os, locals = {} }
	local ok, result = pcall(function()
		if Util.length(template) > registry.limits.template_max_chars then fail("template_too_long", 1) end
		local root = {}
		local stack = { { kind = "root", list = root } }
		local cursor_position
		local text_buffer = {}
		local index, size = 1, #template

		local function emit(node)
			local frame = stack[#stack]
			if cursor_position and is_action(node) then fail("cursor_not_last", node.pos, node.name) end
			frame.list[#frame.list + 1] = node
		end
		local function flush()
			if #text_buffer > 0 then
				local frame = stack[#stack]
				frame.list[#frame.list + 1] = { t = "text", s = table.concat(text_buffer) }
				text_buffer = {}
			end
		end

		while index <= size do
			local character = template:sub(index, index)
			local following = template:sub(index + 1, index + 1)
			if character == "{" and following == "{" then
				text_buffer[#text_buffer + 1] = "{"
				index = index + 2
			elseif character == "}" and following == "}" then
				text_buffer[#text_buffer + 1] = "}"
				index = index + 2
			elseif character == "}" then
				fail("unbalanced_brace", Util.position(template, index))
			elseif character == "{" then
				local position = Util.position(template, index)
				local scan, closing = index + 1, nil
				while scan <= size do
					local current = template:sub(scan, scan)
					if current == "\\" then scan = scan + 2
					elseif current == "}" then closing = scan; break
					elseif current == "{" then break
					else scan = scan + 1 end
				end
				if not closing then fail("unbalanced_brace", position) end
				flush()
				local body = template:sub(index + 1, closing - 1)
				index = closing + 1
				if body == "" then fail("empty_tag", position) end
				local frame = stack[#stack]
				local head = body:match("^[a-z_/]*")
				local after = body:sub(#head + 1)
				if head == "/repeat" or head == "/if" then
					if after ~= "" then fail("unexpected_argument", position, head) end
					if frame.kind ~= head:sub(2) then fail("unexpected_block_end", position, head) end
					stack[#stack] = nil
				elseif head == "else" then
					if after ~= "" then fail("unexpected_argument", position, head) end
					if frame.kind ~= "if" or frame.in_else then fail("unexpected_block_end", position, head) end
					frame.in_else = true
					frame.list = frame.node.no
				elseif head == "repeat" or head == "if" then
					if #stack - 1 >= registry.limits.nesting_max then fail("nesting_too_deep", position, head) end
					local node = { t = head, pos = position }
					if head == "repeat" then
						if after:sub(1, 1) ~= ":" then fail("missing_argument", position, head) end
						node.n = integer(Util.unescape_tag(after:sub(2)), 1, registry.limits.repeat_max, position)
						node.body = {}
						emit(node)
						stack[#stack + 1] = { kind = "repeat", node = node, list = node.body, pos = position }
					else
						if after:sub(1, 1) ~= ":" then fail("missing_argument", position, head) end
						if state.os and registry.var["if"].os[state.os] == "no" then fail("unavailable_on_os", position, head) end
						node.condition = parse_condition(registry, after:sub(2), position, state)
						node.yes, node.no = {}, {}
						emit(node)
						stack[#stack + 1] = { kind = "if", node = node, list = node.yes, pos = position }
					end
				else
					local node = parse_variable(registry, body, position, state)
					if node.name == "cursor" then
						if cursor_position then fail("duplicate_cursor", position) end
						for _, open in ipairs(stack) do
							if open.kind == "repeat" then fail("cursor_not_last", position, "cursor") end
						end
						cursor_position = position
					end
					emit(node)
				end
			else
				local stop = template:find("[{}]", index) or (size + 1)
				text_buffer[#text_buffer + 1] = template:sub(index, stop - 1)
				index = stop
			end
		end
		flush()
		if #stack > 1 then fail("unclosed_block", stack[#stack].pos, stack[#stack].kind) end
		if TableUtil.count(state.locals) > registry.limits.locals_max then fail("too_many_locals", 1) end
		return root
	end)
	if ok then return { ok = true, nodes = result } end
	if type(result) == "table" and result.refusal then return result.refusal end
	error(result, 0)
end

return M
