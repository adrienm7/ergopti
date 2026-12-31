--- common/dictionary/engine/words/packed.lua

--- ==============================================================================
--- MODULE: Words In Context, The Files A Computer Downloads (Shared)
--- DESCRIPTION:
--- The words of a language that every release publishes beside the apps, the
--- same file the phone downloads (published-words.cjs of the tools): the length
--- of its dictionary on a first line, the dictionary, then its words in
--- context. A driver downloads the packed file a release lists in
--- common/dictionary/data/word_downloads.json, checks its size and SHA-256,
--- unpacks it into a file named after its digest, and gives that text here.
--- A file of an earlier version stays usable until the new one is in place.
--- ==============================================================================

local Written = require("dictionary.engine.written")

local M = {}

--- How an unpacked file is named, and a file kept as it came.
M.UNPACKED = ".txt"
local PACKED = ".gz"

--- The most an unpacked file may hold, as on the phone (Languages.UNPACKED_MOST).
M.UNPACKED_MOST = 16 * 1024 * 1024

--- How many hexadecimal digits of the digest name a file, as on the phone (Languages.NAMED).
local NAMED = 16

--- What an unpacked file of a language is named, so that no version is taken for another.
--- @param code string fr, en…
--- @param digest string The SHA-256 of the packed file, in hexadecimal.
--- @return string
function M.file_name(code, digest)
	assert(code:match("^%l%l$"), "packed words: a language code is two letters")
	assert(digest:match("^%x+$") and #digest >= NAMED, "packed words: a digest in hexadecimal")
	return Written.words_file_start(code) .. digest:sub(1, NAMED):lower() .. M.UNPACKED
end

--- What the packed file is named where it is kept as it came, unpacked each time it loads (Windows).
--- @return string
function M.packed_name(code, digest)
	return M.file_name(code, digest):sub(1, -#M.UNPACKED - 1) .. PACKED
end

--- What a next-word model of a language is named once checked (next_word.lua reads it as it is).
local function model_name(code, digest)
	assert(code:match("^%l%l$"), "packed words: a language code is two letters")
	assert(digest:match("^%x+$") and #digest >= NAMED, "packed words: a digest in hexadecimal")
	return "next-word-" .. code .. "-" .. digest:sub(1, NAMED):lower() .. ".bin"
end

--- The language of a model this module named, or nil for another file.
local function of_model_name(name)
	return name:match("^next%-word%-(%l%l)%-(%x+)%.bin$")
end

--- The files a release offers of one kind: each entry, or what it names under a key.
local function offers_of(listed, version, key, name_of)
	assert(type(listed) == "table" and type(listed.languages) == "table", "packed words: the list of the downloads")
	local out = {}
	if version == nil then return out end
	assert(type(version) == "string" and version:match("^v?%d+%.%d+%.%d+[%w%.%-]*$"), "packed words: a release version")
	-- A release is tagged with its version after a v, as the updater reads it (updater/engine/channels.lua).
	local tag = "v" .. version:gsub("^v", "")
	for _, listed_entry in ipairs(listed.languages) do
		-- Not « key and listed_entry[key] or listed_entry »: an entry without the key would offer itself.
		local entry = listed_entry
		if key then entry = listed_entry[key] end
		if entry ~= nil then
			local code = listed_entry.code
			assert(type(entry.bytes) == "number" and entry.bytes > 0, "packed words: the size of " .. tostring(code))
			assert(type(entry.sha256) == "string" and #entry.sha256 == 64, "packed words: the digest of " .. tostring(code))
			local url = listed.release_download:gsub("{tag}", tag):gsub("{asset}", entry.asset)
			out[#out + 1] = { code = code, url = url, bytes = entry.bytes, sha256 = entry.sha256:lower(),
				name = name_of(code, entry.sha256) }
		end
	end
	return out
end

--- The files a release offers, for the version a computer runs.
--- @param listed table The decoded word_downloads.json.
--- @param version string|nil The release version that runs, « 1.2.3 »; nil for a build that no release publishes.
--- @return table { { code, url, bytes, sha256, name } } in the order listed; empty without a version.
function M.offers(listed, version)
	return offers_of(listed, version, nil, M.file_name)
end

--- The next-word models a release offers, for the languages that have one (their entry's next_word).
--- @return table As offers() gives them.
local function model_offers(listed, version)
	return offers_of(listed, version, "next_word", model_name)
end

--- The two kinds of files a computer keeps for a language, as word_files.lua takes them: the words, packed, which
--- come first, and the next-word model, kept as it comes.
M.WORDS = { offers = M.offers, packed = true, what = "words", title = "Words", are = "are", again = "they are", were = "were",
	holds = function(name, code) return Written.is_words_file(name, code, M.UNPACKED) end }
M.MODELS = { offers = model_offers, packed = false, what = "next-word model", title = "The next-word model",
	are = "is", again = "it is", were = "was", holds = function(name, code) return of_model_name(name) == code end }

--- The dictionary and the words in context of an unpacked file.
--- @param text string
--- @return string|nil dictionary, string context or why it is no such file
function M.parts(text)
	if #text > M.UNPACKED_MOST then return nil, "too large" end
	local line = text:find("\n", 1, true)
	local first = line and text:sub(1, line - 1):match("^%d+$")
	if not first then return nil, "no length" end
	local length = tonumber(first)
	if line + length > #text then return nil, "cut short" end
	return text:sub(line + 1, line + length), text:sub(line + length + 1)
end

return M
