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
local Subjects = require("dictionary.engine.words.grammar.subjects")
local U = require("dictionary.engine.words.util")

local M = {}
local Homophones = {}
Homophones.__index = Homophones

--- The groups of words that allow some endings alone, as context.toml names them.
M.BOUND = "bound"
M.AGREED = "agreed"
--- What a subject and the verb that helps tell of the ending, gender too: « elle est partie ».
M.TOLD = "told"
--- What an article asks of the word after its noun: « des voitures rouges ».
M.GROUPED = "grouped"
--- The groups that rules of grammar make.
M.RULES = { M.BOUND, M.AGREED, M.TOLD, M.GROUPED }
--- The groups whose rules are those of another one.
local SOURCES = { [M.TOLD] = M.BOUND, [M.GROUPED] = M.AGREED }
--- No ending at all; alone in its list, that of a plural is one too many.
local NONE = "-"
local PLURALS = Subjects.PLURALS
local contains, starts_with, ends_with, ends_with_any = U.contains, U.starts_with, U.ends_with, U.ends_with_any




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
--- @param nouns table Subjects: the nouns read as pronouns.
--- @return table
function M.new(rules, languages, length, nouns)
	local self = setmetatable({
		words = {}, endings = {}, chosen = {}, told = {}, agreed_forms = {}, other = {}, unchanged = {}, allowed = {}, binding = {},
		object_endings = {}, object_by = {}, object_not_after = {},
		between = {}, pronouns = {}, subjects = {}, articles = {},
		stem = rules:number("correction.min_stem"), length = length, nouns = nouns,
	}, Homophones)
	for _, vocabulary in ipairs(languages) do
		local language = vocabulary.language
		local prefix = "languages." .. language .. "."
		self.words[language] = sets(rules, prefix .. "homophones")
		self.endings[language] = sets(rules, prefix .. "silent_endings")
		self.chosen[language] = sets(rules, prefix .. "chosen_endings")
		-- The endings that tell the gender and the number, between which the words before may choose: « elles sont parties ».
		self.told[language] = sets(rules, prefix .. "told_endings")
		-- Endings that only a word before calls for, and that are no mistake elsewhere: « las casa », « mit einem neue ».
		self.agreed_forms[language] = sets(rules, prefix .. "agreed_forms")
		-- The words that agree with nothing, though they could: « elle est fort jolie ».
		self.unchanged[language] = rules:texts(prefix .. "told_not")
		-- The endings a participle takes from what was named before it, and after which words: « les photos que j’ai prises ».
		for _, name in ipairs({ "object_endings", "object_by", "object_not_after" }) do
			self[name][language] = rules:texts(prefix .. name)
		end
		-- The other endings that make another form of a word: « voiture », « voitures ».
		self.other[language] = sets(rules, prefix .. "other_endings")
		-- The pronouns that stand between a subject and its verb.
		self.pronouns[language] = rules:texts(prefix .. "conjugation_between")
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

--- Whether a participle agrees with what was named before its subject: « les photos que j’ai prises » is no « pris ».
function Homophones:agrees_with_object(vocabulary, context, word)
	local language = vocabulary.language
	if not ends_with_any(word, self.object_endings[language]) then return false end
	for i, name in ipairs(self.nouns:names(vocabulary, context, 0)) do
		-- « parce qu’on a fait »: these name nothing.
		if i > 1 and contains(self.object_by[language], name) then
			return not contains(self.object_not_after[language], context:back(i))
		end
	end
	return false
end

--- @param least integer The letters a word keeps when its ending changes.
function Homophones:ending(sets_of, vocabulary, word, least)
	return self:ending_in(sets_of[vocabulary.language], vocabulary, word, least)
end

--- The other genders and numbers of a word, by the first line that gives one: « pris » is « prises », not « pries ».
function Homophones:told_of(vocabulary, word)
	for _, set in ipairs(self.told[vocabulary.language]) do
		local found = self:ending_in({ set }, vocabulary, word, 1).list
		if #found > 0 then return found end
	end
	return {}
end

