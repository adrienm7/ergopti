--- _shared/hotstrings/engine/matcher/opportunity.lua

--- ==============================================================================
--- MODULE: Missed Hotstring Opportunity (Shared)
--- DESCRIPTION:
--- Recognises a text the user just typed by hand while an active hotstring
--- produces it: « c'était » typed whole although « ct★ » exists. The reminder
--- and the strict mode of hotstrings.reminder_mode ask it once per finished
--- word. It is a reverse index from the produced text to its triggers, and a
--- pure question about the matcher's own buffer.
---
--- FEATURES & RATIONALE:
--- 1. In memory only: the index holds the active catalogue, the question reads
---    the matcher's buffer, and nothing typed is stored or logged.
--- 2. Asked only when a white space ends a word, never on a letter, so typing
---    costs nothing. A punctuation mark is judged with the white space after it:
---    « facebook » in « facebook.com » is not a finished word.
--- 3. The longest produced text wins: « c'est très bien » before « très bien ».
--- 4. The suggestion must give exactly the text typed: the trigger is offered
---    in the casing that produces it, and a trigger another rule would win is
---    not offered. Accents count; the apostrophe's and the space's spelling do
---    not, since the layout chooses them.
--- 5. Never offered: private outputs, templates, actions, outputs that press a
---    key, several lines, and a trigger that saves less than min_saved_chars.
---    One character is what a typo correction saves (« apeler » for
---    « appeler »): that would teach the mistake.
--- Mirrored by windows/hotstrings/engine/expander/opportunity.ahk, both pinned
--- to _shared/tests/corpus/hotstrings/opportunity_vectors.json.
--- ==============================================================================

local M = {}

local TextUtils = require("core.text.engine.utils_core")

-- One UTF-8 code point.
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- The values of hotstrings.reminder_mode.
M.MODE = { OFF = "off", REMINDER = "reminder", STRICT = "strict" }

-- The white spaces that finish a word, and whether the driver may erase over
-- them: Enter has submitted the line or opened another, Tab has moved the focus.
local WORD_ENDS = {
	[" "] = true, ["\194\160"] = true, ["\226\128\175"] = true,
	["\n"] = false, ["\r"] = false, ["\t"] = false,
}

-- The marks a sentence puts after a word, stripped when the text with them is
-- no output of its own (« etc. » is matched whole first).
local CLOSING_MARKS = {}
for mark in (".,;:!?…)]}\"»”’'"):gmatch(CODEPOINT) do CLOSING_MARKS[mark] = true end

-- Spellings the layout or the application chooses, not the user.
local SAME_CHARACTER = { ["’"] = "'", ["\194\160"] = " ", ["\226\128\175"] = " " }




-- ============================
-- ============================
-- ======= 1/ Index ===========
-- ============================
-- ============================

--- The text with its apostrophes and spaces in one spelling.
local function normalised(text)
	return (text:gsub(CODEPOINT, SAME_CHARACTER))
end

--- Whether a compiled entry comes before another for the same trigger.
local function outranks(candidate, holder)
	if candidate.priority ~= holder.priority then return candidate.priority > holder.priority end
	return candidate.seq < holder.seq
end

--- An exact entry owns its own spelling only; the others own every casing.
local function holder_keys(trigger)
	return { "=" .. trigger, "~" .. TextUtils.trig_fold(trigger) }
end

--- Whether an entry, typed as spelled, gives its own output.
local function owns_trigger(holders, entry)
	local best
	for _, key in ipairs(holder_keys(entry.trigger)) do
		local holder = holders[key]
		if holder and (best == nil or outranks(holder, best)) then best = holder end
	end
	return best.output == entry.output
end

--- Whether an entry's output can be recognised in typed text at all.
local function is_offerable(entry, min_saved)
	if entry.is_private or entry.opaque then return false end
	local output = entry.output
	if output == "" or output:find("[\r\n\t]") or output:find("^%s") then return false end
	return TextUtils.utf8_len(output) - TextUtils.utf8_len(entry.trigger) >= min_saved
end

