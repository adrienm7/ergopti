--- gestures/engine/session_actions.lua

--- ==============================================================================
--- MODULE: Session Actions (macOS)
--- DESCRIPTION:
--- The system actions that sleep, log out, restart or shut down the Mac, switch
--- its Wi-Fi and open Activity Monitor, each a native command run and logged by
--- gestures/engine/system_actions.lua under the dispatching parent.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is forced: System Events asks each application to quit, so an
---    unsaved document still stops the session from ending, as from the Apple
---    menu.
--- 2. No administrator rights: networksetup and pmset need none for these.
--- ==============================================================================

local M = {}

local AuxOwner = require("gestures.engine.actions_aux_owner")
local Logger = require("core.logger.engine.logger")
local System = require("gestures.engine.system_actions")

local LOG = "gestures.session_actions"

-- Reads and switches the Wi-Fi radio.
local NETWORKSETUP_BIN = "/usr/sbin/networksetup"

-- The process viewer every macOS ships.
local TASK_MANAGER_BUNDLE = "com.apple.ActivityMonitor"

--- Asks System Events to end the session.
--- @param command string Its AppleScript command.
--- @param label string What it does, for the log.
--- @param parent string|nil
--- @return boolean started
local function end_session(command, label, parent)
	return System.run_logged(System.OSASCRIPT_BIN, { "-e", 'tell application "System Events" to ' .. command }, label, parent)
end

--- Puts the computer to sleep now.
--- @param parent string|nil
--- @return boolean started
function M.sleep_computer(parent)
	return System.run_logged(System.PMSET_BIN, { "sleepnow" }, "Sleep the computer", parent)
end

--- Ends the session. Confirmed by the dispatcher first, as the two below.
--- @param parent string|nil
--- @return boolean started
function M.log_out(parent)
	return end_session("log out", "Log out", parent)
end

--- Restarts the computer.
--- @param parent string|nil
--- @return boolean started
function M.restart_computer(parent)
	return end_session("restart", "Restart the computer", parent)
end

--- Shuts the computer down.
--- @param parent string|nil
--- @return boolean started
function M.shut_down(parent)
	return end_session("shut down", "Shut down the computer", parent)
end

--- Opens Activity Monitor.
--- @param parent string|nil
--- @return boolean started
function M.open_task_manager(parent)
	return System.run_logged(System.OPEN_BIN, { "-b", TASK_MANAGER_BUNDLE }, "Open Activity Monitor", parent)
end

--- Runs one networksetup query and hands its answer on.
--- @param args table
--- @param on_answer function fn(stdout) when it succeeded.
--- @param parent string|nil
--- @return boolean started
local function with_networksetup(args, on_answer, parent)
	return AuxOwner.run(NETWORKSETUP_BIN, args, "Toggle Wi-Fi", function(ok, out, stderr)
		if ok and type(out) == "string" then return on_answer(out) end
		Logger.error(LOG, "Wi-Fi could not be read: %s.", tostring(stderr))
	end, parent)
end

--- Switches Wi-Fi off, or on. The radio's device name changes with the Mac, so
--- it is read first.
--- @param parent string|nil
--- @return boolean started
function M.wifi_toggle(parent)
	return with_networksetup({ "-listallhardwareports" }, function(ports)
		local device = ports:match("Hardware Port: Wi%-Fi\nDevice: (%w+)")
		if not device then
			Logger.error(LOG, "Wi-Fi could not be switched: this Mac lists no Wi-Fi device.")
			return
		end
		with_networksetup({ "-getairportpower", device }, function(state)
			local power = state:match(": (%a+)%s*$")
			if power ~= "On" and power ~= "Off" then
				Logger.error(LOG, "Wi-Fi could not be switched: unreadable state '%s'.", state)
				return
			end
			local wanted = power == "On" and "off" or "on"
			System.run_logged(NETWORKSETUP_BIN, { "-setairportpower", device, wanted }, "Switch Wi-Fi " .. wanted, parent)
		end, parent)
	end, parent)
end

return M
