--- gestures/adapters/window_placement.lua

--- ==============================================================================
--- MODULE: Window Placement (Linux, X11)
--- DESCRIPTION:
--- Puts the active window in a half or a quarter of its screen, or at its
--- centre. The zones are the shared ones (_shared/shortcuts/engine/window_zones.lua).
---
--- WHY X11 ONLY:
--- No Wayland protocol lets one application move another one's window. The
--- actions require `session:x11` in the shared catalogue, so the picker greys
--- them under Wayland with their reason, and the handler refuses there too.
---
--- FEATURES & RATIONALE:
--- 1. One read: the window, its frame, the work area and the monitors come from
---    one shell command, so nothing changes between two reads.
--- 2. The panels stay free: EWMH gives one work area for the whole desktop, so
---    each monitor is cut by it.
--- 3. The visible frame fills the zone. A window manager's title bar is added
---    around the window it is asked to size, and a GTK window that draws its own
---    title bar counts an invisible shadow in its size: both are compensated.
--- 4. A maximized window is given its own size back first, then measured: a
---    maximized window declares neither its frame nor its shadow. That takes the
---    window manager a moment, which a timer waits for, never the keyboard.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local PointerWarp = require("gestures.adapters.pointer_warp")
local ShellRunner = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local Timings = require("core.timing.engine.timings")
local Zones = require("shortcuts.engine.window_zones")

local LOG = "gestures.window_placement"

--- How long a window that was maximized gets before it is measured, in seconds.
M.UNMAXIMIZE_SETTLE_S = Timings.ms("gestures", "window_unmaximize_settle_ms") / 1000

--- Reads everything a placement needs about the active window.
M.STATE_COMMAND = 'win=$(@{xdotool} getactivewindow 2>/dev/null) && echo "WINDOW=$win"'
	.. ' && @{xprop} -id "$win" _NET_WM_WINDOW_TYPE _NET_WM_STATE _NET_FRAME_EXTENTS _GTK_FRAME_EXTENTS 2>/dev/null'
	.. ' && @{xwininfo} -id "$win" 2>/dev/null'
	.. ' && @{xprop} -root _NET_WORKAREA _NET_CURRENT_DESKTOP 2>/dev/null'
	.. " && " .. PointerWarp.MONITORS_COMMAND





-- ==========================
-- ==========================
-- ======= 1/ Parsing =======
-- ==========================
-- ==========================

