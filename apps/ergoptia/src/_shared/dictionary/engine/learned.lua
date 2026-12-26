--- _shared/dictionary/engine/learned.lua

--- ==============================================================================
--- MODULE: Learned Words (Shared)
--- DESCRIPTION:
--- What the user types often: words, the word that follows another, and e-mail
--- addresses. macOS and Linux run this file; codegen-learned.cjs
--- writes the same decisions in AutoHotkey for Windows and in Java for Android.
---
--- FEATURES & RATIONALE:
--- 1. Pure: no file, clock, setting or log. The caller gives the day, keeps the
---    text of save() encrypted, and calls nothing in a password field, a private
---    window or a field that asks for no learning.
--- 2. A word with a digit teaches nothing, nor a number before a word: a code, a
---    card or a telephone number is never remembered.
--- 3. An address is remembered whole and apart, so it can be seen, forgotten and
---    left out of an export by itself (learned_addresses.lua): « @ » is in no word.
--- 4. Counts and dates only grow; trim() forgets the least typed and the oldest
---    in one go, away from the typing.
---
--- THE LANGUAGE OF THIS FILE:
--- typed records, lists, maps, if, while, for, functions of M and Host, and local
--- functions. The
--- generator refuses anything else, so nothing here behaves differently in
--- another language. A local table names its type with --- @type.
--- ==============================================================================

local Host = require("dictionary.engine.learned_host")

local M = {}

local FORMAT = "learned words 1"
local DIGITS = "0123456789"
-- What cannot be in a word: the file separates its fields with spaces.
local NOT_IN_WORDS = " @\t\r\n"
-- Words are found by their first letters; fewer than this typed offers nothing.
local INDEXED = 2
-- What is kept, in tenths, when there is too much.
local KEPT_TENTHS = 9

--- The letters of charset.txt, as each language holds them.
--- @class Letters

--- @class Entry
--- @field word string
--- @field fold string
--- @field before string
--- @field times integer
--- @field day integer

--- @class Memory
--- @field words map<string, Entry>
--- @field starts map<string, list<Entry>>
--- @field pairs map<string, map<string, Entry>>
--- @field word_count integer
--- @field pair_count integer
--- @field addresses list<string>

--- @class Limits
--- @field times integer
--- @field shortest integer
--- @field longest integer
--- @field most_words integer
--- @field most_pairs integer
--- @field most_addresses integer





-- =============================
-- =============================
-- ======= 1/ Entries ==========
-- =============================
-- =============================

--- Whether a text can be learned as a word.
--- @param limits Limits
--- @param text string
--- @return boolean
local function is_word(limits, text)
	local length = Host.length(text)
	return length > 0 and length <= limits.longest and not Host.has_any(text, DIGITS) and not Host.has_any(text, NOT_IN_WORDS)
end

--- An empty memory.
--- @return Memory
function M.create()
	return { words = {}, starts = {}, pairs = {}, word_count = 0, pair_count = 0, addresses = {} }
end

--- The entry of a word, made when it is new.
--- @param memory Memory
--- @param letters Letters
--- @param word string
--- @return Entry
local function word_entry(memory, letters, word)
	local known = memory.words[word]
	if known ~= nil then return known end
	local fold = Host.fold(letters, word)
	local entry = { word = word, fold = fold, before = "", times = 0, day = 0 } --- @type Entry
	memory.words[word] = entry
	memory.word_count = memory.word_count + 1
	local start = Host.first(fold, INDEXED)
	local same = memory.starts[start]
	if same == nil then
		same = {}
		memory.starts[start] = same
	end
	Host.add(same, entry)
	return entry
end

