--- tests/unit/core/ui/tooltip_behaviour/hotstring/test_hotstring_rows.lua

--- ==============================================================================
--- MODULE: Hotstring Tooltip Rows And Their Deadlines
--- DESCRIPTION:
--- Proves which rows of a stack the hotstring tooltip says are on screen, the
--- timed departure of each one, and the hand-over when the winning row expires.
---
--- WHY:
--- The keyboard path fires an expansion only while its row is said to be on
--- screen. An answer that outlives the pixels, or that ends before them, sends
--- text the user did not choose or refuses the one they see.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Faults = require("tests.support.core.ui.tooltip_native_faults")

--- Runs a scenario on a fresh owner.
local function with_owner(callback) World.run(World.HOTSTRING, callback) end

--- Fires the row deadline at a given clock.
local function expire_at(world, clock)
	world.clock = clock
	local armed = world.armed()
	helpers.assert_eq(#armed, 1, "a timed stack has its row deadline and no idle deadline")
	armed[1]:fire()
end

local function texts(world)
	local list = {}
	for index, row in ipairs(world.drawn) do list[index] = row.text end
	return list
end

helpers.describe("hotstring tooltip surface: a stack of rows", function()
	helpers.it("draws rows that share a delay as they are, on the idle deadline", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", duration = 2, lease_token = "a" }, { text = "b", duration = 2 } }
			helpers.assert_eq(owner.show_stacked(rows, true), true)
			helpers.assert_eq(world.take(), { "render_stacked" })
			helpers.assert_true(rawequal(world.drawn, rows))
			helpers.assert_eq({ #world.taps, world.armed()[1].delay }, { 2, 6 })
			helpers.assert_eq({ owner.is_visible(), owner.has_visible_rows(), owner.has_visible_lease("a"),
				owner.has_visible_lease("b"), owner.has_visible_lease(nil) }, { true, true, true, false, false })
			helpers.assert_eq(owner.hide(), true)
		end)
	end)

	helpers.it("answers no lease for a row without one", function()
		with_owner(function(owner)
			owner.show_stacked({ { text = "a" } }, true)
			helpers.assert_eq({ owner.has_visible_lease(nil), owner.has_visible_lease(false) }, { false, false })
			owner.show("text", false, true)
			helpers.assert_eq(owner.has_visible_rows(), false)
		end)
	end)

	helpers.it("lets each row leave at its own deadline and the last one hide the stack", function()
		with_owner(function(owner, world)
			helpers.assert_eq(owner.show_stacked({ { text = "a", duration = 1.25, lease_token = "a" },
				{ text = "b", duration = 3.25, lease_token = "b" }, { text = "c", lease_token = "c" } }, true), true)
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq({ world.drawn[1].expire_at, world.drawn[2].expire_at, world.drawn[3].expire_at }, { 101, 103, 109 })
			helpers.assert_eq(world.armed()[1].delay, 1)
			helpers.assert_eq(owner.hide(), false, "a click does not cut the longer rows short")
			world.take()
			expire_at(world, 101)
			helpers.assert_eq(texts(world), { "b", "c" })
			helpers.assert_eq(world.take(), { "render_stacked" })
			helpers.assert_eq(#world.taps, 2, "the rebuild keeps the watchers")
			helpers.assert_eq({ owner.has_visible_lease("a"), owner.has_visible_lease("b") }, { false, true })
			helpers.assert_eq(world.armed()[1].delay, 2)
			expire_at(world, 103)
			helpers.assert_eq(texts(world), { "c" })
			helpers.assert_eq(world.armed()[1].delay, 6)
			world.take()
			expire_at(world, 109)
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
			helpers.assert_eq({ owner.is_visible(), #world.listening(), #world.armed() }, { false, 0, 0 })
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("does nothing when disabled, and hides for no row", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a" } }, true)
			world.take()
			helpers.assert_eq(owner.show_stacked({ { text = "b" } }, false), false)
			helpers.assert_eq({ #world.take(), owner.is_visible() }, { 0, true })
			for _, rows in ipairs({ {}, false }) do
				owner.show_stacked({ { text = "a" } }, true)
				world.take()
				helpers.assert_eq(owner.show_stacked(rows or nil, true), false)
				helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
			end
			helpers.assert_eq(world.logs, {})
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: a stack of rows (2)", function()
	helpers.it("hides a stack whose drawing or watchers failed", function()
		local TIMED = { { text = "a", duration = 1 }, { text = "b", duration = 2 } }
		local EQUAL = { { text = "a", duration = 1 }, { text = "b", duration = 1 } }
		for _, rows in ipairs({ TIMED, EQUAL }) do
			for _, failure in ipairs({
				function(world) world.answers.render_stacked = false end,
				function(world) world.answers.render_stacked = 1 end,
				function(world) world.skip_callback = true end,
				function(world) world.on_tap = function() return nil end end,
				function(world) world.on_timer = function() return nil end end,
				function(world) world.hooks.render_stacked = function() error("no canvas") end end,
			}) do
				with_owner(function(owner, world)
					failure(world)
					helpers.assert_eq(owner.show_stacked(rows, true), false)
					local events = world.take()
					helpers.assert_eq({ events[#events - 1], events[#events] }, { "hide", "hide_stacked" })
					helpers.assert_eq({ owner.is_visible(), owner.has_visible_rows(), #world.listening(), #world.armed() },
						{ false, false, 0, 0 })
					helpers.assert_eq(#world.logged("error") > 0, world.on_tap ~= nil or world.on_timer ~= nil
						or world.hooks.render_stacked ~= nil)
				end)
			end
		end
	end)

	helpers.it("mounts watchers for a rebuild that finds none, and again when one was lost", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", expire_at = 105 }, { text = "b", expire_at = 106 } }
			helpers.assert_eq(owner.show_stacked(rows, true), true)
			helpers.assert_eq({ #world.taps, world.armed()[1].delay }, { 2, 5 })
			helpers.assert_eq(owner.show_stacked(rows, true), true)
			helpers.assert_eq({ #world.taps, #world.armed() }, { 2, 1 })
			world.taps[2].enabled = false
			helpers.assert_eq(owner.show_stacked(rows, true), true)
			helpers.assert_eq({ #world.taps, #world.listening(), #world.armed() }, { 4, 2, 1 })
		end)
	end)

	helpers.it("waits less than a second for a row that has less than a second left", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a", duration = 0.75 }, { text = "b", duration = 2 } }, true)
			helpers.assert_eq(world.armed()[1].delay, 0.5)
		end)
	end)

	helpers.it("voids a click aimed at the stack it replaces", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a" } }, true)
			world.taps[1].fn({})
			owner.show_stacked({ { text = "b" } }, true)
			world.drain()
			helpers.assert_eq(owner.is_visible(), true)
		end)
	end)

	helpers.it("does not tick while a rebuild is being drawn", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", expire_at = 101 }, { text = "b", expire_at = 106 } }
			owner.show_stacked(rows, true)
			world.take()
			world.clock = 101
			World.once(world, "render_stacked", function() world.timers[1]:fire() end)
			helpers.assert_eq(owner.show_stacked(rows, true), true)
			helpers.assert_eq(world.take(), { "render_stacked" })
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: a stack of rows (3)", function()
	helpers.it("refuses a rebuild whose drawing never said it was shown", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", expire_at = 105 } }
			owner.show_stacked(rows, true)
			world.skip_callback = true
			helpers.assert_eq(owner.show_stacked(rows, true), false)
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("shows no rebuild whose reused watcher died while it was drawn", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", expire_at = 105 } }
			owner.show_stacked(rows, true)
			world.hooks.render_stacked = function() return false end
			helpers.assert_eq(owner.show_stacked(rows, true), false)
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("a single text ends the row deadlines", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a", duration = 1 }, { text = "b", duration = 2 } }, true)
			owner.show_stacked({ { text = "c", duration = 2, lease_token = "c" } }, true)
			helpers.assert_eq({ #world.armed(), world.armed()[1].delay }, { 1, 6 })
			helpers.assert_eq(owner.has_visible_lease("c"), true)
			helpers.assert_eq(owner.hide(), true)
		end)
	end)

	helpers.it("ignores a row deadline that was replaced or whose stack is gone", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", duration = 1 }, { text = "b", duration = 2 } }
			owner.show_stacked(rows, true)
			owner.show_stacked(rows, true)
			local events = world.take()
			world.clock = 200
			world.timers[1].fn()
			helpers.assert_eq({ #events, #world.take(), owner.is_visible() }, { 2, 0, true })
			helpers.assert_eq(world.timers[2].live, true)
			world.timers[2].fn()
			helpers.assert_eq(owner.is_visible(), false)
			world.take()
			world.timers[2].fn()
			helpers.assert_eq(world.take(), {})
		end)
	end)

	helpers.it("still owns the new deadline after the old one's late callback", function()
		with_owner(function(owner, world)
			local rows = { { text = "a", duration = 1 }, { text = "b", duration = 2 } }
			owner.show_stacked(rows, true)
			owner.show_stacked(rows, true)
			world.timers[1].fn()
			owner.hide_forced()
			helpers.assert_eq(#world.armed(), 0)
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: a stack of rows (4)", function()
	helpers.it("ignores a row deadline delivered after a failed stop of its stack", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a", duration = 1 }, { text = "b", duration = 2 } }, true)
			local timer = world.armed()[1]
			timer.stop = function() end
			helpers.assert_eq(owner.hide_forced(), false)
			world.take()
			world.clock = 200
			timer:fire()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(owner.hide_forced(), true, "the delivered deadline is owed no more")
		end)
	end)

	for _, case in ipairs(Faults.TIMER_ARM) do
		helpers.it("shows no timed stack when the timer service " .. case.name, function()
			with_owner(function(owner, world)
				world.on_timer = case.fault
				helpers.assert_eq(owner.show_stacked({ { text = "a", duration = 1 }, { text = "b", duration = 2 } }, true), false)
				helpers.assert_eq(owner.is_visible(), false)
				local errors = world.logged("error")
				helpers.assert_eq(Faults.reason(errors[1][1]), case.detail)
				helpers.assert_eq(errors[2] and errors[2][1], case.owed and "invalid tooltip dequeue timer" or nil)
				world.on_timer = nil
				helpers.assert_eq(owner.hide_forced(), not case.owed)
			end)
		end)
	end

	helpers.it("reports a tick that raises and hides the stack", function()
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a", duration = 1 }, { text = "b", duration = 2 } }, true)
			world.clock = {}
			world.timers[1]:fire()
			helpers.assert_eq(#world.logged("error"), 1)
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)
end)

--- Shows a winner that asks to resolve again, beside a longer row.
local function with_winner(on_expire, callback)
	with_owner(function(owner, world)
		local rows = { { text = "long", duration = 9.25 }, { text = "win", duration = 1.25, lease_token = "w", on_expire = on_expire } }
		helpers.assert_eq(owner.show_stacked(rows, true), true)
		world.take()
		callback(owner, world)
	end)
end

helpers.describe("hotstring tooltip surface: the winner's deadline", function()
	helpers.it("hides the whole stack, then asks its owner once", function()
		local asked = 0
		local seen
		with_owner(function(owner, world)
			local function resolve() asked = asked + 1; seen = { owner.is_visible(), #world.listening() } end
			owner.show_stacked({ { text = "win", duration = 1.25, on_expire = resolve },
				{ text = "second", duration = 1.25, on_expire = function() error("only the first is asked") end },
				{ text = "long", duration = 9.25 } }, true)
			world.take()
			world.clock = 101
			world.timers[1]:fire()
			helpers.assert_eq({ asked, seen }, { 1, { false, 0 } })
			helpers.assert_eq(world.take(), { "hide", "hide_stacked" })
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("asks nobody before the deadline, for a row that never expires, or for no function", function()
		local asked = 0
		with_winner(function() asked = asked + 1 end, function(owner, world)
			world.clock = 100.99
			world.timers[1]:fire()
			helpers.assert_eq({ asked, owner.is_visible(), #world.armed() }, { 0, true, 1 })
		end)
		with_winner("resolve", function(owner, world)
			world.clock = 101
			world.timers[1]:fire()
			helpers.assert_eq({ #world.drawn, owner.is_visible() }, { 1, true })
		end)
		with_owner(function(owner, world)
			owner.show_stacked({ { text = "a", expire_at = 101 },
				{ text = "b", expire_at = false, on_expire = function() asked = asked + 1 end } }, true)
			world.drawn[2].expire_at = 0
			world.clock = 101
			world.timers[1]:fire()
			helpers.assert_eq({ asked, #world.drawn }, { 0, 1 })
			helpers.assert_eq(owner.is_visible(), true)
		end)
	end)

	helpers.it("reports an owner that raises", function()
		with_winner(function() error("resolve failed") end, function(owner, world)
			world.clock = 101
			world.timers[1]:fire()
			local errors = world.logged("error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1][1], "resolve failed")
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("keeps the lease and retries in 50 ms while the pixels remain", function()
		local asked = 0
		with_winner(function() asked = asked + 1 end, function(owner, world)
			world.clock = 101
			world.answers.hide_stacked = false
			world.timers[1]:fire()
			helpers.assert_eq({ asked, owner.has_visible_lease("w") }, { 0, true })
			helpers.assert_eq({ #world.armed(), world.armed()[1].delay }, { 1, 0.05 })
			world.answers.hide_stacked = nil
			world.armed()[1]:fire()
			helpers.assert_eq({ asked, owner.has_visible_lease("w"), #world.armed() }, { 1, false, 0 })
		end)
	end)
end)

helpers.describe("hotstring tooltip surface: the winner's deadline (2)", function()
	helpers.it("hands the cleanup to the next click when no retry can be armed", function()
		with_winner(function() end, function(owner, world)
			world.clock = 101
			world.answers.hide_stacked = false
			world.on_timer = function(timer) if timer.delay == 0.05 then return nil end; return timer end
			world.timers[1]:fire()
			helpers.assert_eq(#world.logged("warn"), 1)
			helpers.assert_eq({ #world.listening(), owner.has_visible_lease("w") }, { 2, true })
			world.answers.hide_stacked = nil
			world.taps[#world.taps - 1].fn({})
			world.drain()
			helpers.assert_eq(owner.is_visible(), false, "the click is no longer guarded by the row deadlines")
		end)
	end)

	helpers.it("voids a click queued before the cleanup changed hands", function()
		with_winner(function() end, function(owner, world)
			world.taps[1].fn({})
			world.clock = 101
			world.answers.hide_stacked = false
			world.on_timer = function(timer) if timer.delay == 0.05 then return nil end; return timer end
			world.timers[1]:fire()
			world.take()
			world.drain()
			helpers.assert_eq(world.take(), {})
		end)
	end)

	helpers.it("tries one last hide when nothing can own the cleanup", function()
		with_winner(function() end, function(owner, world)
			world.clock = 101
			world.on_tap = function() return nil end
			world.on_timer = function() return nil end
			-- The tick and the failed watchers each try before the last hide.
			local refusals = 0
			world.hooks.hide_stacked = function() refusals = refusals + 1; if refusals <= 2 then return false end end
			world.timers[1]:fire()
			helpers.assert_eq(world.logged("warn"), {})
			local errors = world.logged("error")
			helpers.assert_eq(errors[#errors].n, 0, "the lost cleanup is reported last")
			helpers.assert_eq(owner.is_visible(), false)
			helpers.assert_eq(world.renderer.shown, {})
			local events = world.take()
			helpers.assert_eq({ events[#events - 1], events[#events] }, { "hide", "hide_stacked" })
		end)
	end)
end)

return true
