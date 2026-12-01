--- _shared/hotstrings/engine/template/regex.lua

--- ==============================================================================
--- MODULE: Hotstring Template Portable Regex
--- DESCRIPTION:
--- The regular expression subset of the `regex` template filter, implemented by
--- the same backtracking algorithm in Lua, JavaScript and AutoHotkey so a
--- pattern means one thing everywhere: literal characters, `.`, classes
--- (`[a-z]`, `[^0-9]`), `\d \w \s` and their negations, anchors `^ $`, groups,
--- alternation and the quantifiers `* + ? {n} {n,} {n,m}`. Everything else
--- (lazy or possessive quantifiers, `(?` groups, back-references, flags) is
--- refused when the template loads.
---
--- FEATURES & RATIONALE:
--- 1. Greedy, leftmost, first-alternative-wins: the Perl order every engine
---    shares, written out rather than delegated to a host regex so the three
---    ports cannot drift on `.`, `\w`, `\s` or on astral characters.
--- 2. Bounded work: a step budget turns a catastrophic pattern into the
---    `regex_too_complex` refusal instead of a frozen keyboard.
--- 3. The result is group 1, or the whole match when the pattern has no group,
---    and the empty text when nothing matches.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")

local M = {}

local UNBOUNDED = math.huge
local DIGIT = { { 48, 57 } }
local WORD = { { 48, 57 }, { 65, 90 }, { 97, 122 }, { 95, 95 } }
local SPACE = { { 32, 32 }, { 9, 13 } }
local SHORTHAND = { d = DIGIT, w = WORD, s = SPACE }
local CONTROL = { n = "\n", t = "\t", r = "\r" }
local COMPLEX = {}





-- =============================================
-- =============================================
-- ======= 1/ Parser ===========================
-- =============================================
-- =============================================

--- Reads a decimal count at a position; returns the number and the next index.
local function read_number(chars, index)
	local first = index
	while chars[index] and chars[index]:match("^%d$") do index = index + 1 end
	if index == first then return nil, index end
	return tonumber(table.concat(chars, "", first, index - 1)), index
end

--- Parses a brace quantifier at `index` (pointing at `{`); nil when the braces
--- are not a quantifier, so they stay literal characters.
local function brace_quantifier(chars, index)
	local low, cursor = read_number(chars, index + 1)
	if not low then return nil end
	local high = low
	if chars[cursor] == "," then
		high, cursor = read_number(chars, cursor + 1)
		high = high or UNBOUNDED
	end
	if chars[cursor] ~= "}" then return nil end
	return low, high, cursor + 1
end

--- Parses the escape after a backslash into a node, or nil on an unsupported one.
local function escape_node(letter, in_class)
	if SHORTHAND[letter] then return { t = "class", neg = false, items = SHORTHAND[letter] } end
	if not in_class and SHORTHAND[letter:lower()] and letter:match("^%u$") then
		return { t = "class", neg = true, items = SHORTHAND[letter:lower()] }
	end
	if CONTROL[letter] then return { t = "char", c = CONTROL[letter] } end
	if letter:match("^[%p ]$") then return { t = "char", c = letter } end
	return nil
end

