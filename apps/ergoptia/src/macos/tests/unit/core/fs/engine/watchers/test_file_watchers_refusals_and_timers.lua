--- tests/unit/core/fs/engine/watchers/test_file_watchers_refusals_and_timers.lua

--- ==============================================================================
--- MODULE: File Watcher Refusals and Timers
--- DESCRIPTION:
--- What becomes of a settled burst when the reload is refused, when its timer
--- cannot be armed or stopped, and when the watchers stop under it.
---
--- WHY: a burst lost on a refusal leaves the user running old sources with no
--- error anywhere, and a timer left armed reloads a stopped driver.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.file_watcher_reload_world")

local with_world, edit, poll, reloads, levels = World.with_world, World.edit, World.poll, World.reloads, World.levels
local COORDINATOR, BASE = World.COORDINATOR, World.BASE





-- ===========================================
-- ===========================================
-- ======= 1/ Refusals and Retry Burst =======
-- ===========================================
-- ===========================================

helpers.describe("file watcher refused reloads", function()
	helpers.it("keeps the burst, tells the user once, and warns once until a new change", function()
		with_world(function(world)
			world.reload = function() return nil end
			edit(world, 110)
			levels(world)
			poll(world, 111)
			helpers.assert_eq(levels(world), "info,warn")
			helpers.assert_contains(world.last_text, "result nil")
			poll(world, 112)
			helpers.assert_eq(levels(world), "info,debug")
			edit(world, 113, { BASE .. "second.lua" })
			levels(world)
			poll(world, 114)
			helpers.assert_contains(world.logs[1].text, "2 file(s): edited.lua, second.lua")
			helpers.assert_eq(levels(world), "info,warn")
			helpers.assert_eq(world.trace, {
				"snapshot", "init.reload_title|init.reload_script|info", "reload",
				"snapshot", "reload", "snapshot", "reload",
			})
			helpers.assert_eq(#world.timers, 5, "two edits and three refusals each arm one timer")
		end)
	end)

	helpers.it("tells the reload queue exactly what became of the delivery", function()
		with_world(function(world)
			world.defer = function(deliver) world.answer = deliver(); return world.answer end
			world.reload = function() return false end
			edit(world, 110)
			poll(world, 111)
			helpers.assert_eq(world.answer, false)
			world.reload = nil
			poll(world, 112)
			helpers.assert_eq(world.answer, true)
		end)
	end)

	helpers.it("survives a failing notification and still reloads", function()
		with_world(function(world)
			world.notify = function() error("no notification centre") end
			edit(world, 110)
			levels(world)
			poll(world, 111)
			helpers.assert_eq(reloads(world), 1)
			helpers.assert_eq(levels(world), "info,warn")
			helpers.assert_contains(world.last_text, "no notification centre")
			helpers.assert_eq(#world.timers, 1)
		end)
	end)
end)

helpers.describe("file watcher refusal causes", function()
	helpers.it("retries when the UI snapshot raises, even during a reload", function()
		with_world(function(world)
			package.loaded[COORDINATOR] = { terminal_in_progress = function() return true end }
			world.snapshot = function() error("snapshot store refused") end
			edit(world, 110)
			levels(world)
			poll(world, 111)
			helpers.assert_eq(reloads(world), 0)
			helpers.assert_eq(levels(world), "info,warn", "an exception is not the expected refusal")
			helpers.assert_contains(world.last_text, "snapshot store refused")
			helpers.assert_eq(#world.timers, 2)
		end)
	end)

	for _, case in ipairs({
		{ "a coordinator in a terminal phase", "info,info", { terminal_in_progress = function() return true end } },
		{ "a coordinator answering a non-boolean", "info,warn", { terminal_in_progress = function() return 1 end } },
		{ "a coordinator whose probe raises", "info,warn",
			{ terminal_in_progress = function() error(true, 0) end } },
		{ "a coordinator that is not a table", "info,warn", true },
		{ "a coordinator that cannot load", "info,warn", nil },
	}) do
		helpers.it("classifies a refusal under " .. case[1], function()
			with_world(function(world)
				package.loaded[COORDINATOR] = case[3]
				-- The error value is a table that answers like the module would.
				package.preload[COORDINATOR] = function()
					error({ terminal_in_progress = function() return true end })
				end
				world.reload = function() return false end
				edit(world, 110)
				levels(world)
				poll(world, 111)
				helpers.assert_eq(levels(world), case[2])
				helpers.assert_eq(#world.timers, 2, "the burst stays pending")
			end)
		end)
	end
end)

helpers.describe("file watcher reload queue answers", function()
	for _, case in ipairs({
		{ "false", function() return false end, "result false" },
		{ "nil", function() return nil end, "result nil" },
		{ "an exception", function() error("queue offline") end, "queue offline" },
	}) do
		helpers.it("keeps the burst when the reload queue answers " .. case[1], function()
			with_world(function(world)
				world.defer = case[2]
				edit(world, 110)
				levels(world)
				poll(world, 111)
				helpers.assert_eq(levels(world), "warn")
				helpers.assert_contains(world.last_text, case[3])
				helpers.assert_eq(#world.timers, 2)
				poll(world, 112)
				helpers.assert_eq(levels(world), "", "one warning per burst")
				helpers.assert_eq(#world.timers, 3)
				world.defer = nil
				poll(world, 113)
				helpers.assert_eq(reloads(world), 1)
			end)
		end)
	end

	helpers.it("arms no second retry when the queue raises after an accepted delivery", function()
		with_world(function(world)
			world.defer = function(deliver) deliver(); error("queue cleanup failed") end
			edit(world, 110)
			levels(world)
			poll(world, 111)
			helpers.assert_eq(reloads(world), 1)
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(levels(world), "info")
		end)
	end)

	helpers.it("discards a delivery that a newer change replaced", function()
		with_world(function(world)
			world.defer = function() return true end
			edit(world, 110)
			poll(world, 111)
			local stale = world.deliver
			edit(world, 112)
			helpers.assert_nil(stale())
			helpers.assert_eq(world.trace, {})
			helpers.assert_eq(#world.timers, 2, "the newer change keeps its own timer")
			world.defer = nil
			poll(world, 113)
			helpers.assert_eq(reloads(world), 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Timer Ownership =======
-- ==================================
-- ==================================

helpers.describe("file watcher debounce timer", function()
	helpers.it("stops the timer a new change replaces and ignores its late firing", function()
		with_world(function(world)
			edit(world, 110)
			edit(world, 111)
			helpers.assert_eq({ world.timers[1].stops, world.timers[2].stops }, { 1, 0 })
			world.clock(120)
			world.timers[1].fire()
			helpers.assert_eq(world.trace, {})
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq({ world.timers[1].stops, world.timers[2].stops }, { 1, 1 })
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq({ world.timers[1].stops, world.timers[2].stops }, { 1, 1 })
		end)
	end)

	helpers.it("retries every timer that refused to stop until each one settles", function()
		with_world(function(world)
			edit(world, 110)
			world.timers[1].stop_result = false
			edit(world, 111)
			world.timers[2].stop_result = false
			levels(world)
			edit(world, 112)
			helpers.assert_eq(levels(world), "debug,error")
			world.timers[2].stop_result = nil
			helpers.assert_eq(world.owner:stop(), false)
			helpers.assert_eq({ world.timers[1].stops, world.timers[2].stops, world.timers[3].stops }, { 2, 2, 1 })
			world.timers[1].stop_result = true
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq({ world.timers[1].stops, world.timers[2].stops, world.timers[3].stops }, { 3, 2, 1 })
		end)
	end)

	for _, case in ipairs({
		{ "nothing", function() return nil end },
		{ "false", function() return false end },
		{ "a number", function() return 7 end },
		{ "an object that cannot be stopped", function() return {} end },
		{ "an exception", function() error("run loop refused") end },
	}) do
		helpers.it("recovers when the native timer answers " .. case[1], function()
			with_world(function(world)
				edit(world, 110)
				local healthy = hs.timer.doAfter
				hs.timer.doAfter = case[2]
				levels(world)
				edit(world, 111)
				helpers.assert_eq(levels(world), "debug,error")
				helpers.assert_eq(world.timers[1].stops, 1)
				hs.timer.doAfter = healthy
				edit(world, 112)
				helpers.assert_eq(#world.timers, 2)
				helpers.assert_eq(world.timers[1].stops, 1, "a settled timer is not stopped twice")
				poll(world, 113)
				helpers.assert_eq(reloads(world), 1)
			end)
		end)
	end

	helpers.it("accepts and stops the userdata timer Hammerspoon returns", function()
		with_world(function(world)
			local stops, fire = 0, nil
			local native = assert(io.tmpfile())
			assert(native:close())
			debug.setmetatable(native, { __index = { stop = function() stops = stops + 1 end } })
			hs.timer.doAfter = function(_, callback) fire = callback; return native end
			levels(world)
			edit(world, 110)
			helpers.assert_eq(levels(world), "debug", "no arming failure")
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq(stops, 1)
			fire()
			helpers.assert_eq(world.trace, {})
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Stopped Driver =======
-- =================================
-- =================================

helpers.describe("file watcher after stop", function()
	helpers.it("discards a delivery released after the watchers stopped", function()
		with_world(function(world)
			world.defer = function() return true end
			edit(world, 110)
			poll(world, 111)
			helpers.assert_eq(world.owner:stop(), true)
			levels(world)
			helpers.assert_nil(world.deliver())
			helpers.assert_eq(world.trace, {})
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(levels(world), "")
		end)
	end)

	helpers.it("arms no retry when shutdown stops the watchers inside a refused reload", function()
		with_world(function(world)
			world.reload = function()
				helpers.assert_eq(world.owner:stop(), true)
				return false
			end
			edit(world, 110)
			poll(world, 111)
			helpers.assert_eq(reloads(world), 1)
			helpers.assert_eq(#world.timers, 1, "a timer armed after teardown would have no owner")
		end)
	end)

	helpers.it("reports the Git hold it interrupts exactly once", function()
		with_world(function(world)
			world.busy[BASE] = true
			edit(world, 110)
			poll(world, 111)
			levels(world)
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq(levels(world), "warn")
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq(levels(world), "")
		end)
		with_world(function(world)
			edit(world, 110)
			levels(world)
			helpers.assert_eq(world.owner:stop(), true)
			helpers.assert_eq(levels(world), "", "no hold, nothing to report")
		end)
	end)
end)

return true
