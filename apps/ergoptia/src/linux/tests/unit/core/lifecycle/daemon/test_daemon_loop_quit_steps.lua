--- tests/unit/core/lifecycle/daemon/test_daemon_loop_quit_steps.lua

--- ==============================================================================
--- MODULE: A Quit That Arrives While The Daemon Starts
--- DESCRIPTION:
--- A Quit delivered during one startup step stops the start before the next
--- one, and the startup's own ownership is released once, or says why not.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }
local MENU = { "tray_icon", "menu_builder" }

local function port(name) return package.loaded[name] end

local function quit(world)
	if world.quit_sent then return end
	world.quit_sent = true
	world.signals.on_term(15)
end

--- Sends the Quit from inside one port call, after its own work.
--- @param world table
--- @param owner table Port table.
--- @param name string Function of the port.
--- @param when function|nil Which call of the port delivers it.
local function quit_from(world, owner, name, when)
	local original = owner[name]
	owner[name] = function(...)
		local results = { original(...) }
		if not when or when(...) then quit(world) end
		return unpack(results, 1, 3)
	end
end

local function boot(names, facts, prepare, body)
	facts.prepare = Optional.with(names, prepare)
	World.run(facts, function(world)
		helpers.assert_eq(world.failure or world.crash or "none", "none")
		helpers.assert_eq(world.quit_sent, true, "the step was reached")
		body(world)
	end)
end

--- Whether a boot stage was opened or closed.
local function staged(world, call, name)
	for _, entry in ipairs(world.called(call)) do
		if entry[1] == name then return true end
	end
	return false
end

local function never(name) return function(world) helpers.assert_eq(world.count(name), 0, name) end end

local function stage(name) return function(wanted) return wanted == name end end

local STEPS = {
	{ "the tray icon starts, before the menu", MENU, { args = TRAY }, function(world)
		quit_from(world, port("tray.adapters.menu"), "start")
	end, function(world) helpers.assert_nil(world.auto_click) end },
	{ "the menu is wired, before the tray stage closes", MENU, { args = TRAY }, function(world)
		quit_from(world, port("onboarding.ui.menu_start_at_login"), "watch")
	end, function(world) helpers.assert_eq(staged(world, "boot.done", "tray"), false) end },
	{ "the tray stage closes, before the services", {}, {}, function(world)
		quit_from(world, port("core.logger.engine.boot_profiler"), "stage_done", stage("tray"))
	end, function(world) helpers.assert_eq(staged(world, "boot.stage", "services"), false) end },
	{ "the prediction window starts, before the preview switches", { "preview", "overlay" }, {}, function(world)
		package.loaded["hotstrings.engine.preview_settings"] = {
			init = function() Ports.note(world, "switches.init") end, apply = function() end }
		quit_from(world, port("core.ui.ui.tooltip.llm"), "init")
	end, never("switches.init") },
	{ "the preview switches are wired, before they are applied", { "preview" }, {}, function(world)
		package.loaded["hotstrings.engine.preview_settings"] = { init = function() quit(world) end,
			apply = function() Ports.note(world, "switches.apply") end }
	end, never("switches.apply") },
	{ "the wizard is offered, before the updater", { "updater" }, {}, function(world)
		quit_from(world, port("onboarding.ui.startup"), "run")
	end, function(world) helpers.assert_nil(world.updater_options) end },
	{ "the diagnostics are prepared, before the watchers", { "watchers" }, {}, function(world)
		quit_from(world, port("diagnostics.engine.reports.snapshot"), "prepare")
	end, function(world) helpers.assert_nil(world.watch_options) end },
	{ "the front window is read, before it is followed", { "lifecycle" }, {}, function(world)
		quit_from(world, port("core.process.adapters.lifecycle"), "getForegroundApp")
	end, never("game.focus") },
	{ "its field is primed, before the focus poll starts", { "lifecycle" }, {}, function(world)
		local new = port("metrics.engine.focus_guard").new
		port("metrics.engine.focus_guard").new = function(...)
			local guard = new(...)
			local primes = 0
			quit_from(world, guard, "prime", function()
				primes = primes + 1
				return primes == 2
			end)
			return guard
		end
	end, never("lifecycle.start") },
	{ "the watchers stage closes, before the input hooks", {}, {}, function(world)
		quit_from(world, port("core.logger.engine.boot_profiler"), "stage_done", stage("watchers"))
	end, function(world) helpers.assert_eq(staged(world, "boot.stage", "input hooks"), false) end },
	{ "the input stage opens, before anything is read ahead", {}, {}, function(world)
		quit_from(world, port("core.logger.engine.boot_profiler"), "stage", stage("input hooks"))
	end, never("keys.load_media_policy") },
}

helpers.describe("a Quit during startup", function()
	for _, step in ipairs(STEPS) do
		helpers.it("is honoured as " .. step[1], function()
			boot(step[2], step[3], step[4], step[5])
		end)
	end
end)

