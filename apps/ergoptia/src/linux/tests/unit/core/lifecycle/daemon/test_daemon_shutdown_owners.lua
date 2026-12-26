--- tests/unit/core/lifecycle/daemon/test_daemon_shutdown_owners.lua

--- ==============================================================================
--- MODULE: What A Quit Of The Running Daemon Waits For
--- DESCRIPTION:
--- Every owner of native work the daemon retires before it exits: the loop must
--- keep running while one still refuses, and stop once it answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

--- An answer the case settles later, counted by name.
local function answer(world, name)
	return function()
		Ports.note(world, name)
		return world.settled == true
	end
end

--- Boots with every capability an owner needs, one function replaced.
local function booted(capabilities, module_name, function_name, extra, body)
	local facts = { prepare = Optional.with(capabilities, function(world)
		local port = package.loaded[module_name]
		if not port then port = {}; package.loaded[module_name] = port end
		port[function_name] = answer(world, "owner")
		if extra then extra(world, port) end
	end) }
	World.run(facts, function(world)
		helpers.assert_eq(world.failure or world.crash or "none", "none")
		world.forget()
		body(world)
		world.settled = true
		world.idle()
	end)
end

local WAITED = {
	{ {}, "platform.system.screen_capture", "shutdown" },
	{ {}, "layouts.engine.registry.registry", "shutdown" },
	{ {}, "ai.engine.local_servers.local_servers", "shutdown", function(_, port) port.pause = function() return true end end },
	{ {}, "ai.engine.agent.connectors", "shutdown" },
	{ {}, "apps.adapters.desktop_opener", "shutdown" },
	{ {}, "core.network.adapters.http_client", "shutdown" },
	{ {}, "metrics.engine.keystats", "stop" },
	{ {}, "core.events.timer_scheduler", "cancelAll" },
	{ {}, "core.lifecycle.engine.shutdown.signal_handlers", "stop" },
	{ { "prediction" }, "ai.engine.prediction.engine", "shutdown_runtime" },
	{ { "dynamic" }, "hotstrings.engine.dynamic.manager", "stop_user_code" },
	{ { "window" }, "platform.focus.window_info", "stop_compositor_focus" },
	{ { "preview" }, "core.ui.ui.tooltip.preview", "destroy" },
	{ { "gestures" }, "gestures.engine.manager", "stop_reading" },
	{ { "webview" }, "core.ui.ui.webview_manager", "shutdown" },
	{ { "watchers" }, "core.fs.engine.file_watchers", "stop" },
}

