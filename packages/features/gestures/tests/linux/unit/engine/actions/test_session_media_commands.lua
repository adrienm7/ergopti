--- tests/unit/gestures/engine/actions/test_session_media_commands.lua

--- ==============================================================================
--- MODULE: Session And Media Commands (Linux)
--- DESCRIPTION:
--- Runs what the session, application and media actions launch in a real shell
--- against stub tools: which program each one starts, with which arguments, and
--- that nothing of its answer reaches the driver's output.
--- ==============================================================================

local helpers = require("tests.helpers")
local SystemCommands = require("core.process.engine.system_commands")
local Session = require("gestures.engine.session_actions")
local Media = require("gestures.engine.media_actions")
local run_with_stubs = require("tests.support.gestures.stub_tools").run

local GNOME = "gdbus call --session --dest org.gnome.SessionManager --object-path /org/gnome/SessionManager"
	.. " --method org.gnome.SessionManager."
local KDE = "gdbus call --session --dest org.kde.Shutdown --object-path /Shutdown --method org.kde.Shutdown."

--- Every candidate chooser, viewer and settings window, in the order offered.
local APPLICATIONS = {
	open_emoji_picker = { { "plasma-emojier" }, { "ibus", " emoji" }, { "smile" } },
	open_task_manager = { { "gnome-system-monitor" }, { "plasma-systemmonitor" }, { "xfce4-taskmanager" },
		{ "mate-system-monitor" }, { "qps" }, { "lxtask" } },
	open_system_settings = { { "gnome-control-center" }, { "systemsettings" }, { "xfce4-settings-manager" },
		{ "cinnamon-settings" }, { "mate-control-center" }, { "lxqt-config" } },
}

--- The command one HANDLERS action backgrounds with only `available` installed.
local function launched(action, available)
	local commands = {}
	helpers.with_available_programs(available, function()
		require("gestures.engine.system_actions").HANDLERS[action]({
			run_background = function(command) commands[#commands + 1] = command end,
		})
	end)
	return commands
end

--- Runs a command and returns the stub calls and whatever it printed.
local function calls_and_output(command, stubs)
	local log, dir = run_with_stubs("{ " .. command .. '; } >"$STUBS/out" 2>&1', stubs)
	local file = assert(io.open(dir .. "/out", "rb"))
	local output = file:read("*a")
	file:close()
	os.execute("rm -rf '" .. dir .. "'")
	return log, output
end

--- A stub that answers on both streams, then fails.
local NOISY = "echo said; echo complaint >&2; exit 1"

helpers.describe("linux session commands (session-commands)", function()
	helpers.it("sleep waits for the keys to be released, then suspends", function()
		local log = run_with_stubs(SystemCommands.fill(Session.COMMANDS.sleep_computer),
			{ sleep = "", systemctl = "" })
		helpers.assert_eq(log, "sleep 1\nsystemctl suspend\n")
	end)

	helpers.it("asks each session manager its own method, silently", function()
		local asked = {
			log_out = { GNOME .. "Logout 1", KDE .. "logout", "xfce4-session-logout --logout" },
			restart_computer = { GNOME .. "Reboot", KDE .. "logoutAndReboot", "xfce4-session-logout --reboot" },
			shut_down = { GNOME .. "Shutdown", KDE .. "logoutAndShutdown", "xfce4-session-logout --halt" },
		}
		for action, expected in pairs(asked) do
			local log, output = calls_and_output(SystemCommands.fill(Session.COMMANDS[action]),
				{ gdbus = "echo complaint >&2; exit 1", ["xfce4-session-logout"] = "echo complaint >&2",
					systemctl = "", loginctl = "" })
			helpers.assert_eq(log, table.concat(expected, "\n") .. "\n", action)
			helpers.assert_eq(output, "", action)
		end
	end)

	helpers.it("the radio toggles read silently and stop on a state they do not know", function()
		for action, tool in pairs({ wifi_toggle = "nmcli", bluetooth_toggle = "bluetoothctl" }) do
			local log, output = calls_and_output(SystemCommands.fill(Session.COMMANDS[action]),
				{ [tool] = "echo complaint >&2; exit 0", rfkill = "" })
			helpers.assert_eq(output, "", action)
			helpers.assert_eq(log:find("\n"), #log, action .. " only reads")
		end
	end)

	helpers.it("both radio toggles are serialized", function()
		local Actions = require("gestures.engine.system_actions")
		for _, action in ipairs({ "wifi_toggle", "bluetooth_toggle" }) do
			helpers.assert_eq(Session.SERIALIZED[action], true)
			helpers.assert_contains(Actions.command_for(action, "label", false), "system-toggle.lock")
		end
	end)
end)

helpers.describe("linux session applications (session-commands)", function()
	helpers.it("opens each candidate when it is the installed one", function()
		for action, candidates in pairs(APPLICATIONS) do
			for _, candidate in ipairs(candidates) do
				local name = candidate[1]
				local commands = launched(action, { [name] = true })
				helpers.assert_eq(commands, { "{ " .. SystemCommands.path(name) .. (candidate[2] or "") .. "; }" }, name)
			end
		end
	end)

	helpers.it("tries the installed candidates in the desktop order", function()
		for action, candidates in pairs(APPLICATIONS) do
			local available, chain = {}, {}
			for index, candidate in ipairs(candidates) do
				available[candidate[1]] = true
				chain[index] = SystemCommands.path(candidate[1]) .. (candidate[2] or "")
			end
			helpers.assert_eq(launched(action, available), { "{ " .. table.concat(chain, " || ") .. "; }" }, action)
		end
	end)
end)

helpers.describe("linux media commands (media-commands)", function()
	local ACTIONS = {
		vol_up = { "pactl set-sink-volume @DEFAULT_SINK@ +5%", "XF86AudioRaiseVolume" },
		vol_down = { "pactl set-sink-volume @DEFAULT_SINK@ -5%", "XF86AudioLowerVolume" },
		mute = { "pactl set-sink-mute @DEFAULT_SINK@ toggle", "XF86AudioMute" },
		brightness_up = { "brightnessctl --class=backlight set +5%", "XF86MonBrightnessUp" },
		brightness_down = { "brightnessctl --class=backlight set 5%-", "XF86MonBrightnessDown" },
		track_play = { "playerctl play-pause", "XF86AudioPlay" },
		track_next = { "playerctl next", "XF86AudioNext" },
		track_prev = { "playerctl previous", "XF86AudioPrev" },
		track_stop = { "playerctl stop", "XF86AudioStop" },
	}

	helpers.it("runs each tool under a one-second limit, silently", function()
		for action, expected in pairs(ACTIONS) do
			local tool = expected[1]:match("^%S+")
			local log, output = calls_and_output(Media.command(Media.ACTIONS[action]),
				{ timeout = 'shift; exec "$@"', [tool] = NOISY })
			local first, second = log:match("^([^\n]*)\n([^\n]*)\n$")
			helpers.assert_eq(second, expected[1], action)
			helpers.assert_true(first:match("^timeout 1 %S*/?" .. tool:gsub("%-", "%%-") .. " ") ~= nil, first)
			helpers.assert_eq(output, "", action)
		end
	end)

	helpers.it("presses the matching media key when the tool cannot", function()
		local count = 0
		for action, media in pairs(Media.ACTIONS) do
			count = count + 1
			helpers.assert_eq(media.key, ACTIONS[action][2], action)
		end
		helpers.assert_eq(count, 9)
	end)
end)