--- Delivers the Quit as the logger writes one line.
local function quit_on_line(world, level, start)
	local logger = port("core.logger.engine.shim")
	local original = logger[level]
	logger[level] = function(source, message, ...)
		original(source, message, ...)
		if tostring(message):find(start, 1, true) == 1 then quit(world) end
	end
end

helpers.describe("a Quit once the keyboard is captured", function()
	helpers.it("is honoured as the hook starts, before it is announced", function()
		boot({}, {}, function(world)
			quit_from(world, port("platform.input.keyboard_hook"), "start")
		end, function(world)
			helpers.assert_eq(world.logged("info", "Keyboard hook started"), false)
		end)
	end)

	helpers.it("is honoured as the hook is announced, before it is supervised", function()
		boot({}, {}, function(world) quit_on_line(world, "info", "Keyboard hook started") end,
			never("layout.publish"))
	end)

	helpers.it("is honoured as readiness is logged, before the boot is timed", function()
		boot({}, {}, function(world)
			port("core.logger.engine.boot_profiler").complete = function() Ports.note(world, "boot.complete"); return 1 end
			quit_on_line(world, "success", "Daemon ready")
		end, never("boot.complete"))
	end)
end)

helpers.describe("what a Quit during startup leaves", function()
	local function early(prepare)
		return function(world)
			quit_from(world, port("hotstrings.engine.injector"), "open_fast_channel")
			if prepare then prepare(world) end
		end
	end

	helpers.it("closes the output without a loop when nothing is pending", function()
		boot({}, {}, early(), function(world)
			helpers.assert_eq(world.count("loop.retire"), 0)
			helpers.assert_eq(world.count("output.close"), 1)
		end)
	end)

	helpers.it("waits for pending native work on the retirement loop", function()
		boot({}, { guard_stops = false }, early(function(world)
			port("core.events.loop").run = function(callbacks)
				world.period = callbacks.periodSec
				world.guard_stops = true
				callbacks.onIdle()
			end
		end), function(world)
			helpers.assert_eq(world.period, 0.25)
		end)
	end)

	for message, facts in pairs({
		["Startup native cleanup remains unacknowledged"] = { guard_stops = false },
		["Startup output retirement remains unacknowledged"] = { channel_closes = false },
	}) do
		helpers.it("fails with: " .. message, function()
			facts.prepare = early()
			World.run(facts, function(world)
				helpers.assert_eq(world.exit, 1)
				helpers.assert_true(world.logged("error", "unhandled error: " .. message))
			end)
		end)
	end

	helpers.it("keeps the output open for a daemon that was not asked to quit", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.count("output.close"), 0)
		end)
	end)
end)

helpers.describe("the startup's own ownership", function()
	helpers.it("is a failure when the shutdown will not take it back", function()
		World.run({ prepare = function()
			local coordinator = require("core.lifecycle.engine.shutdown.coordinator")
			local new = coordinator.new
			local wrapped = setmetatable({ new = function(...)
				local shutdown = new(...)
				local finish = shutdown.finish_preparation
				shutdown.finish_preparation = function(token) finish(token); return false end
				return shutdown
			end }, { __index = coordinator })
			package.loaded["core.lifecycle.engine.shutdown.coordinator"] = wrapped
		end }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.logged("error", "unhandled error: Startup preparation ownership refused"))
		end)
	end)

	helpers.it("is released only once when the running loop then fails", function()
		World.run({ prepare = function()
			port("core.events.loop").run = function() error("loop broke", 0) end
		end }, function(world)
			helpers.assert_eq(world.failure, "controlled exit 1", "the failure handler reached its exit")
			helpers.assert_true(world.logged("error", "unhandled error: loop broke"))
			helpers.assert_true(world.logged("start", "Shutdown quiescence started (startup runtime failure)."))
			helpers.assert_eq(world.logged("error", "Startup preparation ownership refused"), false)
		end)
	end)

	helpers.it("does not exist yet when the start fails early", function()
		World.run({ prepare = function()
			port("core.logger.engine.boot_profiler").stage = function() error("clock broke", 0) end
		end }, function(world)
			helpers.assert_eq(world.failure, "controlled exit 1", "the failure handler reached its exit")
			helpers.assert_true(world.logged("error", "unhandled error: clock broke"))
			helpers.assert_eq(world.logged("error", "attempt to"), false)
		end)
	end)
end)

helpers.describe("the failure that ends the daemon", function()
	local function failing(flush)
		return function()
			port("core.events.loop").run = function() error("loop broke", 0) end
			port("core.logger.engine.shim").flush_repeats = flush
		end
	end

	helpers.it("flushes every withheld line first", function()
		local flushed = {}
		World.run({ prepare = failing(function(all) flushed[#flushed + 1] = all end) }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_eq(flushed[1], true)
		end)
	end)

	helpers.it("says on stderr that the flush itself failed", function()
		World.run({ prepare = failing(function() error("no disk", 0) end) }, function(world)
			helpers.assert_eq(world.called("stderr")[1],
				{ "[ergopti_hotstrings] terminal log flush failed: no disk\n" })
		end)
	end)
end)
