--- gestures/engine/media_actions.lua

--- ==============================================================================
--- MODULE: Media Actions (Linux)
--- DESCRIPTION:
--- The media and brightness actions: the tool that drives the system, and the
--- media key the desktop binds to the same thing, which gestures/engine/manager.lua
--- presses when the tool is missing or refuses.
---
--- ROOT CAUSE ENCODED:
--- The fallback was `xdotool key XF86...`, which exits zero and presses nothing
--- under Wayland, so a missing brightnessctl or playerctl left the action dead
--- with no error.
--- ==============================================================================

local M = {}

local BrightnessActions = require("shortcuts.engine.brightness_actions")
local SystemCommands = require("core.process.engine.system_commands")
local Brightness = BrightnessActions.load()

-- How long a media tool may take before its key is pressed instead.
local MEDIA_TOOL_TIMEOUT_S = 1

--- One brightness tool command, its program named for the trusted resolver.
--- @param action string Brightness action id.
--- @return string
local function brightness_tool(action)
	local program = Brightness.linux_program
	return "@{" .. program .. "}" .. BrightnessActions.linux_command(Brightness, action):sub(#program + 1)
end

--- The tool and the key of each action.
M.ACTIONS = {
	vol_up          = { tool = "@{pactl} set-sink-volume @DEFAULT_SINK@ +5%", key = "XF86AudioRaiseVolume" },
	vol_down        = { tool = "@{pactl} set-sink-volume @DEFAULT_SINK@ -5%", key = "XF86AudioLowerVolume" },
	mute            = { tool = "@{pactl} set-sink-mute @DEFAULT_SINK@ toggle", key = "XF86AudioMute" },
	brightness_up   = { tool = brightness_tool("brightness_up"), key = Brightness.actions.brightness_up.linux_key },
	brightness_down = { tool = brightness_tool("brightness_down"), key = Brightness.actions.brightness_down.linux_key },
	track_play      = { tool = "@{playerctl} play-pause", key = "XF86AudioPlay" },
	track_next      = { tool = "@{playerctl} next", key = "XF86AudioNext" },
	track_prev      = { tool = "@{playerctl} previous", key = "XF86AudioPrev" },
	track_stop      = { tool = "@{playerctl} stop", key = "XF86AudioStop" },
}

--- The shell command that runs an action's tool, its answer in the exit status.
--- @param media table An entry of ACTIONS.
--- @return string
function M.command(media)
	return SystemCommands.path("timeout") .. " " .. MEDIA_TOOL_TIMEOUT_S .. " " .. SystemCommands.fill(media.tool) .. " >/dev/null 2>&1"
end

return M
