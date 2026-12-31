--- common/dictionary/engine/words/data/word_file.lua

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
--- How many lines are read between two calls of the step a caller gives.
local LINES_SLICE = 8192
--- How many bytes written in hexadecimal are read between two calls of that step.
local HEX_SLICE = 4096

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
function M.lines(file, from, to, step)
	local starts = {}
	local n = 0
	local at = from
	while at <= to do
		n = n + 1
		starts[n] = at
		at = find(file, "\n", at, true) + 1
		if step and n % LINES_SLICE == 0 then step() end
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
function M.hexadecimal(file, from, to, step)
	local digits = sub(file, from, to):gsub("\n", "")
	local parts = {}
	for at = 1, #digits, 2 * HEX_SLICE do
		local piece = sub(digits, at, at + 2 * HEX_SLICE - 1)
		parts[#parts + 1] = piece:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end)
		if step then step() end
	end
	return table.concat(parts)
end

--- The lines « class TAB places in base 36 » of the nouns (word-nouns.cjs): the letters of the classes of each word,
--- by place, and those of every class.
function M.nouns(file, from, to, count)
	local found, classes = {}, ""
	local at = from
	while at < to do
		local stop = M.line_end(file, at)
		local class = sub(file, at, at)
		if sub(file, at + 1, at + 1) ~= "\t" then error("a class of nouns is one letter", 3) end
		classes = classes .. class
		for token in sub(file, at + 2, stop):gmatch("[^ ]+") do
			local place = tonumber(token, 36)
			if place >= count then error("a noun at place " .. place .. " of " .. count .. " words", 3) end
			found[place] = (found[place] or "") .. class
		end
		at = stop + 2
	end
	return found, classes
end

return M
