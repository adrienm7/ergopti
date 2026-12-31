--- tests/unit/core/lifecycle/daemon/test_daemon_boot_quit.lua

--- ==============================================================================
--- MODULE: The Owners A Start Registers For Its End
--- DESCRIPTION:
--- A quit with capabilities absent, the owners the start creates itself, a start
--- refused because the hook keeps tap-holds that cannot run, and the wrap selection a pause or a capturing
--- window must end.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")


local TRAY = { "--device", "/d", "--config", "/c", "--tray" }
local REFUSED = "Tap-hold initialization refused; refusing input capture"
local UNSETTLED = "Tap-hold startup cleanup remains unacknowledged"

--- Boots a daemon whose hook keeps tap-holds that refused, its metrics flush settling after some
--- polls, and records how the retirement ran.
local function refused_tap_holds(polls, extra, body)
	World.run({ tap_hold_starts = false, tap_hold_withdraws = false, prepare = function(world)
		world.hook_running = true
		local asked = 0
		package.loaded["metrics.engine.keystats"].stop = function()
			asked = asked + 1
			return asked > polls
		end
		local loop = package.loaded["core.events.loop"]
		local run = loop.run
		loop.run = function(callbacks)
			world.retiring = world.retiring or callbacks
			return run(callbacks)
		end
		if extra then extra(world) end
	end }, body)
end

helpers.describe("a quit of a daemon without optional capabilities", function()
	helpers.it("asks nothing of the ones it does not have", function()
		World.ready({}, function(world)
			world.forget()
			world.signals.on_term(15)
			helpers.assert_eq(world.count("loop.stop"), 1)
			helpers.assert_eq(world.logged("error", "Shutdown owner"), false)
		end)
	end)

	helpers.it("asks nothing of an input gate a refused start never built", function()
		World.run({ tap_hold_starts = false, tap_hold_withdraws = false }, function(world)
			helpers.assert_eq(world.logged("error", "Shutdown owner"), false)
		end)
	end)
end)

helpers.describe("a quit and the owners the start created", function()
	for _, case in ipairs({ { "the AI selection capture", "selection" }, { "the focus watch", "watch" } }) do
		helpers.it("waits for " .. case[1], function()
			World.ready({ prepare = Optional.with({ "prediction" }, function(world)
				local function stop() return world.settled == true end
				if case[2] == "selection" then
					world.selection_owner = { stop = stop }
				else
					package.loaded["platform.focus.atspi_focus_watch"] = { new = function()
						return Ports.quiet({ start = function() return true end, wait_ready = function() return true end,
							stop = stop })
					end }
				end
			end) }, function(world)
				world.signals.on_term(15)
				world.idle()
				helpers.assert_eq(world.count("loop.stop"), 0)
				world.settled = true
				world.idle()
				helpers.assert_eq(world.count("loop.stop"), 1)
			end)
		end)
	end

	helpers.it("drops a menu click still waiting for its refreshed menu", function()
		World.ready({ args = TRAY, prepare = Optional.with({ "tray_icon", "menu_builder" }, function()
			local builder = package.loaded["menu.ui.builder.builder"]
			local build = builder.build
			builder.build = function(context)
				build(context)
				return { { title = "row", fn = function() end } }
			end
		end) }, function(world)
			world.idle()
			local published = world.called("tray.setMenu")
			local row = published[#published][1][1]
			world.menu.on_menu_changed()
			row.fn()
			world.signals.on_term(15)
			helpers.assert_true(world.logged("warn",
				"Held menu click on 'row' dropped: the tray menu stopped before it could run."))
		end)
	end)
end)

helpers.describe("a start whose refused tap-holds stay in the hook", function()
	helpers.it("retires its owners at once when all answer, then refuses", function()
		refused_tap_holds(0, nil, function(world)
			helpers.assert_eq(world.crash:find(REFUSED, 1, true), 1, world.crash)
			helpers.assert_eq(world.count("loop.retire"), 0)
			helpers.assert_eq(world.count("hook.start"), 0)
			helpers.assert_true(world.logged("error", "The keyboard hook keeps the engine that did not start: false."))
			helpers.assert_true(world.logged("start", "Shutdown quiescence started (tap-hold startup refused)."))
			helpers.assert_eq(world.called("hook.emergency"), { { "tap-hold startup refused" } })
		end)
	end)

	helpers.it("runs the loop until a slow owner answers", function()
		local period
		World.ready({}, function(world) period = world.loop.periodSec end)
		refused_tap_holds(2, nil, function(world)
			helpers.assert_eq(world.count("loop.retire"), 1)
			helpers.assert_eq(world.crash:find(REFUSED, 1, true), 1, world.crash)
			helpers.assert_eq(world.retiring.periodSec, period, "it polls as often as the daemon's loop")
		end)
	end)

	helpers.it("says when an owner never answers", function()
		refused_tap_holds(1000, nil, function(world)
			helpers.assert_eq(world.crash:find(UNSETTLED, 1, true), 1, world.crash)
		end)
	end)
end)

helpers.describe("the wrap selection", function()
	helpers.it("ends when a window captures the keyboard, and on a pause", function()
		World.ready({ prepare = Optional.with({ "webview" }) }, function(world)
			world.forget()
			world.daemon_state.input_capture_gate.acquire("window")
			helpers.assert_eq(world.count("wrap.end"), 1)
			world.daemon_state.input_capture_gate.release("window")
			world.script.toggle_pause()
			helpers.assert_eq(world.count("wrap.end"), 2)
		end)
	end)

	helpers.it("is not asked for before it exists", function()
		World.ready({ restore_paused = true }, function(world)
			helpers.assert_eq(world.logged("error", "Pause change listener failed"), false)
		end)
		local gate, admitted
		World.ready({ prepare = Optional.with({ "dynamic" }, function()
			local real = require("platform.input.capture_gate").new
			package.loaded["platform.input.capture_gate"] = { new = function(options)
				gate = real(options)
				return gate
			end }
			package.loaded["hotstrings.engine.dynamic.manager"].set_user_code_time_activation = function()
				admitted = gate.acquire("early")
				gate.release("early")
				return true
			end
		end) }, function()
			helpers.assert_eq(admitted, true)
		end)
	end)
end)

helpers.describe("the programmable hotstrings at start", function()
	for _, case in ipairs({ { "start_user_code", "programmable hotstring native generation did not initialize" },
		{ "set_user_code_time_activation",
			"canonical programmable-hotstring interval did not commit before hook startup" } }) do
		helpers.it("refuses to start when " .. case[1] .. " is refused", function()
			World.run({ prepare = Optional.with({ "dynamic" }, function()
				package.loaded["hotstrings.engine.dynamic.manager"][case[1]] = function() return false end
			end) }, function(world)
				helpers.assert_true(world.crash:find(case[2], 1, true) ~= nil, world.crash)
				helpers.assert_eq(world.count("hook.start"), 0)
			end)
		end)
	end

	helpers.it("says only a refused source stays closed", function()
		for _, accepted in ipairs({ true, false }) do
			World.ready({ prepare = Optional.with({ "dynamic" }, function()
				package.loaded["hotstrings.engine.dynamic.manager"].set_user_code_enabled = function() return accepted end
			end) }, function(world)
				helpers.assert_eq(world.logged("error", "Programmable hotstrings remain closed"), not accepted)
			end)
		end
	end)
end)

return helpers