function Homophones:ending_in(sets_of, vocabulary, word, least)
	local found = new_set()
	local length = self.length
	local word_length = length(word)
	for _, set in ipairs(sets_of) do
		for _, ending in ipairs(set) do
			local stop = ending == NONE and "" or ending
			if ends_with(word, stop) and word_length - length(stop) >= least then
				local start = word:sub(1, #word - #stop)
				for _, other in ipairs(set) do add(found, start .. (other == NONE and "" or other)) end
			end
		end
	end
	return others(found, vocabulary, word)
end

--- The words of a vocabulary that sound like this one, but for an ending nobody hears.
function Homophones:endings_of(vocabulary, word)
	local found = self:ending(self.endings, vocabulary, word, self.stem)
	local chosen = self:chosen_of(vocabulary, word)
	local out = new_set()
	for _, other in ipairs(found.list) do
		if not chosen.has[other] then add(out, other) end
	end
	return out
end

--- Those that differ by an ending only who writes can choose.
function Homophones:chosen_of(vocabulary, word)
	return self:ending(self.chosen, vocabulary, word, self.stem)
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

--- The other forms of a word: its plural, its gender.
--- @return table An ordered set.
function Homophones:others_of(vocabulary, word)
	local found = self:ending(self.other, vocabulary, word, self.stem)
	for _, other in ipairs(self:ending(self.told, vocabulary, word, self.stem).list) do add(found, other) end
	for _, other in ipairs(self:chosen_of(vocabulary, word).list) do add(found, other) end
	return found
end

--- Where the word that binds this one stands, 0 for the previous one, and whether it says it alone; nil when the group
--- has nothing to say.
function Homophones:binder_at(context, group, vocabulary)
	local language = vocabulary.language
	local at = contains(self.between[language], context.second) and 1 or 0
	local is_near = self:is_article(vocabulary, context)
	if is_near then at = 0 end
	local is_agreed = group == M.AGREED or group == M.GROUPED
	if contains(self.subjects[language], context.second) and self:binds(context.first, vocabulary) then
		if is_agreed then return nil end
		at = 1
	end
	-- « il est en mauvaise posture »: a pronoun stands before its verb, so this one is none.
	if group == M.TOLD and contains(self.pronouns[language], context.second) then return nil end
	if group == M.GROUPED and (at > 0 or not self.nouns:is_plural_group(vocabulary, context)) then return nil end
	return at, is_near
end

--- The name that binds a word: « elle est parti » tells more than « est » alone, gender too, so the most words named
--- together say it.
--- @return string|nil, boolean The name, and whether it holds several words; nil when another group says it.
function Homophones:binder_of(context, group, vocabulary, at, is_near)
	-- « des voitures rouge »: what the article asks of the noun, it asks of what follows the noun.
	if group == M.GROUPED then return context.first, false end
	local binder = context:back(at)
	if is_near then return binder, false end
	local prefix = "languages." .. vocabulary.language .. "."
	local own = self.binding[prefix .. (group == M.TOLD and M.BOUND or group)]
	local bound = self.binding[prefix .. M.BOUND]
	local names = self.nouns:names(vocabulary, context, at)
	for i = #names, 2, -1 do
		if group == M.AGREED and is_named(bound, names[i]) then return nil, false end
		if is_named(own, names[i]) then return names[i], true end
	end
	return binder, false
end

--- What one set of endings the binder allows finds: « un chiens » has one ending too many.
--- @param is_group boolean Whether only an ending added to the word will do.
local function allowed_by(found, word, endings, alike, is_group)
	if contains(endings, NONE) then
		if not ends_with_any(word, PLURALS) then return end
		for _, other in ipairs(alike) do
			if starts_with(word, other) and not ends_with_any(other, PLURALS) then add(found, other) end
		end
	elseif not ends_with_any(word, endings) then
		for _, other in ipairs(alike) do
			if ends_with_any(other, endings) and (not is_group or starts_with(other, word)) then add(found, other) end
		end
	end
end

--- The words between which a group chooses: the gender and the number are told together, by endings that need not sound
--- alike (« petit », « petite »).
function Homophones:alike_of(vocabulary, word, is_told)
	if not is_told then
		local found = new_set()
		for _, other in ipairs(self:endings_of(vocabulary, word).list) do add(found, other) end
		for _, other in ipairs(self:ending(self.agreed_forms, vocabulary, word, self.stem).list) do add(found, other) end
		return found.list
	end
	local kept = {}
	for _, other in ipairs(self:told_of(vocabulary, word)) do
		-- « née » keeps one letter of its stem, but « que » is not « qu ».
		if self.length(other) > self.stem then kept[#kept + 1] = other end
	end
	return kept
end

--- The word that tells which ending this group allows, or nil when nothing before does.
function Homophones:telling(context, group, vocabulary, word)
	local language = vocabulary.language
	-- « on les dé… »: a word that stands between them is not the bound one.
	if contains(self.between[language], word) then return nil end
	local is_told = group == M.TOLD
	if is_told and contains(self.unchanged[language], word) then return nil end
	local at, is_near = self:binder_at(context, group, vocabulary)
	if at == nil then return nil end
	local binder, is_long = self:binder_of(context, group, vocabulary, at, is_near)
	if is_long ~= is_told and (is_told or group == M.BOUND) then return nil end
	return binder
end

--- The words that sound like this one with the only ending the word before allows: « vous avez manger » is « mangé ».
--- @param group string M.BOUND for the verbs that help another one, M.AGREED for « tu », « ils », « des », M.TOLD for a
---   subject and the verb that helps, M.GROUPED for an article and its noun.
function Homophones:after(context, group, vocabulary, word)
	local found = new_set()
	local binder = self:telling(context, group, vocabulary, word)
	if binder == nil then return found end
	local named = "languages." .. vocabulary.language .. "." .. (SOURCES[group] or group)
	local binding, allowed = self.binding[named], self.allowed[named]
	local alike = nil
	for i = 1, #binding do
		if contains(binding[i], binder) then
			alike = alike or self:alike_of(vocabulary, word, group == M.TOLD)
			allowed_by(found, word, allowed[i], alike, group == M.GROUPED)
		end
	end
	return found
end

return M
