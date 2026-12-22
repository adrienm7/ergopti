--- hotstrings/engine/expander/reminder.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder (macOS)
--- DESCRIPTION:
--- The macOS owner of hotstrings.reminder_mode: when the user types by hand a
--- text an active hotstring produces, a banner names the trigger, and in strict
--- mode the text is erased so that the trigger has to be typed. The rule is the
--- shared one (_shared/hotstrings/engine/matcher/reminder.lua); this module
--- gives it the keymap's registry, buffer, clock and notice.
---
--- FEATURES & RATIONALE:
--- 1. What is typed by hand is what extends the buffer this module last saw:
---    an expansion, an accepted prediction, an undo or any reset rewrites the
---    buffer elsewhere, so the comparison fails and the count starts over
---    without any of those owners telling this module.
--- 2. Never erased in a terminal: its undo key suspends the program, so
---    nothing would bring the text back. There the user is only reminded.
--- 3. Off, a key costs one comparison.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local text_utils = require("core.text.engine.utils")
local Reminder = require("hotstrings.engine.matcher.reminder")
local Opportunity = require("hotstrings.engine.matcher.opportunity")

local LOG = "keymap.reminder"

--- The live registry as the shared index takes it.
--- @param mappings table The keymap's mappings.
--- @return table entries
local function entries(mappings)
	local out = {}
	for _, mapping in ipairs(mappings) do
		out[#out + 1] = {
			trigger = mapping.trigger, output = mapping.plain_repl, mode = mapping.match_mode,
			priority = mapping.priority, seq = mapping.seq, conflicts = mapping.conflicts,
			is_private = mapping.is_private, group = mapping.group, personal_source = mapping.personal_source,
			opaque = mapping.repl ~= mapping.plain_repl or mapping.action ~= nil or mapping.template ~= nil,
		}
	end
	return out
end

--- Judges the word a white space ended, erases it when strict mode may, and
--- shows the line on a later turn.
--- @param layer table The shared reminder layer.
--- @param ports table M.new's ports.
--- @param ctx table Reminder.ask's context.
--- @param chars string The characters just typed, already in the buffer.
--- @param char_len number Their code points.
--- @return boolean consumed True when the text was erased.
local function judge(layer, ports, ctx, chars, char_len)
	local found = layer.ask(ctx)
	if not found then return false end
	local display_ms = ports.timings.ms("hotstrings", "reminder_display_ms")
	local erased = false
	if found.action == Reminder.ACTION.ERASE then
		erased = ports.erase(found.typed, found.tail, chars, char_len, display_ms, function() layer.declined(found) end)
		-- A refused erase left the text in place, and the bubble must say so.
		if not erased then found.action = Reminder.ACTION.REMIND end
	end
	local text = Reminder.notice(found, ports.translate, ports.limits.notice_max_chars)
	ports.defer(function() ports.show(text, display_ms / 1000) end)
	return erased
end

--- Creates the reminder of one keymap: its index, its mode and its hand-typed
--- run live and end with that keymap. The keymap hands its collaborators in:
--- requiring them here would close an import cycle through it.
--- @param core_state table The keymap state (mappings, buffer, start_is_word_boundary).
--- @param ports table { erase = the expander's erase_typed_text, generation = the
---   registry's publication token, is_terminal() -> whether a terminal receives
---   the typing, is_off() -> whether hotstrings are off here, is_blocked(entry),
---   defer(fn) runs fn on a later turn, now_ms(), timings, translate(key), show(text, seconds) }
--- @return table reminder
function M.new(core_state, ports)
	local self = {}
	ports.limits = Reminder.limits(ports.timings)
	local layer = Reminder.new({
		entries = function() return entries(core_state.mappings) end,
		generation = ports.generation, defer = ports.defer, now_ms = ports.now_ms, limits = ports.limits,
	})
	local _mode = Opportunity.MODE.OFF
	-- The buffer as the last typed key left it, and how many of its last
	-- characters were typed by hand.
	local _seen_buffer, _hand_typed = nil, 0

	--- Applies hotstrings.reminder_mode.
	--- @param mode string "off", "reminder" or "strict".
	--- @return boolean committed False for another value.
	function self.set_mode(mode)
		if not Reminder.is_mode(mode) then
			Logger.error(LOG, "Reminder mode refused: '%s' is not off, reminder or strict.", tostring(mode))
			return false
		end
		_mode = mode
		layer.set_mode(mode)
		return true
	end

	--- @return string mode The mode in force.
	function self.mode()
		return _mode
	end

	--- Notes characters the user typed, once they are in the buffer.
	--- @param before string The buffer before them.
	--- @param chars string The characters.
	function self.typed(before, chars)
		if _mode == Opportunity.MODE.OFF then return end
		if before ~= _seen_buffer then _hand_typed = 0 end
		_hand_typed = _hand_typed + text_utils.utf8_len(chars)
		_seen_buffer = core_state.buffer
	end

	--- Notes a Backspace that shortened the buffer.
	--- @param before string The buffer before it.
	function self.backspaced(before)
		if _mode == Opportunity.MODE.OFF or before ~= _seen_buffer then return end
		local removed = text_utils.utf8_len(before) - text_utils.utf8_len(core_state.buffer)
		_hand_typed = math.max(0, _hand_typed - removed)
		_seen_buffer = core_state.buffer
	end

	--- Ends the hand-typed run: the caret moved while the word stays in the buffer.
	function self.caret_moved()
		_seen_buffer, _hand_typed = nil, 0
	end

	--- Judges a character no hotstring took.
	--- @param chars string The characters just typed, already in the buffer.
	--- @param char_len number Their code points.
	--- @return boolean consumed True when strict mode erased the text, the
	---   character held back with it.
	function self.on_char(chars, char_len)
		if not layer.wants(chars) or ports.is_off() then return false end
		if _seen_buffer ~= core_state.buffer then return false end
		return judge(layer, ports, {
			buffer = core_state.buffer, hand_typed = _hand_typed,
			start_is_boundary = core_state.start_is_word_boundary == true, is_blocked = ports.is_blocked,
			can_erase = function() return not ports.is_terminal() end,
		}, chars, char_len)
	end

	return self
end

return M