--- The entry of a word after another, made when it is new.
--- @param memory Memory
--- @param letters Letters
--- @param before string
--- @param word string
--- @return Entry
local function pair_entry(memory, letters, before, word)
	local after = memory.pairs[before]
	if after == nil then
		after = {}
		memory.pairs[before] = after
	end
	local known = after[word]
	if known ~= nil then return known end
	local entry = { word = word, fold = Host.fold(letters, word), before = before, times = 0, day = 0 } --- @type Entry
	after[word] = entry
	memory.pair_count = memory.pair_count + 1
	return entry
end





-- =============================
-- =============================
-- ======= 2/ Offering =========
-- =============================
-- =============================

--- A word with a capital first; a word that has capitals keeps its own.
--- @param letters Letters
--- @param word string
--- @return string
local function title(letters, word)
	if Host.lower(letters, word) ~= word then return word end
	return Host.upper(letters, Host.first(word, 1)) .. Host.rest(word, 1)
end

--- A word with the capitals of what is typed.
--- @param letters Letters
--- @param typed string
--- @param word string
--- @return string
function M.dress(letters, typed, word)
	local lower = Host.lower(letters, typed)
	if Host.length(typed) > 1 and typed == Host.upper(letters, typed) and typed ~= lower then
		return Host.upper(letters, word)
	end
	if Host.first(typed, 1) ~= Host.first(lower, 1) then return title(letters, word) end
	return word
end

--- The entries typed often that begin with what is typed, accents aside, the
--- most typed first.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param typed string
--- @return list<Entry>
local function begun(memory, limits, letters, typed)
	local found = {} --- @type list<Entry>
	local length = Host.length(typed)
	if length < INDEXED then return found end
	local prefix = Host.fold(letters, typed)
	local same = memory.starts[Host.first(prefix, INDEXED)]
	if same == nil then return found end
	for _, entry in ipairs(same) do
		if entry.times >= limits.times and Host.starts(entry.fold, prefix) and Host.length(entry.word) > length then
			Host.add(found, entry)
		end
	end
	Host.sort(found)
	return found
end

--- The words typed often that begin with what is typed, accents aside.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param typed string
--- @param most integer
--- @return list<string>
function M.starting(memory, limits, letters, typed, most)
	local offered = {} --- @type list<string>
	for _, entry in ipairs(begun(memory, limits, letters, typed)) do
		if #offered >= most then break end
		Host.add_new(offered, M.dress(letters, typed, entry.word))
	end
	return offered
end

--- The words that often follow another.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param before string
--- @param most integer
--- @return list<string>
function M.following(memory, limits, letters, before, most)
	local offered = {} --- @type list<string>
	local after = memory.pairs[Host.lower(letters, before)]
	if after == nil then return offered end
	local found = {} --- @type list<Entry>
	for _, entry in ipairs(Host.values(after)) do
		if entry.times >= limits.times then Host.add(found, entry) end
	end
	Host.sort(found)
	for _, entry in ipairs(found) do
		if #offered >= most then break end
		Host.add(offered, entry.word)
	end
	return offered
end

--- Every word offered, for the user to read, the most typed first.
--- @param memory Memory
--- @param limits Limits
--- @return list<Entry>
function M.known(memory, limits)
	local found = {} --- @type list<Entry>
	for _, entry in ipairs(Host.values(memory.words)) do
		if entry.times >= limits.times then Host.add(found, entry) end
	end
	Host.sort(found)
	return found
end

--- Whether a word was typed often enough to be the user's own.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param word string
--- @return boolean
function M.owns(memory, limits, letters, word)
	local entry = memory.words[word]
	if entry == nil then entry = memory.words[Host.lower(letters, word)] end
	if entry == nil then return false end
	return entry.times >= limits.times
end





-- =============================
-- =============================
-- ======= 3/ Learning =========
-- =============================
-- =============================

