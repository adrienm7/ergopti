--- gestures/engine/session_actions.lua

--- ==============================================================================
--- MODULE: Session Actions (Linux)
--- DESCRIPTION:
--- The system actions that sleep, log out, restart or shut down the computer,
--- switch its radios, and open its settings, its process viewer or an emoji
--- chooser. Data only: gestures/engine/system_actions.lua runs these commands and
--- applications like its own.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is forced: the desktop's own session manager asks each application
---    to close, so an unsaved document still holds the session. logind is only
---    for a desktop that has none.
--- 2. No administrator rights: logind, NetworkManager and BlueZ let the user of
---    the active session do all of this without a password.
--- ==============================================================================

local M = {}

--- One method of the desktop's own session manager, which asks each application
--- to close first. GNOME, Cinnamon and MATE answer the first name, KDE Plasma
--- the second.
--- @param gnome string A method of org.gnome.SessionManager, with its arguments.
--- @param kde string A method of org.kde.Shutdown.
--- @return string
local function session_manager(gnome, kde)
	return "@{gdbus} call --session --dest org.gnome.SessionManager --object-path /org/gnome/SessionManager"
		.. " --method org.gnome.SessionManager." .. gnome .. " 2>/dev/null"
		.. " || @{gdbus} call --session --dest org.kde.Shutdown --object-path /Shutdown"
		.. " --method org.kde.Shutdown." .. kde .. " 2>/dev/null"
end

--- The fixed shell command of each action.
M.COMMANDS = {
	-- logind lets the user of the active session do these without a password.
	-- The last command of each serves a desktop without a session manager.
	sleep_computer = "@{sleep} 1 && @{systemctl} suspend",
	-- 1 = without GNOME's own question: the confirmation has asked already.
	log_out = session_manager("Logout 1", "logout")
		.. ' || @{xfce4-session-logout} --logout 2>/dev/null || @{loginctl} terminate-session "$XDG_SESSION_ID"',
	restart_computer = session_manager("Reboot", "logoutAndReboot")
		.. " || @{xfce4-session-logout} --reboot 2>/dev/null || @{systemctl} reboot",
	shut_down = session_manager("Shutdown", "logoutAndShutdown")
		.. " || @{xfce4-session-logout} --halt 2>/dev/null || @{systemctl} poweroff",
	wifi_toggle = 'state=$(@{nmcli} radio wifi 2>/dev/null) && case "$state" in'
		.. " enabled) @{nmcli} radio wifi off;; disabled) @{nmcli} radio wifi on;; *) false;; esac",
	-- bluetoothctl waits for ever for a service that is not running. A radio the
	-- desktop switched off is soft-blocked, and stays off until rfkill lifts it.
	bluetooth_toggle = 'state=$(@{timeout} 5 @{bluetoothctl} show 2>/dev/null) && case "$state" in'
		.. " *'Powered: yes'*) @{timeout} 5 @{bluetoothctl} power off;;"
		.. " *'Powered: no'*) @{rfkill} unblock bluetooth 2>/dev/null; @{timeout} 5 @{bluetoothctl} power on;;"
		.. " *) false;; esac",
}

--- The actions that read a state and write the one derived from it.
M.SERIALIZED = { wifi_toggle = true, bluetooth_toggle = true }

--- The applications each action opens the first installed of, in order: GNOME,
--- KDE Plasma, Xfce, then the smaller desktops. Linux desktops share no emoji
--- chooser: KDE Plasma ships plasma-emojier, GNOME's IBus answers `ibus emoji`
--- (the panel its text fields open on Ctrl+.), and Smile is the one the others
--- install. Each copies the emoji, so the user pastes it where they typed.
M.APPLICATIONS = {
	open_emoji_picker = {
		{ binary = "plasma-emojier", command = "@{plasma-emojier}" },
		{ binary = "ibus", command = "@{ibus} emoji" },
		{ binary = "smile", command = "@{smile}" },
	},
	open_task_manager = {
		{ binary = "gnome-system-monitor", command = "@{gnome-system-monitor}" },
		{ binary = "plasma-systemmonitor", command = "@{plasma-systemmonitor}" },
		{ binary = "xfce4-taskmanager", command = "@{xfce4-taskmanager}" },
		{ binary = "mate-system-monitor", command = "@{mate-system-monitor}" },
		{ binary = "qps", command = "@{qps}" },
		{ binary = "lxtask", command = "@{lxtask}" },
	},
	open_system_settings = {
		{ binary = "gnome-control-center", command = "@{gnome-control-center}" },
		{ binary = "systemsettings", command = "@{systemsettings}" },
		{ binary = "xfce4-settings-manager", command = "@{xfce4-settings-manager}" },
		{ binary = "cinnamon-settings", command = "@{cinnamon-settings}" },
		{ binary = "mate-control-center", command = "@{mate-control-center}" },
		{ binary = "lxqt-config", command = "@{lxqt-config}" },
	},
}

return M
