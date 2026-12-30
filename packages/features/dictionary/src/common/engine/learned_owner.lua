--- _shared/dictionary/engine/learned_owner.lua

--- ==============================================================================
--- MODULE: Learned Words, Owned By A Lua Driver (Shared)
--- DESCRIPTION:
--- What macOS and Linux hold of the words the user types often (learned.lua): the
--- dictionary layer teaches it each word left as typed, asks it for the end of a
--- word and leaves the user's own words alone; its page lists, adds and forgets them.
--- Windows has its twin in dictionary/engine/learned_words.ahk; the three replay
--- _shared/tests/corpus/dictionary/learned_typing_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is learned before the words kept are read: a word typed meanwhile would
---    be lost, or the file written over. A file that cannot be read is kept as it is
---    and the words of the session last until the program stops, unless the user
---    forgets them all.
--- 2. Written once the user stops typing: sealing thousands of words takes longer
---    than a key may wait.
--- 3. A word is never logged. The caller asks nothing in a password field, a private
---    window or an application left out.
--- ==============================================================================

local M = {}

local Charset = require("dictionary.engine.charset")
local File = require("dictionary.engine.learned_file")
local Learned = require("dictionary.engine.learned")
local Logger = require("core.logger.engine.shim")
local Share = require("dictionary.engine.learned_share")

local LOG = "dictionary.learned"

--- The states the page tells apart.
M.LOADING = "loading"
M.KEPT = "kept"
M.SESSION_ONLY = "session_only"
M.UNREADABLE = "unreadable"

--- What ends a sentence, so that the next word takes a capital of its own.
local SENTENCE_ENDS = { ["."] = true, ["!"] = true, ["?"] = true, ["…"] = true, ["\n"] = true, ["\r"] = true }

local _ports, _letters, _limits = nil, nil, nil
local _memory = nil
local _state = M.LOADING
local _listener = nil
-- What the user chose: how many times a word is typed before it is offered, nil for constants.toml's, and the words
-- never offered, a set in lower case.
local _times, _hidden = nil, {}
-- The write that waits for the end of the typing, and whether one is due.
local _writing, _unsaved = nil, false

--- What a word may be, with the user's own number of times.
local function apply_times()
	if _ports == nil then return end
	_limits = {}
	for name, value in pairs(_ports.limits) do _limits[name] = value end
	if _times ~= nil then _limits.times = _times end
end

