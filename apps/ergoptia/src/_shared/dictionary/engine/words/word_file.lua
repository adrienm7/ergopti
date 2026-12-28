--- _shared/dictionary/engine/words/word_file.lua

--- ==============================================================================
--- MODULE: Words In Context, The Word Files (Shared)
--- DESCRIPTION:
--- Reads the sections of a dictionary (build-dictionaries.cjs) or of a words
--- in context file (build-word-context.cjs) as Vocabulary.java does: the
--- lines « key TAB rest » of a section stay in the text and are found by
--- halves, by the order of their bytes.
--- ==============================================================================

local Text = require("dictionary.engine.words.text")

local M = {}

local sub, find = string.sub, string.find
local floor = math.floor
local less = Text.less

function M.header(file, name)
	local sought = "\n@" .. name
	local at = find(file, sought, 1, true)
	if not at then error("word data without @" .. name, 3) end
	local from = at + #sought
	local stop = find(file, "\n", from, true) or (#file + 1)
	return sub(file, from, stop - 1)
end

--- Where a section's lines start and end (both included, the last one a line break).
function M.section(file, name, next_name)
	local at = find(file, "\n@" .. name .. "\n", 1, true)
	local stop = at and find(file, "\n@" .. next_name .. "\n", at + 1, true)
	if not stop then error("word data cut short: no @" .. next_name .. " after @" .. name, 3) end
	return at + #name + 3, stop
end

--- The sorted lines « key TAB rest » of a section.
function M.lines(file, from, to)
	local starts = {}
	local n = 0
	local at = from
	while at <= to do
		n = n + 1
		starts[n] = at
		at = find(file, "\n", at, true) + 1
	end
	return { text = file, starts = starts }
end

--- Where the rest of a key's line starts, or nil.
function M.find_line(found, key)
	local text, starts = found.text, found.starts
	local low, high = 1, #starts
	while low <= high do
		local middle = floor((low + high) / 2)
		local at = starts[middle]
		local tab = find(text, "\t", at, true)
		local own = sub(text, at, tab - 1)
		if own == key then return tab + 1 end
		if less(own, key) then low = middle + 1 else high = middle - 1 end
	end
	return nil
end

function M.line_end(text, from)
	return (find(text, "\n", from, true) or (#text + 1)) - 1
end

--- The bytes written as two hexadecimal digits each, in as many lines as wanted.
function M.hexadecimal(file, from, to)
	local digits = sub(file, from, to):gsub("\n", "")
	return (digits:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

return M