--- A word has just ended. The capital that starts a sentence is not its own.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param before string The word before it in the sentence, or an empty text.
--- @param word string
--- @param starts_sentence boolean
--- @param day integer
function M.learn(memory, limits, letters, before, word, starts_sentence, day)
	if not is_word(limits, word) then return end
	local own = word
	local lower = Host.lower(letters, word)
	if starts_sentence and word == title(letters, lower) then own = lower end
	if Host.length(own) >= limits.shortest then
		local entry = word_entry(memory, letters, own)
		entry.times = entry.times + 1
		entry.day = day
	end
	if starts_sentence or not is_word(limits, before) then return end
	local pair = pair_entry(memory, letters, Host.lower(letters, before), own)
	pair.times = pair.times + 1
	pair.day = day
end

--- Adds what a ledger counted of a word: it kept no sentence, so a capital that
--- started one is still there, and counted() settles it.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param word string
--- @param times integer
--- @param day integer
function M.gather(memory, limits, letters, word, times, day)
	if not is_word(limits, word) or Host.length(word) < limits.shortest then return end
	local entry = word_entry(memory, letters, word)
	entry.times = entry.times + times
	if day > entry.day then entry.day = day end
end

--- Whether the same word is typed more often in small letters or with a capital:
--- « Bonjour » starts sentences, « Pierre » is a name.
--- @param memory Memory
--- @param letters Letters
--- @param entry Entry
--- @return boolean
local function is_outdone(memory, letters, entry)
	local lower = Host.lower(letters, entry.word)
	local twin = memory.words[lower]
	if lower == entry.word then twin = memory.words[title(letters, lower)] end
	if twin == nil then return false end
	return twin.times > entry.times or (twin.times == entry.times and lower ~= entry.word)
end

--- The gathered words that begin with what is typed, the most typed first, each
--- in the one form that is typed most.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param typed string
--- @param most integer
--- @return list<Entry>
function M.counted(memory, limits, letters, typed, most)
	local found = {} --- @type list<Entry>
	for _, entry in ipairs(begun(memory, limits, letters, typed)) do
		if #found >= most then break end
		if not is_outdone(memory, letters, entry) then Host.add(found, entry) end
	end
	return found
end

--- The user took a correction back: what was typed is a word from now on.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param word string
--- @param day integer
function M.keep(memory, limits, letters, word, day)
	if not is_word(limits, word) then return end
	local entry = word_entry(memory, letters, word)
	if entry.times < limits.times then entry.times = limits.times end
	entry.day = day
end





-- =============================
-- =============================
-- ======= 4/ Forgetting =======
-- =============================
-- =============================

--- @param memory Memory
--- @param word string
local function drop_word(memory, word)
	local entry = memory.words[word]
	if entry == nil then return end
	memory.words[word] = nil
	memory.word_count = memory.word_count - 1
	local same = memory.starts[Host.first(entry.fold, INDEXED)]
	for at = 1, #same do
		if Host.item(same, at).word == word then
			Host.remove_at(same, at)
			return
		end
	end
end

--- @param memory Memory
--- @param before string
--- @param word string
local function drop_pair(memory, before, word)
	local after = memory.pairs[before]
	if after == nil then return end
	if after[word] == nil then return end
	after[word] = nil
	memory.pair_count = memory.pair_count - 1
	if #Host.values(after) == 0 then memory.pairs[before] = nil end
end

--- Every pair of words, in no order.
--- @param memory Memory
--- @return list<Entry>
local function all_pairs(memory)
	local all = {} --- @type list<Entry>
	for _, after in ipairs(Host.values(memory.pairs)) do
		for _, entry in ipairs(Host.values(after)) do Host.add(all, entry) end
	end
	return all
end

--- Every pair of words, the most typed first.
--- @param memory Memory
--- @return list<Entry>
function M.best_pairs(memory)
	local all = all_pairs(memory)
	Host.sort(all)
	return all
end

--- Forgets a word and every pair it is in, however it was written there.
--- @param memory Memory
--- @param letters Letters
--- @param word string
function M.forget(memory, letters, word)
	drop_word(memory, word)
	local lower = Host.lower(letters, word)
	for _, entry in ipairs(all_pairs(memory)) do
		if entry.before == lower or Host.lower(letters, entry.word) == lower then
			drop_pair(memory, entry.before, entry.word)
		end
	end
