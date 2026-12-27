--- tests/unit/gestures/engine/actions/aux_owner/test_pause_settles.lua

--- ==============================================================================
--- MODULE: Pausing the Owner of Timers and Processes
--- DESCRIPTION:
--- A pause of one parent stops all its timers and processes, tells the owners
--- registered with it, and answers true only once nothing is left. Resuming
--- first finishes that cleanup. The other parents never notice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

local function nothing() end

helpers.describe("a pause settles everything of its parent", function()
	it("stops every timer and process, and starts nothing more", function(world)
		local runs = 0
		local function count() runs = runs + 1 end
		for index = 1, 3 do
			world.owner.after(index, "timer", count)
			world.queue_process({ settles_on = 1 })
			world.owner.open("/tmp", "process", count)
		end
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(world.owner.is_paused(), true)
		for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.timer, nil) end
		for _, process in ipairs(world.processes) do helpers.assert_eq(process.terminations, 1) end
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.owner.after(1, "paused", count), false)
		helpers.assert_eq(world.owner.open("/tmp", "paused", count), false)
		for _, process in ipairs(world.processes) do process.terminal(true) end
		for _, timer in ipairs(world.timers) do timer.callback() end
		helpers.assert_eq(runs, 0)
		helpers.assert_eq(world.owner.resume(), true)
		helpers.assert_eq(world.owner.is_paused(), false)
		helpers.assert_eq(world.owner.after(1, "resumed", count), true)
	end)

	it("answers false while one of several is left, whichever it is", function(world)
		for _, stuck in ipairs({ 1, 2 }) do
			local first = #world.timers
			world.owner.after(1, "first", nothing)
			world.owner.after(1, "second", nothing)
			local timer = world.timers[first + stuck]
			timer.cancel_mode = false
			helpers.assert_eq(world.owner.pause(), false)
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(world.owner.is_paused(), true)
			world.stop(timer)
			helpers.assert_eq(world.owner.resume(), true)
		end
		for _, stuck in ipairs({ 1, 2 }) do
			local first = #world.processes
			world.owner.open("/tmp", "first")
			world.owner.open("/tmp", "second")
			local process = world.processes[first + stuck]
			world.processes[first + 3 - stuck].settles_on = 1
			helpers.assert_eq(world.owner.pause(), false)
			helpers.assert_eq(world.owner.resume(), false)
			process.vanish()
			helpers.assert_eq(world.owner.resume(), true)
		end
	end)

	it("leaves the other parents alone", function(world)
		local runs = 0
		local function count() runs = runs + 1 end
		world.owner.after(1, "other timer", count, "shortcut_bindings")
		world.owner.open("/tmp", "other process", count, "shortcut_bindings")
		helpers.assert_eq(world.owner.pause("gestures"), true)
		helpers.assert_eq(world.owner.is_paused("shortcut_bindings"), false)
		helpers.assert_eq(world.owner.has_pending("shortcut_bindings"), true)
		helpers.assert_eq(world.owner.has_pending("gestures"), false)
		world.fire(world.timers[1])
		world.processes[1].finish(true)
		helpers.assert_eq(runs, 2)
		helpers.assert_eq(world.owner.has_pending("shortcut_bindings"), false)
		helpers.assert_eq(world.owner.has_pending("gestures"), false)
	end)
end)

helpers.describe("the parent a pause names", function()
	it("takes a missing or unusable parent for the gestures", function(world)
		for _, parent in ipairs({ "", false, 7, {} }) do
			world.owner.pause("gestures")
			helpers.assert_eq(world.owner.is_paused(parent), true)
			helpers.assert_eq(world.owner.resume(parent), true)
			helpers.assert_eq(world.owner.is_paused("gestures"), false)
		end
		world.owner.pause("gestures")
		helpers.assert_eq(world.owner.is_paused(nil), true)
	end)

	it("stop is a pause", function(world)
		world.owner.after(1, "timer", nothing)
		helpers.assert_eq(world.owner.stop(), true)
		helpers.assert_eq(world.timers[1].timer, nil)
		helpers.assert_eq(world.owner.is_paused(), true)
		world.owner.resume()
		world.owner.open("/tmp", "process")
		helpers.assert_eq(world.owner.stop(), false)
	end)
end)

