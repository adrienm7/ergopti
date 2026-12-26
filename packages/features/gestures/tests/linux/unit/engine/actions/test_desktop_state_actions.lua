--- tests/unit/gestures/engine/actions/test_desktop_state_actions.lua

--- ==============================================================================
--- MODULE: Desktop State Actions (Linux)
--- DESCRIPTION:
--- Runs the commands that read the selection aloud and switch « do not disturb »
--- in a real shell against stub tools, and checks which window receives Ctrl+H.
---
--- ROOT CAUSES ENCODED:
--- 1. Switching the setting of a desktop that is installed but not running
---    succeeds and changes nothing.
--- 2. A selection holding « @{…} » or an apostrophe is text to read, never a
---    program to name nor shell text.
--- 3. Ctrl+H outside a file manager erases a character or opens a history.
--- 4. BusyBox's flock (Alpine) refuses the options only util-linux has: the voice
---    stayed silent there.
--- ==============================================================================

local helpers = require("tests.helpers")
local SystemCommands = require("core.process.engine.system_commands")
local State = require("gestures.engine.desktop_state_actions")
local run_with_stubs = require("tests.support.gestures.stub_tools").run

--- Runs a handler over recording ports.
--- @param action string
--- @param ports table|nil Overrides of the ports.
--- @return table record { commands, notices, combos }
local function handle(action, ports)
	local record = { commands = {}, notices = {}, combos = {} }
	ports = ports or {}
	State.HANDLERS[action]({
		run_background = function(command) record.commands[#record.commands + 1] = command end,
		notify = function(key) record.notices[#record.notices + 1] = key end,
		emit_combo = function(combo) record.combos[#record.combos + 1] = combo; return true end,
		capture_file_manager = ports.capture, has_command = function() return false end,
		timings = require("core.timing.engine.timings"),
		clipboard = { read_primary = function() return ports.read_ok ~= false, ports.text or "" end },
	})
	return record
end

helpers.describe("linux desktop state actions (desktop-state-actions)", function()
	helpers.it("the voice reads the exact selection, and nothing without one (speak-selection)", function()
		local text = "l'été $(id) \"x\"\nfin"
		local log = run_with_stubs(State.speech_command(text), { ["spd-say"] = "exit 0" })
		helpers.assert_eq(log, "spd-say --wait -- " .. text .. "\n")
		helpers.assert_contains(State.speech_command("@{rm}"), "'@{rm}'")
		for _, ports in ipairs({ { text = " \n" }, { read_ok = false } }) do
			local record = handle("speak_selection", ports)
			helpers.assert_eq(record.commands, {})
			helpers.assert_eq(record.notices, { "system_actions.speak_no_selection" })
		end
		helpers.assert_eq(#handle("speak_selection", { text = "a" }).commands, 1)
	end)

	helpers.it("the same action stops the reading in progress (speak-selection)", function()
		-- The first reading is still talking when the second press comes.
		local command = State.speech_command("text")
		local log = run_with_stubs("( " .. command .. " ) & sleep 0.3; ( " .. command .. " ); wait",
			{ ["spd-say"] = '[ "$1" = --wait ] && sleep 1; exit 0' })
		helpers.assert_eq(log, "spd-say --wait -- text\nspd-say --cancel\n")
	end)

	helpers.it("the lock asks flock for nothing BusyBox lacks (speak-selection)", function()
		-- Its options: -s, -x, -u, -n and -c. A stub that refuses the others stands for it.
		local log = run_with_stubs(State.speech_command("text"), {
			["flock"] = 'for one; do case "$one" in -[sxunc]) ;; -*) exit 1 ;; esac; done; exit 0',
			["spd-say"] = "exit 0",
		})
		helpers.assert_eq(log, "flock -n 9\nspd-say --wait -- text\n")
	end)

	helpers.it("a long selection is cut before a whole character (speak-selection)", function()
		local record = handle("speak_selection", { text = "a" .. ("é"):rep(20000) })
		local read = record.commands[1]:match("'(a[^']*)'")
		helpers.assert_eq(#read, 29999)
		helpers.assert_eq(read:sub(-2), "é")
	end)
end)

helpers.describe("linux do not disturb and hidden files (desktop-state-actions)", function()
	helpers.it("do not disturb switches the running desktop's own setting (do-not-disturb)", function()
		local function all() return true end
		local cases = {
			{ "ubuntu:GNOME", "gsettings", "true", "gsettings set org.gnome.desktop.notifications show-banners false" },
			{ "GNOME", "gsettings", "false", "gsettings set org.gnome.desktop.notifications show-banners true" },
			{ "X-Cinnamon", "gsettings", "true",
				"gsettings set org.cinnamon.desktop.notifications display-notifications false" },
			{ "MATE", "gsettings", "false", "gsettings set org.mate.NotificationDaemon do-not-disturb true" },
			-- An unreadable setting is left alone.
			{ "GNOME", "gsettings", "", "gsettings get org.gnome.desktop.notifications show-banners" },
			{ "XFCE", "xfconf-query", "", "xfconf-query -c xfce4-notifyd -p /do-not-disturb --toggle" },
			{ "sway", "dunstctl", "", "dunstctl set-paused toggle" },
		}
		for index, case in ipairs(cases) do
			local session, tool, answer, wanted = (table.unpack or unpack)(case, 1, 4)
			local log = run_with_stubs(SystemCommands.fill(State.do_not_disturb_command(session, all)),
				{ [tool] = "echo '" .. answer .. "'" })
			helpers.assert_eq(log:match("([^\n]+)\n$"), wanted, "case " .. index)
		end
	end)

	helpers.it("Plasma's date is written when it is past and removed when it is ahead (do-not-disturb)", function()
		local target = " --notify --file plasmanotifyrc --group DoNotDisturb --key Until"
		local command = State.do_not_disturb_command("KDE", function(name) return name == "kwriteconfig6" end)
		for until_date, on in pairs({ [""] = false, ["2020,8,9,8,5,1.5"] = false, ["2999,1,1,0,0,0"] = true }) do
			local log = run_with_stubs(SystemCommands.fill(command),
				{ kreadconfig6 = "echo '" .. until_date .. "'", kwriteconfig6 = "exit 0", date = "exec " .. helpers.program("date") .. ' "$@"' })
			local last = log:match("(kwriteconfig6[^\n]*)\n$")
			if on then
				helpers.assert_eq(last, "kwriteconfig6" .. target .. " --delete")
			else
				helpers.assert_true(last:find("^kwriteconfig6" .. target:gsub("%-", "%%-") .. " %d%d%d%d,%d+,%d+,%d+,%d+,%d+$") ~= nil, last)
			end
		end
	end)

	helpers.it("a desktop without the setting says so (do-not-disturb)", function()
		helpers.assert_nil(State.do_not_disturb_command("LXQt", function() return false end))
		helpers.assert_nil(State.do_not_disturb_command(nil, function() return false end))
		local record = handle("do_not_disturb_toggle")
		helpers.assert_eq(record.commands, {})
		helpers.assert_eq(record.notices, { "system_actions.do_not_disturb_unavailable" })
	end)

	helpers.it("Ctrl+H reaches a focused file manager only (hidden-files)", function()
		local function focused(captured)
			return handle("hidden_files_toggle", { capture = function() return captured end })
		end
		helpers.assert_eq(focused(function() return true end).combos, { "ctrl+h" })
		for _, record in ipairs({ focused(function() return false end), focused(nil) }) do
			helpers.assert_eq(record.combos, {})
			helpers.assert_eq(record.notices, { "system_actions.no_folder" })
		end
	end)
end)
