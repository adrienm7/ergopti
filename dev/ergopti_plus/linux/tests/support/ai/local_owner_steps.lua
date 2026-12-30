--- tests/support/ai/local_owner_steps.lua

--- ==============================================================================
--- MODULE: Local Server Owner Steps
--- DESCRIPTION:
--- Steps shared by the local server owner cases over the discovery world: a
--- configured loopback entry, the retirement of an exact operation and a probe
--- of whether a caller's admission is still held after the collector ran.
--- ==============================================================================

local World = require("tests.support.ai.engine.runtime.discovery_world")

local M = {}

M.STOPPED = { alpha = { running = false }, beta = { running = false } }

--- Collects everything no live owner reaches. A compiled trace keeps the
--- functions it saw as constants, so the traces go first.
function M.collect()
	if jit then jit.flush() end
	collectgarbage("collect")
	collectgarbage("collect")
end

--- A generic entry at a loopback address no catalogue server uses.
--- @return table entry
function M.configured()
	return World.entry({ id = "c1", provider = "openai_compat", base_url = "http://127.0.0.1:7777/v1" })
end

--- Watches one caller admission without holding it.
--- @param hand_over function Receives the admission; it must not keep it itself.
--- @return function held Tells whether anything still holds the admission.
function M.watch(hand_over)
	local weak = setmetatable({}, { __mode = "v" })
	-- A separate frame, so no stack slot of the case keeps the closure alive
	local function give()
		local consent = { true }
		local function admit() return consent[1] end
		weak[1] = admit
		hand_over(admit)
	end
	give()
	return function()
		M.collect()
		return weak[1] ~= nil
	end
end

--- Forgets what the doubles themselves recorded of past scans and requests.
--- @param world table
function M.forget(world)
	for index in ipairs(world.scans) do world.scans[index] = {} end
	for index in ipairs(world.calls) do world.calls[index] = {} end
end

return M