--- Builds the reverse index of the active catalogue.
--- @param entries table Array of { trigger, output, mode = "exact"|"fold"|"conform",
---   priority, seq, is_private, opaque (a template, an action or an output that
---   presses a key), conflicts }. An end-character entry is one like another.
--- @param min_saved number constants.toml [hotstrings] reminder_min_saved_chars.
--- @param max_closing number constants.toml [hotstrings] reminder_max_closing_marks.
--- @return table index For M.find.
function M.build(entries, min_saved, max_closing)
	if type(entries) ~= "table" then error("opportunity.build(): entries must be a table", 2) end
	if type(min_saved) ~= "number" or min_saved < 1 then
		error("opportunity.build(): min_saved must be a positive number", 2)
	end
	if type(max_closing) ~= "number" then error("opportunity.build(): max_closing must be a number", 2) end
	-- Every entry takes part, the ones never offered included: a private rule or
	-- a mask that owns a trigger makes a lower rule of that trigger a wrong advice.
	local holders = {}
	for _, entry in ipairs(entries) do
		local key = holder_keys(entry.trigger)[entry.mode == "exact" and 1 or 2]
		if holders[key] == nil or outranks(entry, holders[key]) then holders[key] = entry end
	end
	local by_output, longest, size = {}, 0, 0
	for _, entry in ipairs(entries) do
		if is_offerable(entry, min_saved) and owns_trigger(holders, entry) then
			local text = normalised(entry.output):gsub("%s+$", "")
			local key = TextUtils.trig_fold(text)
			local bucket = by_output[key]
			if not bucket then
				bucket = {}
				by_output[key] = bucket
			end
			bucket[#bucket + 1] = { entry = entry, tlen = TextUtils.utf8_len(entry.trigger) }
			longest = math.max(longest, TextUtils.utf8_len(text))
			size = size + 1
		end
	end
	for _, bucket in pairs(by_output) do
		table.sort(bucket, function(a, b)
			if a.tlen ~= b.tlen then return a.tlen < b.tlen end
			if a.entry.priority ~= b.entry.priority then return a.entry.priority > b.entry.priority end
			return a.entry.seq < b.entry.seq
		end)
	end
	return { by_output = by_output, longest = longest, size = size, max_closing = max_closing }
end




-- ============================
-- ============================
-- ======= 2/ Question ========
-- ============================
-- ============================

--- Whether a character can finish a word: the only one worth asking M.find for.
--- @param ch string The character just typed.
--- @return boolean
function M.is_word_end(ch)
	return WORD_ENDS[ch] ~= nil
end

--- The trigger, in the casing that makes this entry type `text`, or nil.
local function trigger_giving(entry, text)
	local function gives(output)
		return output ~= nil and (normalised(output):gsub("%s+$", "")) == text
	end
	if entry.mode ~= "conform" then return gives(entry.output) and entry.trigger or nil end
	local spellings = { entry.trigger }
	for _, variants in ipairs({ TextUtils.trig_title(entry.trigger), TextUtils.trig_upper(entry.trigger) }) do
		spellings[#spellings + 1] = variants[1]
	end
	for _, trigger in ipairs(spellings) do
		if gives(TextUtils.conform_replacement(entry.output, trigger, entry.trigger)) then return trigger end
	end
	return nil
end

--- The best entry producing `text`, or nil.
local function producer(index, text, is_blocked)
	local bucket = index.by_output[TextUtils.trig_fold(text)]
	for _, candidate in ipairs(bucket or {}) do
		if not is_blocked(candidate.entry) then
			local trigger = trigger_giving(candidate.entry, text)
			if trigger then return candidate.entry, trigger end
		end
	end
	return nil
end

local function never() return false end

--- The last `count` code points of a text, oldest first.
local function tail_of(text, count)
	local reversed, stop = {}, #text
	while stop > 0 and #reversed < count do
		local start = stop
		while start > 1 and text:byte(start) >= 0x80 and text:byte(start) < 0xC0 do start = start - 1 end
		reversed[#reversed + 1] = text:sub(start, stop)
		stop = start - 1
	end
	local out = {}
	for position = #reversed, 1, -1 do out[#out + 1] = reversed[position] end
	return out
end

--- The longest text of the index that opens a word and ends at `stop`.
--- @param window table { cps, first (the first code point typed by hand), start_is_boundary }.
--- @param stop number The text's last code point.
--- @return number|nil start, table entry, string trigger
local function longest_at(index, window, stop, is_blocked)
	local cps = window.cps
	for start = math.max(window.first, stop - index.longest + 1), stop do
		local before = cps[start - 1]
		local opens = window.start_is_boundary
		if before ~= nil then opens = not TextUtils.is_hotstring_word_char(before) end
		if opens then
			local entry, trigger = producer(index, normalised(table.concat(cps, "", start, stop)), is_blocked)
			if entry then return start, entry, trigger end
		end
	end
	return nil
end

--- The hotstring the user could have typed for the text a white space just ended.
--- @param index table M.build's result.
--- @param buffer string The matcher's buffer, the white space included.
--- @param hand_typed number Its trailing code points typed by hand, without an
---   expansion, a paste, a prediction or a caret move in between.
--- @param start_is_boundary boolean Whether the buffer's start opens a word.
--- @param is_blocked function|nil (entry) -> boolean, a rule not in force here.
--- @return table|nil { trigger, typed, tail (the closing marks and the white
---   space after it), erase (code points of both), erasable (whether they may be
---   erased), entry }
function M.find(index, buffer, hand_typed, start_is_boundary, is_blocked)
	if index.size == 0 or hand_typed < 2 then return nil end
	is_blocked = is_blocked or never
	-- The text, its closing marks, the white space, and what stands before.
	local wanted = math.min(hand_typed, index.longest + index.max_closing + 1) + 1
	local cps = tail_of(buffer, wanted)
	local last = #cps
	local erasable = WORD_ENDS[cps[last]]
	if erasable == nil then return nil end
	-- The first code point is the buffer's own start, or only context.
	local window = { cps = cps, first = last < wanted and 1 or 2, start_is_boundary = start_is_boundary == true }
	local stop, closing = last - 1, 0
	while stop >= window.first do
		local start, entry, trigger = longest_at(index, window, stop, is_blocked)
		if start then
			return { trigger = trigger, typed = table.concat(cps, "", start, stop),
				tail = table.concat(cps, "", stop + 1, last), erase = last - start + 1, erasable = erasable, entry = entry }
		end
		local mark = cps[stop]
		if closing == index.max_closing or not (CLOSING_MARKS[mark] or (closing > 0 and WORD_ENDS[mark])) then return nil end
		stop, closing = stop - 1, closing + 1
	end
	return nil
end

return M
