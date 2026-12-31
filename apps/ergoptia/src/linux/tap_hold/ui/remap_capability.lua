--- tap_hold/ui/remap_capability.lua

--- ==============================================================================
--- MODULE: Remap Runtime Capability (Linux)
--- DESCRIPTION:
--- This driver's probe of the `remap_runtime` capability (`[menu.capabilities]`
--- in menu.toml): the tap-hold engine, which also runs the key combinations,
--- remaps only while the keyboard capture runs grabbed. Every feature whose
--- enable row requires the capability is grayed by the shared renderer while
--- this probe answers false (common/menu/engine/capabilities.lua).
---
--- FEATURES & RATIONALE:
--- 1. Grabbed Capture Only: the hook installs the remapper only with EVIOCGRAB
---    held (keyboard_hook `_running and _intercept`); a lost keyboard waiting to
---    be acquired again, or the `--no-grab` observe mode, remaps nothing. An
---    engine that did not start (tap_hold/engine/start.lua) remaps nothing either.
--- 2. Live Tray: the tray has no per-open rebuild, so the daemon's idle loop
---    calls `poll`, which rebuilds the menu once each time the answer changes.
--- ==============================================================================

local M = {}

local CAPABILITY = require("menu.engine._generated.capability_names").REMAP_RUNTIME
local OWNER = "tap_hold.ui.remap_capability"

local _hook = nil
local _manager = nil
local _last = nil




-- ====================================
-- ====================================
-- ======= 1/ Probe ===================
-- ====================================
-- ====================================

--- Whether the engine is there and the keyboard capture can remap now.
--- @param hook table The keyboard hook (platform/input/keyboard_hook.lua).
--- @param manager table The tap-hold manager.
--- @return boolean available
function M.available(hook, manager)
	return manager.is_initialized() == true and hook.isRunning() == true and hook.get_mode() == "intercept"
end

--- Registers this driver's probe over the daemon's hook. The daemon run again
--- in the same Lua state replaces its own probe (menu/engine/capabilities.lua).
--- @param hook table The keyboard hook.
--- @param manager table The tap-hold manager.
function M.register(hook, manager)
	if type(hook) ~= "table" or type(hook.isRunning) ~= "function" or type(hook.get_mode) ~= "function" then
		error("the remap capability needs a keyboard hook with isRunning() and get_mode()", 2)
	end
	if type(manager) ~= "table" or type(manager.is_initialized) ~= "function" then
		error("the remap capability needs the tap-hold manager", 2)
	end
	require("menu.engine.capabilities").register(CAPABILITY, OWNER, function() return M.available(hook, manager) end)
	_hook, _manager = hook, manager
	_last = M.available(hook, manager)
end




-- ====================================
-- ====================================
-- ======= 2/ Live Tray ===============
-- ====================================
-- ====================================

--- Rebuilds the tray once when the capture's answer changed since last time.
--- @param rebuild function|nil The tray rebuild; nil before the tray exists.
--- @return boolean changed
function M.poll(rebuild)
	if _hook == nil then return false end
	local now = M.available(_hook, _manager)
	if now == _last then return false end
	_last = now
	if type(rebuild) == "function" then rebuild() end
	return true
end

--- Forgets the registration, for a test that registers its own hook.
function M._reset_for_test()
	_hook, _manager, _last = nil, nil, nil
end

return M
