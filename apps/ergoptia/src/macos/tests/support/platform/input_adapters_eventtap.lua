--- tests/support/platform/input_adapters_eventtap.lua

--- ==============================================================================
--- MODULE: Input Adapter Event Tap
--- DESCRIPTION:
--- An hs.eventtap whose taps really switch on and off, answer themselves from
--- start and stop as Hammerspoon does, and can be made to refuse any step.
--- ==============================================================================

local World = require("tests.support.platform.input_adapters_world")

local M = {}

-- What a tap does instead of its healthy step, by the case that names it.
M.REFUSALS = {
	raises = function() error("native eventtap raised") end,
	answers_nothing = function() return nil end,
	answers_false = function() return false end,
}

M.KEY_DOWN = 10

--- Builds the fake module.
--- @return table eventtap `taps` holds every tap made; `hooks` replaces a step:
---   new(types, handler), start(tap), stop(tap), isEnabled(tap).
function M.make()
	local eventtap = { taps = {}, hooks = {}, event = { types = { keyDown = M.KEY_DOWN } } }

	--- Runs a tap's step, or the case's replacement for it.
	local function step(tap, name, healthy)
		tap.calls[name] = (tap.calls[name] or 0) + 1
		local hook = eventtap.hooks[name]
		if hook then return hook(tap) end
		return healthy(tap)
	end

	function eventtap.new(types, handler)
		if eventtap.hooks.new then return eventtap.hooks.new(types, handler) end
		local tap = { types = types, handler = handler, enabled = false, calls = {} }
		function tap:start() return step(self, "start", function(own) own.enabled = true; return own end) end
		function tap:stop() return step(self, "stop", function(own) own.enabled = false; return own end) end
		function tap:isEnabled() return step(self, "isEnabled", function(own) return own.enabled end) end
		eventtap.taps[#eventtap.taps + 1] = tap
		return tap
	end

	return eventtap
end

--- Runs a case over a fresh keyboard hook with no application in front.
--- @param callback function Receives the hook, the fake eventtap and the logger.
function M.with_keyboard_hook(callback)
	local eventtap = M.make()
	World.with_adapter("platform.input.keyboard_hook", { hs = {
		eventtap = eventtap,
		application = { frontmostApplication = function() return nil end },
		timer = { secondsSinceEpoch = function() return 0 end },
	} }, function(hook, logger) callback(hook, eventtap, logger) end)
end

return M
