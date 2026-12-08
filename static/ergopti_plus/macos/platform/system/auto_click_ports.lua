--- platform/system/auto_click_ports.lua

--- ==============================================================================
--- MODULE: Auto-Click Ports (macOS)
--- DESCRIPTION:
--- The pure side of the anti-sleep auto-clicker's session ports
--- (_shared/shortcuts/engine/keep_awake/auto_click_session.lua): the frontmost
--- window and its bundle id, the lock, pause and secure-field state, the scan
--- through the screen vision service, the click, the clock and the user's
--- languages. modules/shortcuts/actions/auto_click.lua owns the session and
--- calls only these ports; the Hammerspoon calls live in
--- adapters/auto_click_native.lua.
---
--- FEATURES & RATIONALE:
--- 1. Fail closed: a state that cannot be read counts as locked, paused or
---    secure, so an unanswered question never lets a click through.
--- 2. The click is platform/input/synthetic_click.lua's left click, two
---    Ergopti-tagged mouse events with their phase and click state, so the
---    keep-awake watcher never takes it for the user's input and a refused up
---    is released by the owner's cleanup; the pointer then goes back where it
---    was. A click that is not sent is logged with the refusal's detail.
--- 3. The native is injectable, so the policy is proved without Hammerspoon.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "platform.system.auto_click_ports"

-- The keep-awake session's own provenance: its watcher ignores it.
local CLICK_OWNER = "shortcuts.keep_awake"

local NANOSECONDS_PER_MILLISECOND = 1000000

--- @return table native The Hammerspoon adapter.
local function default_native()
	return require("adapters.auto_click_native")
end

--- The user's preferred languages for Vision; none known lets it detect them.
--- @param native table|nil Injected native, the Hammerspoon adapter by default.
--- @return table languages BCP 47 tags.
function M.languages(native)
	native = native or default_native()
	local ok, languages = pcall(native.preferred_languages)
	return ok and type(languages) == "table" and languages or {}
end

--- The session ports.
--- @param vision function Returns the started screen vision service.
--- @param native table|nil Injected native, the Hammerspoon adapter by default.
--- @param clicker table|nil Injected click owner, platform/input/synthetic_click.lua by default.
--- @return table ports
function M.ports(vision, native, clicker)
	native = native or default_native()
	clicker = clicker or require("platform.input.synthetic_click")
	local Secure = require("platform.focus.secure_field_detector")
	return {
		foreground = function()
			local ok, foreground = pcall(native.frontmost)
			if not ok or type(foreground) ~= "table" then return nil end
			return foreground
		end,
		state = function()
			local ok_lock, properties = pcall(native.session_properties)
			local locked = not ok_lock or type(properties) ~= "table" or properties.CGSSessionScreenIsLocked == true
			local ok_pause, paused = pcall(function() return require("modules.shortcuts.script_control").is_paused() end)
			local ok_secure, secure = pcall(Secure.isSecureField)
			return { locked = locked, paused = not ok_pause or paused == true, secure_field = not ok_secure or secure == true }
		end,
		scan = function(window, request, callback) vision().scan_window(window, request, callback) end,
		click = function(x, y)
			local ok_pos, origin = pcall(native.mouse_position)
			local clicked, detail = clicker.click_as(CLICK_OWNER, x, y, "left", 1)
			if clicked ~= true then
				Logger.warn(LOG, "An automatic click at (%s, %s) was not sent: %s.", tostring(x), tostring(y), tostring(detail))
			end
			if ok_pos and origin then pcall(native.set_mouse_position, origin) end
			return clicked == true
		end,
		now_ms = function() return math.floor(native.absolute_time_ns() / NANOSECONDS_PER_MILLISECOND) end,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
		languages = function() return M.languages(native) end,
	}
end

return M