end

--- How many entries stay when there are too many: fewer than the most, so that
--- the next words do not start it again.
--- @param most integer
--- @return integer
local function kept(most)
	return Host.divide(most * KEPT_TENTHS, 10)
end

--- Forgets the least typed and the oldest when there is too much. Call it when
--- nobody types.
--- @param memory Memory
--- @param limits Limits
function M.trim(memory, limits)
	if memory.word_count > limits.most_words then
		local words = Host.values(memory.words)
		Host.sort(words)
		for at = kept(limits.most_words) + 1, #words do drop_word(memory, Host.item(words, at).word) end
	end
	if memory.pair_count > limits.most_pairs then
		local all = M.best_pairs(memory)
		for at = kept(limits.most_pairs) + 1, #all do
			local entry = Host.item(all, at)
			drop_pair(memory, entry.before, entry.word)
		end
	end
end





-- =============================
-- =============================
-- ======= 5/ Keeping ==========
-- =============================
-- =============================

--- The line of an entry: how often, when, then its words.
--- @param entry Entry
--- @return string
local function line(entry)
	return Host.to_text(entry.times) .. " " .. Host.to_text(entry.day) .. " " .. entry.word
end

--- Everything remembered as text, for the caller to encrypt.
--- @param memory Memory
--- @return string
function M.save(memory)
	local lines = {} --- @type list<string>
	Host.add(lines, FORMAT)
	local words = Host.values(memory.words)
	Host.sort(words)
	for _, entry in ipairs(words) do Host.add(lines, "word " .. line(entry)) end
	local all = M.best_pairs(memory)
	for _, entry in ipairs(all) do Host.add(lines, "pair " .. line(entry) .. " " .. entry.before) end
	for _, address in ipairs(memory.addresses) do Host.add(lines, "address " .. address) end
	return Host.join(lines, "\n")
end

--- Puts back a word, or a word after another, as it was remembered.
--- @param memory Memory
--- @param letters Letters
--- @param before string The word before it, in small letters, or an empty text.
--- @param word string
--- @param times integer
--- @param day integer
function M.restore(memory, letters, before, word, times, day)
	if before == "" then
		local entry = word_entry(memory, letters, word)
		entry.times = times
		entry.day = day
		return
	end
	local entry = pair_entry(memory, letters, before, word)
	entry.times = times
	entry.day = day
end

--- Reads one line of save(). A damaged one changes nothing.
--- @param memory Memory
--- @param letters Letters
--- @param line string
--- @return boolean Whether the line was understood.
local function load_line(memory, letters, line)
	local parts = Host.split(line, " ")
	local kind = Host.item(parts, 1)
	if kind == "address" and #parts == 2 then
		Host.add(memory.addresses, Host.item(parts, 2))
		return true
	end
	if #parts < 4 then return false end
	local times = Host.to_number(Host.item(parts, 2))
	local day = Host.to_number(Host.item(parts, 3))
	if times < 1 or day < 0 then return false end
	if kind == "word" and #parts == 4 then
		M.restore(memory, letters, "", Host.item(parts, 4), times, day)
		return true
	end
	if kind == "pair" and #parts == 5 then
		M.restore(memory, letters, Host.item(parts, 5), Host.item(parts, 4), times, day)
		return true
	end
	return false
end

--- What save() wrote, or nil when the text is damaged: the caller says so and
--- keeps the file, it never starts afresh over it.
--- @param letters Letters
--- @param text string
--- @return Memory?
function M.load(letters, text)
	local lines = Host.split(text, "\n")
	if Host.item(lines, 1) ~= FORMAT then return nil end
	local memory = M.create()
	for at = 2, #lines do
		if not load_line(memory, letters, Host.item(lines, at)) then return nil end
	end
	return memory
end

return M