--- The numbers of an xprop CARDINAL property, empty when the window has none.
--- @param text string
--- @param name string
--- @return table
local function cardinals(text, name)
	local values = {}
	local list = text:match(name .. "%(CARDINAL%) = ([%d, ]+)")
	for value in (list or ""):gmatch("%d+") do values[#values + 1] = tonumber(value) end
	return values
end

--- Four extents in EWMH order, zero when the window declares none.
--- @param values table
--- @return table { left, right, top, bottom }
local function extents(values)
	return { left = values[1] or 0, right = values[2] or 0, top = values[3] or 0, bottom = values[4] or 0 }
end

--- The part of a monitor the panels leave free.
--- @param monitor table { x, y, w, h }.
--- @param work table|nil The desktop's work area { x, y, w, h }.
--- @return table area
function M.usable_area(monitor, work)
	if not work then return monitor end
	local left, top = math.max(monitor.x, work.x), math.max(monitor.y, work.y)
	local right = math.min(monitor.x + monitor.w, work.x + work.w)
	local bottom = math.min(monitor.y + monitor.h, work.y + work.h)
	if right <= left or bottom <= top then return monitor end
	return { x = left, y = top, w = right - left, h = bottom - top }
end

--- Reads the state the command printed.
--- @param text string
--- @return table|nil state { window, maximized, visible, frame, shadow, area }: what
---   the user sees of the window, the title bar around it, and the shadow inside it.
--- @return string|nil reason Why there is none.
function M.parse(text)
	if type(text) ~= "string" then return nil, "no_answer" end
	local window = text:match("WINDOW=(%d+)")
	if not window then return nil, "no_window" end
	if text:find("_NET_WM_WINDOW_TYPE_DESKTOP", 1, true) or text:find("_NET_WM_WINDOW_TYPE_DOCK", 1, true) then
		return nil, "desktop_shell"
	end
	local x, y = text:match("Absolute upper%-left X:%s+(%-?%d+)"), text:match("Absolute upper%-left Y:%s+(%-?%d+)")
	local w, h = text:match("\n%s*Width:%s+(%d+)"), text:match("\n%s*Height:%s+(%d+)")
	x, y, w, h = tonumber(x), tonumber(y), tonumber(w), tonumber(h)
	if not (x and y and w and h) then return nil, "no_geometry" end
	local frame, shadow = extents(cardinals(text, "_NET_FRAME_EXTENTS")), extents(cardinals(text, "_GTK_FRAME_EXTENTS"))
	local visible = {
		x = x - frame.left + shadow.left, y = y - frame.top + shadow.top,
		w = w + frame.left + frame.right - shadow.left - shadow.right,
		h = h + frame.top + frame.bottom - shadow.top - shadow.bottom,
	}
	local monitors = PointerWarp.parse_monitors(text)
	if #monitors == 0 then return nil, "no_monitor" end
	local index = PointerWarp.monitor_at(monitors, visible.x + visible.w / 2, visible.y + visible.h / 2) or 1
	local areas = cardinals(text, "_NET_WORKAREA")
	local first = (cardinals(text, "_NET_CURRENT_DESKTOP")[1] or 0) * 4
	local work = areas[first + 4] and { x = areas[first + 1], y = areas[first + 2], w = areas[first + 3], h = areas[first + 4] }
	return { window = window, maximized = text:find("_NET_WM_STATE_MAXIMIZED_", 1, true) ~= nil, visible = visible, frame = frame, shadow = shadow,
		area = M.usable_area(monitors[index], work) }
end





-- ============================
-- ============================
-- ======= 2/ Placement =======
-- ============================
-- ============================

--- The command that moves the window so its visible frame is at `rect`. EWMH
--- takes the corner of the managed frame, but the size of the window inside it.
--- @param state table From parse().
--- @param rect table { x, y, w, h }; w and h nil keep the size.
--- @return string
function M.move_command(state, rect)
	local frame, shadow = state.frame, state.shadow
	local width = rect.w and (rect.w - frame.left - frame.right + shadow.left + shadow.right) or -1
	local height = rect.h and (rect.h - frame.top - frame.bottom + shadow.top + shadow.bottom) or -1
	return SystemCommands.fill(string.format(
		"@{wmctrl} -i -r %s -e 0,%d,%d,%d,%d", state.window, rect.x - shadow.left, rect.y - shadow.top, width, height))
end

--- Reads the active window, or says why not.
--- @param action string For the log.
--- @return table|nil state
local function read_state(action)
	local state, reason = M.parse(ShellRunner.exec(SystemCommands.fill(M.STATE_COMMAND)))
	if not state then
		Logger.warn(LOG, "%s was refused: the active window could not be read (%s).", action, tostring(reason))
	end
	return state
end

--- Moves a window that has its own size.
--- @param action string A zone id, or center_window.
--- @param state table From parse().
--- @return boolean placed
local function place(action, state)
	local rect
	if action == "center_window" then
		local x, y = Zones.center(state.area, state.visible.w, state.visible.h)
		rect = { x = x, y = y }
	else
		rect = Zones.place(state.area, assert(Zones.ZONES[action], "window_placement: unknown action " .. tostring(action)))
	end
	if not ShellRunner.run(M.move_command(state, rect)) then
		Logger.error(LOG, "%s was refused by the window manager.", action)
		return false
	end
	Logger.info(LOG, "%s: the active window was placed.", action)
	return true
end

--- Runs one placement.
--- @param action string A zone id, or center_window.
--- @param after function|nil fn(seconds, callback), the timer (tests).
--- @return boolean started
function M.run(action, after)
	if require("core.ui.engine.display_server").is_wayland() then
		Logger.error(LOG, "%s: a Wayland session lets no program move another one's window.", action)
		return false
	end
	local state = read_state(action)
	if not state then return false end
	if not state.maximized then return place(action, state) end
	if not ShellRunner.run(SystemCommands.fill("@{wmctrl} -i -r " .. state.window
		.. " -b remove,maximized_vert,maximized_horz")) then
		Logger.error(LOG, "%s: the maximized window could not be restored.", action)
		return false
	end
	after = after or require("core.events.timer_scheduler").after
	after(M.UNMAXIMIZE_SETTLE_S, function()
		local restored = read_state(action)
		if not restored then return end
		if restored.window ~= state.window then
			Logger.info(LOG, "%s was dropped: another window became active meanwhile.", action)
			return
		end
		place(action, restored)
	end)
	return true
end

return M
