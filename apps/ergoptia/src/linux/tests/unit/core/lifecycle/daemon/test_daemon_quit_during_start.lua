--- tests/unit/core/lifecycle/daemon/test_daemon_quit_during_start.lua

--- ==============================================================================
--- MODULE: A Termination While The Daemon Starts
--- DESCRIPTION:
--- A TERM delivered inside any acquisition of the start: the daemon takes
--- nothing after it, never enters its loop and hands back what it holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local ARGS = { "--device", "/d", "--config", "/c", "--tray" }

local CAPABILITIES = { "tray_icon", "menu_builder", "preview", "overlay", "gestures", "shortcuts", "webview", "updater",
	"watchers", "lifecycle", "notifier" }

--- Makes one function deliver TERM when it runs, then answer as before.
local function terminate_in(world, module_name, function_name)
	local port = package.loaded[module_name]
	local original = rawget(port, function_name)
	port[function_name] = function(...)
		local answers = { original and original(...) }
		world.signals.on_term(15)
		return unpack(answers, 1, 3)
	end
end

--- Each acquisition of the start, in order: where TERM lands, and what the
--- daemon would have done next.
local POINTS = {
	{ "platform.input.hook_supervisor", nil },
	{ "hotstrings.engine.injector", "open_fast_channel", "layout.refresh_unless_current" },
	{ "layouts.adapters.keyboard_layout", "refresh_unless_current", "sequences_start.start" },
	{ "tray.adapters.menu", "start", "menu.build" },
	{ "onboarding.ui.menu_start_at_login", "watch", "boot.stage:services" },
	{ "core.ui.ui.tooltip.preview", "init", "overlay.init" },
	{ "core.ui.ui.tooltip.preview", "set_enabled", "magic.init" },
	{ "hotstrings.engine.magic_key", "init", "wpm.restore" },
	{ "metrics.ui.wpm.widget", "restore", "readout.restore" },
	{ "metrics.ui.wpm.tray_readout", "restore", "gestures.init" },
	{ "gestures.engine.manager", "init", "shortcuts.init" },
	{ "shortcuts.engine.manager", "init", "webview.state" },
	{ "core.ui.ui.webview_manager", "set_daemon_state", "startup.run" },
	{ "onboarding.ui.startup", "run", "updater.init" },
	{ "updater.engine.manager", "init", "boot.stage:watchers" },
	{ "shortcuts.engine.personal_shortcuts", "load", "guard.prime" },
	{ "diagnostics.engine.reports.snapshot", "prepare", "watchers.start" },
	{ "core.fs.engine.file_watchers", "start", "lifecycle.onFocusChange" },
	{ "core.process.adapters.lifecycle", "getForegroundApp", "lifecycle.start" },
	{ "core.process.adapters.lifecycle", "start", "diagnostics.remove_dumps" },
	{ "diagnostics.engine.reports.crash_reporter", "remove_legacy_dumps", "layout.refresh_unless_current:2" },
	{ "layouts.adapters.keyboard_layout", "publish_current_capture", "boot.done:input hooks" },
	{ "platform.input.keyboard_hook", "start", "layout.publish" },
	{ "core.logger.engine.boot_profiler", "complete", "snapshot.emitted" },
	{ "updater.engine.boot_ready", "report", "snapshot.emitted" },
	{ "core.lifecycle.engine.driver_control", "start", "field_run.start" },
	{ "diagnostics.engine.field_run.field_run", "start", "boot.deferred" },
	{ "diagnostics.ui.field_check.field_report", "show_interrupted_run", "boot.deferred" },
}

--- Whether something the next step does already happened.
local function happened(world, step)
	if step == "snapshot.emitted" then return world.snapshot ~= nil end
	if step == "boot.deferred" then return #world.deferred > 0 end
	local kind, detail = step:match("^([^:]+):(.+)$")
	if kind == "boot.stage" or kind == "boot.done" then
		for _, call in ipairs(world.called(kind)) do if call[1] == detail then return true end end
		return false
	end
	if kind then return world.count(kind) >= tonumber(detail) end
	return world.count(step) > 0
end

local function prepare(point)
	return Optional.with(CAPABILITIES, function(world)
		local Ports = require("tests.support.core.daemon_ports")
		local function noted(name) return function() Ports.note(world, name) end end
		package.loaded["core.ui.ui.tooltip.config"] = { load = function() return "style" end,
			llm_delay_category = function() return "ai" end }
		package.loaded["core.ui.ui.tooltip.llm"].init = function() Ports.note(world, "overlay.init"); return true end
		world.optional["core.ui.ui.tooltip.llm"] = package.loaded["core.ui.ui.tooltip.llm"]
		package.loaded["hotstrings.engine.magic_key"].init = function(_, apply)
			Ports.note(world, "magic.init"); world.apply_magic = apply
		end
		for name, label in pairs({ ["metrics.ui.wpm.widget"] = "wpm", ["metrics.ui.wpm.tray_readout"] = "readout" }) do
			local port = { restore = noted(label .. ".restore"), tick = function() end, stop = function() end }
			package.loaded[name], world.optional[name] = port, port
		end
		package.loaded["core.process.adapters.lifecycle"].onFocusChange = noted("lifecycle.onFocusChange")
		package.loaded["diagnostics.engine.reports.crash_reporter"].remove_legacy_dumps = noted("diagnostics.remove_dumps")
		package.loaded["diagnostics.engine.field_run.field_run"].start = function()
			Ports.note(world, "field_run.start")
			return { stop = function() return true end }
		end
		if point[2] then terminate_in(world, point[1], point[2]) end
	end)
end

helpers.describe("a TERM during the start", function()
	for index = 2, #POINTS do
		local point = POINTS[index]
		helpers.it("in " .. point[1] .. " " .. point[2] .. " stops before " .. point[3], function()
			World.run({ args = ARGS, prepare = prepare(point) }, function(world)
				helpers.assert_eq(world.signals ~= nil, true)
				helpers.assert_eq(world.called("boot_ready.report_quit"), { { "signal 15" } }, "TERM landed")
				helpers.assert_eq(happened(world, point[3]), false, point[3])
				helpers.assert_eq(world.loop, nil, "the daemon's loop is never entered")
				helpers.assert_eq(world.count("output.close"), 1, "the output is handed back")
				helpers.assert_eq(world.hook_running ~= true, true)
				helpers.assert_eq(world.failure or world.crash or "none", "none")
				helpers.assert_eq(world.exit, nil)
			end)
		end)
	end

	helpers.it("waits for owners still busy, and fails if they never finish", function()
		World.run({ args = ARGS, guard_stops = false, prepare = prepare(POINTS[17]) }, function(world)
			helpers.assert_true(world.count("loop.retire") >= 1)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.logged("error", "Startup native cleanup remains unacknowledged"))
		end)
	end)
end)