--- Parses `[...]` at `index` (pointing after the bracket).
local function parse_class(chars, index)
	local neg = false
	if chars[index] == "^" then neg, index = true, index + 1 end
	local items, first = {}, true
	while true do
		local character = chars[index]
		if character == nil then return nil end
		if character == "]" and not first then return { t = "class", neg = neg, items = items }, index + 1 end
		first = false
		local low
		if character == "\\" then
			local node = chars[index + 1] and escape_node(chars[index + 1], true)
			if not node then return nil end
			index = index + 2
			if node.t == "class" then
				for _, item in ipairs(node.items) do items[#items + 1] = item end
			else
				low = Util.codepoint(node.c)
			end
		else
			low = Util.codepoint(character)
			index = index + 1
		end
		if low then
			local high = low
			if chars[index] == "-" and chars[index + 1] and chars[index + 1] ~= "]" then
				local upper = chars[index + 1]
				if upper == "\\" then
					local node = chars[index + 2] and escape_node(chars[index + 2], true)
					if not node or node.t ~= "char" then return nil end
					upper, index = node.c, index + 3
				else
					index = index + 2
				end
				high = Util.codepoint(upper)
				if high < low then return nil end
			end
			items[#items + 1] = { low, high }
		end
	end
end

--- Compiles a pattern into a program.
--- @param pattern string
--- @param quantifier_max integer The largest count a brace quantifier may name.
--- @return table|nil program
function M.compile(pattern, quantifier_max)
	local chars = Util.chars(pattern)
	local index, groups, failed = 1, 0, false
	local parse_alternation

	local function parse_atom()
		local character = chars[index]
		index = index + 1
		if character == "(" then
			if chars[index] == "?" then return nil end
			groups = groups + 1
			local slot = groups
			local body = parse_alternation()
			if not body or chars[index] ~= ")" then return nil end
			index = index + 1
			return { t = "group", slot = slot, node = body }
		elseif character == "[" then
			local node, following = parse_class(chars, index)
			if not node or #node.items == 0 then return nil end
			index = following
			return node
		elseif character == "." then return { t = "any" }
		elseif character == "^" then return { t = "bol" }
		elseif character == "$" then return { t = "eol" }
		elseif character == "\\" then
			local node = chars[index] and escape_node(chars[index], false)
			if not node then return nil end
			index = index + 1
			return node
		elseif character == "*" or character == "+" or character == "?" then return nil
		end
		return { t = "char", c = character }
	end

	local function parse_quantified()
		local atom = parse_atom()
		if not atom then return nil end
		local low, high, following
		local character = chars[index]
		if character == "*" then low, high, following = 0, UNBOUNDED, index + 1
		elseif character == "+" then low, high, following = 1, UNBOUNDED, index + 1
		elseif character == "?" then low, high, following = 0, 1, index + 1
		elseif character == "{" then low, high, following = brace_quantifier(chars, index) end
		if not low then return atom end
		if atom.t == "bol" or atom.t == "eol" then return nil end
		if low > quantifier_max or (high ~= UNBOUNDED and (high > quantifier_max or high < low)) then return nil end
		index = following
		local after = chars[index]
		if after == "?" or after == "+" or after == "*" then return nil end
		if after == "{" and brace_quantifier(chars, index) then return nil end
		return { t = "rep", min = low, max = high, node = atom }
	end

	local function parse_sequence()
		local items = {}
		while chars[index] and chars[index] ~= "|" and chars[index] ~= ")" do
			local item = parse_quantified()
			if not item then failed = true; return nil end
			items[#items + 1] = item
		end
		return { t = "seq", items = items }
	end

	parse_alternation = function()
		local branches = { parse_sequence() }
		if failed then return nil end
		while chars[index] == "|" do
			index = index + 1
			branches[#branches + 1] = parse_sequence()
			if failed then return nil end
		end
		if #branches == 1 then return branches[1] end
		return { t = "alt", branches = branches }
	end

	local root = parse_alternation()
	if not root or failed or index <= #chars then return nil end
	return { root = root, groups = groups }
end





-- =============================================
-- =============================================
-- ======= 2/ Matcher ==========================
-- =============================================
-- =============================================

--- Whether one character belongs to a class node.
local function in_class(node, character)
	local value = Util.codepoint(character)
	local found = false
	for _, item in ipairs(node.items) do
		if value >= item[1] and value <= item[2] then found = true; break end
	end
	return found ~= node.neg
end

--- Matches one single-character node at a position.
local function single(node, characters, index)
	local character = characters[index]
	if character == nil then return false end
	if node.t == "char" then return character == node.c end
	if node.t == "any" then return character ~= "\n" end
	return in_class(node, character)
end

--- Finds the first match of a program in a text.
--- @param program table From `compile`.
--- @param text string
--- @param max_steps integer The step budget.
--- @param max_depth integer The nesting budget (the Lua and JavaScript stacks are finite).
--- @return string|nil value Group 1 (or the whole match), "" when nothing matches.
--- @return string|nil reason "regex_too_complex" when the budget ran out.
function M.find(program, text, max_steps, max_depth)
	local characters = Util.chars(text)
	local total = #characters
	local steps, depth = 0, 0
	local captures
	local run

	local function run_node(node, index, continuation)
		steps = steps + 1
		if steps > max_steps then error(COMPLEX) end
		local kind = node.t
		if kind == "char" or kind == "any" or kind == "class" then
			if single(node, characters, index) then return continuation(index + 1) end
			return false
		elseif kind == "bol" then
			return index == 1 and continuation(index)
		elseif kind == "eol" then
			return index == total + 1 and continuation(index)
		elseif kind == "seq" then
			local function step(position, cursor)
				if position > #node.items then return continuation(cursor) end
				return run(node.items[position], cursor, function(following) return step(position + 1, following) end)
			end
			return step(1, index)
		elseif kind == "alt" then
			for _, branch in ipairs(node.branches) do
				if run(branch, index, continuation) then return true end
			end
			return false
		elseif kind == "group" then
			return run(node.node, index, function(following)
				local previous = captures[node.slot]
				captures[node.slot] = { index, following }
				if continuation(following) then return true end
				captures[node.slot] = previous
				return false
			end)
		end
		local inner = node.node
		if inner.t == "char" or inner.t == "any" or inner.t == "class" then
			local count = 0
			while count < node.max and single(inner, characters, index + count) do
				count = count + 1
				steps = steps + 1
				if steps > max_steps then error(COMPLEX) end
			end
			for taken = count, node.min, -1 do
				if continuation(index + taken) then return true end
				steps = steps + 1
				if steps > max_steps then error(COMPLEX) end
			end
			return false
		end
		local function repeat_from(count, cursor)
			if count < node.max then
				local matched = run(inner, cursor, function(following)
					if following == cursor and count >= node.min then return false end
					return repeat_from(count + 1, following)
				end)
				if matched then return true end
			end
			return count >= node.min and continuation(cursor)
		end
		return repeat_from(0, index)
	end

	run = function(node, index, continuation)
		depth = depth + 1
		if depth > max_depth then error(COMPLEX) end
		local matched = run_node(node, index, continuation)
		depth = depth - 1
		return matched
	end

	local value = ""
	local ok, failure = pcall(function()
		for start = 1, total + 1 do
			captures = {}
			local finish
			if run(program.root, start, function(following) finish = following; return true end) then
				if program.groups == 0 then
					value = table.concat(characters, "", start, finish - 1)
				elseif captures[1] then
					value = table.concat(characters, "", captures[1][1], captures[1][2] - 1)
				end
				return
			end
		end
	end)
	if not ok then
		if failure == COMPLEX then return nil, "regex_too_complex" end
		error(failure, 0)
	end
	return value
end

return M
