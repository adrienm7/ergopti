--- gestures/engine/neutral_modifiers.lua

--- ==============================================================================
--- MODULE: Neutral Modifiers (Linux)
--- DESCRIPTION:
--- Runs one bounded call with no modifier down on the daemon's device, then
--- gives each one back. A click or a wheel notch another program sends must not
--- take the Ctrl, Alt or Super of the shortcut that asked for it: Ctrl and a turn
--- of the wheel zoom.
--- ==============================================================================

local M = {}

local ComboEmitter = require("gestures.engine.combo_emitter")
local Logger = require("core.logger.engine.shim")

local LOG = "gestures.neutral_modifiers"

--- Releases every modifier the reservation finds down.
--- @param reservation table The output channel, reserved.
--- @return boolean released False when one could not be.
--- @return table suspended The codes to give back, in order.
local function release(reservation)
	local suspended = {}
	for _, code in ipairs(ComboEmitter.modifier_codes()) do
		if reservation.borrow(code) then
			suspended[#suspended + 1] = code
			local called, neutralized = pcall(reservation.neutralize, code)
			if not called or neutralized ~= true then return false, suspended end
		end
	end
	return true, suspended
end

--- Runs a body and reports a raised one as refused.
--- @param label string
--- @param body function
--- @return boolean
local function contained(label, body)
	local called, result = pcall(body)
	if not called then Logger.error(LOG, "'%s' raised: %s.", label, tostring(result)) end
	return called and result == true
end

--- Runs `body` with no modifier down. It runs at once and must be bounded, as
--- the output channel is reserved meanwhile. A channel this session does not
--- have holds no modifier.
--- @param label string What runs, for the log.
--- @param body function Returns true when it worked.
--- @return boolean ran What the body returned; false when it was refused.
function M.run(label, body)
	local Writer = require("platform.input.uinput_writer")
	if not Writer.is_open() then return contained(label, body) end
	local broker = require("platform.input.modifier_broker").for_channel(Writer)
	local reservation = broker and broker.begin()
	if not reservation then
		Logger.warn(LOG, "'%s' was refused: the output channel is busy.", label)
		return false
	end
	local released, suspended = release(reservation)
	local ran = released and contained(label, body)
	if not released then Logger.warn(LOG, "'%s' was refused: a held modifier could not be released.", label) end
	for index = #suspended, 1, -1 do pcall(reservation.restore, suspended[index]) end
	if reservation.finish() then return ran end
	require("platform.input.keyboard_hook").emergency_stop("pointer action custody unresolved")
	return false
end

return M
