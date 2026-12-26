--- _shared/dictionary/engine/store.lua

--- ==============================================================================
--- MODULE: Dictionary Store (Shared)
--- DESCRIPTION:
--- Loads one language's dictionary file (_shared/dictionary/data/dictionaries/
--- <language>.txt, written by tools/build/generators/build-dictionaries.cjs) and the
--- Ergopti key neighbour table.
---
--- WHY THE FILE IS PRE-INDEXED:
--- Every ranking that does not depend on what the user types is decided by the
--- build: word frequencies, unambiguous accent restorations, completion
--- buckets in frequency order. Loading is then one pass that fills hash
--- tables; a completion bucket stays a string until a prefix first asks for
--- it, so the 30,000-word vocabulary costs nothing at load.
--- ==============================================================================

local M = {}

local FORMAT_VERSION = "1"




-- ============================================
-- ============================================
-- ======= 1/ Files ===========================
-- ============================================
-- ============================================

--- Reads a whole file.
--- @param path string
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return string
local function read_all(path, read_file)
	return assert(read_file(path), "dictionary file missing: " .. tostring(path))
end

--- Splits a string on single spaces.
--- @param text string
--- @return table
local function words_of(text)
	local out = {}
	for word in text:gmatch("[^ ]+") do out[#out + 1] = word end
	return out
end




-- ============================================
-- ============================================
-- ======= 2/ Dictionary ======================
-- ============================================
-- ============================================

--- Loads a dictionary file.
--- @param path string Absolute path of <language>.txt.
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return table { language, alphabet, count, frequent, lexicon, accents, completions }
function M.load(path, read_file)
	local text = read_all(path, read_file)
	local dict = { frequent = {}, lexicon = {}, accents = {}, completions = {} }
	local section, ended = nil, false
	-- A plain find walks the 2 MB text about twice as fast as gmatch("[^\n]+").
	local find, sub, position, length = string.find, string.sub, 1, #text
	while position <= length do
		local stop = find(text, "\n", position, true) or (length + 1)
		local line = sub(text, position, stop - 1)
		position = stop + 1
		local first = sub(line, 1, 1)
		if first == "#" then
			-- Header comment.
		elseif first == "@" then
			local key, value = line:match("^@(%S+) ?(.*)$")
			if key == "format" then
				assert(value == FORMAT_VERSION, "dictionary " .. path .. ": format " .. value .. " is not " .. FORMAT_VERSION)
			elseif key == "language" then
				dict.language = value
			elseif key == "alphabet" then
				dict.alphabet = value
			elseif key == "count" then
				dict.count = tonumber(value)
			elseif key == "end" then
				ended = true
			else
				section = key
			end
		else
			local head, rest = line:match("^([^\t]+)\t(.+)$")
			assert(head, "dictionary " .. path .. ": malformed " .. tostring(section) .. " line")
			if section == "frequent" then
				local z, frequent = tonumber(head), dict.frequent
				for word in rest:gmatch("[^ ]+") do frequent[word] = z end
			elseif section == "lexicon" then
				dict.lexicon[head] = " " .. rest .. " "
			elseif section == "accents" then
				dict.accents[head] = rest
			elseif section == "completions" then
				dict.completions[head] = rest
			end
		end
	end
	assert(ended, "dictionary " .. path .. " is truncated (no @end)")
	assert(dict.language and dict.alphabet and dict.count, "dictionary " .. path .. " has no @language, @alphabet or @count")
	return dict
end

--- Whether a lower-case word is in the dictionary. The shard of its first
--- two letters stays one string, framed by spaces at load, and is searched
--- with a plain find: splitting the largest French shard (« dé », 116 kB)
--- into a set cost up to 49 ms under LuaJIT on the keystroke that first
--- needed it, while one plain find over it costs well under a millisecond.
--- @param dict table Loaded dictionary.
--- @param word string Lower-case word.
--- @param shard_key string Its first two characters.
--- @return boolean
function M.contains(dict, word, shard_key)
	local shard = dict.lexicon[shard_key]
	if shard == nil then return false end
	return string.find(shard, " " .. word .. " ", 1, true) ~= nil
end

--- The completion bucket of a folded prefix: parallel `keys` and `words`
--- lists in frequency order, split on first use.
--- @param dict table Loaded dictionary.
--- @param prefix string Folded bucket prefix.
--- @return table|nil
function M.bucket(dict, prefix)
	local bucket = dict.completions[prefix]
	if type(bucket) == "string" then
		local keys, words = bucket:match("^([^\t]+)\t(.+)$")
		bucket = { keys = words_of(keys), words = words_of(words) }
		dict.completions[prefix] = bucket
	end
	return bucket
end




-- ============================================
-- ============================================
-- ======= 3/ Key neighbours ==================
-- ============================================
-- ============================================

--- Loads keyboard_neighbours.txt: letter → set of the letters touching it.
--- @param path string
--- @param charset table Loaded charset (to split the neighbour letters).
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return table
function M.load_neighbours(path, charset, read_file)
	local out = {}
	for line in read_all(path, read_file):gmatch("[^\n]+") do
		if line:sub(1, 1) ~= "#" then
			local letter, list = line:match("^(%S+) (%S+)$")
			assert(letter, "keyboard_neighbours.txt: malformed line « " .. line .. " »")
			local set = {}
			for _, ch in ipairs(charset.chars(list)) do set[ch] = true end
			out[letter] = set
		end
	end
	return out
end

return M
