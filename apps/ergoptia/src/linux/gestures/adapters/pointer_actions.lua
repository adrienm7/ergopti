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

local EvdevCodes = require("platform.input.evdev_codes")
local Logger = require("core.logger.engine.shim")
local SharedActions = require("shortcuts.engine.actions.pointer_actions")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "gestures.pointer_actions"

-- The X11 button of each mouse button, and the evdev button it stands for.
local BUTTONS = {
	left = { x11 = 1, evdev = EvdevCodes.BTN_LEFT },
	middle = { x11 = 2, evdev = EvdevCodes.BTN_MIDDLE },
	right = { x11 = 3, evdev = EvdevCodes.BTN_RIGHT },
}

-- X11 numbers the wheel directions as buttons.
local WHEEL_BUTTONS = { up = 4, down = 5, left = 6, right = 7 }

--- The shell command of one action.
--- @param button integer X11 button.
--- @param count integer How many times it is pressed.
--- @param timings table The timing registry.
--- @return string
local function command_for(button, count, timings)
	return SystemCommands.fill(string.format("@{timeout} %d @{xdotool} click --repeat %d --delay %d %d >/dev/null 2>&1",
		timings.ms("gestures", "pointer_tool_timeout_ms") / 1000, count,
		timings.ms("gestures", "pointer_click_interval_ms"), button))
end

--- Runs one pointer action.
--- @param action string An id of the shared pointer actions.
--- @param deps table { holding = fn() -> boolean, on_click = fn(evdev_code)|nil,
---   without_modifiers = fn(label, body) -> boolean, timings = the timing registry,
---   shell = the shell runner }.
--- @return boolean done
function M.run(action, deps)
	local spec = assert(SharedActions.ACTIONS[action], "pointer_actions: unknown action")
	if require("core.ui.engine.display_server").is_wayland() then
		Logger.error(LOG, "%s: a Wayland session lets no program click or scroll for another.", action)
		return false
	end
	local button = BUTTONS[spec.button]
	if button and deps.holding() then
		Logger.warn(LOG, "%s was refused: another action holds a mouse button down.", action)
		return false
	end
	local command = button and command_for(button.x11, spec.count, deps.timings)
		or command_for(WHEEL_BUTTONS[spec.wheel], deps.timings.count("gestures", "scroll_action_notches"), deps.timings)
	if not deps.without_modifiers(action, function() return deps.shell.run(command) end) then
		Logger.error(LOG, "%s did not reach the display (is xdotool installed?).", action)
		return false
	end
	if button and deps.on_click then deps.on_click(button.evdev) end
	Logger.debug(LOG, "%s sent.", action)
	return true
end

return M
