--- tests/unit/metrics/engine/journal/test_log_manager_sparse_typing.lua

--- ==============================================================================
--- MODULE: Sparse Typing Tests
--- DESCRIPTION:
--- What a typing row holds when a part of what it is made of is missing, and what
--- the log says of the rows that could not be written.
---
--- FEATURES & RATIONALE:
--- 1. An invented millisecond, pixel or date is a wrong statistic for ever: the
---    history file is never corrected afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

local logged, fire = World.logged, World.fire
local TIMESTAMP = "metrics.engine.journal.timestamp"

--- Flushes the given state and hands over the row written for it.
local function flushed(state_values, missing, body)
	World.with(nil, function(manager, world, state)
		for name, value in pairs(state_values) do state[name] = value end
		for _, name in ipairs(missing) do state[name] = nil end
		helpers.assert_eq(manager.flush_buffer(), true)
		fire(world)
		body(world.appended[1], world)
	end)
end





-- =============================
-- =============================
-- ======= 1/ Lost Parts =======
-- =============================
-- =============================

helpers.describe("a typing row made of partial data", function()
	helpers.it("invents neither a distance nor a formatted text", function()
		flushed({ session_mouse_clicks = 1 }, { "mouse_distance_px", "rich_chunks" }, function(entry)
			helpers.assert_eq({ entry.mouse_distance_px, entry.mouse_clicks, entry.rich_text }, { 0, 1, "" })
		end)
	end)

	helpers.it("is dated now when its start is not a time", function()
		helpers.with_stub_scope({ TIMESTAMP }, function()
			-- Loaded again so that it reads this case's clock
			package.loaded[TIMESTAMP] = nil
			with_manager(function(manager, world, state)
				state.session_mouse_clicks, state.buffer_started_epoch = 1, "1600000000"
				manager.flush_buffer()
				fire(world)
				helpers.assert_eq(world.appended[1].timestamp, require(TIMESTAMP).format_epoch(world.now))
			end)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Lost Rows =======
-- ============================
-- ============================

helpers.describe("the reason a row waits", function()
	helpers.it("is logged when no timer can be armed, and the next row tries again", function()
		World.with(nil, function(manager, world)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local after = scheduler.after
			scheduler.after = function() return { committed = false }, false end
			manager.log_shortcut("a", "A")
			helpers.assert_true(logged(world, "error Cannot schedule deferred keystats drain") ~= nil)
			scheduler.after = after
			manager.log_shortcut("b", "A")
			fire(world)
			helpers.assert_eq({ #world.appended, world.appended[1].key }, { 2, "a" })
		end)
	end)

	helpers.it("arms no second timer beside one that failed to start and is still there", function()
		World.with(nil, function(manager, world)
			local armed = 0
			package.loaded["core.events.timer_scheduler"].after = function()
				armed = armed + 1
				return { timer = {}, committed = false }, false
			end
			manager.log_shortcut("a", "A")
			manager.log_shortcut("b", "A")
			helpers.assert_eq({ armed, #world.appended }, { 1, 0 })
		end)
	end)
end)
