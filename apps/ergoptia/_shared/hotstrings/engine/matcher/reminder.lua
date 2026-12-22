--- _shared/hotstrings/engine/matcher/reminder.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder (Shared)
--- DESCRIPTION:
--- What a driver does when the user types by hand a text an active hotstring
--- produces (matcher/opportunity.lua): remind them of the trigger, or in strict
--- mode erase the text too so that they have to type the trigger. Owns the
--- index, when it is built, and how often a trigger may be reminded.
---
--- FEATURES & RATIONALE:
--- 1. Off costs nothing: no index is built and the question answers at once.
--- 2. The index is built on a later turn, never inside a key: until then the
---    layer stays silent. A change of the active catalogue is seen by its
---    generation, so no loader has to tell this module.
--- 3. It does not nag: a trigger just reminded stays silent for the pause of
---    constants.toml, and so does a trigger whose erase the user undid, strict
---    mode included. A text brought back by an undo is theirs to keep.
--- 4. Strict mode erases only when the driver says it is safe and the word
---    ended on a space; otherwise it reminds.
--- 5. Nothing typed is logged or stored, only counts.
--- Mirrored by windows/hotstrings/engine/matcher/opportunity.ahk.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local TextUtils = require("core.text.engine.utils_core")
local Opportunity = require("hotstrings.engine.matcher.opportunity")

local LOG = "shared.hotstring_reminder"

--- What M.new's ask() tells the driver to do.
M.ACTION = { REMIND = "remind", ERASE = "erase" }

-- A long text is cut in the notice: its beginning is enough to recognise it.
local NOTICE_MAX_CHARS = 40

local NOTICE_KEY = {
	[M.ACTION.REMIND] = "hotstring_reminder.notice",
	[M.ACTION.ERASE] = "hotstring_reminder.notice_erased",
}

--- The translated line naming the trigger for the text typed by hand.
--- @param found table ask()'s answer.
--- @param translate function (key) -> text
--- @return string
function M.notice(found, translate)
	local typed = found.typed
	if TextUtils.utf8_len(typed) > NOTICE_MAX_CHARS then
		typed = TextUtils.utf8_sub(typed, 1, NOTICE_MAX_CHARS) .. "…"
	end
	local values = { typed, found.trigger }
	return (translate(NOTICE_KEY[found.action]):gsub("{(%d)}", function(slot) return values[tonumber(slot)] end))
end

--- Whether a value is one hotstrings.reminder_mode accepts.
--- @param value any
--- @return boolean
function M.is_mode(value)
	for _, mode in pairs(Opportunity.MODE) do
		if mode == value then return true end
	end
	return false
end

--- Creates the one reminder owner of a driver, off.
--- @param ports table { entries = function() -> array for Opportunity.build,
---   generation = function() -> value that changes with the active catalogue, now_ms = function() -> monotonic milliseconds, defer = function(fn) runs fn
---   on a later turn, min_saved_chars, pause_ms }
--- @return table layer
function M.new(ports)
	for _, name in ipairs({ "entries", "generation", "now_ms", "defer" }) do
		if type(ports[name]) ~= "function" then error("the hotstring reminder needs the " .. name .. " port", 2) end
	end
	for _, name in ipairs({ "min_saved_chars", "pause_ms" }) do
		if type(ports[name]) ~= "number" then error("the hotstring reminder needs " .. name, 2) end
	end

	local layer = {}
	local mode = Opportunity.MODE.OFF
	local index = nil
	-- The catalogue generation the index, or the pending build, belongs to.
	local generation = nil
	-- The build a later turn will run; a newer one or « off » replaces it.
	local pending = nil
	-- Trigger → the time until which it stays silent.
	local silent_until = {}

	local function schedule(reason)
		index = nil
		generation = ports.generation()
		if mode == Opportunity.MODE.OFF then
			pending = nil
			return
		end
		local token = {}
		pending = token
		ports.defer(function()
			if pending ~= token then return end
			pending = nil
			local started = ports.now_ms()
			local built, result = pcall(function()
				return Opportunity.build(ports.entries(), ports.min_saved_chars)
			end)
			if not built then
				Logger.error(LOG, "The reminder index was not built; the reminder stays silent: %s.", tostring(result))
				return
			end
			index = result
			Logger.info(LOG, "Reminder index ready: %d hotstring(s) in %d ms (%s).",
				index.size, math.floor(ports.now_ms() - started), reason)
		end)
	end

	--- Applies hotstrings.reminder_mode.
	--- @param value string One of Opportunity.MODE.
	function layer.set_mode(value)
		if not M.is_mode(value) then error("unknown reminder mode: " .. tostring(value), 2) end
		if value == mode then return end
		local was_off = mode == Opportunity.MODE.OFF
		mode = value
		Logger.debug(LOG, "Reminder mode: %s.", mode)
		if was_off or mode == Opportunity.MODE.OFF then schedule("mode") end
	end

	--- Whether a typed character is worth a question. Called on every key.
	--- @param ch string
	--- @return boolean
	function layer.wants(ch)
		if mode == Opportunity.MODE.OFF or not Opportunity.is_word_end(ch) then return false end
		if ports.generation() ~= generation then schedule("catalogue") end
		return index ~= nil
	end

	--- Judges the word a white space just ended.
	--- @param ctx table { buffer, hand_typed, start_is_boundary, is_blocked } as
	---   Opportunity.find takes them, and can_erase = function(found) -> boolean,
	---   asked only when strict mode is about to erase.
	--- @return table|nil { action, trigger, typed, tail, erase, entry }
	function layer.ask(ctx)
		if index == nil then return nil end
		local found = Opportunity.find(index, ctx.buffer, ctx.hand_typed, ctx.start_is_boundary, ctx.is_blocked)
		if not found then return nil end
		local now = ports.now_ms()
		if (silent_until[found.entry.trigger] or 0) > now then return nil end
		if mode == Opportunity.MODE.STRICT and found.erasable and ctx.can_erase(found) == true then
			found.action = M.ACTION.ERASE
		else
			found.action = M.ACTION.REMIND
			silent_until[found.entry.trigger] = now + ports.pause_ms
		end
		Logger.debug(LOG, "Missed hotstring: %s, %d char(s) typed.", found.action, found.erase)
		return found
	end

	--- The user undid an erase: the trigger stays silent for the pause.
	--- @param found table What ask() returned for that erase.
	function layer.declined(found)
		silent_until[found.entry.trigger] = ports.now_ms() + ports.pause_ms
		Logger.info(LOG, "Erase undone: this trigger stays silent for a while.")
	end

	return layer
end

return M
