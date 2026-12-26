--- tests/unit/gestures/engine/actions/desktop/test_session_commands.lua

--- ==============================================================================
--- MODULE: Session Commands Named and Refused (macOS)
--- DESCRIPTION:
--- The name each session command carries into the log, the answer of the owner
--- that starts it, and what is said when the Wi-Fi radio cannot be switched.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

local TAG = "gestures.session_actions"
local PARENT = "shortcut_bindings"
local OWNED = { "gestures.engine.session_actions", "gestures.engine.system_actions",
	"gestures.engine.actions_aux_owner", "core.logger.engine.logger" }
local WIFI_PORTS = "Hardware Port: Wi-Fi\nDevice: en1\n"

--- Loads the module over recording owners.
--- @param body function fn(Session, world, log)
local function with_session(body)
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		local world = { commands = {}, queries = {}, started = true }
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["gestures.engine.actions_aux_owner"] = { run = function(_, args, label, done, parent)
			world.queries[#world.queries + 1] = { args = args, label = label, done = done, parent = parent }
			return world.started
		end }
		package.loaded["gestures.engine.system_actions"] = {
			OSASCRIPT_BIN = "osascript", PMSET_BIN = "pmset", OPEN_BIN = "open",
			run_logged = function(bin, args, label, parent)
				world.commands[#world.commands + 1] = { bin = bin, args = args, label = label, parent = parent }
				return world.started
			end,
		}
		body(require("gestures.engine.session_actions"), world, log)
	end)
end

helpers.describe("the session commands carry their name (macOS)", function()
	local LABELS = { sleep_computer = "Sleep the computer", log_out = "Log out",
		restart_computer = "Restart the computer", shut_down = "Shut down the computer",
		open_task_manager = "Open Activity Monitor" }
	for method, label in pairs(LABELS) do
		helpers.it(method .. " is logged as « " .. label .. " » and answers whether it started", function()
			with_session(function(Session, world)
				helpers.assert_eq(Session[method](PARENT), true)
				helpers.assert_eq(world.commands[1].label, label)
				helpers.assert_eq(world.commands[1].parent, PARENT)
				world.started = false
				helpers.assert_eq(Session[method](PARENT), false)
			end)
		end)
	end

	helpers.it("the Wi-Fi switch names each step and the state it switches to", function()
		for state, wanted in pairs({ On = "off", Off = "on" }) do
			with_session(function(Session, world, log)
				helpers.assert_eq(Session.wifi_toggle(PARENT), true)
				world.queries[1].done(true, WIFI_PORTS, "")
				world.queries[2].done(true, "Wi-Fi Power (en1): " .. state .. "\n", "")
				helpers.assert_eq({ world.queries[1].label, world.queries[2].label }, { "Toggle Wi-Fi", "Toggle Wi-Fi" })
				helpers.assert_eq({ world.queries[1].parent, world.queries[2].parent }, { PARENT, PARENT })
				helpers.assert_eq(world.commands, { { bin = "/usr/sbin/networksetup",
					args = { "-setairportpower", "en1", wanted }, label = "Switch Wi-Fi " .. wanted, parent = PARENT } })
				log.assert_silent(TAG)
			end)
		end
	end)
end)

helpers.describe("a Wi-Fi radio that cannot be switched (macOS)", function()
	helpers.it("answers that nothing started when the first query is refused", function()
		with_session(function(Session, world)
			world.started = false
			helpers.assert_eq(Session.wifi_toggle(PARENT), false)
		end)
	end)

	helpers.it("reports a query that failed or answered no text, and asks nothing more", function()
		for _, answer in ipairs({ { false, WIFI_PORTS }, { true, nil } }) do
			with_session(function(Session, world, log)
				Session.wifi_toggle(PARENT)
				world.queries[1].done(answer[1], answer[2], "networksetup refused")
				log.assert_one("error", TAG, "Wi-Fi", "networksetup refused")
				helpers.assert_eq(#world.queries, 1)
			end)
		end
	end)

	helpers.it("reports a Mac without Wi-Fi", function()
		with_session(function(Session, world, log)
			Session.wifi_toggle(PARENT)
			world.queries[1].done(true, "Hardware Port: Ethernet\nDevice: en0\n", "")
			log.assert_one("error", TAG, "no Wi-Fi device")
			helpers.assert_eq(#world.queries, 1)
		end)
	end)

	helpers.it("reports a state it cannot read, with what it read", function()
		with_session(function(Session, world, log)
			Session.wifi_toggle(PARENT)
			world.queries[1].done(true, WIFI_PORTS, "")
			world.queries[2].done(true, "Wi-Fi Power (en1): Unknown", "")
			log.assert_one("error", TAG, "Wi-Fi Power (en1): Unknown")
			helpers.assert_eq(world.commands, {})
		end)
	end)
end)
