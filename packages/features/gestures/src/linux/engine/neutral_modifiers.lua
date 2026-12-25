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

local Logger = require("core.logger.engine.shim")

local LOG = "gestures.neutral_modifiers"

--- Releases every modifier the reservation finds down.
--- @param reservation table The output channel, reserved.
--- @param codes table Every modifier code of the device.
--- @return boolean released False when one could not be.
--- @return table suspended The codes to give back, in order.
local function release(reservation, codes)
	local suspended = {}
	for _, code in ipairs(codes) do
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

--- The runner of one session's device: it runs `body` with no modifier down. It runs at once and must be bounded, as
--- the output channel is reserved meanwhile. A channel this session does not
--- have holds no modifier.
--- @param ports table { writer (the uinput device), broker (modifier_broker),
---   modifier_codes() (combo_emitter), emergency_stop(reason) }
--- @return function run(label, body): label names what runs, for the log; it returns
---   what the body returned, false when it was refused.
function M.new(ports)
	return function(label, body)
		if not ports.writer.is_open() then return contained(label, body) end
		local broker = ports.broker.for_channel(ports.writer)
		local reservation = broker and broker.begin()
		if not reservation then
			Logger.warn(LOG, "'%s' was refused: the output channel is busy.", label)
			return false
		end
		local released, suspended = release(reservation, ports.modifier_codes())
		local ran = released and contained(label, body)
		if not released then Logger.warn(LOG, "'%s' was refused: a held modifier could not be released.", label) end
		for index = #suspended, 1, -1 do pcall(reservation.restore, suspended[index]) end
		if reservation.finish() then return ran end
		ports.emergency_stop("pointer action custody unresolved")
		return false
	end
end

return M
