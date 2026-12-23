--- gestures/adapters/pointer_actions.lua

--- ==============================================================================
--- MODULE: Pointer Actions (Linux, X11)
--- DESCRIPTION:
--- The actions of the shared catalogue that click or turn the wheel where the
--- pointer is: one left, right or middle click, a double click and the four
--- scroll directions.
---
--- WHY X11 ONLY:
--- xdotool sends the button through XTEST, which Wayland does not carry. A
--- virtual mouse of the daemon would reach Wayland, but while one exists many
--- desktops count a mouse as connected and switch the touchpad off, and a
--- desktop needs a moment to notice a new one. The catalogue therefore asks for
--- `session:x11`, so the picker greys these under Wayland with their reason,
--- and the handler refuses there too.
---
--- FEATURES & RATIONALE:
--- 1. No borrowed modifier: Ctrl still held from the shortcut that fired the
---    action would turn a scroll into a zoom and a click into a multiple
---    selection, so the held modifiers are lifted for the time of the click.
--- 2. Waited for, and bounded: the modifiers come back right after, so xdotool
---    cannot be left in the background. It takes a few milliseconds.
--- 3. A click moves the caret: the daemon is told, as for a physical click,
---    so a hotstring never erases text typed somewhere else.
--- ==============================================================================

local M = {}

local ComboEmitter = require("gestures.engine.combo_emitter")
local EvdevCodes = require("platform.input.evdev_codes")
local Logger = require("core.logger.engine.shim")
local ShellRunner = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local Timings = require("core.timing.engine.timings")

local LOG = "gestures.pointer_actions"

--- How many wheel notches one scroll action turns.
M.SCROLL_NOTCHES = Timings.count("gestures", "scroll_action_notches")

--- Time between two clicks of one action, in milliseconds: xdotool's own
--- default is 100, which the caller would wait for at every notch.
M.CLICK_INTERVAL_MS = 1

--- How long xdotool may take, in seconds, before the modifiers come back
--- without it.
M.TOOL_TIMEOUT_S = 1

--- Each action's X11 button, how many times it is pressed, and for a click the
--- evdev button it stands for. X11 numbers the wheel directions as buttons.
M.ACTIONS = {
	left_click   = { button = 1, count = 1, evdev = EvdevCodes.BTN_LEFT },
	middle_click = { button = 2, count = 1, evdev = EvdevCodes.BTN_MIDDLE },
	right_click  = { button = 3, count = 1, evdev = EvdevCodes.BTN_RIGHT },
	double_click = { button = 1, count = 2, evdev = EvdevCodes.BTN_LEFT },
	scroll_up    = { button = 4, count = M.SCROLL_NOTCHES },
	scroll_down  = { button = 5, count = M.SCROLL_NOTCHES },
	scroll_left  = { button = 6, count = M.SCROLL_NOTCHES },
	scroll_right = { button = 7, count = M.SCROLL_NOTCHES },
}

--- The shell command of one action.
--- @param spec table An ACTIONS entry.
--- @return string
local function command_for(spec)
	return SystemCommands.fill(string.format("@{timeout} %d @{xdotool} click --repeat %d --delay %d %d >/dev/null 2>&1",
		M.TOOL_TIMEOUT_S, spec.count, M.CLICK_INTERVAL_MS, spec.button))
end

--- Runs one pointer action.
--- @param action string An ACTIONS id.
--- @param deps table { holding = fn() -> boolean, on_click = fn(evdev_code)|nil }.
--- @return boolean done
function M.run(action, deps)
	local spec = M.ACTIONS[action]
	if not spec then error("pointer_actions: unknown action '" .. tostring(action) .. "'", 2) end
	if require("core.ui.engine.display_server").is_wayland() then
		Logger.error(LOG, "%s: a Wayland session lets no program click or scroll for another.", action)
		return false
	end
	if spec.evdev and deps.holding() then
		Logger.warn(LOG, "%s was refused: another action holds a mouse button down.", action)
		return false
	end
	local done = ComboEmitter.without_modifiers(action, function() return ShellRunner.run(command_for(spec)) end)
	if not done then
		Logger.error(LOG, "%s did not reach the display (is xdotool installed?).", action)
		return false
	end
	if spec.evdev and deps.on_click then deps.on_click(spec.evdev) end
	Logger.debug(LOG, "%s sent.", action)
	return true
end

return M
