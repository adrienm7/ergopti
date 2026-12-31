--- hotstrings/engine/catalogue/typed_word_owner.lua

--- ==============================================================================
--- MODULE: Last Word Typed Owner (macOS)
--- DESCRIPTION:
--- Reads the last word typed from the keymap's own buffer, for a new hotstring
--- when nothing is selected and no word is at the caret. Each place that empties
--- the buffer says here, just before, what that means for the word
--- (common/hotstrings/engine/catalogue/typed_word.lua).
---
--- FEATURES & RATIONALE:
--- 1. Its state lives in CoreState: `typed_word` (the memory, absent from a state
---    whose owner keeps none), `last_typed_sec` (when the buffer last grew) and
---    `typed_word_withheld` (its text must not be proposed).
--- 2. Text typed while the focused field could not be classified is withheld: it
---    may be a password. So is personal information the driver typed.
--- 3. A lock or a sleep forgets it, whether the metrics run or not.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local TimerScheduler = require("core.events.timer_scheduler")
local TypedWord = require("hotstrings.engine.catalogue.typed_word")
local TypographyLayer = require("hotstrings.engine.dynamic.typography.layer")
local WakeWatcher = require("core.events.wake_watcher")

local LOG = "hotstrings.catalogue.typed_word"

-- What ends the session: a lock, a sleep, another user's turn.
local SESSION_ENDS = { "screensDidLock", "systemWillSleep", "sessionDidResignActive" }

-- Kept here: a native watcher nothing refers to is collected.
local _watcher = nil

--- What the last word may be read from: the buffer without its private part.
local function public_text(state)
	if state.typed_word_withheld then return "", true end
	return TypedWord.public_part(state.buffer, state.llm_private_mark, false)
end

--- Gives a state its memory.
--- @param state table CoreState.
function M.attach(state)
	if state.typed_word ~= nil then error("typed_word_owner.attach(): the state already has a memory", 2) end
	state.typed_word = TypedWord.new({
		now_ms = function() return TimerScheduler.hotstring_time() * 1000 end,
		after = function(ms, fn)
			local _, committed = TimerScheduler.after(ms / 1000, fn)
			if committed ~= true then Logger.error(LOG, "The last typed word's delay was not armed; it is refused once over.") end
		end,
	})
end

--- Says what emptying the buffer means for the last word, just before it.
--- @param state table CoreState.
--- @param caret string "here", "elsewhere" or "unsure" as for typed_word.lua,
---   "word_deleted" for Option+Backspace, "gone" when the buffer no longer reads
---   what is on screen.
local function leave(state, caret)
	-- No longer hotstring can take back text that the caret has left.
	state.longer_over, state.longer_wait = nil, nil
	local memory = state.typed_word
	if not memory then return end
	if caret == "gone" then
		memory:leave("", true, "unsure", nil)
	else
		local text, cut = public_text(state)
		local typed_ms = (state.last_typed_sec or 0) * 1000
		if caret == "word_deleted" then memory:delete_word(text, cut, typed_ms) else memory:leave(text, cut, caret, typed_ms) end
	end
	state.typed_word_withheld = false
end

--- Says what emptying the buffer means, just before it. Only "here" leaves the
--- typography rules the text that precedes the caret.
--- @param state table CoreState.
--- @param caret string As above.
function M.leave(state, caret)
	if caret ~= "here" then TypographyLayer.forget() end
	leave(state, caret)
end

--- Says the caret left the last word while the buffer keeps its text: what was
--- withheld is still in it, so it stays withheld.
--- @param state table CoreState.
--- @param caret string As for leave().
function M.leave_in_place(state, caret)
	local withheld = state.typed_word_withheld
	leave(state, caret)
	state.typed_word_withheld = withheld
end

--- Empties the hotstring buffer, once the last word is out of it.
--- @param state table CoreState.
--- @param caret string As for leave().
--- @param at_word_start boolean Whether the next run is known to start a word.
--- @param at_line_start boolean|nil Whether the caret is at the start of an empty line.
function M.empty(state, caret, at_word_start, at_line_start)
	M.leave(state, caret)
	-- The private mark describes the buffer: it goes with it.
	state.buffer, state.llm_private_mark = "", ""
	state.start_is_word_boundary = at_word_start == true
	state.start_is_line_start = at_line_start == true
end

--- Follows a Backspace the empty buffer could not take.
--- @param state table CoreState.
function M.backspace(state)
	state.longer_over, state.longer_wait = nil, nil
	if state.typed_word then state.typed_word:backspace() end
end

--- Follows a Backspace that undid an expansion: the buffer holds the trigger again.
--- @param state table CoreState.
function M.restored(state)
	if not state.typed_word then return end
	state.typed_word:restored()
	state.last_typed_sec = TimerScheduler.hotstring_time()
end

--- The last word typed, as it reads on screen.
--- @param state table CoreState.
--- @return string|nil word
function M.find(state)
	if not state.typed_word then return nil end
	local text, cut = public_text(state)
	return state.typed_word:find(text, cut, (state.last_typed_sec or 0) * 1000)
end

--- Forgets the word at each lock and sleep from now on.
--- @param state table CoreState.
--- @return boolean started
function M.start(state)
	if _watcher then return true end
	_watcher = WakeWatcher.new(function() state.typed_word:forget() end, SESSION_ENDS)
	if _watcher.start() then return true end
	Logger.error(LOG, "Lock and sleep are not watched: the last word typed is forgotten by its delay alone.")
	return false
end

--- Forgets the word and stops watching.
--- @param state table CoreState.
--- @return boolean stopped
function M.stop(state)
	if state.typed_word then state.typed_word:forget() end
	if _watcher and _watcher.stop() ~= true then return false end
	_watcher = nil
	return true
end

return M
