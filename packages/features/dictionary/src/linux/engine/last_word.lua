--- dictionary/engine/last_word.lua

--- ==============================================================================
--- MODULE: Last Word Before It Is Sent (Linux)
--- DESCRIPTION:
--- Enter, Tab and the shortcut that sends leave the line: nothing can be erased
--- once they reached the application. The word before the cursor is corrected
--- before they do, and the Backspace that follows Enter gives it back as typed.
---
--- FEATURES & RATIONALE:
--- 1. Enter is never typed again with the word given back: it may send what the
---    field holds.
--- 2. Only the very next key takes a correction back, within the window of the
---    hotstrings, in the same field and while the buffer still ends with it.
--- 3. What a shortcut leaves in the field is unknown and Tab moves elsewhere:
---    neither leaves a word to give back.
--- ==============================================================================

local M = {}

local Choices = require("dictionary.engine.choices")
local Written = require("dictionary.engine.written")
local EvdevCodes = require("platform.input.evdev_codes")
local Learned = require("dictionary.engine.learned_owner")
local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local TypedWord = require("dictionary.engine.typed_word")

local LOG = "dictionary.layer"

-- The keys that leave the line or send it, and the end of word each one is.
local SENDING_KEYS = { [EvdevCodes.KEY_ENTER] = "\n", [EvdevCodes.KEY_TAB] = "\t" }

local LastWord = {}
LastWord.__index = LastWord

--- @param layer table What the dictionary layer answers: { ports() and ledger() once started, is_ready(), words_ready(),
---   refusal(settings, field) -> why nothing is read there or nil, shipped(settings, word, app_id) -> correction|nil,
---   teach(settings, field, before, word, ended_by), undone({ word, learnable }) }
--- @return table
function M.new(layer)
	-- sent: the correction the next Backspace may take back, { typed, text, ended_by, destination, committed_ms,
	-- before, at_boundary, learnable }.
	return setmetatable({ layer = layer, sent = nil }, LastWord)
end

--- Forgets the correction that could be taken back.
function LastWord:forget() self.sent = nil end




-- ===================================
-- ===================================
-- ======= 1/ Before the key ========
-- ===================================
-- ===================================

--- The end of word a key about to reach the application is: Enter, alone or in the shortcut that sends, or Tab.
--- @param detail table The key press { code, mods }.
--- @return string|nil ended_by, boolean|nil chord Whether a shortcut sends rather than the key itself.
local function sending(detail)
	local ended_by = SENDING_KEYS[detail.code]
	if ended_by == nil then return nil end
	local mods = type(detail.mods) == "table" and detail.mods or {}
	if mods.alt or mods.altgr then return nil end
	local chord = (mods.ctrl or mods.meta) and true or false
	if ended_by == "\t" and (chord or mods.shift) then return nil end
	return ended_by, chord
end

--- Why a delivery did not happen, or nil when it did.
local function failure_of(called, delivery)
	if called and type(delivery) == "table" and delivery.ok == true then return nil end
	return tostring(called and type(delivery) == "table" and delivery.error or delivery)
end

--- What a word becomes, by the engine that answers; the user's own words always stay.
--- @param before string The text before the cursor, without the end of word.
--- @param word string The word it ends with.
--- @return table|nil { word, text, erase, kind, category, section, language }, string|nil reason
function LastWord:correction_of(settings, before, word, ended_by, app_id)
	if Learned.owns(word) then return nil, "learned" end
	local layer = self.layer
	if layer.words_ready() then
		local made, ledger = layer.ports().words.correct(before, settings.words_bold, ended_by), layer.ledger()
		if not made then return nil, "no_correction" end
		return { word = made.word, text = made.text, erase = made.erase, kind = made.kind,
			category = ledger.category, section = ledger.correction_section }
	end
	local made, unknown = layer.shipped(settings, word, app_id)
	if not made then return nil, unknown end
	return { word = word, text = made.output, erase = made.erase, kind = made.kind, language = made.language,
		category = made.category, section = made.section }
end

--- The word a key ends, when the settings and the field let it be corrected.
--- @return string|nil word, table|nil settings, table|nil field
function LastWord:word_at(before, at_boundary, ended_by, read_field)
	local settings = self.layer.ports().settings.current()
	if Choices.correction_refusal(settings, ended_by) then return nil end
	local field = read_field()
	if self.layer.refusal(settings, field) then return nil end
	-- A word a space already ended was judged there: nothing is left to judge.
	local text = self.layer.words_ready() and Written.judged(before) or before
	local word = TypedWord.before(text, at_boundary, field.is_terminator, false)
	if not word or field.claimed(word) then return nil end
	return word, settings, field
