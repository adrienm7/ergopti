--- tests/support/platform/input_adapters_hotkeys.lua

--- ==============================================================================
--- MODULE: Input Adapter Hotkeys
--- DESCRIPTION:
--- The hotkey registrar over an hs.hotkey that fires only live hotkeys and an
--- hs.keycodes.map that follows a layout, with the US-ANSI fallback Hammerspoon
--- puts behind it. Any native step can be made to refuse.
--- ==============================================================================

local World = require("tests.support.platform.input_adapters_world")

local M = {}

-- What the active layout names, and what only the US-ANSI fallback does.
M.CODES = { a = 0, s = 1, f = 3, z = 6, space = 49, f17 = 64, ["é"] = 10, last = 127, past = 128 }
local FALLBACK_CODES = { g = 5 }
-- Whether macOS trusts the driver: a gate of its own for each case.
local GATE = "keyboard.adapters.event_tap_gate"

--- Builds the native hotkey of one bind.
local function native_hotkey(native, mods, key, pressed)
	local hotkey = { mods = mods, key = key, pressed = pressed, enabled = true, deleted = false, calls = {} }
	local function step(name, healthy)
		return function(self)
			assert(self == hotkey, "a hotkey's method is called on it")
			hotkey.calls[#hotkey.calls + 1] = name
			local hook = native.hooks[name]
			if hook then return hook(hotkey) end
			return healthy()
		end
	end
	hotkey.enable = step("enable", function() hotkey.enabled = true; return hotkey end)
	hotkey.disable = step("disable", function() hotkey.enabled = false; return hotkey end)
	hotkey.delete = step("delete", function() hotkey.enabled, hotkey.deleted = false, true end)
	return hotkey
end

--- Runs a case against a fresh registrar.
--- @param callback function Receives the registrar and the native side:
---   { hotkeys, hooks, press(index, ...), logger, gate }.
function M.with_registrar(callback)
	local native = { hotkeys = {}, hooks = {} }
	local map = setmetatable({}, { __index = FALLBACK_CODES })
	for name, code in pairs(M.CODES) do map[name] = code end
	World.with_adapter("platform.input.hotkey_registrar", { reload = { GATE }, hs = {
		keycodes = { map = map },
		hotkey = { bind = function(mods, key, pressed)
			if native.hooks.bind then
				local refused, answer = native.hooks.bind(mods, key, pressed)
				if refused then return answer end
			end
			native.hotkeys[#native.hotkeys + 1] = native_hotkey(native, mods, key, pressed)
			return native.hotkeys[#native.hotkeys]
		end },
	} }, function(registrar, logger)
		native.logger = logger
		native.gate = require(GATE)
		--- Presses the chord of one hotkey, as macOS would.
		function native.press(index, ...)
			local hotkey = native.hotkeys[index]
			if hotkey.enabled then return hotkey.pressed(...) end
			return "not delivered"
		end
		callback(registrar, native)
	end)
end

return M