helpers.describe("resuming finishes the cleanup first", function()
	it("leaves an active parent as it is", function(world)
		world.owner.after(1, "timer", nothing)
		world.owner.open("/tmp", "process")
		helpers.assert_eq(world.owner.resume(), true)
		helpers.assert_eq(world.timers[1].cancels, 0)
		helpers.assert_eq(world.processes[1].terminations, 0)
		helpers.assert_eq(world.owner.has_pending(), true)
	end)

	it("clears what a rolled back timer left without any pause", function(world)
		local _, token = world.owner.after(1, "stuck", nothing)
		world.timers[1].cancel_mode = false
		world.owner.rollback_after(token)
		helpers.assert_eq(world.owner.resume(), false)
		helpers.assert_eq(world.owner.is_paused(), false)
		world.timers[1].cancel_mode = nil
		helpers.assert_eq(world.owner.resume(), true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	for _, kind in ipairs({ "after", "open" }) do
		it("does not call settled what started while it settled: " .. kind, function(world)
			local _, token = world.owner.after(1, "stuck", nothing)
			local timer = world.timers[1]
			timer.cancel_mode = false
			world.owner.rollback_after(token)
			timer.cancel_mode = nil
			local again
			timer.observers[#timer.observers + 1] = function()
				if kind == "after" then again = world.owner.after(1, "again", nothing)
				else again = world.owner.open("/tmp", "again") end
			end
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(again, true)
			helpers.assert_eq(world.owner.has_pending(), true)
			helpers.assert_eq(world.owner.has_pending("shortcut_bindings"), false)
		end)
	end
end)

helpers.describe("the owners registered for a pause hear it", function()
	it("each one, at every pause, with the parent paused", function(world)
		local heard = {}
		world.owner.register_pause_listener("first", function(parent)
			heard[#heard + 1] = "first " .. parent .. " " .. tostring(world.owner.is_paused(parent))
		end)
		world.owner.register_pause_listener("second", function(parent) heard[#heard + 1] = "second " .. parent end)
		world.owner.pause("shortcut_bindings")
		table.sort(heard)
		helpers.assert_eq(heard, { "first shortcut_bindings true", "second shortcut_bindings" })
		world.owner.pause("shortcut_bindings")
		helpers.assert_eq(#heard, 4)
		helpers.assert_eq(world.errors, {})
	end)

	it("a second registration replaces the first", function(world)
		local heard = {}
		world.owner.register_pause_listener("same", function() heard[#heard + 1] = "old" end)
		world.owner.register_pause_listener("same", function() heard[#heard + 1] = "new" end)
		world.owner.pause()
		helpers.assert_eq(heard, { "new" })
	end)

	it("one that raises is named, and the pause still settles", function(world)
		world.owner.register_pause_listener("broken owner", function() error("no owner left") end)
		world.owner.after(1, "timer", nothing)
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(world.timers[1].timer, nil)
		helpers.assert_true(world.reported(Fixture.LOG_TAG, "broken owner", "no owner left"))
	end)

	it("an owner without a name or a function is a programming error", function(world)
		for _, registration in ipairs({ { false, nothing }, { 7, nothing }, { "", nothing }, { "id", false }, { "id", "f" } }) do
			local ok, err = pcall(function()
				world.owner.register_pause_listener(registration[1], registration[2])
				return "reached"
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "actions_aux_owner.register_pause_listener")
			helpers.assert_contains(err, "test_pause_settles.lua")
		end
		helpers.assert_eq(world.owner.pause(), true)
	end)

	it("a timer stopped by a listener is settled by the pause", function(world)
		local runs = 0
		world.owner.after(1, "stopped early", function() runs = runs + 1 end)
		local pending
		world.owner.register_pause_listener("early", function()
			world.stop(world.timers[1])
			pending = world.owner.has_pending()
		end)
		helpers.assert_eq(world.owner.pause(), true)
		helpers.assert_eq(pending, false)
		helpers.assert_eq(runs, 0)
	end)
end)
