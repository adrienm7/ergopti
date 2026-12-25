--- tests/unit/platform/input/adapters/test_loopback_owner.lua

--- ==============================================================================
--- MODULE: Loopback Native Release Owner
--- DESCRIPTION:
--- Drives one loopback pair over a hand-driven scheduler and native events that
--- can refuse. The Down is attempted once at most, a possible Down always gets its
--- Up, and the outcome is published once, after the timer's own settlement.
--- ==============================================================================

local helpers = require("tests.helpers")
local LoopbackOwner = require("platform.input.synthetic_input_loopback_owner")

--- Builds an owner whose collaborators write down every step in order.
--- @return table world { owner, steps, tick, settle, hooks, scheduler }
local function make_world()
	local world = { steps = {}, hooks = {}, diagnostics = {}, posts = { down = 0, up = 0 } }
	local function note(name)
		world.steps[#world.steps + 1] = name
		local hook = world.hooks[name]
		if hook then return hook() end
	end
	world.scheduler = {
		every = function(interval, callback)
			world.interval, world.tick = interval, callback
			world.handle = { interval = interval }
			local committed, detail = true, nil
			if world.hooks.every then committed, detail = world.hooks.every(callback) end
			return world.handle, committed, detail
		end,
		onSettled = function(handle, callback)
			if world.hooks.onSettled then return world.hooks.onSettled(handle, callback) end
			world.settle = callback
			return true
		end,
		cancel = function(handle)
			assert(handle == world.handle, "only the acquired timer may be cancelled")
			world.steps[#world.steps + 1] = "cancel"
			if world.hooks.cancel then return world.hooks.cancel() end
			world.settle()
			return true
		end,
	}
	local function event(phase)
		return { post = function(self)
			assert(type(self) == "table", "a native event posts itself")
			world.posts[phase] = world.posts[phase] + 1
			note(phase)
		end }
	end
	world.owner = LoopbackOwner.new(world.scheduler, { event("down"), event("up") }, {
		admit = function() return note("admit") ~= false end,
		withdraw = function() note("withdraw") end,
		discard = function() note("discard") end,
		terminal = function(status, failure)
			world.steps[#world.steps + 1] = "terminal " .. status
			world.failure = failure
		end,
		diagnostic = function(format, ...)
			world.diagnostics[#world.diagnostics + 1] = string.format(format, ...)
		end,
	})
	return world
end

--- Asserts the steps since the last call, joined in order.
local function expect_steps(world, expected, promise)
	helpers.assert_eq(table.concat(world.steps, ", "), expected, promise)
	world.steps = {}
end

local HANDED_OFF = "admit, withdraw, down, up, cancel"

helpers.describe("loopback owner: a healthy pair", function()
	helpers.it("posts nothing before its first tick, then Down, Up, timer, outcome", function()
		local world = make_world()
		helpers.assert_eq(world.owner.down_attempted, false)
		helpers.assert_eq(world.owner.start(0.25), true)
		helpers.assert_eq(world.interval, 0.25, "the caller's retry interval")
		expect_steps(world, "", "a start posts nothing")
		world.hooks.withdraw = function()
			helpers.assert_eq(world.owner.down_attempted, true, "the pair leaves the queue as already attempted")
		end
		world.tick()
		expect_steps(world, HANDED_OFF .. ", terminal dispatched")
		helpers.assert_nil(world.failure)
		helpers.assert_eq(world.diagnostics, {}, "a healthy pair reports nothing")
		world.tick()
		helpers.assert_eq(world.owner.cancel(), false)
		expect_steps(world, "", "a finished owner is inert")
	end)

	helpers.it("waits for the timer's settlement before it publishes the outcome", function()
		local world = make_world()
		world.hooks.cancel = function() return true end
		world.owner.start(1)
		world.tick()
		expect_steps(world, HANDED_OFF, "the timer has not settled yet")
		helpers.assert_eq(world.diagnostics, {}, "an accepted cancellation is no failure")
		world.tick()
		expect_steps(world, "", "a retiring owner never posts again")
		world.settle()
		expect_steps(world, "terminal dispatched")
		world.settle()
		expect_steps(world, "", "a second settlement publishes nothing")
	end)

	for _, case in ipairs({
		{ "is refused", function() return false end },
		{ "gives no answer", function() return nil end },
		{ "raises", function() error("timer stop raised") end },
	}) do
		helpers.it("reports a timer whose cancellation " .. case[1] .. " and still waits for it", function()
			local world = make_world()
			world.hooks.cancel = case[2]
			world.owner.start(1)
			world.tick()
			expect_steps(world, HANDED_OFF)
			helpers.assert_eq(#world.diagnostics, 1, "the pending timer is reported")
			helpers.assert_contains(world.diagnostics[1], "timer cleanup remains pending")
			world.settle()
			expect_steps(world, "terminal dispatched", "a late settlement completes the pair")
		end)
	end
end)

helpers.describe("loopback owner: a pair that never starts", function()
	helpers.it("drops a pair whose publication is no longer current", function()
		local world = make_world()
		world.hooks.admit = function() return false end
		world.owner.start(1)
		world.tick()
		expect_steps(world, "admit, discard, cancel, terminal failed")
		helpers.assert_contains(world.failure, "current", "the outcome carries its reason")
		helpers.assert_eq(world.owner.down_attempted, false)
	end)

	helpers.it("withdraws a cancelled pair at once and retires it at the next tick", function()
		local world = make_world()
		world.owner.start(1)
		helpers.assert_eq(world.owner.cancel(), false, "the cancellation is only a request")
		expect_steps(world, "withdraw, discard")
		world.tick()
		expect_steps(world, "discard, cancel, terminal cancelled", "admission is not even asked")
		helpers.assert_nil(world.failure, "a cancellation is no failure")
		helpers.assert_eq(world.owner.cancel(), false)
		expect_steps(world, "", "a finished cancellation withdraws nothing more")
	end)

	helpers.it("finishes a pair whose timer settled while its Up was posted", function()
		local world = make_world()
		world.hooks.up = function() world.settle() end
		world.owner.start(1)
		world.tick()
		expect_steps(world, "admit, withdraw, down, up, terminal dispatched", "no settled timer is cancelled")
		helpers.assert_eq(world.diagnostics, {})
	end)

	helpers.it("posts nothing when its own admission cancels it", function()
		local world = make_world()
		world.hooks.admit = function() world.owner.cancel() end
		world.owner.start(1)
		world.tick()
		expect_steps(world, "admit, withdraw, discard")
		world.tick()
		expect_steps(world, "discard, cancel, terminal cancelled")
		helpers.assert_eq(world.posts, { down = 0, up = 0 })
	end)

	helpers.it("fails and releases a pair whose admission raises", function()
		local world = make_world()
		world.hooks.admit = function() error("admission raised") end
		world.owner.start(1)
		world.tick()
		expect_steps(world, "admit, discard, cancel, terminal failed")
		helpers.assert_contains(world.failure, "admission raised")
	end)
end)

helpers.describe("loopback owner: an uncertain native post", function()
	helpers.it("releases a Down that raised, once, and fails with its error", function()
		local world = make_world()
		world.hooks.down = function() error("down raised") end
		world.owner.start(1)
		world.tick()
		expect_steps(world, HANDED_OFF .. ", terminal failed")
		helpers.assert_contains(world.failure, "down raised")
		helpers.assert_eq(#world.diagnostics, 1, "the failed pair is reported")
		helpers.assert_contains(world.diagnostics[1], "down raised")
	end)

	helpers.it("retries a refused Up alone, reports it once and keeps its first error", function()
		local world = make_world()
		world.hooks.up = function() error("up raised " .. world.posts.up) end
		world.owner.start(1)
		for _ = 1, 3 do world.tick() end
		expect_steps(world, "admit, withdraw, down, up, up, up", "no outcome while the key may stay down")
		helpers.assert_eq(#world.diagnostics, 1, "one report, not one per retry")
		helpers.assert_contains(world.diagnostics[1], "Up cleanup remains pending")
		world.hooks.up = nil
		world.tick()
		expect_steps(world, "up, cancel, terminal failed")
		helpers.assert_contains(world.failure, "up raised 1")
	end)

	helpers.it("keeps the Down's error when its Up is refused as well", function()
		local world = make_world()
		world.hooks.down = function() error("down raised") end
		world.hooks.up = function() if world.posts.up == 1 then error("up raised") end end
		world.owner.start(1)
		world.tick()
		world.tick()
		expect_steps(world, "admit, withdraw, down, up, up, cancel, terminal failed")
		helpers.assert_contains(world.failure, "down raised")
	end)

	helpers.it("posts the Up of a cancelled pair whose Down may have landed", function()
		local world = make_world()
		world.hooks.down = function()
			helpers.assert_eq(world.owner.cancel(), false)
			world.tick()
		end
		world.owner.start(1)
		world.tick()
		expect_steps(world, HANDED_OFF .. ", terminal cancelled",
			"no second withdrawal, and a reentrant tick posts nothing")
	end)

	helpers.it("releases a pair whose withdrawal raised, without its Down", function()
		local world = make_world()
		world.hooks.withdraw = function() error("withdrawal raised") end
		world.owner.start(1)
		world.tick()
		expect_steps(world, "admit, withdraw", "the attempted pair keeps its events")
		world.tick()
		expect_steps(world, "up, cancel, terminal failed")
		helpers.assert_contains(world.failure, "withdrawal raised")
	end)
end)

helpers.describe("loopback owner: a timer that does not start", function()
	helpers.it("refuses the pair with the scheduler's reason", function()
		local world = make_world()
		world.hooks.every = function() return false, "native timer refused" end
		helpers.assert_eq(world.owner.start(1), false)
		expect_steps(world, "discard, cancel, terminal failed")
		helpers.assert_eq(world.failure, "native timer refused")
	end)

	helpers.it("gives a reason of its own when the scheduler has none", function()
		local world = make_world()
		world.hooks.every = function() return nil end
		helpers.assert_eq(world.owner.start(1), false)
		expect_steps(world, "discard, cancel, terminal failed")
		helpers.assert_contains(world.failure, "refused")
	end)

	helpers.it("publishes a refused start only once its timer settled", function()
		local world = make_world()
		world.hooks.every = function() return false end
		world.hooks.cancel = function() return false end
		helpers.assert_eq(world.owner.start(1), false)
		expect_steps(world, "discard, cancel")
		world.settle()
		expect_steps(world, "terminal failed")
	end)

	helpers.it("does not start a pair cancelled while its timer was installed", function()
		local world = make_world()
		world.hooks.every = function() world.owner.cancel(); return true end
		helpers.assert_eq(world.owner.start(1), false)
		expect_steps(world, "withdraw, discard, discard, cancel, terminal cancelled")
		helpers.assert_nil(world.failure)
	end)

	helpers.it("ignores a tick delivered before the timer was accepted", function()
		local world = make_world()
		world.hooks.every = function(callback) callback(); return true end
		helpers.assert_eq(world.owner.start(1), true)
		expect_steps(world, "", "nothing was posted during the installation")
		world.tick()
		expect_steps(world, HANDED_OFF .. ", terminal dispatched")
	end)

	for _, case in ipairs({
		{ "refuses its settlement observer", "onSettled", function() return false end, "observer" },
		{ "raises", "every", function() error("scheduler raised") end, "scheduler raised" },
	}) do
		helpers.it("stays uncertain, silent and unfinished when the scheduler " .. case[1], function()
			local world = make_world()
			world.hooks[case[2]] = case[3]
			local refusal = helpers.assert_throws(function() world.owner.start(1) end)
			helpers.assert_contains(tostring(refusal), case[4], "the caller learns the cause")
			helpers.assert_contains(world.diagnostics[1], "remains uncertain: " .. refusal,
				"the caller gets the reported cause unchanged")
			helpers.assert_eq(world.owner.admission_uncertain, true)
			expect_steps(world, "withdraw, discard")
			helpers.assert_eq(#world.diagnostics, 1, "the uncertain timer is reported")
			helpers.assert_contains(world.diagnostics[1], case[4])
			world.tick()
			expect_steps(world, "", "a tick of the unknown timer posts nothing")
		end)
	end

	helpers.it("does not take another timer's settlement for its own", function()
		local world = make_world()
		world.owner.start(1)
		local first_settlement = world.settle
		world.owner.start(1)
		world.hooks.cancel = function() return true end
		world.tick()
		world.steps = {}
		first_settlement()
		expect_steps(world, "", "the live timer has not settled")
		world.settle()
		expect_steps(world, "terminal dispatched")
	end)
end)
