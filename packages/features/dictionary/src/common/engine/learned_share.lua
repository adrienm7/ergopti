--- common/dictionary/engine/learned_share.lua

--- ==============================================================================
--- MODULE: Learned Words, Shared Between Computers And Phones
--- DESCRIPTION:
--- The file that carries the learned words from one keyboard to another, and the words
--- never to propose, which it carries too. Written in the same small Lua as learned.lua
--- and turned into AutoHotkey and Java by the same codegen-learned.cjs.
---
--- THE FILE, plain UTF-8 text:
---   # learned words, version 1
---   word<tab>times       the times are optional in a list written by hand
---   !word                never to propose
--- Empty lines and other lines « # … », a space after the sign, say nothing, and what follows the
--- times is left for a later version. There is no date, no sentence, no pair of words, no
--- address, and no language either: a learned word has none.
---
--- FEATURES & RATIONALE:
--- 1. A merge loses nothing: the larger count stays, what this keyboard already says of a
---    word wins, and a memory that is full takes no more instead of forgetting.
--- 2. A list without its first line is an older file, or one written by hand: it is read
---    with more patience.
--- 3. « ! » begins no word: a keyboard that does not know the mark leaves the line out
---    instead of learning the word.
--- ==============================================================================

local Host = require("dictionary.engine.learned_host")
local Learned = require("dictionary.engine.learned")

local M = {}

local HEADER = "# learned words, version "
local VERSION = 1
local REMARK = "#"
local NEVER_MARK = "!"
local FIELD_END = "\t"
local CURLY = "’"
local STRAIGHT = "'"
-- What no word holds, and what may only join two parts of one.
local NOT_IN_WORDS = "0123456789 !\"#$%&()*+,./:;<=>?@[\\]^_`{|}~"
local WIDE_SIGNS = "« » “ ” „ … – — · • ¿ ¡ ° € £ § © ® ™"
local JOINING = "'-"
-- More than anyone types a word: a count beyond it comes from a damaged file.
local MOST_TIMES = 999999

--- The letters of charset.txt, as each language holds them.
--- @class Letters

--- What a file holds, before anything of it is merged.
--- @class Shared
--- @field refusal string Why nothing of it is read: "newer", "empty", or "" when it is.
--- @field refused integer The lines that say nothing it can read.
--- @field held Memory Its words and those it never proposes.

--- What a file brought.
--- @class Brought
--- @field added integer
--- @field raised integer
--- @field never integer
--- @field known integer
--- @field full integer





-- =====================================
-- =====================================
-- ======= 1/ Never To Propose =========
-- =====================================
-- =====================================

--- A word as it is looked for: in small letters, with a curly apostrophe.
--- @param letters Letters
--- @param word string
--- @return string
local function key_of(letters, word)
	return Host.join(Host.split(Host.lower(letters, word), STRAIGHT), CURLY)
end

--- Whether a text may be proposed: no word of it is one never to propose, nor what follows an apostrophe in it.
--- @param memory Memory
--- @param letters Letters
--- @param text string
--- @return boolean
function M.proposes(memory, letters, text)
	for _, word in ipairs(Host.split(key_of(letters, text), " ")) do
		if memory.never[word] ~= nil then return false end
		if memory.never[Host.rest(word, Host.find(word, CURLY))] ~= nil then return false end
	end
	return true
end

--- The words never to propose, by code point.
--- @param memory Memory
--- @return list<Entry>
function M.never(memory)
	local all = Host.values(memory.never)
	Host.sort(all)
	return all
end

--- Lets a word be proposed again.
--- @param memory Memory
--- @param letters Letters
--- @param word string
function M.allow(memory, letters, word)
	local key = key_of(letters, word)
	if memory.never[key] ~= nil then memory.never[key] = nil end
end

--- The words typed often enough, but those never to propose, the most typed first.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @return list<Entry>
function M.known(memory, limits, letters)
	-- Read before each word offered: nothing is compared while no word is left out.
	if #M.never(memory) == 0 then return Learned.known(memory, limits) end
	local shown = {} --- @type list<Entry>
	for _, entry in ipairs(Learned.known(memory, limits)) do
		if M.proposes(memory, letters, entry.word) then Host.add(shown, entry) end
	end
	return shown
end





-- =====================================
-- =====================================
-- ======= 2/ Writing The File =========
-- =====================================
-- =====================================

--- The file: every word kept, those not proposed yet too, then those never to propose.
--- @param memory Memory
--- @param letters Letters
--- @return string
function M.text(memory, letters)
	local lines = {} --- @type list<string>
	Host.add(lines, HEADER .. Host.to_text(VERSION))
	local words = Host.values(memory.words)
	Host.sort(words)
	for _, entry in ipairs(words) do
		if M.proposes(memory, letters, entry.word) then
			Host.add(lines, entry.word .. FIELD_END .. Host.to_text(entry.times))
		end
	end
	for _, entry in ipairs(M.never(memory)) do Host.add(lines, NEVER_MARK .. entry.word) end
	return Host.join(lines, "\n") .. "\n"
end





-- =====================================
-- =====================================
-- ======= 3/ Reading A File ===========
-- =====================================
-- =====================================

--- Whether a text of a file can be a word: letters of any alphabet, joined by an apostrophe or a hyphen.
--- @param limits Limits
--- @param text string
--- @return boolean
local function is_word(limits, text)
	local length = Host.length(text)
	if length < limits.shortest or length > limits.longest or Host.has_any(text, NOT_IN_WORDS) then return false end
	for _, sign in ipairs(Host.split(WIDE_SIGNS, " ")) do
		if Host.find(text, sign) > 0 then return false end
	end
	local start = Host.first(text, 1)
	return start ~= CURLY and not Host.has_any(start, JOINING)
