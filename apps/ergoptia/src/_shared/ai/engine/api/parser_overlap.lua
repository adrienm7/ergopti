--- _shared/ai/engine/api/parser_overlap.lua

--- ==============================================================================
--- MODULE: Words A Reply Repeats
--- DESCRIPTION:
--- An untagged reply often starts by repeating the end of the typed text. This
--- finds what it repeats, so only the new words are typed.
--- Words are compared whatever blanks and punctuation surround them: French
--- typography puts no-break spaces where the person typed plain ones, so the same
--- « Bonjour » is one run of characters in the reply and three in the text.
--- Pure: it holds no state and reads no file.
--- ==============================================================================

local M = {}

local Diff = require("ai.engine.api.parser_diff")
local UnicodeCase = require("core.text.engine.unicode_case")

local OPENING, CLOSING = "«", "»"





-- =====================================
-- =====================================
-- ======= 1/ Runs Of Characters =======
-- =====================================
-- =====================================

--- @param char string One UTF-8 character.
--- @return boolean mark True for punctuation: it tells no word from another.
local function is_mark(char)
	return char == OPENING or char == CLOSING or char:match("^[%p%c]$") ~= nil
end

--- Cuts a text at its blanks, no-break ones included.
--- @param text string Valid UTF-8 text.
--- @return table runs { word, head, tail, last }: the lowercase word without its
---   marks, the marks before and after it, and its last character's index. A run
---   of marks alone has no word and is all head.
--- @return table chars Characters of the text.
local function runs_of(text)
	local chars = assert(Diff.get_chars(text), "repeated words require valid UTF-8")
	local runs, run = {}, nil
	for index, char in ipairs(chars) do
		if Diff.is_spacing_character(char) then
			run = nil
		else
			if not run then
				run = { word = "", head = "", tail = "" }
				runs[#runs + 1] = run
			end
			if not is_mark(char) then
				run.word, run.tail = run.word .. char, ""
			elseif run.word == "" then
				run.head = run.head .. char
			else
				run.tail = run.tail .. char
			end
			run.last = index
		end
	end
	for _, each in ipairs(runs) do each.word = UnicodeCase.lower(each.word) end
	return runs, chars
end

--- @param runs table
--- @return table indexes Indexes of the runs that hold a word.
local function words_of(runs)
	local indexes = {}
	for index, run in ipairs(runs) do
		if run.word ~= "" then indexes[#indexes + 1] = index end
	end
	return indexes
end

--- Tells which marks end a text after its last word.
--- @param runs table
--- @param last integer Index of the last run holding a word, 0 without any.
--- @return string marks
local function closing_marks(runs, last)
	local marks = last > 0 and runs[last].tail or ""
	for index = last + 1, #runs do marks = marks .. runs[index].head end
	return marks
end





-- =========================================
-- =========================================
-- ======= 2/ What The Reply Repeats =======
-- =========================================
-- =========================================

--- Finds the last run a reply repeats, its closing marks included.
--- @param typed table Runs of the text.
--- @param last integer Index of the last typed word.
--- @param reply table Runs of the reply.
--- @param index integer Run of the reply that repeats that word.
--- @return integer|nil last Nil when the text went on with marks the reply does not repeat.
local function repeated_end(typed, last, reply, index)
	local missing, own = closing_marks(typed, last), reply[index].tail
	if missing:sub(1, #own) == own then missing = missing:sub(#own + 1) end
	local seen, at = "", index
	while seen ~= missing and reply[at + 1] and reply[at + 1].word == "" do
		at = at + 1
		seen = seen .. reply[at].head
	end
	if seen == missing then return at end
	-- « chat ! » then « chat noir »: the reply starts a sentence of its own
	if last < #typed then return nil end
	return index
end

--- @param typed table Runs of the text.
--- @param reply table Runs of the reply.
--- @param limit integer Words of the text a reply may repeat.
--- @return integer|nil last Index of the last repeated run of the reply.
local function repeated_words(typed, reply, limit)
	local typed_words, reply_words = words_of(typed), words_of(reply)
	for count = math.min(#typed_words, #reply_words, limit), 1, -1 do
		local same = true
		for step = 1, count do
			local mine = typed[typed_words[#typed_words - count + step]].word
			if mine ~= reply[reply_words[step]].word then same = false; break end
		end
		if same then return repeated_end(typed, typed_words[#typed_words], reply, reply_words[count]) end
	end
	return nil
end

--- Tells whether the text ends on a guillemet the reply opens again.
local function repeats_opening(typed, reply)
	local words = words_of(typed)
	local marks = closing_marks(typed, words[#words] or 0)
	return reply[1] ~= nil and reply[1].head == OPENING and marks:sub(-#OPENING) == OPENING
end

--- Removes from a reply what the end of the text already holds.
--- @param text string Typed text.
--- @param reply string Untagged reply, without blanks at its ends.
--- @param limit integer Words of the text a reply may repeat.
--- @return string rest What is new. It starts with a no-break space only when
---   French typography wants one after what was typed.
function M.strip_repeated(text, reply, limit)
	local typed = runs_of(text)
	local answered, chars = runs_of(reply)
	local last = repeated_words(typed, answered, limit)
	local from
	if last then
		from = answered[last].last + 1
	elseif repeats_opening(typed, answered) then
		from = 1
		while chars[from] ~= OPENING do from = from + 1 end
		from = from + 1
	else
		return reply
	end
	local rest = table.concat(chars, "", from, #chars):gsub("%s+", " ")
	local before = Diff.get_chars(text)
	if rest:sub(1, 1) == " " or Diff.is_spacing_character(before[#before]) then
		rest = Diff.strip_leading_spacing(rest)
	end
	return rest
end

return M
