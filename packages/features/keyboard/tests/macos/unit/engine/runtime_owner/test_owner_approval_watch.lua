--- tests/unit/keyboard/engine/runtime_owner/test_owner_approval_watch.lua

--- ==============================================================================
--- MODULE: Owned Runtime Approval Watch Outcomes
--- DESCRIPTION:
--- How keyboard/adapters/runtime/approval_watch.lua ends: the driver allowed, the
--- deadline reached, or a timer that cannot be armed, each with its log line, its
--- progress report and no timer left behind.
---
--- ROOT CAUSE ENCODED: a watch that ends without a word leaves the user before an
--- approval step that never completes (field report 2026-12-16).
--- ==============================================================================

local helpers = require("tests.helpers")
local listing = require("tests.support.keyboard.runtime_owner_fixture").listing
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.runtime_approval_watch"
local WAITING, ALLOWED = listing("8.5.0", "activated waiting for user"), listing("8.5.0", "activated enabled")

--- Builds a watch over a held clock, held timers and a held listing.
--- @param overrides table|nil Ports to replace.
--- @return table watch
--- @return table world
local function fake(overrides)
	local world = { clock = 1000, looks = {}, timers = {}, cancelled = {}, opened = {}, reloads = 0, reports = {},
		version = "8.5.0" }
	local function report(name)
		return function(...) world.reports[#world.reports + 1] = { name, ... } end
	end
	world.ports = {
		listing = function(done) world.looks[#world.looks + 1] = done end,
		now = function() return world.clock end,
		after = function(seconds, fn)
			world.timers[#world.timers + 1] = { seconds = seconds, fire = fn }
			return "timer " .. #world.timers, world.refuses_timer ~= true
		end,
		cancel = function(handle) world.cancelled[#world.cancelled + 1] = handle or "no timer" end,
		open_settings = function(url) world.opened[#world.opened + 1] = url; return true end,
		reload = function() world.reloads = world.reloads + 1 end,
		version = function() return world.version end,
		progress = { step = report("step"), done = report("done"), failed = report("failed"),
			cancelled = report("cancelled"), released = report("released") },
	}
	for name, port in pairs(overrides or {}) do world.ports[name] = port or nil end
	return require("keyboard.adapters.runtime.approval_watch").new(world.ports), world
end

helpers.describe("driver approval watch: the wait", function()
	Scope.it("watches nothing before its start, then once every three seconds", function(logs)
		local watch, world = fake()
		helpers.assert_eq(watch.active(), false)
		helpers.assert_eq(watch.start(), true)
		helpers.assert_eq(watch.active(), true)
		logs.one("start", LOG, "approval pane")
		helpers.assert_eq(world.reports, { { "step", "approval" } })
		helpers.assert_eq(world.opened, { require("keyboard.adapters.karabiner.ke_paths").EXTENSIONS_SETTINGS_URL })
		world.looks[1](WAITING)
		helpers.assert_eq({ #world.timers, world.timers[1].seconds, #world.looks }, { 1, 3, 1 })
		world.timers[1].fire()
		helpers.assert_eq(#world.looks, 2)
		helpers.assert_eq(watch.start(), false, "one watch per launch")
		helpers.assert_eq({ #world.opened, #world.reports }, { 1, 1 })
	end)

	Scope.it("reloads once the pinned driver is allowed, and leaves no timer", function(logs)
		local watch, world = fake()
		watch.start()
		world.looks[1](WAITING)
		world.timers[1].fire()
		world.looks[2](ALLOWED)
		helpers.assert_eq({ world.reloads, watch.active(), #world.timers, world.cancelled }, { 1, false, 1, {} })
		helpers.assert_eq(world.reports, { { "step", "approval" }, { "done" } })
		logs.one("success", LOG, "allowed")
		world.looks[2](ALLOWED)
		helpers.assert_eq(world.reloads, 1, "a second answer reloads nothing")
	end)

	Scope.it("keeps watching while the pinned version or the listing is unknown, or another version is active", function()
		for _, case in ipairs({ { version = "9.0.0", text = ALLOWED }, { text = ALLOWED }, { version = "8.5.0" } }) do
			local watch, world = fake()
			world.version = case.version
			watch.start()
			world.looks[1](case.text)
			helpers.assert_eq({ world.reloads, watch.active(), #world.timers }, { 0, true, 1 })
		end
	end)

	Scope.it("tells a pane macOS refused from one that raised, and watches on", function(logs)
		local watch = fake({ open_settings = function() return false end })
		watch.start()
		logs.one("error", LOG, "refused to open", "false")
		logs.clear()
		watch = fake({ open_settings = function() error("no System Settings") end })
		watch.start()
		logs.one("error", LOG, "could not be opened", "no System Settings")
		helpers.assert_eq({ logs.count("error"), watch.active() }, { 1, true })
	end)
end)

helpers.describe("driver approval watch: its ends without the approval", function()
	local TIMEOUT = { { "step", "approval" }, { "failed", "approval_timeout", "the driver was not allowed within 900 s" } }

	--- Asserts that the watch gave up at its deadline.
	--- @param watch table Watch.
	--- @param world table World.
	--- @param logs table Recorded log.
	local function assert_expired(watch, world, logs)
		helpers.assert_eq({ watch.active(), world.reloads, world.cancelled }, { false, 0, {} })
		helpers.assert_eq(world.reports, TIMEOUT)
		logs.one("warn", LOG, "900 s")
	end

	Scope.it("gives up when a listing answers at the very second of the deadline", function(logs)
		local watch, world = fake()
		watch.start()
		world.clock = 1899
		world.looks[1](WAITING)
		helpers.assert_eq(watch.active(), true)
		world.timers[1].fire()
		world.clock = 1900
		world.looks[2](ALLOWED)
		assert_expired(watch, world, logs)
		helpers.assert_eq(#world.timers, 1)
	end)

	Scope.it("gives up without another look when a timer fires after the deadline", function(logs)
		local watch, world = fake()
		watch.start()
		world.looks[1](WAITING)
		world.clock = 1900
		world.timers[1].fire()
		assert_expired(watch, world, logs)
		helpers.assert_eq(#world.looks, 1)
	end)

	Scope.it("stops, cancels and says so when its next look cannot be armed", function(logs)
		local watch, world = fake()
		world.refuses_timer = true
		watch.start()
		world.looks[1](WAITING)
		helpers.assert_eq({ watch.active(), world.cancelled }, { false, { "timer 1" } })
		helpers.assert_eq(world.reports[2], { "failed", "approval_watch_stopped", "the next look could not be scheduled" })
		logs.one("error", LOG, "could not schedule")
	end)

	Scope.it("reaches each end without a progress port", function(logs)
		for _, ending in ipairs({ { ALLOWED, 1000 }, { WAITING, 1900 }, { WAITING, 1000 } }) do
			local watch, world = fake({ progress = false })
			world.refuses_timer = true
			watch.start()
			world.clock = ending[2]
			world.looks[1](ending[1])
			helpers.assert_eq(watch.active(), false)
		end
		helpers.assert_eq({ logs.count("success"), logs.count("warn"), logs.count("error") }, { 1, 1, 1 })
	end)
end)

helpers.describe("driver approval watch: its ports", function()
	Scope.it("names each port that is missing, and a progress port that is incomplete", function()
		for _, name in ipairs({ "listing", "now", "after", "cancel", "open_settings", "reload", "version" }) do
			Scope.raises("Missing approval watch port: " .. name, function() fake({ [name] = false }) end)
		end
		local new = require("keyboard.adapters.runtime.approval_watch").new
		Scope.raises("Missing approval watch ports", function() new(nil) end)
		Scope.raises("approval watch progress port: step", function() fake({ progress = {} }) end)
	end)
end)