--- @param ports table { letters = charset.lua's, limits = constants.toml [learned],
---   day() -> integer, file = learned_file.lua's, after(seconds, fn) -> handle, cancel(handle),
---   save_after_sec = number }
function M.init(ports)
	if _ports ~= nil then error("the learned words are already initialized", 2) end
	for _, name in ipairs({ "day", "after", "cancel" }) do
		if type(ports[name]) ~= "function" then error("the learned words need the port " .. name, 2) end
	end
	for _, name in ipairs({ "times", "shortest", "longest", "most_words", "most_pairs", "most_addresses", "usual_times" }) do
		if type(ports.limits[name]) ~= "number" then error("the learned words need the limit " .. name, 2) end
	end
	Logger.start(LOG, "Learned words loading…")
	_ports, _letters = ports, ports.letters
	apply_times()
	ports.file:load(function(state, text)
		local memory = state == File.READ and Learned.load(_letters, text) or nil
		_memory = memory or Learned.create()
		if memory or state == File.ABSENT then
			_state = M.KEPT
			Logger.success(LOG, "Learned words loaded (%d).", #Learned.known(_memory, _limits))
		else
			_state = M.UNREADABLE
			Logger.error(LOG, "The learned words kept could not be read (%s): the file stays, nothing is written over it.",
				state == File.READ and "damaged" or tostring(text))
		end
	end)
end

--- How many times a word is typed before it is offered; the user's choice. Before init() too.
--- @param times integer
function M.set_times(times)
	if type(times) ~= "number" then error("the learned words need how many times a word is typed", 2) end
	_times = times
	apply_times()
end

--- The words never offered, though the user typed them: the coarse ones, when the user hides them.
--- @param words table Set of lower-case words.
function M.hide(words)
	_hidden = words
end

--- Whether init() ran.
--- @return boolean
function M.is_initialized()
	return _ports ~= nil
end

--- Whether the words kept are read, so that others can be learned.
--- @return boolean
function M.is_ready()
	return _memory ~= nil
end

--- What a word may be: constants.toml [learned].
--- @return table
function M.limits()
	if _limits == nil then error("the learned words are not initialized", 2) end
	return _limits
end

--- What becomes of the words: M.LOADING, M.KEPT, M.SESSION_ONLY or M.UNREADABLE.
--- @return string
function M.state()
	return _state
end

--- Names the one listener of the user's own choices: a word kept or forgotten.
--- @param listener function (word|nil for every word, kept boolean)
function M.follow(listener)
	if type(listener) ~= "function" then error("the learned words need their listener", 2) end
	_listener = listener
end

--- Writes the words now, when some are not written.
function M.save()
	if _writing then _ports.cancel(_writing) end
	_writing = nil
	if not _unsaved or _state == M.UNREADABLE then return end
	_unsaved = false
	Learned.trim(_memory, _limits)
	_ports.file:save(Learned.save(_memory), function(ok, reason)
		if ok then
			_state = M.KEPT
			return
		end
		if _state ~= M.SESSION_ONLY then
			Logger.warn(LOG, "The learned words are not written: %s. They last until the program stops.", tostring(reason))
		end
		_state = M.SESSION_ONLY
	end)
end

--- Writes the words once nothing changed for a moment.
local function save_later()
	_unsaved = true
	if _writing then _ports.cancel(_writing) end
	_writing = _ports.after(_ports.save_after_sec, function()
		_writing = nil
		M.save()
	end)
end

--- The word before the one typed, and whether that one starts a sentence.
--- @param text string What comes before the word, up to the start of the line or of what was seen.
--- @return string before, boolean starts_sentence
function M.context_of(text)
	local chars = Charset.chars(text)
	local at = #chars
	while chars[at] == " " do at = at - 1 end
	if at == 0 or SENTENCE_ENDS[chars[at]] then return "", true end
	-- Only a space joins two words: « (word » and « word, word » are no pair
	if at ~= #chars - 1 then return "", false end
	local first = at
	while first >= 1 and _letters.to_lower[chars[first]] do first = first - 1 end
	return table.concat(chars, "", first + 1, at), false
end

--- A word was left as typed: at an end of word, where learning is allowed.
--- @param text string What comes before the word.
--- @param word string
function M.learn(text, word)
	if not _memory then return end
	local before, starts_sentence = M.context_of(text)
	Learned.learn(_memory, _limits, _letters, before, word, starts_sentence, _ports.day())
	save_later()
end

--- Keeps a word the user chose: a correction taken back, or a word added on the page.
--- @param word string
--- @return boolean kept False for what cannot be a word.
function M.keep(word)
	if not _memory then return false end
	Learned.keep(_memory, _limits, _letters, word, _ports.day())
	-- The user's own choice of the word: it may be proposed again.
	Share.allow(_memory, _letters, word)
	if not Learned.owns(_memory, _limits, _letters, word) then return false end
	save_later()
	if _listener then _listener(word, true) end
	return true
end

--- Forgets one word.
--- @param word string
function M.forget(word)
	if not _memory then return end
	Learned.forget(_memory, _letters, word)
	_unsaved = true
	M.save()
	if _listener then _listener(word, false) end
end

--- Forgets every word and deletes their file, one that could not be read too.
--- @return boolean forgotten False when the file could not be deleted: nothing is forgotten then.
function M.forget_all()
	if not _memory then return false end
	if not _ports.file:remove() then
		Logger.error(LOG, "The file of the learned words could not be deleted: nothing is forgotten.")
		return false
	end
	if _writing then _ports.cancel(_writing) end
	_memory, _writing, _unsaved, _state = Learned.create(), nil, false, M.KEPT
	Logger.info(LOG, "Every learned word was forgotten.")
	if _listener then _listener(nil, false) end
	return true
end

--- Whether a text may be proposed: no word of it is one the user never wants.
--- @param text string
--- @return boolean
function M.proposes(text)
	return _memory == nil or Share.proposes(_memory, _letters, text)
end

--- The words never to propose, in small letters.
--- @return table List of words.
function M.never()
	local words = {}
	for index, entry in ipairs(_memory and Share.never(_memory) or {}) do words[index] = entry.word end
	return words
end

--- Never proposes a word again, one never typed too.
--- @param word string
--- @return boolean False for what cannot be a word.
function M.ban(word)
	if not _memory or not Share.ban(_memory, _limits, _letters, word) then return false end
	_unsaved = true
	M.save()
	return true
end

--- Lets a word be proposed again.
--- @param word string
function M.allow(word)
	if not _memory then return end
	Share.allow(_memory, _letters, word)
	_unsaved = true
	M.save()
end

--- The file that carries the words to another keyboard.
--- @return string
function M.text()
	return _memory and Share.text(_memory, _letters) or ""
end

--- Merges the file of another keyboard into the words, and writes them.
--- @param text string The file, UTF-8.
--- @return string refusal Why nothing of it was read, "" when it was.
--- @return table brought learned_share.lua's Brought, with the lines refused.
function M.bring(text)
	local file = Share.read(_limits, _letters, text, _limits.usual_times)
	local brought = Share.merge(_memory, _limits, _letters, file, _ports.day())
	Logger.info(LOG, "Words brought by a file: %d added, %d raised, %d never proposed, %d known, %d refused, %d without room%s.",
		brought.added, brought.raised, brought.never, brought.known, file.refused, brought.full,
		file.refusal == "" and "" or " (" .. file.refusal .. ")")
	if brought.added + brought.raised + brought.never > 0 then
		_unsaved = true
		M.save()
	end
	return file.refusal, { added = brought.added, raised = brought.raised, never = brought.never, known = brought.known,
		full = brought.full, refused = file.refused }
end

--- Whether a word is the user's own: it is never corrected.
--- @param word string
--- @return boolean
function M.owns(word)
	return _memory ~= nil and Learned.owns(_memory, _limits, _letters, word)
end

--- The first word a list gives that may be shown.
--- @param list function (most) -> words, best first.
local function first_shown(list)
	local first_will_do = next(_hidden) == nil and next(_memory.never) == nil
	for _, word in ipairs(list(first_will_do and 1 or _limits.most_words)) do
		if not _hidden[table.concat(Charset.lower_chars(_letters, Charset.chars(word)))] and M.proposes(word) then return word end
	end
	return nil
end

--- The word typed most often that begins with what is typed, or nil.
--- @param typed string
--- @return string|nil
function M.ending(typed)
	return _memory and first_shown(function(most) return Learned.starting(_memory, _limits, _letters, typed, most) end) or nil
end

--- The word typed most often after the one a text ends with, one space aside, or nil.
--- @param text string What is before the cursor.
--- @return string|nil
function M.next_word(text)
	local before = _memory and M.context_of(text) or ""
	if before == "" then return nil end
	return first_shown(function(most) return Learned.following(_memory, _limits, _letters, before, most) end)
end

--- Every word learned, the most typed first.
--- @return table List of { word, times }.
function M.list()
	local list = {}
	for index, entry in ipairs(_memory and Share.known(_memory, _limits, _letters) or {}) do
		list[index] = { word = entry.word, times = entry.times }
	end
	return list
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _letters, _limits, _memory, _listener, _writing = nil, nil, nil, nil, nil, nil
	_state, _unsaved, _times, _hidden = M.LOADING, false, nil, {}
end

return M
