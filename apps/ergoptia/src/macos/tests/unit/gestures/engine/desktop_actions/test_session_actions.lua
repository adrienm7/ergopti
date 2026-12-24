--- tests/unit/gestures/engine/desktop_actions/test_session_actions.lua

--- ==============================================================================
--- MODULE: Session Actions (macOS)
--- DESCRIPTION:
--- Pins the exact command each action that sleeps, ends the session, switches
--- Wi-Fi or opens Activity Monitor hands to the parent-scoped owner, and
--- replays the answers of networksetup.
---
--- ROOT CAUSE ENCODED:
--- The displays could be put to sleep from a shortcut; the Mac could not, and
--- neither the session nor the radio could be reached.
--- ==============================================================================

local helpers = require("tests.helpers")

local PARENT = "gestures"

--- Loads the module over a recording owner of native commands.
--- @param body function fn(Session, record), record.runs = { { bin, args, done, parent } }.
local function with_session(body)
	local record = { runs = {} }
	local saved = package.loaded["gestures.engine.actions_aux_owner"]
	package.loaded["gestures.engine.actions_aux_owner"] = {
		run = function(bin, args, _, done, parent)
			record.runs[#record.runs + 1] = { bin = bin, args = args, done = done, parent = parent }
			return true
		end,
		register_pause_listener = function() end,
	}
	package.loaded["gestures.engine.system_actions"] = nil
	package.loaded["gestures.engine.session_actions"] = nil
	local ok, err = pcall(function()
		body(helpers.load_with_stubs("gestures.engine.session_actions"), record)
	end)
	package.loaded["gestures.engine.actions_aux_owner"] = saved
	package.loaded["gestures.engine.system_actions"] = nil
	package.loaded["gestures.engine.session_actions"] = nil
	if not ok then error(err, 0) end
end

local function assert_run(run, bin, args)
	helpers.assert_true(run ~= nil, bin .. " must run")
	helpers.assert_eq(run.bin, bin)
	helpers.assert_eq(run.args, args)
	helpers.assert_eq(run.parent, PARENT, "the command belongs to the dispatching parent")
end

local function complete(run, ok, out) run.done(ok, out, "") end

helpers.describe("macOS session actions (session-actions)", function()
	-- « shut down » without a target application is a syntax error that does nothing.
	helpers.it("sleep, log out, restart and shut down each run their own command (power-actions)", function()
		with_session(function(System, record)
			helpers.assert_eq(System.sleep_computer(PARENT), true)
			assert_run(record.runs[1], "/usr/bin/pmset", { "sleepnow" })
			System.log_out(PARENT)
			assert_run(record.runs[2], "/usr/bin/osascript", { "-e", 'tell application "System Events" to log out' })
			System.restart_computer(PARENT)
			assert_run(record.runs[3], "/usr/bin/osascript", { "-e", 'tell application "System Events" to restart' })
			System.shut_down(PARENT)
			assert_run(record.runs[4], "/usr/bin/osascript", { "-e", 'tell application "System Events" to shut down' })
		end)
	end)

	-- The Wi-Fi device is en0 on most Macs and en1 on others: guessed, the switch
	-- would act on the Ethernet port of those.
	helpers.it("wifi_toggle reads the device and its state, then switches it (radio-actions)", function()
		local ports = "\nHardware Port: Ethernet\nDevice: en0\nEthernet Address: 00:00\n"
			.. "\nHardware Port: Wi-Fi\nDevice: en1\nEthernet Address: 00:01\n"
		for state, wanted in pairs({ On = "off", Off = "on" }) do
			with_session(function(System, record)
				helpers.assert_eq(System.wifi_toggle(PARENT), true)
				assert_run(record.runs[1], "/usr/sbin/networksetup", { "-listallhardwareports" })
				complete(record.runs[1], true, ports)
				assert_run(record.runs[2], "/usr/sbin/networksetup", { "-getairportpower", "en1" })
				complete(record.runs[2], true, "Wi-Fi Power (en1): " .. state .. "\n")
				assert_run(record.runs[3], "/usr/sbin/networksetup", { "-setairportpower", "en1", wanted })
			end)
		end
	end)

	helpers.it("wifi_toggle switches nothing without a Wi-Fi device or a readable state (radio-actions)", function()
		with_session(function(System, record)
			System.wifi_toggle(PARENT)
			complete(record.runs[1], true, "Hardware Port: Ethernet\nDevice: en0\n")
			helpers.assert_eq(#record.runs, 1)
			System.wifi_toggle(PARENT)
			complete(record.runs[2], true, "Hardware Port: Wi-Fi\nDevice: en1\n")
			complete(record.runs[3], true, "Error: en1 is not a Wi-Fi interface.")
			helpers.assert_eq(#record.runs, 3)
		end)
	end)

	helpers.it("open_task_manager opens Activity Monitor (radio-actions)", function()
		with_session(function(System, record)
			helpers.assert_eq(System.open_task_manager(PARENT), true)
			assert_run(record.runs[1], "/usr/bin/open", { "-b", "com.apple.ActivityMonitor" })
		end)
	end)
end)
