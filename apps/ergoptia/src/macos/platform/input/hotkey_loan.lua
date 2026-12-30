--- platform/input/hotkey_loan.lua

--- ==============================================================================
--- MODULE: Hotkey Loan
--- DESCRIPTION:
--- Leaves a chord to macOS for the time the driver types it. macOS gives a typed
--- chord to a hotkey as it gives a pressed one: an action that types the chord of
--- the system would otherwise run what the user put on that chord.
---
--- FEATURES & RATIONALE:
--- 1. The owner of a hotkey sees no change: the entry stays enabled for it, and
---    a switch it makes meanwhile ends the loan (hotkey_registrar.lua clears
---    `lent`).
--- 2. A hotkey always comes back: by a timer, and at once when none can be armed.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local TimerScheduler = require("core.events.timer_scheduler")

local LOG = "platform.input.hotkey_loan"

--- Asks macOS to turn one hotkey on or off.
--- @param entry table A binding of the registrar.
--- @param step string "enable" or "disable".
--- @return boolean done
--- @return any detail What macOS answered instead.
local function switch(entry, step)
	local ok, result = pcall(function() return entry.hotkey[step](entry.hotkey) end)
	return ok and result ~= nil and result ~= false, result
end

--- Turns the lent hotkeys on again, unless their owner switched them meanwhile.
--- @param lent table Array of the entries lent together.
--- @param loan table Identity of that loan: a later one keeps its own time.
local function finish(lent, loan)
	for _, entry in ipairs(lent) do
		if entry.lent == loan then
			entry.lent = nil
			if entry.enabled and entry.held ~= true and entry.native_deleted ~= true then
				local on, detail = switch(entry, "enable")
				if not on then
					entry.enabled, entry.native_settled = false, false
					Logger.error(LOG, "%s did not turn on again after its chord was typed: %s.",
						entry.chord, tostring(detail))
				end
			end
		end
	end
end

--- Turns off, for a moment, the hotkeys that hold one chord.
--- @param bindings table The registrar's live bindings.
--- @param identity string|nil The chord's physical identity.
--- @return boolean lent False when a hotkey still holds the chord.
function M.lend(bindings, identity)
	if identity == nil then
		Logger.error(LOG, "A chord with no key on this layout cannot be lent.")
		return false
	end
	local lent, loan = {}, {}
	for _, entry in pairs(bindings) do
		if entry.identity == identity and entry.enabled and entry.held ~= true and entry.native_deleted ~= true then
			local off, detail = switch(entry, "disable")
			if not off then
				Logger.error(LOG, "%s could not be turned off: %s.", entry.chord, tostring(detail))
				finish(lent, loan)
				return false
			end
			entry.lent = loan
			lent[#lent + 1] = entry
		end
	end
	if #lent == 0 then return true end
	-- Read at the first loan: most sessions never lend a chord.
	local seconds = require("core.timing.engine.timings").sec("adapters", "hotkey_lend_ms")
	local _, armed = TimerScheduler.after(seconds, function() finish(lent, loan) end)
	if armed ~= true then
		Logger.error(LOG, "No timer to end a loan: the chord is not lent.")
		finish(lent, loan)
	end
	return armed == true
end

return M
