--- tests/unit/core/lifecycle/daemon/test_daemon_loop_ticks.lua

--- ==============================================================================
--- MODULE: What One Turn Of The Running Daemon Drives
--- DESCRIPTION:
--- Each periodic and idle duty under its own name in the guard, so one that
--- raises is told and retired alone, and what the loop is given to wait on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }

local function with(names, prepare, body, facts)
	facts = facts or {}
	facts.prepare = Optional.with(names, prepare)
	World.ready(facts, body)
end

local function port(name) return package.loaded[name] end

local function raising() error("broke") end

--- How often a duty was reported failed, by the name the guard was given.
local function failures(world, label)
	local count = 0
	for _, call in ipairs(world.called("guard.failed")) do
		if call[1] == label then count = count + 1 end
	end
	return count
end

--- A widget or readout that records each tick, without a stop of its own.
local function readout(world, module_name, key)
	world.optional[module_name] = { tick = function(live, seconds, paused)
		world[key] = world[key] or {}
		world[key][#world[key] + 1] = { live, seconds, paused }
	end }
end

local function widget(world) readout(world, "metrics.ui.wpm.widget", "widget") end
local function tray_readout(world) readout(world, "metrics.ui.wpm.tray_readout", "readout") end

--- Every duty of a periodic tick: the name it fails under, and what raises.
local TICKED = {
	["logger repeat flush"] = { {}, function() port("core.logger.engine.shim").flush_repeats = raising end },
	["text automation notice"] = { {}, function() port("platform.focus.text_automation_status").tick = raising end },
	["desktop focus notice"] = { { "window" },
		function() port("platform.focus.window_info").compositor_script_state = raising end },
	["desktop focus extension notice"] = { { "window" },
		function() port("platform.focus.text_automation_status").check_focus_extension = raising end },
	["keystats migration pump"] = { {}, function() port("metrics.engine.keystats").pump_migration = raising end },
	["tap-to-click setting refresh"] = { {},
		function() port("metrics.engine.keystats").refresh_tap_settings = raising end },
	["keystats ledger pump"] = { {}, function() port("metrics.engine.keystats").pump_ledger = raising end },
	["shortcut configuration retry"] = { {},
		function() port("shortcuts.engine.tap_keys").retry_failed_load = raising end },
	["network metrics sampler"] = { {},
		function() port("metrics.engine.system.network_metrics").daemon_tick = raising end },
	["topology metrics sampler"] = { {},
		function() port("metrics.engine.system.topology_metrics").daemon_tick = raising end },
	["process lifecycle tick"] = { { "lifecycle" },
		function() port("core.process.adapters.lifecycle").tick = raising end },
}

helpers.describe("a periodic duty that raises", function()
	for label, case in pairs(TICKED) do
		helpers.it("is reported as the " .. label, function()
			with(case[1], nil, function(world)
				case[2](world)
				world.tick()
				helpers.assert_eq(failures(world, label), 1)
				-- The exit flushes the streaks once more, outside the guard.
				port("core.logger.engine.shim").flush_repeats = function() end
			end)
		end)
	end

	helpers.it("is reported as the periodic flush and the machine sampler", function()
		with({}, function(world)
			world.optional["metrics.engine.system.metrics"] = { bind_desktop_source = function() end, tick = raising }
		end, function(world)
			port("metrics.engine.keystats").flush_periodic = raising
			world.tick()
			helpers.assert_eq(failures(world, "system metrics sampler"), 1)
			local every = math.floor(require("core.timing.engine.timings").ms("keystats", "ingest_tick_ms") / 250)
			world.tick(every - 1)
			helpers.assert_eq(failures(world, "keystats periodic flush"), 1)
		end)
	end)

	helpers.it("is dropped even when it cannot be stopped", function()
		with({ "lifecycle" }, function()
			local lifecycle = port("core.process.adapters.lifecycle")
			setmetatable(lifecycle, nil)
			lifecycle.stop = nil
			lifecycle.getForegroundApp = function() return nil end
			lifecycle.onFocusChange = function() end
			lifecycle.start = function() end
		end, function(world)
			port("core.process.adapters.lifecycle").tick = raising
			world.tick(2)
			helpers.assert_eq(failures(world, "process lifecycle tick"), 1)
			port("core.process.adapters.lifecycle").stop = function() end
		end)
	end)
end)

helpers.describe("a keyboard that cannot be read", function()
	for label, case in pairs({ ["keyboard device watchdog"] = { "check_device", "tick" },
		["keyboard pump"] = { "pump", "idle" } }) do
		helpers.it("is reported as the " .. label .. " before the daemon gives up", function()
			World.run({}, function(world)
				port("platform.input.keyboard_hook")[case[1]] = raising
				world[case[2]]()
				helpers.assert_eq(failures(world, label), 1)
				coroutine.resume(world.thread)
			end)
		end)
	end
end)

helpers.describe("the logger's repeat streaks", function()
	helpers.it("are summarised when due on each tick, and all at the end", function()
		local flushed = {}
		with({}, function()
			port("core.logger.engine.shim").flush_repeats = function(all) flushed[#flushed + 1] = all end
		end, function(world)
			world.tick()
			helpers.assert_eq(flushed, { false })
		end)
		helpers.assert_eq(flushed, { false, true })
	end)
end)

helpers.describe("the desktop's focus sources", function()
	helpers.it("are asked nothing when the desktop has no such report", function()
		with({ "window" }, function()
			setmetatable(port("platform.focus.window_info"), nil)
		end, function(world)
			world.tick()
			helpers.assert_eq(world.count("status.desktop"), 0)
			helpers.assert_eq(world.count("status.extension"), 0)
			helpers.assert_eq(world.count("guard.failed"), 0)
		end)
	end)
end)

helpers.describe("a shortcut owner that failed to read its file", function()
	helpers.it("is asked to read it again, each of the three", function()
		local OWNERS = { "shortcuts.engine.tap_keys", "shortcuts.engine.script_chords",
			"shortcuts.engine.keyboard_shortcuts" }
		with({}, nil, function(world)
			for _, name in ipairs(OWNERS) do
				port(name).retry_failed_load = function() Ports.note(world, "retry", name) end
			end
			world.tick()
			helpers.assert_eq(world.called("retry"), { { OWNERS[1] }, { OWNERS[2] }, { OWNERS[3] } })
			package.loaded[OWNERS[1]] = nil
			world.forget()
			world.tick()
			helpers.assert_eq(world.called("retry"), { { OWNERS[2] }, { OWNERS[3] } })
			helpers.assert_eq(world.count("guard.failed"), 0)
		end)
	end)
end)

helpers.describe("a failing file watcher", function()
	helpers.it("is pumped no more, and its retirement is retried under its own name", function()
		with({ "watchers" }, nil, function(world)
			local pumps = 0
			local watchers = port("core.fs.engine.file_watchers")
			watchers.pump = function() pumps = pumps + 1; error("inotify broke") end
			world.tick()
			helpers.assert_eq(failures(world, "file watcher pump"), 1)
			watchers.stop = raising
			world.tick(2)
			helpers.assert_eq(pumps, 1)
			helpers.assert_eq(failures(world, "file watcher retirement"), 2)
			watchers.stop = function() return true end
		end, { watchers_stop = false })
	end)
end)

helpers.describe("the speed readouts", function()
	helpers.it("read the live speed only when one is shown", function()
		for _, case in ipairs({ { 0 }, { 1, widget }, { 1, tray_readout } }) do
			local reads = 0
			with({}, case[2], function(world)
				port("metrics.engine.keystats").get_live_stats = function() reads = reads + 1; return { wpm = 9 } end
				world.tick()
				helpers.assert_eq(reads, case[1])
				helpers.assert_eq(world.count("guard.failed"), 0)
			end)
		end
	end)

	helpers.it("each get the speed, the time and the pause", function()
		with({}, function(world) widget(world); tray_readout(world) end, function(world)
			world.tick()
			local expected = { { wpm = 1 }, world.now / 1000, false }
			helpers.assert_eq({ world.widget[1], world.readout[1] }, { expected, expected })
		end)
	end)

	for label, case in pairs({ ["WPM widget tick"] = { "metrics.ui.wpm.widget", widget },
		["WPM tray readout tick"] = { "metrics.ui.wpm.tray_readout", tray_readout } }) do
		helpers.it("drop the one whose " .. label .. " fails, with or without a stop", function()
			with({}, case[2], function(world)
				local ticks = 0
				world.optional[case[1]].tick = function() ticks = ticks + 1; error("broke") end
				world.tick(2)
				helpers.assert_eq({ ticks, failures(world, label) }, { 1, 1 })
			end)
		end)
	end
end)

--- Boots with a tray and its menu.
local function tray(prepare, body, facts)
	facts = facts or {}
	facts.args = TRAY
	with({ "tray_icon", "menu_builder" }, prepare, body, facts)
end

--- Replaces the floating widget's surface, whose window the idle turn pumps.
local function surface(world)
	package.loaded["metrics.adapters.wpm_surface"] = {
		pump = function() Ports.note(world, "surface.pump") end,
		is_visible = function() return world.visible == true end,
	}
end

helpers.describe("an idle turn's duties", function()
	helpers.it("pumps the floating widget and the focus watcher", function()
		with({}, function(world)
			surface(world)
			local new = port("platform.focus.atspi_focus_watch").new
			port("platform.focus.atspi_focus_watch").new = function(...)
				local watch = new(...)
				watch.pump = function() Ports.note(world, "watch.pump") end
				return watch
			end
		end, function(world)
			world.idle()
			helpers.assert_eq({ world.count("surface.pump"), world.count("watch.pump") }, { 1, 1 })
		end)
	end)

	helpers.it("asks to tick again only for a visible widget with no tray to wake it", function()
		with({}, surface, function(world)
			helpers.assert_eq(world.idle(), false)
			world.visible = true
			helpers.assert_eq(world.idle(), true)
		end)
		tray(surface, function(world)
			helpers.assert_eq(world.idle(), false)
		end, { visible = true })
	end)

	helpers.it("lets the remap features follow the capture, redrawing the tray", function()
		local function remap(world)
			port("tap_hold.ui.remap_capability").poll = function(redraw) world.redraw = redraw end
		end
		tray(remap, function(world)
			world.idle()
			local before = world.count("menu.build")
			world.redraw()
			world.idle()
			helpers.assert_eq(world.count("menu.build"), before + 1)
		end)
	end)

	helpers.it("drops a failing tray that cannot be destroyed", function()
		tray(function()
			local menu = port("tray.adapters.menu")
			setmetatable(menu, nil)
			menu.destroy = nil
			for _, name in ipairs({ "setPaused", "setFallbackMenu" }) do menu[name] = menu[name] or function() end end
		end, function(world)
			port("tray.adapters.menu").pump = raising
			world.idle()
			world.idle()
			helpers.assert_eq(failures(world, "tray pump"), 1)
			port("tray.adapters.menu").destroy = function() end
		end)
	end)
end)

helpers.describe("an idle duty that raises", function()
	local IDLE = {
		["WPM surface pump"] = { {}, function() package.loaded["metrics.adapters.wpm_surface"].pump = raising end },
		["metrics SQLite flush acknowledgement"] = { {},
			function() port("metrics.engine.keystats").pump_flush = raising end },
		["gesture pump"] = { { "gestures" }, function() port("gestures.engine.manager").pump = raising end },
		["tooltip caret follow"] = { {}, function(world) world.caret_moved = true end },
	}
	for label, case in pairs(IDLE) do
		helpers.it("is reported as the " .. label, function()
			with(case[1], function(world)
				surface(world)
				package.loaded["core.ui.ui.tooltip.preview"] = { follow_caret = raising }
			end, function(world)
				case[2](world)
				world.idle()
				helpers.assert_eq(failures(world, label), 1)
			end)
		end)
	end

	helpers.it("is reported as the tray menu rebuild", function()
		tray(function()
			package.loaded["menu.ui.builder.rebuild_owner"] = { new = function()
				return { request = function() end, stop = function() return true end, pump = raising,
					published_tree = function() end }
			end }
		end, function(world)
			world.idle()
			helpers.assert_eq(failures(world, "tray menu rebuild"), 1)
		end)
	end)
end)

helpers.describe("what the loop is given", function()
	helpers.it("ticks four times a second", function()
		World.ready({}, function(world) helpers.assert_eq(world.loop.periodSec, 0.25) end)
	end)

	helpers.it("sleeps on the tray's descriptor even without the loop's own", function()
		tray(nil, function(world)
			world.loop.idleWait(20, nil)
			helpers.assert_eq(world.called("hook.idle_wait")[1], { 20, { "glib-fd" } })
		end, { tray_companion = "glib-fd" })
	end)
end)

helpers.describe("the deferred work after « ready »", function()
	helpers.it("has no preview to warm up without a preview", function()
		World.ready({}, function(world)
			world.run_deferred()
			helpers.assert_eq(world.count("guard.failed"), 0)
		end)
	end)

	for label, case in pairs({
		["preview prewarm"] = { { "preview" }, function() port("core.ui.ui.tooltip.preview").prewarm = raising end },
		["configuration folder volume check"] = { {},
			function() port("settings.engine.folder_volume").check_at_start = raising end },
	}) do
		helpers.it("is reported as the " .. label .. " when it raises", function()
			with(case[1], nil, function(world)
				case[2](world)
				world.run_deferred()
				helpers.assert_eq(failures(world, label), 1)
			end)
		end)
	end
end)