helpers.describe("a Quit waits for native work", function()
	for _, case in ipairs(WAITED) do
		helpers.it("of " .. case[2] .. "." .. case[3], function()
			booted(case[1], case[2], case[3], case[4], function(world)
				world.signals.on_term(15)
				helpers.assert_true(world.count("owner") >= 1, "the owner is asked")
				helpers.assert_eq(world.count("loop.stop"), 0, "and waited for")
				world.idle()
				helpers.assert_eq(world.count("loop.stop"), 0)
				world.settled = true
				world.idle()
				helpers.assert_eq(world.count("loop.stop"), 1)
			end)
		end)
	end

	for _, case in ipairs({ { "gestures", "gestures.engine.manager", "stop_window_switches", "when_window_switches_settled" },
		{ "gestures", "gestures.engine.manager", "stop_programs", "when_programs_settled" },
		{ nil, "layouts.engine.emulation.pause_layout_switch", "is_settled", "when_settled" } }) do
		helpers.it("is told by " .. case[2] .. "." .. case[3] .. " when it finishes", function()
			booted({ case[1] }, case[2], case[3], function(world, port)
				port[case[4]] = function(callback) world.notify_settled = callback; return true end
				if case[2]:find("pause_layout", 1, true) then port.is_initialised = function() return true end end
			end, function(world)
				world.signals.on_term(15)
				helpers.assert_eq(world.count("loop.stop"), 0)
				world.settled = true
				world.notify_settled()
				helpers.assert_eq(world.count("loop.stop"), 1, "no poll was needed")
			end)
		end)
	end

	helpers.it("but not for a layout switch that never started", function()
		booted({}, "layouts.engine.emulation.pause_layout_switch", "is_settled", function(_, port)
			port.is_initialised = function() return false end
		end, function(world)
			world.signals.on_term(15)
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)

	helpers.it("keeps the desktop launcher's debt when it cannot be stopped", function()
		World.run({ prepare = function() package.loaded["apps.adapters.desktop_opener"] = {} end }, function(world)
			world.forget()
			world.signals.on_term(15)
			helpers.assert_eq(world.count("loop.stop"), 0)
			package.loaded["apps.adapters.desktop_opener"].shutdown = function() return true end
			world.idle()
			helpers.assert_eq(world.count("loop.stop"), 0, "only the export first seen may answer")
			helpers.assert_eq(coroutine.resume(world.thread), false, "the exit reports the debt")
		end)
	end)

	for _, case in ipairs({ { "layouts.engine.registry.registry" }, { "ai.engine.agent.connectors" },
		{ "core.network.adapters.http_client" } }) do
		helpers.it("is answered only by the first " .. case[1] .. " it saw", function()
			booted({}, case[1], "shutdown", nil, function(world)
				world.signals.on_term(15)
				package.loaded[case[1]].shutdown = function() return true end
				world.idle()
				helpers.assert_eq(world.count("loop.stop"), 0, "a replacement cannot acknowledge")
				world.settled = true
				world.idle()
				helpers.assert_eq(world.count("loop.stop"), 1)
			end)
		end)
	end
end)

helpers.describe("a Quit waits for native work (2)", function()
	helpers.it("keeps the window host until the AI runtime has stopped", function()
		booted({ "prediction", "webview" }, "ai.engine.prediction.engine", "shutdown_runtime", function(world)
			package.loaded["core.ui.ui.webview_manager"].shutdown = function() Ports.note(world, "web"); return true end
		end, function(world)
			world.signals.on_term(15)
			helpers.assert_eq(world.count("web"), 0)
			world.settled = true
			world.idle()
			helpers.assert_true(world.count("web") >= 1)
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)

	helpers.it("says which local server work is still owed", function()
		booted({}, "ai.engine.local_servers.local_servers", "shutdown", nil, function(world)
			world.signals.on_term(15)
			helpers.assert_true(world.logged("warn", "Local API discovery still owns native cleanup debt."))
		end)
	end)
end)

helpers.describe("a Quit tells every other owner", function()
	helpers.it("to stop, flush or release", function()
		local facts = { prepare = Optional.with({ "prediction", "updater", "lifecycle", "preview" }, function(world)
			local function noted(name) return function() Ports.note(world, name); return true end end
			package.loaded["core.lifecycle.engine.driver_control"].start = function()
				return { stop = noted("control.stop"), handle = function() end }
			end
			package.loaded["diagnostics.engine.field_run.field_run"].start = function() return { stop = noted("field.stop") } end
			package.loaded["ai.engine.prediction.engine"].cancel_model_download = noted("download.cancel")
			package.loaded["ai.engine.settings.api_key_migration"] = { init = function() return false end,
				shutdown = noted("migration.stop") }
			package.loaded["ai.engine.agent.learning"] = { flush = noted("learning.flush") }
			package.loaded["ai.engine.local_servers.warmup"] = { init = function() return false end,
				shutdown = noted("warmup.stop") }
			package.loaded["clipboard.adapters.wayland_selection_counter"] = { stop = noted("clipboard.stop") }
			local new = require("platform.input.capture_gate").new
			package.loaded["platform.input.capture_gate"] = { new = function(options)
				local gate = new(options)
				gate.release_all = noted("gate.release")
				return gate
			end }
		end) }
		World.run(facts, function(world)
			world.forget()
			world.signals.on_term(15)
			for _, name in ipairs({ "control.stop", "field.stop", "prediction.cancel", "download.cancel", "learning.flush",
				"migration.stop", "warmup.stop", "topology_metrics.daemon_stop", "clipboard.stop", "sequences.stop", "lifecycle.stop",
				"updater.stop_background_checks", "updater.cancel_update", "gate.release", "guard.stop" }) do
				helpers.assert_true(world.count(name) >= 1, name)
			end
			helpers.assert_eq(world.count("loop.stop"), 1)
			helpers.assert_eq(world.hook_running, false)
		end)
	end)

	helpers.it("and a menu that no longer redraws", function()
		local facts = { args = { "--device", "/d", "--config", "/c", "--tray" },
			prepare = Optional.with({ "tray_icon", "menu_builder" }) }
		World.ready(facts, function(world)
			world.idle()
			local before = world.count("menu.build")
			world.signals.on_term(15)
			world.menu.on_menu_changed()
			world.idle()
			helpers.assert_eq(world.count("menu.build"), before)
		end)
	end)
end)
