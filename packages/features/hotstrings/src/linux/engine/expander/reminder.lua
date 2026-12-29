--- hotstrings/engine/expander/reminder.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder (Linux)
--- DESCRIPTION:
--- The Linux owner of hotstrings.reminder_mode: when the user types by hand a
--- text an active hotstring produces, a notification names the trigger, and in
--- strict mode the text is erased so that the trigger has to be typed. The
--- rule is the shared one (_shared/hotstrings/engine/matcher/reminder.lua);
--- this module gives it the daemon's engine, clock and notice, and turns an
--- erase into a match result the daemon commits like an expansion.
---
--- FEATURES & RATIONALE:
--- 1. An erase is an expansion to nothing: the injection transaction, the
---    destination guard and the queue of keys typed meanwhile are the daemon's.
--- 2. Erased only where one Backspace deletes one character for certain: never
---    in a terminal (its Ctrl+Z suspends the program, so nothing would bring
---    the text back) nor over a character of several code points. There the
---    user is only reminded.
--- 3. The notice is transient and private: the desktop keeps no history of it
---    and its text never reaches the log.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local Reminder = require("hotstrings.engine.matcher.reminder")
local Opportunity = require("hotstrings.engine.matcher.opportunity")
local Timings = require("core.timing.engine.timings")
local TextUtils = require("core.text.engine.utils_core")
local WordReset = require("hotstrings.engine.word_reset")
local AppGate = require("hotstrings.engine.matcher.app_gate")
local QuietTyping = require("hotstrings.engine.matcher.quiet_typing")

local LOG = "hotstrings.reminder"

--- How long the notice stays, and how long a Backspace still undoes an erase:
--- the user has to read which trigger was meant before deciding.
M.DISPLAY_MS = Timings.ms("hotstrings", "reminder_display_ms")

local LIMITS = Reminder.limits(Timings)

local _ports = nil
local _layer = nil

--- Initialises the reminder with the mode in force.
--- @param ports table { engine = the hotstring engine, defer = function(fn),
---   notify = function(text), translate = function(key) -> text,
---   caret_steps = function(text) -> Backspaces it takes, is_blocked = function(entry) }
function M.init(ports)
	if _ports ~= nil then error("the hotstring reminder is already initialized", 2) end
	for _, name in ipairs({ "defer", "notify", "translate", "caret_steps", "is_blocked" }) do
		if type(ports[name]) ~= "function" then error("the hotstring reminder needs the " .. name .. " port", 2) end
	end
	if type(ports.engine) ~= "table" then error("the hotstring reminder needs the engine port", 2) end
	Logger.start(LOG, "Hotstring reminder initialising…")
	_ports = ports
	_layer = Reminder.new({
		entries = function() return ports.engine:opportunity_entries() end,
		generation = function() return ports.engine:mapping_state().generation end,
		now_ms = Monotonic.now_ms,
		defer = ports.defer,
		limits = LIMITS,
	})
	_layer.set_mode(WordReset.reminder_mode())
	Logger.success(LOG, "Hotstring reminder initialised (%s).", WordReset.reminder_mode())
end

--- Starts the reminder on a later turn: the boot never waits for it, and its
--- index is built only when hotstrings.reminder_mode is on.
--- @param daemon table { engine, defer, caret_steps, notifier = the desktop
---   notifier or nil }.
function M.start(daemon)
	daemon.defer(function()
		local started, failure = pcall(M.init, {
			engine = daemon.engine, defer = daemon.defer, caret_steps = daemon.caret_steps,
			notify = function(text)
				if daemon.notifier then daemon.notifier.send(text, { level = "info", private = true, transient = true }) end
			end,
			translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
			is_blocked = AppGate.blocks,
		})
		if not started then Logger.error(LOG, "The hotstring reminder was not started: %s.", tostring(failure)) end
	end)
end

--- Judges a character no hotstring took. Called on every one of them.
--- @param ch string The character just fed to the engine.
--- @param app_id string|nil The application in front.
--- @return table|nil result An erase, for the daemon to commit; nil otherwise.
function M.on_char(ch, app_id)
	if _layer == nil or QuietTyping.is_on() or not Opportunity.is_word_end(ch) then return nil end
	_layer.set_mode(WordReset.reminder_mode())
	if not _layer.wants(ch) then return nil end
	local engine = _ports.engine
	local found = _layer.ask({
		buffer = engine:current_buffer(), hand_typed = engine:hand_typed(),
		start_is_boundary = engine:buffer_starts_at_word_boundary(), is_blocked = _ports.is_blocked,
		can_erase = function(candidate)
			return not WordReset.is_terminal_app(app_id)
				and _ports.caret_steps(candidate.typed .. candidate.tail) == candidate.erase
		end,
	})
	if not found then return nil end
	local text = Reminder.notice(found, _ports.translate, LIMITS.notice_max_chars)
	-- Off the key path: the notice starts a process.
	_ports.defer(function() _ports.notify(text) end)
	if found.action ~= Reminder.ACTION.ERASE then return nil end
	return {
		trigger = found.typed, typed_trigger = found.typed, replacement = "", backspace_count = found.erase,
		terminator = ch, end_char = true, consume_terminator = true, final_result = false, is_private = false,
		-- What tells an erase from an expansion: no hotstring use to record, and
		-- its own undo (restored_text).
		erased = found,
	}
end

--- What a Backspace right after an erase types back: the erased text, after the
--- character that Backspace just deleted in front of it.
--- @param undo table The daemon's undo record { erased, buffer_before }.
--- @return string|nil text Nil when what the Backspace deleted is unknown.
--- @return string buffer_before What still stands before that text.
function M.restored_text(undo)
	local before, steps = undo.buffer_before, _ports.caret_steps
	if before == "" then return nil, before end
	local target = steps(before) - 1
	for keep = TextUtils.utf8_len(before) - 1, 0, -1 do
		local prefix = TextUtils.utf8_sub(before, 1, keep)
		if steps(prefix) == target then
			return before:sub(#prefix + 1) .. undo.erased.typed .. undo.erased.tail, prefix
		end
	end
	return nil, before
end

--- The undo of an erase, in place of an expansion's: nothing was typed over the
--- erased text, so the Backspace removed what stood before it and both come back.
--- @param undo table The daemon's undo record; its buffer_before is updated.
--- @return string|nil restored The text to type.
--- @return number remaining The Backspaces still to send.
function M.undo(undo)
	local restored
	restored, undo.buffer_before = M.restored_text(undo)
	if restored == nil then return nil, 0 end
	M.declined(undo)
	return restored, 1
end

--- The user undid an erase, with Backspace or the application's own undo.
--- @param undo table The daemon's undo record.
function M.declined(undo)
	_layer.declined(undo.erased)
end

--- Forgets every state (test seam).
function M._reset_for_tests()
	_ports, _layer = nil, nil
end

return M