end

--- Types a correction over the word, and tells the buffer and the ledger.
--- @return table|nil destination The field it was typed in; nil when it was not.
function LastWord:type_over(made)
	local ports = self.layer.ports()
	local destination = ports.capture_text_owner()
	if not destination then return nil end
	local failure = failure_of(pcall(ports.inject, made.erase, made.text, destination))
	if failure then
		ports.engine:reset(false, nil, nil, "gone")
		Logger.error(LOG, "The last word was not corrected; the word buffer is reset: %s.", failure)
		return nil
	end
	ports.engine:apply_expansion({ backspace_count = made.erase, replacement = made.text })
	ports.record_completion(made.word, made.text, made.erase, made.category)
	Logger.debug(LOG, "Last word corrected before it is sent (%s): %d char(s) replaced.", made.kind, made.erase)
	return destination
end

--- Corrects the word before the cursor as a key that leaves the line is about to reach the application.
--- @param detail table The key press { code, mods }.
--- @param read_field function What the daemon knows of the field: { app_id, is_terminator, preview_showing, blocked,
---   learnable = whether the word may be learned, claimed = function(word) -> whether a hotstring takes that word at this key }.
--- @return boolean corrected
function LastWord:before_key(detail, read_field)
	if detail.code ~= EvdevCodes.KEY_BACKSPACE then self.sent = nil end
	local ended_by, chord = sending(detail)
	if ended_by == nil or not self.layer.is_ready() then return false end
	local ports = self.layer.ports()
	if ports.dry_run then return false end
	local before, at_boundary = ports.engine:current_buffer(), ports.engine:buffer_starts_at_word_boundary()
	local word, settings, field = self:word_at(before, at_boundary, ended_by, read_field)
	if not word then return false end
	local made = self:correction_of(settings, before, word, ended_by, field.app_id)
	if not made then
		-- The end of word a shortcut is reaches no buffer: the word is learned now.
		if chord then self.layer.teach(settings, field, before, word, ended_by) end
		return false
	end
	local destination = self:type_over(made)
	if not destination then return false end
	if ended_by == "\n" and not chord then
		self.sent = { typed = made.word, text = made.text, ended_by = ended_by, destination = destination,
			committed_ms = Monotonic.now_ms(), before = TypedWord.without_last(before, made.erase),
			at_boundary = at_boundary, learnable = field.learnable }
	end
	return true
end




-- ===================================
-- ===================================
-- ======= 2/ The Backspace =========
-- ===================================
-- ===================================

--- Whether a correction can still be taken back: in time, in the same field, the buffer ending with it.
local function is_takeable(sent, ctx, buffer)
	if not ctx.enabled or Monotonic.now_ms() - sent.committed_ms > ctx.window_ms then return false end
	local expected = sent.text .. sent.ended_by
	if buffer:sub(-#expected) ~= expected then return false end
	-- Another field, or one nobody can answer for: nothing is written there.
	return type(sent.destination.current) ~= "function" or sent.destination.current() == true
end

--- A Backspace that reached the application: right after Enter, it gives back the word it corrected.
--- @param ctx table { enabled = whether a Backspace undoes at all, window_ms = for how long }
--- @return boolean restored True when the word buffer already follows it.
function LastWord:take_back(ctx)
	local sent = self.sent
	self.sent = nil
	if sent == nil then return false end
	local ports = self.layer.ports()
	if not is_takeable(sent, ctx, ports.engine:current_buffer()) then return false end
	self.layer.undone({ word = sent.typed, learnable = sent.learnable })
	local failure = failure_of(pcall(ports.inject, ports.caret_steps(sent.text), sent.typed, sent.destination))
	if failure then
		ports.engine:reset(false, nil, nil, "gone")
		Logger.error(LOG, "The last word was not given back: %s.", failure)
	else
		ports.engine:restore(sent.before .. sent.typed, sent.at_boundary, math.floor(Monotonic.now_ms()))
		Logger.debug(LOG, "The last word is back as typed (%d char(s)).", TypedWord.count(sent.typed))
	end
	return true
end

return M
