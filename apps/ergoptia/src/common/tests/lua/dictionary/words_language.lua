--- common/tests/lua/dictionary/words_language.lua

--- ==============================================================================
--- MODULE: A Small Language For The Word Engine (Shared Tests)
--- DESCRIPTION:
--- Writes the two word files of a language from a list of words and their
--- scores, so that a test of the word engine chooses what is likely itself
--- instead of depending on the published words.
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")

local DATA = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do DATA = assert(NativePath.dirname(DATA)) end
DATA = DATA .. "/dictionary/data/"

--- The class of a word whose kind is not known, the last of the four every grammar has.
local NO_CLASS = "03"
local GRAMMAR = ("00"):rep(4 * 4 * 4)

--- @param name string A file of the shared dictionary data.
--- @return string text
function M.data(name)
	local handle = assert(io.open(DATA .. name, "rb"), "missing " .. name)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- The two files of a language.
--- @param words table { { score, word }… }
--- @param told table|nil What the files say instead: language, context_language, format, classes.
--- @return string dictionary
--- @return string context
function M.files(words, told)
	told = told or {}
	local language = told.language or "fr"
	local lines = {}
	for index, entry in ipairs(words) do lines[index] = entry[1] .. ":" .. entry[2] .. "\n" end
	local dictionary = "# words\n@format " .. (told.format or 1) .. "\n@language " .. language
		.. "\n@frequent\n@lexicon\n@accents\n@completions\n@end\n"
	local context = "# context\n@format 3\n@language " .. (told.context_language or language) .. "\n@words\n"
		.. table.concat(lines) .. "@pairs\n@triples\n@classes\n" .. NO_CLASS:rep(told.classes or #words)
		.. "\n@grammar\n" .. GRAMMAR .. "\n@nouns\n@end\n"
	return dictionary, context
end

--- The word engine of a computer that writes French with a few words.
--- @param words table As files() takes them.
--- @param rows table|nil The keys of its layout, as word_keyboards.json lists them.
--- @return table service
function M.service(words, rows)
	local Keys = require("dictionary.engine.words.data.keys")
	local service = require("dictionary.engine.words.service").new({
		charset = M.data("charset.txt"), rules = M.data("context.toml"), keys = Keys.of_rows(rows or {}),
	})
	service:add_language("fr", M.files(words))
	service:set_languages({ "fr" }, {})
	return service
end

return M
