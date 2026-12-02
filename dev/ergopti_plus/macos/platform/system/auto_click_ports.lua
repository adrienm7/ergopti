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
--- 2. The click is two Ergopti-tagged mouse events through
---    platform/input/synthetic_input.lua, so the keep-awake watcher never takes
---    it for the user's input; the pointer then goes back where it was.
--- 3. The native is injectable, so the policy is proved without Hammerspoon.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "platform.system.auto_click_ports"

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

--- Posts one tagged mouse event at a point.
local function post_mouse(event_type, point)
	local SyntheticInput = require("platform.input.synthetic_input")
	local prepared, detail = SyntheticInput.prepare_mouse_event(
		-- The keep-awake session's own provenance: its watcher ignores it.
		"shortcuts.keep_awake", event_type, point)
	if not prepared then
		Logger.warn(LOG, "An automatic click could not be prepared: %s.", tostring(detail))
		return false
	end
	local posted, post_detail = SyntheticInput.post_mouse_event(prepared)
	if not posted then Logger.warn(LOG, "An automatic click could not be posted: %s.", tostring(post_detail)) end
	return posted == true
end

--- The session ports.
--- @param vision function Returns the started screen vision service.
--- @param native table|nil Injected native, the Hammerspoon adapter by default.
--- @return table ports
function M.ports(vision, native)
	native = native or default_native()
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
			local point = { x = x, y = y }
			local types = native.left_click_types()
			local clicked = post_mouse(types.down, point) and post_mouse(types.up, point)
			if ok_pos and origin then pcall(native.set_mouse_position, origin) end
			return clicked
		end,
		now_ms = function() return math.floor(native.absolute_time_ns() / NANOSECONDS_PER_MILLISECOND) end,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
		languages = function() return M.languages(native) end,
	}
end

return M
