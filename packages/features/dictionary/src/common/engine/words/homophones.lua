--- _shared/dictionary/engine/words/homophones.lua

--- ==============================================================================
--- MODULE: Words In Context, Words That Sound The Same (Shared)
--- DESCRIPTION:
--- The words that sound the same in a language (Homophones.java): « tu peu »
--- is « tu peux », « il a manger » is « il a mangé ». The hand types one for
--- the other without a slip, so the words around tell them apart with less
--- proof than two unlike ones. A set keeps the order its words came in, as
--- Java's LinkedHashSet does.
--- ==============================================================================

local Rules = require("dictionary.engine.words.data.rules")

local M = {}
local Homophones = {}
Homophones.__index = Homophones

--- The groups of words that allow some endings alone, as context.toml names them.
M.BOUND = "bound"
M.AGREED = "agreed"
--- Joins two words that bind together: « elle_est ».
local PAIR = "_"
--- No ending at all; alone in its list, that of a plural is one too many.
local NONE = "-"
local PLURALS = { "s", "x" }




-- ===================================
-- ===================================
-- ======= 1/ Ordered sets ===========
-- ===================================
-- ===================================

local function new_set() return { list = {}, has = {} } end

local function add(set, word)
	if set.has[word] then return end
	set.has[word] = true
	set.list[#set.list + 1] = word
end

local function contains(list, value)
	for i = 1, #list do
		if list[i] == value then return true end
	end
	return false
end

local function ends_with(word, ending)
	return ending == "" or word:sub(-#ending) == ending
end

local function ends_with_any(word, endings)
	for _, ending in ipairs(endings) do
		if ends_with(word, ending) then return true end
	end
	return false
end

--- The set without a word and without what the vocabulary does not hold, as a list.
local function others(set, vocabulary, word)
	local out = new_set()
	for _, other in ipairs(set.list) do
		if other ~= word and vocabulary:place_of(other) >= 0 then add(out, other) end
	end
	return out
end




-- ===================================
-- ===================================
-- ======= 2/ Reading ================
-- ===================================
-- ===================================

--- « ["a à", "ces ses"] »: one list for each set; a dash is an ending of no letter.
local function sets(rules, key)
	local out = {}
	for _, set in ipairs(rules:texts(key)) do out[#out + 1] = Rules.split(set, " ") end
	return out
end

--- @param rules table Rules.
--- @param languages table The vocabularies words are offered in.
--- @param length function length(word): how many characters a word has.
--- @return table
function M.new(rules, languages, length)
	local self = setmetatable({
		words = {}, endings = {}, chosen = {}, allowed = {}, binding = {}, between = {}, subjects = {}, articles = {},
		stem = rules:number("correction.min_stem"), length = length,
	}, Homophones)
	for _, vocabulary in ipairs(languages) do
		local language = vocabulary.language
		local prefix = "languages." .. language .. "."
		self.words[language] = sets(rules, prefix .. "homophones")
		self.endings[language] = sets(rules, prefix .. "silent_endings")
		self.chosen[language] = sets(rules, prefix .. "chosen_endings")
		for _, group in ipairs({ M.BOUND, M.AGREED }) do
			local named = prefix .. group
			self.allowed[named] = sets(rules, named .. "_endings")
			self.binding[named] = sets(rules, named .. "_by")
			if #self.allowed[named] ~= #self.binding[named] then
				error(named .. ": as many endings as words", 2)
			end
		end
		self.between[language] = rules:texts(prefix .. "between")
		self.subjects[language] = rules:texts(prefix .. "subjects")
		self.articles[language] = rules:texts(prefix .. "articles")
	end
	return self
end




-- ===================================
-- ===================================
-- ======= 3/ Questions ==============
-- ===================================
-- ===================================

--- The words of a vocabulary that the language names as mixed up with this one: « sa » and « ça ».
--- @return table An ordered set: its list, then what it has.
function Homophones:mixed(vocabulary, word)
	local found = new_set()
	for _, set in ipairs(self.words[vocabulary.language]) do
		if contains(set, word) then
			for _, other in ipairs(set) do add(found, other) end
		end
	end
	return others(found, vocabulary, word)
end

function Homophones:ending(sets_of, vocabulary, word)
	local found = new_set()
	local length = self.length
	local word_length = length(word)
	for _, set in ipairs(sets_of[vocabulary.language]) do
		for _, ending in ipairs(set) do
			local stop = ending == NONE and "" or ending
			if ends_with(word, stop) and word_length - length(stop) >= self.stem then
				local start = word:sub(1, #word - #stop)
				for _, other in ipairs(set) do add(found, start .. (other == NONE and "" or other)) end
			end
		end
	end
	return others(found, vocabulary, word)
end

--- The words of a vocabulary that sound like this one, but for an ending nobody hears.
function Homophones:endings_of(vocabulary, word)
	local found = self:ending(self.endings, vocabulary, word)
	local chosen = self:chosen_of(vocabulary, word)
	local out = new_set()
	for _, other in ipairs(found.list) do
		if not chosen.has[other] then add(out, other) end
	end
	return out
end

--- Those that differ by an ending only who writes can choose.
function Homophones:chosen_of(vocabulary, word)
	return self:ending(self.chosen, vocabulary, word)
end

local function is_named(sets_of, word)
	for _, set in ipairs(sets_of) do
		if contains(set, word) then return true end
	end
	return false
end

--- Whether a word is a verb that helps another one.
function Homophones:binds(word, vocabulary)
	return is_named(self.binding["languages." .. vocabulary.language .. "." .. M.BOUND], word)
end

--- Whether the word before is « les » before a noun, and not after a subject: « je les mange ».
function Homophones:is_article(vocabulary, context)
	local language = vocabulary.language
	local before = context.first
	return contains(self.articles[language], context.second) and not contains(self.between[language], before)
		and not contains(self.subjects[language], before)
end

--- The word that binds this one, and the one before it, which tells more with it: « elle est parti ».
--- @return string|nil binder, string older; nil when the group has nothing to say.
function Homophones:binders(context, group, vocabulary)
	local language = vocabulary.language
	local parted = contains(self.between[language], context.second)
	local binder, older = context.second, context.first
	if parted then binder, older = context.first, context.third end
	if self:is_article(vocabulary, context) then binder, older = context.second, "" end
	if contains(self.subjects[language], context.second) and self:binds(context.first, vocabulary) then
		if group == M.AGREED then return nil, "" end
		binder = context.first
	end
	return binder, older
end

--- What one set of endings the binder allows finds: « un chiens » has one ending too many.
local function allowed_by(found, word, endings, alike)
	if contains(endings, NONE) then
		if not ends_with_any(word, PLURALS) then return end
		for _, other in ipairs(alike.list) do
			if word:sub(1, #other) == other and not ends_with_any(other, PLURALS) then add(found, other) end
		end
	elseif not ends_with_any(word, endings) then
		for _, other in ipairs(alike.list) do
			if ends_with_any(other, endings) then add(found, other) end
		end
	end
end

--- The words that sound like this one with the only ending the word before allows: « vous avez manger » is « mangé ».
--- @param group string M.BOUND for the verbs that help another one, M.AGREED for « tu », « ils », « des ».
function Homophones:after(context, group, vocabulary, word)
	local found = new_set()
	local language = vocabulary.language
	-- « on les dé… »: a word that stands between them is not the bound one.
	if contains(self.between[language], word) then return found end
	local binder, older = self:binders(context, group, vocabulary)
	if binder == nil then return found end
	local named = "languages." .. language .. "." .. group
	local binding, allowed = self.binding[named], self.allowed[named]
	-- « elle est parti » tells more than « est » alone, gender too.
	local pair = older .. PAIR .. binder
	local is_pair = is_named(binding, pair)
	if group == M.AGREED and is_named(self.binding["languages." .. language .. "." .. M.BOUND], pair) then return found end
	local alike = self:endings_of(vocabulary, word)
	if is_pair then
		for _, other in ipairs(self:chosen_of(vocabulary, word).list) do add(alike, other) end
	end
	local key = is_pair and pair or binder
	for i = 1, #binding do
		if contains(binding[i], key) then allowed_by(found, word, allowed[i], alike) end
	end
	return found
end

return M
