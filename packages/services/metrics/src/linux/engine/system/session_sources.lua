--- metrics/engine/system/session_sources.lua

--- ==============================================================================
--- MODULE: Session Sources of the Metrics (Linux)
--- DESCRIPTION:
--- Binds what the metrics read from the desktop session, once at start: the
--- position of the pointer, the current desktop, the windows' geometry and the
--- touchpad's taps.
---
--- FEATURES & RATIONALE:
--- 1. Pointer distance and virtual-desktop changes are read from the X server:
---    the cursor's screen position (the pixels Windows and macOS store) and the
---    EWMH current desktop. Wayland grants no cursor position to a client; its
---    current workspace comes from sway, Hyprland or KWin when one runs.
--- 2. What no source answers is said, in the menu and in the log, instead of a
---    zero that looks measured.
--- 3. Its own module because the daemon's main() is at LuaJIT's 60-upvalue
---    limit: binding here costs it no new upvalue.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "metrics.session_sources"

--- What no source of the session gives, by its menu text.
local REASON = {
	pointer = "platform_reason.pointer_distance_needs_cursor_position",
	desktop = "platform_reason.desktop_changes_need_workspace_interface",
	topology = "platform_reason.window_topology_needs_x11",
}

--- Hands a source to its reader, or the reason why there is none.
--- @param bind function (source|nil, reason|nil)
--- @param source any
--- @param reason string
local function hand(bind, source, reason)
	if source then bind(source) else bind(nil, reason) end
end

--- The diagnostics trail of the menu's « not measured » rows. Wayland grants no
--- client the cursor position or window geometry: that is the platform's limit, an
--- expected INFO, while an X11 session without them lost a source it should have, a
--- WARNING to investigate.
--- @param sources table
--- @param desktop any
--- @param desktop_reason string|nil
local function report(sources, desktop, desktop_reason)
	local note_unmeasured = require("core.ui.engine.display_server").is_wayland() and Logger.info or Logger.warn
	if not sources.pointer then
		note_unmeasured(LOG, "Metrics: pointer distance is not measured in this session "
			.. "(no X11 cursor position; Wayland exposes none to a client).")
	end
	if not desktop then
		Logger.warn(LOG, "Metrics: desktop changes are not measured in this session "
			.. "(no X11 desktop and no workspace interface: %s).", tostring(desktop_reason))
	end
	if not sources.topology then
		note_unmeasured(LOG, "Metrics: window topology is not measured in this session "
			.. "(no X11 window geometry; Wayland exposes none to a client).")
	end
end

--- Binds every source of the session, or the reason why it has none.
--- @param ports table { window_info: table|nil, keystats: table,
---   system_metrics: table|nil, now_ms: function }
function M.bind(ports)
	local sources = ports.window_info and ports.window_info.metrics_sources() or {}
	hand(function(read, reason) ports.keystats.bind_pointer_position(read, read and ports.now_ms or nil, reason) end,
		sources.pointer, REASON.pointer)
	local desktop, desktop_reason = sources.desktop, nil
	if not desktop then
		desktop, desktop_reason = require("gestures.adapters.workspace_switcher").current_workspace_source(ports.now_ms)
	end
	if ports.system_metrics then hand(ports.system_metrics.bind_desktop_source, desktop, REASON.desktop) end
	hand(require("metrics.engine.system.topology_metrics").bind_topology_source, sources.topology, REASON.topology)
	report(sources, desktop, desktop_reason)
	-- A touchpad tap-to-click never reaches evdev as a button: the metrics
	-- count the touches libinput turns into one, under the desktop's setting.
	require("metrics.engine.tap_click_sources").bind(ports.keystats, ports.now_ms)
end

return M
