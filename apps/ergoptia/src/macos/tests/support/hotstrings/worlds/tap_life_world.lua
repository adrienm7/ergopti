--- tests/support/hotstrings/worlds/tap_life_world.lua

--- ==============================================================================
--- MODULE: Tap Life World (macOS test support)
--- DESCRIPTION:
--- The gestures the tap and watchdog cases share over the keymap engine world:
--- run the one-second watchdog, and make a native tap refuse or fail.
--- ==============================================================================

local World = require("tests.support.hotstrings.keymap_engine_world")

local M = {}

--- The keymap's name for each tap the engine world files.
M.NAMES = { keyDown = "keyDown", keyUp = "loopbackKeyUp", flags = "flagsChanged", mouse = "mouse" }
M.TAPS = { "keyDown", "keyUp", "flags", "mouse" }

--- The running one-second watchdog timer.
function M.watchdog()
	local timers = hs.timer.__timers
	for index = #timers, 1, -1 do
		if timers[index].delay == 1 and timers[index].running then return timers[index] end
	end
	error("no watchdog is running")
end

--- Runs it once.
function M.watch() return M.watchdog().fn() end

--- Disables a tap so that no start brings it back; `how` is "ignored", "raises"
--- or "unreadable".
function M.refuse(tap, how)
	tap.enabled = false
	tap.start = function(self)
		if how == "raises" then error("revoked", 0) end
		return self
	end
	if how == "unreadable" then
		tap.start = function(self)
			self.isEnabled = function() error("gone", 0) end
			return self
		end
	end
end

--- Runs `body(world)` over a started keymap with an empty log.
function M.started(body, options)
	World.with(options or {}, function(w)
		assert(w.keymap.start() == true)
		w.clear()
		body(w)
	end)
end

return M
