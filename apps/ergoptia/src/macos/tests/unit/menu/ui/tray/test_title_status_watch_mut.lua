--- tests/unit/menu/ui/tray/test_title_status_watch_mut.lua

--- ==============================================================================
--- MODULE: Submenu Title Status Dot and Watch
--- DESCRIPTION:
--- The glyph read from the manifest, the row it decorates, and the repaint
--- watch over a scheduler double: every timer call, repaint and log line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.small_modules_recorder_mut")

local MODULE = "menu.ui.title_status"
local LOG = "ui.menu.title_status"
local DOTS = { ready = "G", warming = "Y", unreachable = "R", blank = "", number = 7 }
local ROOT = { top_level = {
	"not an entry",
	{ id = "first", health_dot = "not a table" },
	{ id = "llm", health_dot = DOTS },
	{ id = "other", health_dot = { ready = "wrong" } },
} }
local UNAVAILABLE = "error " .. LOG .. ": Manifest renderer unavailable \226\128\148 the menu titles have no status dot."

--- Runs a body over the module with a manifest and a scheduler double.
--- @param menu any The manifest renderer module, or nil for the shared fixture.
--- @param body function Receives (Status, fixture).
local function with_status(menu, body)
	local logger, take = Recorder.logger()
	local f = { take = take, timers = {}, cancelled = {}, cancels = 0, reads = 0, committed = true }
	if menu == nil then
		menu = { get_root = function()
			f.reads = f.reads + 1
			return ROOT
		end }
	end
	Recorder.with_modules({ MODULE }, {
		["core.logger.engine.logger"] = logger,
		["menu.engine.manifest_menu"] = menu,
		["core.events.timer_scheduler"] = {
			every = function(seconds, callback)
				local handle = { seconds = seconds, callback = callback }
				f.timers[#f.timers + 1] = handle
				return handle, f.committed
			end,
			cancel = function(handle)
				f.cancels = f.cancels + 1
				f.cancelled[#f.cancelled + 1] = handle
				return true
			end,
		},
	}, function() body(require(MODULE), f) end)
end





-- ================================
-- ================================
-- ======= 1/ Title Glyph =========
-- ================================
-- ================================

helpers.describe("title status dot", function()
	helpers.it("reads the first declared table and lists its statuses sorted", function()
		with_status(nil, function(status)
			helpers.assert_eq(status.statuses(), { "blank", "number", "ready", "unreachable", "warming" })
			helpers.assert_eq(status.dot("ready"), "G")
			helpers.assert_eq(status.dot("warming"), "Y")
			helpers.assert_eq(status.dot("unreachable"), "R")
			helpers.assert_eq(status.dot("unknown"), nil)
			helpers.assert_eq(status.dot("blank"), nil)
			helpers.assert_eq(status.dot("number"), nil)
		end)
	end)

	helpers.it("draws nothing for no status without reading the manifest", function()
		with_status(nil, function(status, f)
			helpers.assert_eq(status.dot(nil), nil)
			helpers.assert_eq(f.reads, 0)
		end)
	end)

	helpers.it("has no dot when the manifest declares none", function()
		for _, root in ipairs({ 5, { top_level = 5 }, { top_level = {} }, { top_level = { { id = "a" }, 3 } }, {} }) do
			with_status({ get_root = function() return root end }, function(status, f)
				helpers.assert_eq(status.statuses(), {})
				helpers.assert_eq(status.dot("ready"), nil)
				helpers.assert_eq(f.take(), {})
			end)
		end
		with_status({ get_root = function() return nil end }, function(status)
			helpers.assert_eq(status.dot("ready"), nil)
		end)
	end)

	helpers.it("logs an unusable manifest renderer", function()
		for _, menu in ipairs({ true, {}, { get_root = "no" } }) do
			with_status(menu, function(status, f)
				helpers.assert_eq(status.dot("ready"), nil)
				helpers.assert_eq(f.take(), { UNAVAILABLE })
			end)
		end
		local previous = package.preload["menu.engine.manifest_menu"]
		package.preload["menu.engine.manifest_menu"] = function() error("no manifest") end
		local ok, err = pcall(with_status, false, function(status, f)
			package.loaded["menu.engine.manifest_menu"] = nil
			helpers.assert_eq(status.dot("ready"), nil)
			helpers.assert_eq(f.take(), { UNAVAILABLE })
		end)
		package.preload["menu.engine.manifest_menu"] = previous
		helpers.assert_true(ok, tostring(err))
	end)

	helpers.it("appends the glyph to a labelled row and returns that row", function()
		with_status(nil, function(status)
			local row = { label = "AI" }
			helpers.assert_true(rawequal(status.decorate(row, "ready"), row))
			helpers.assert_eq(row, { label = "AI G" })
			helpers.assert_eq(status.decorate({ label = "AI" }, nil), { label = "AI" })
			helpers.assert_eq(status.decorate({ label = "AI" }, "blank"), { label = "AI" })
			helpers.assert_eq(status.decorate({ label = 4 }, "ready"), { label = 4 })
			helpers.assert_eq(status.decorate({ title = "AI" }, "ready"), { title = "AI" })
			helpers.assert_eq(status.decorate(nil, "ready"), nil)
			helpers.assert_eq(status.decorate("AI", "ready"), "AI")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Repaint Watch ========
-- =================================
-- =================================

--- A read and a repaint that record their calls; the status is world.now.
local function probes(now)
	local world = { now = now, reads = 0, repaints = 0 }
	function world.read()
		world.reads = world.reads + 1
		return world.now
	end
	function world.repaint() world.repaints = world.repaints + 1 end
	return world
end

helpers.describe("title status watch: arguments", function()
	helpers.it("refuses a missing name, a bad interval and bad options", function()
		with_status(nil, function(status)
			for _, case in ipairs({
				{ nil, 1, nil, "Missing title status watch name" },
				{ "", 1, nil, "Missing title status watch name" },
				{ 3, 1, nil, "Missing title status watch name" },
				{ "AI", "1", nil, "Invalid title status watch interval" },
				{ "AI", 0, nil, "Invalid title status watch interval" },
				{ "AI", -1, nil, "Invalid title status watch interval" },
				{ "AI", 1, true, "Invalid title status watch options" },
			}) do
				local ok, err = pcall(status.new_watch, case[1], case[2], case[3])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), ": " .. case[4])
			end
			helpers.assert_eq(type(status.new_watch("AI", 0.5, {}).check), "function")
		end)
	end)
end)

helpers.describe("title status watch: ticks", function()
	helpers.it("arms one timer and repaints once for each change", function()
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 2.5)
			local world = probes("ready")
			watch.watch("ready", world.read, world.repaint)
			watch.watch("ready", world.read, world.repaint)
			helpers.assert_eq(#f.timers, 1)
			helpers.assert_eq(f.timers[1].seconds, 2.5)
			local tick = f.timers[1].callback
			tick()
			helpers.assert_eq({ world.reads, world.repaints }, { 1, 0 })
			helpers.assert_eq(f.take(), {})
			world.now = "warming"
			tick()
			tick()
			helpers.assert_eq({ world.reads, world.repaints }, { 3, 1 })
			helpers.assert_eq(f.take(), {
				"debug " .. LOG .. ": AI status changed from ready to warming: repainting its title." })
			helpers.assert_eq(f.cancelled, {})
		end)
	end)

	helpers.it("does not repaint again when the repaint checks the watch", function()
		with_status(nil, function(status)
			local watch = status.new_watch("AI", 1)
			local repaints = 0
			watch.watch("ready", function() return "warming" end, function()
				repaints = repaints + 1
				if repaints < 3 then watch.check() end
			end)
			watch.check()
			helpers.assert_eq(repaints, 1)
		end)
	end)

	helpers.it("uses the latest read and repaint on the armed timer", function()
		with_status(nil, function(status)
			local watch = status.new_watch("AI", 1)
			local old, new = probes("warming"), probes("unreachable")
			watch.watch("ready", old.read, old.repaint)
			watch.watch("ready", new.read, new.repaint)
			watch.check()
			helpers.assert_eq({ old.reads, old.repaints, new.reads, new.repaints }, { 0, 0, 1, 1 })
		end)
	end)

	helpers.it("stops before the last repaint when the dot disappears", function()
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 1)
			local world, seen = probes(nil), nil
			watch.watch("ready", world.read, function() seen = #f.cancelled end)
			watch.check()
			helpers.assert_eq(seen, 1)
			helpers.assert_true(rawequal(f.cancelled[1], f.timers[1]))
			watch.check()
			helpers.assert_eq(world.reads, 1)
		end)
	end)

	helpers.it("keeps watching without a dot only when the option is true", function()
		for _, case in ipairs({ { true, true }, { 1, false }, { false, false } }) do
			with_status(nil, function(status, f)
				local watch = status.new_watch("Tap", 1, { keep_without_dot = case[1] })
				local world = probes(nil)
				watch.watch("ready", world.read, world.repaint)
				watch.check()
				helpers.assert_eq(world.repaints, 1)
				helpers.assert_eq(#f.cancelled, case[2] and 0 or 1)
				world.now = "ready"
				watch.check()
				helpers.assert_eq(world.repaints, case[2] and 2 or 1)
			end)
		end
	end)
end)

helpers.describe("title status watch: ticks", function()
	helpers.it("arms or stops on a build that paints no dot", function()
		with_status(nil, function(status, f)
			local keeping = status.new_watch("Tap", 1, { keep_without_dot = true })
			local world = probes("ready")
			keeping.watch(nil, world.read, world.repaint)
			helpers.assert_eq(#f.timers, 1)
			keeping.check()
			helpers.assert_eq(world.repaints, 1)
		end)
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 1)
			local world = probes("ready")
			watch.watch(nil, world.read, world.repaint)
			helpers.assert_eq(#f.timers, 0)
			helpers.assert_eq(#f.cancelled, 0)
			watch.check()
			helpers.assert_eq(world.reads, 0)
			watch.watch("ready", world.read, world.repaint)
			watch.watch(nil, world.read, world.repaint)
			helpers.assert_eq(#f.cancelled, 1)
			watch.check()
			helpers.assert_eq(world.reads, 0)
			watch.watch("ready", world.read, world.repaint)
			helpers.assert_eq(#f.timers, 2)
		end)
	end)

	helpers.it("cancels once and forgets the callbacks on stop", function()
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 1)
			local world = probes("warming")
			watch.stop()
			helpers.assert_eq(f.cancels, 0)
			watch.watch("ready", world.read, world.repaint)
			watch.stop()
			watch.stop()
			helpers.assert_eq(f.cancels, 1)
			watch.check()
			helpers.assert_eq({ world.reads, world.repaints }, { 0, 0 })
		end)
	end)

	helpers.it("does nothing without both a read and a repaint", function()
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 1)
			local world = probes("warming")
			watch.watch("ready", world.read, "not a function")
			watch.check()
			helpers.assert_eq(world.reads, 0)
			watch.watch("ready", "not a function", world.repaint)
			watch.check()
			helpers.assert_eq(world.repaints, 0)
			helpers.assert_eq(f.take(), {})
		end)
	end)
end)

helpers.describe("title status watch: failures", function()
	helpers.it("logs a read that raises and repaints nothing", function()
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 1)
			local world = probes("warming")
			watch.watch("ready", function() error("unreadable", 0) end, world.repaint)
			watch.check()
			helpers.assert_eq(world.repaints, 0)
			helpers.assert_eq(f.take(), { "error " .. LOG .. ": The AI status could not be read: unreadable." })
		end)
	end)

	helpers.it("logs a repaint that raises", function()
		with_status(nil, function(status, f)
			local watch = status.new_watch("AI", 1)
			watch.watch("ready", function() return "warming" end, function() error("no menu", 0) end)
			watch.check()
			helpers.assert_eq(f.take(), {
				"debug " .. LOG .. ": AI status changed from ready to warming: repainting its title.",
				"error " .. LOG .. ": The AI title repaint failed: no menu." })
		end)
	end)

	helpers.it("logs a refused timer and retries at the next build", function()
		for _, committed in ipairs({ false, "yes" }) do
			with_status(nil, function(status, f)
				f.committed = committed
				local watch = status.new_watch("AI", 1)
				local world = probes("ready")
				watch.watch("ready", world.read, world.repaint)
				helpers.assert_eq(f.take(), { "error " .. LOG
					.. ": The AI status watch could not start: its title dot follows menu rebuilds only." })
				watch.stop()
				helpers.assert_eq(f.cancelled, {})
				watch.watch("ready", world.read, world.repaint)
				helpers.assert_eq(#f.timers, 2)
			end)
		end
	end)
end)