end

--- Never proposes a word again, one never typed too.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param word string
--- @return boolean False for what cannot be a word.
function M.ban(memory, limits, letters, word)
	if not is_word(limits, word) then return false end
	Learned.never_propose(memory, key_of(letters, word))
	return true
end

--- The version a first line gives: 0 when it is none, -1 when it cannot be read.
--- @param line string
--- @return integer
local function version_of(line)
	if not Host.starts(line, HEADER) then return 0 end
	return Host.to_number(Host.rest(line, Host.length(HEADER)))
end

--- Reads one line into what the file holds.
--- @param file Memory
--- @param limits Limits
--- @param letters Letters
--- @param line string
--- @param given integer How often a word without a count was typed; 0 when each must have one it can read.
--- @param usual integer How often a word alone on its line was typed.
--- @return boolean Whether the line was understood.
local function read_line(file, limits, letters, line, given, usual)
	if Host.starts(line, NEVER_MARK) then
		local never = Host.trim_end(Host.rest(line, 1), " \t")
		if not is_word(limits, never) then return false end
		Learned.never_propose(file, key_of(letters, never))
		return true
	end
	local fields = Host.split(line, FIELD_END)
	local word = Host.trim_end(Host.item(fields, 1), " ")
	if not is_word(limits, word) then return false end
	local times = usual
	if #fields > 1 then times = Host.to_number(Host.trim_end(Host.item(fields, 2), " ")) end
	if times < 1 or times > MOST_TIMES then times = given end
	if times == 0 then return false end
	local same = file.words[word]
	if same == nil or same.times < times then Learned.restore(file, letters, "", word, times, 0) end
	return true
end

--- Reads the lines of a file, and counts those that say nothing it can read.
--- @param file Memory
--- @param limits Limits
--- @param letters Letters
--- @param lines list<string>
--- @param usual integer
--- @return integer
local function read_lines(file, limits, letters, lines, usual)
	local given = usual
	if version_of(Host.item(lines, 1)) > 0 then given = 0 end
	local refused = 0
	for _, line in ipairs(lines) do
		local kept = Host.trim_end(line, " \t")
		local silent = kept == "" or kept == REMARK or Host.starts(line, REMARK .. " ")
		if not silent and not read_line(file, limits, letters, line, given, usual) then refused = refused + 1 end
	end
	return refused
end


--- Reads a file. Nothing is merged yet: a program that does not hold the words can already tell what is wrong with it.
--- @param limits Limits
--- @param letters Letters
--- @param text string The file, decoded.
--- @param usual integer How often a word without a count was typed.
--- @return Shared
function M.read(limits, letters, text, usual)
	local shared = { refusal = "", refused = 0, held = Learned.create() } --- @type Shared
	local lines = Host.split(Host.plain_text(text), "\n")
	local version = version_of(Host.item(lines, 1))
	if version < 0 or version > VERSION then
		shared.refusal = "newer"
		return shared
	end
	shared.refused = read_lines(shared.held, limits, letters, lines, usual)
	if shared.held.word_count == 0 and #Host.values(shared.held.never) == 0 then shared.refusal = "empty" end
	return shared
end




-- =====================================
-- =====================================
-- ======= 4/ Merging ==================
-- =====================================
-- =====================================

--- Merges the words of a file, the most typed first, so that they enter before the memory is full.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param file Memory
--- @param day integer
--- @param brought Brought
local function merge_words(memory, limits, letters, file, day, brought)
	local found = Host.values(file.words)
	Host.sort(found)
	for _, entry in ipairs(found) do
		local key = key_of(letters, entry.word)
		local own = memory.words[entry.word]
		if file.never[key] == nil then
			if memory.never[key] ~= nil then
				brought.known = brought.known + 1
			elseif own == nil and memory.word_count >= limits.most_words then
				brought.full = brought.full + 1
			elseif own == nil then
				Learned.restore(memory, letters, "", entry.word, entry.times, day)
				brought.added = brought.added + 1
			elseif own.times < entry.times then
				own.times = entry.times
				brought.raised = brought.raised + 1
			else
				brought.known = brought.known + 1
			end
		end
	end
end

--- Merges the words a file never proposes, but those this keyboard proposes.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param file Memory
--- @param brought Brought
local function merge_never(memory, limits, letters, file, brought)
	local never = M.never(file)
	if #never == 0 then return end
	local proposed = {} --- @type map<string, Entry>
	for _, entry in ipairs(Learned.known(memory, limits)) do proposed[key_of(letters, entry.word)] = entry end
	local count = #Host.values(memory.never)
	for _, entry in ipairs(never) do
		if memory.never[entry.word] ~= nil or proposed[entry.word] ~= nil then
			brought.known = brought.known + 1
		elseif count >= limits.most_words then
			brought.full = brought.full + 1
		else
			Learned.never_propose(memory, entry.word)
			count = count + 1
			brought.never = brought.never + 1
		end
	end
end

--- Merges a file into what this keyboard knows.
--- @param memory Memory
--- @param limits Limits
--- @param letters Letters
--- @param file Shared What read() gave; a refused one changes nothing.
--- @param day integer Today.
--- @return Brought
function M.merge(memory, limits, letters, file, day)
	local brought = { added = 0, raised = 0, never = 0, known = 0, full = 0 } --- @type Brought
	if file.refusal ~= "" then return brought end
	-- What is proposed here is told before the words of the file join it.
	merge_never(memory, limits, letters, file.held, brought)
	merge_words(memory, limits, letters, file.held, day, brought)
	return brought
end

return M
