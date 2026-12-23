--- _shared/hotstrings/engine/catalogue/typed_word.lua

--- ==============================================================================
--- MODULE: Last Word Typed (shared by macOS and Linux)
--- DESCRIPTION:
--- The last word typed, as it reads on screen, which starts a new hotstring when
--- nothing is selected and no word is at the caret. It is read from the buffer
--- the hotstring matcher already keeps; when the driver empties that buffer, only
--- its last word is set aside here. The Windows driver mirrors this in
--- hotstrings/engine/expander/typed_word.ahk; one corpus holds the three
--- (_shared/tests/corpus/hotstrings/typed_word_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. No key reaches this module: a driver calls it when its buffer empties, or
---    on a Backspace that finds it empty. Typing costs nothing more.
--- 2. `caret` says where the caret is against the word set aside. "here": right
---    after it, so what follows continues it. "elsewhere": the word stays whole
---    whatever is deleted now. "unsure": a deletion may have changed it, and it
---    is then forgotten rather than proposed wrong.
--- 3. The buffer holds only text the driver admitted: never a password field, an
---    excluded application or a paused driver. A private expansion is left out by
---    its owner through `cut`.
--- 4. Kept in memory only, for a bounded time, and never logged.
--- ==============================================================================

local M = {}

local CaretWord = require("hotstrings.engine.catalogue.caret_word")
local Timings = require("core.timing.engine.timings")

local CARETS = { here = true, elsewhere = true, unsure = true }
local LAST_CHARACTER = "[%z\1-\127\194-\244][\128-\191]*$"

--- What a buffer gives this module once a private expansion is left out of it.
--- @param buffer string
--- @param private_text string|nil The buffer as of its last private expansion.
--- @param cut boolean Whether the buffer lost its start.
--- @return string text
--- @return boolean cut
function M.public_part(buffer, private_text, cut)
	if private_text == nil or private_text == "" then return buffer, cut end
	if private_text:sub(1, #buffer) == buffer then return "", true end
	if buffer:sub(1, #private_text) == private_text then return buffer:sub(#private_text + 1), true end
	return buffer, cut
end

local TypedWord = {}
TypedWord.__index = TypedWord

--- Creates the memory of one input owner.
--- @param options table { now_ms = fn() -> number (monotonic), after = fn(ms, fn) (runs fn once) }
--- @return table memory
function M.new(options)
	for _, name in ipairs({ "now_ms", "after" }) do
		if type(options) ~= "table" or type(options[name]) ~= "function" then
			error("typed_word.new(): " .. name .. " must be a function", 2)
		end
	end
	return setmetatable({ now_ms = options.now_ms, after = options.after, armed = false,
		keep_ms = Timings.ms("hotstrings", "editor_typed_word_keep_ms"),
		-- A longer word is proposed as nothing, as at the caret.
		max_chars = Timings.count("hotstrings", "editor_caret_context_chars") }, TypedWord)
end

--- Forgets everything typed so far, the text still in the driver's buffer
--- included: the session was locked or put to sleep, or the text is a secret.
function TypedWord:forget()
	self.kept, self.caret, self.typed_ms = nil, nil, nil
	self.forgotten_ms = self.now_ms()
end

--- Whether a text typed at a time may still be proposed.
local function is_live(self, typed_ms)
	return typed_ms > (self.forgotten_ms or -math.huge) and self.now_ms() - typed_ms < self.keep_ms
end

--- Erases the word set aside once its time is over, with one timer at most.
local function arm(self)
	if self.armed then return end
	self.armed = true
	self.after(math.max(0, self.typed_ms + self.keep_ms - self.now_ms()), function()
		self.armed = false
		if not self.kept then return end
		if is_live(self, self.typed_ms) then return arm(self) end
		self.kept, self.caret, self.typed_ms = nil, nil, nil
	end)
end

--- The text whose last word counts: what was set aside continues in the buffer
--- when the caret did not leave it.
local function joined(self, text, cut)
	if self.kept and self.caret == "here" and not cut then return self.kept .. text end
	return text
end

--- Sets the last word of the buffer aside, just before the driver empties it.
--- @param text string The buffer.
--- @param cut boolean Whether text the driver does not hold, or a secret, touches its start.
--- @param caret string "here", "elsewhere" or "unsure": where the caret is now.
--- @param typed_ms number|nil When its last character was typed; nil for an empty buffer.
function TypedWord:leave(text, cut, caret, typed_ms)
	if not CARETS[caret] then error("typed_word:leave(): unknown caret " .. tostring(caret), 2) end
	local word, _, after = nil, nil, nil
	if text ~= "" and is_live(self, typed_ms) then word, _, after = CaretWord.last(joined(self, text, cut), cut) end
	if word then
		self.kept, self.caret, self.typed_ms = word .. after, caret, typed_ms
		return arm(self)
	end
	-- Nothing new to keep: the word before it stays. Text that is no word of
	-- ours stands between the two, or the caret left: it no longer touches it.
	if not self.kept then return end
	if caret == "elsewhere" then self.caret = caret
	elseif self.caret == "here" and (caret == "unsure" or text ~= "" or cut) then self.caret = "unsure" end
end

--- Follows a Backspace the driver's buffer was too short for.
function TypedWord:backspace()
	if not self.kept or self.caret == "elsewhere" then return end
	if self.caret == "here" then
		self.kept = self.kept:gsub(LAST_CHARACTER, "")
		if CaretWord.last(self.kept, false) then return end
	end
	self.kept, self.caret, self.typed_ms = nil, nil, nil
end

--- Follows a buffer the driver gives back the text it had lost (a Backspace that
--- undoes a final expansion): what was set aside at the caret is not there any more.
function TypedWord:restored()
	if self.caret == "here" then self.kept, self.caret, self.typed_ms = nil, nil, nil end
end

--- Follows a deletion of the previous word (Ctrl+Backspace), just before the
--- driver empties its buffer: the word before the deleted one is now the last.
--- @param text string The buffer.
--- @param cut boolean As for leave().
--- @param typed_ms number As for leave().
function TypedWord:delete_word(text, cut, typed_ms)
	local whole = joined(self, text, cut)
	if whole == "" then
		if self.caret ~= "elsewhere" then self.kept, self.caret, self.typed_ms = nil, nil, nil end
		return
	end
	local _, before = CaretWord.last(whole, cut)
	typed_ms = text ~= "" and typed_ms or self.typed_ms
	if self.caret == "here" then self.kept, self.caret, self.typed_ms = nil, nil, nil end
	if before then self:leave(before, cut, "here", typed_ms) end
end

--- The last word typed.
--- @param text string The driver's buffer, "" when it is empty.
--- @param cut boolean As for leave().
--- @param typed_ms number|nil As for leave(); nil with an empty buffer.
--- @return string|nil word
function TypedWord:find(text, cut, typed_ms)
	local word, length, _ = nil, nil, nil
	if text ~= "" and is_live(self, typed_ms) then word, _, _, length = CaretWord.last(joined(self, text, cut), cut) end
	if not word and self.kept and is_live(self, self.typed_ms) then word, _, _, length = CaretWord.last(self.kept, false) end
	if not word or length > self.max_chars then return nil end
	return word
end

return M
