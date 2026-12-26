--- tests/unit/gestures/engine/actions/test_session_actions.lua

--- ==============================================================================
--- MODULE: Session Actions (Linux)
--- DESCRIPTION:
--- Runs the commands that end the session or switch a radio in a real shell
--- against stub tools, and checks which process viewer opens.
---
--- ROOT CAUSES ENCODED:
--- 1. logind ends a session without asking anyone: used first, it would close an
---    application over its unsaved document.
--- 2. A radio toggle that acts on a state it could not read switches a radio the
---    user meant to leave alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local SystemCommands = require("core.process.engine.system_commands")
local run_with_stubs = require("tests.support.gestures.stub_tools").run

helpers.describe("linux session actions (session-actions)", function()
	-- power-actions: the desktop's session manager lets an application keep its
	-- unsaved document; logind is only for a desktop that has none.
	helpers.it("ending the session asks the first session manager that answers (power-actions)", function()
		local SystemActions = require("gestures.engine.system_actions")
		local cases = {
			{ gdbus = 'case "$*" in *org.gnome*) exit 0;; *) exit 1;; esac', last = "gdbus", manager = "org.gnome.SessionManager" },
			{ gdbus = 'case "$*" in *org.kde*) exit 0;; *) exit 1;; esac', last = "gdbus", manager = "org.kde.Shutdown" },
			{ gdbus = "exit 1", xfce = "exit 0", last = "xfce4-session-logout" },
			{ gdbus = "exit 1", xfce = "exit 1" },
		}
		local direct = { log_out = "loginctl terminate-session", restart_computer = "systemctl reboot",
			shut_down = "systemctl poweroff" }
		for action, fallback in pairs(direct) do
			for index, case in ipairs(cases) do
				local log = run_with_stubs(SystemCommands.fill(SystemActions.COMMANDS[action]), {
					gdbus = case.gdbus, ["xfce4-session-logout"] = case.xfce or "exit 1",
					systemctl = "", loginctl = "",
				})
				local last = log:match("([^\n]+)\n$") or ""
				helpers.assert_true(last:find(case.last or fallback, 1, true) == 1, action .. " case " .. index .. ": " .. log)
				if case.manager then helpers.assert_true(last:find(case.manager, 1, true) ~= nil, log) end
			end
		end
	end)

	helpers.it("the radio toggles switch the state they read, and nothing they could not read (radio-actions)", function()
		local SystemActions = require("gestures.engine.system_actions")
		local cases = {
			{ "wifi_toggle", "nmcli", 'radio wifi" ]', "enabled", "nmcli radio wifi off" },
			{ "wifi_toggle", "nmcli", 'radio wifi" ]', "disabled", "nmcli radio wifi on" },
			{ "bluetooth_toggle", "bluetoothctl", 'show" ]', "Powered: yes", "bluetoothctl power off" },
			{ "bluetooth_toggle", "bluetoothctl", 'show" ]', "Powered: no", "bluetoothctl power on" },
			{ "wifi_toggle", "nmcli", 'radio wifi" ]', "" },
			{ "bluetooth_toggle", "bluetoothctl", 'show" ]', "No default controller available" },
		}
		for index, case in ipairs(cases) do
			local action, tool, query, state, wanted = (table.unpack or unpack)(case, 1, 5)
			local log = run_with_stubs(SystemCommands.fill(SystemActions.COMMANDS[action]), {
				[tool] = '[ "$*" = "' .. query .. ' && echo "' .. state .. '"; exit 0', rfkill = "exit 0",
			})
			local last = log:match("([^\n]+)\n$")
			if wanted then
				helpers.assert_eq(last, wanted, action .. " case " .. index)
			else
				helpers.assert_true(not log:find("power o", 1, true) and not log:find("wifi o", 1, true), log)
			end
			helpers.assert_eq(log:find("rfkill unblock bluetooth", 1, true) ~= nil, state == "Powered: no")
		end
	end)

	helpers.it("open_task_manager starts the installed process viewer (radio-actions)", function()
		helpers.with_available_programs({ ["xfce4-taskmanager"] = true }, function()
			local commands = {}
			require("gestures.engine.system_actions").HANDLERS.open_task_manager({
				run_background = function(command) commands[#commands + 1] = command end,
			})
			helpers.assert_eq(commands, { "{ /usr/bin/xfce4-taskmanager; }" })
		end)
	end)
end)
