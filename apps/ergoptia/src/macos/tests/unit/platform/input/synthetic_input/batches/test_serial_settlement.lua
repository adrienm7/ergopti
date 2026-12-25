--- tests/unit/platform/input/synthetic_input/batches/test_serial_settlement.lua

--- ==============================================================================
--- MODULE: Synthetic Serial Owner Settlement
--- DESCRIPTION:
--- Follows target-posted output, one native event at a time: which process may still
--- receive it, how often a refused post is retried, and how the queue goes on when a
--- batch ends well, badly or while its own observers break.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

local TERMINAL_PID = 4242


--- Reserves one Return key for an application and opens the reservation.
--- @param world table Batches world.
--- @param app table|nil Target application.
--- @return table outcome { statuses, owner }
local function type_return(world, app)
	local input = world.input
	local predecessor = world.open("replacement")
	local owner = input.prepare_reserved_successor(predecessor.tx, function()
		return input.emit_key_stroke({}, "return", 0)
	end, app)
	local outcome = { owner = owner, statuses = {} }
	input.on_reserved_complete(owner, function(_, status) outcome.statuses[#outcome.statuses + 1] = status end)
	input.authorize_reserved_successor(owner)
	input.commit_reserved_successor(owner)
	input.seal(predecessor.tx)
	input.activate_reserved_successor(owner)
	return outcome
end


--- Builds an application double.
--- @param pid any Value its pid method returns, or a function.
--- @param running any Value its isRunning method returns, a function, or nil for none.
--- @return table app
local function application(pid, running)
	local function answer(value) return type(value) == "function" and value or function() return value end end
	return { pid = pid ~= nil and answer(pid) or nil, isRunning = running ~= nil and answer(running) or nil }
end


--- Raises like a native accessor on a dead application.
local function dead() error("application is gone", 0) end


local TARGETS = {
	{ name = "no target", posts = true },
	{ name = "the same process", app = application(TERMINAL_PID), current = application(TERMINAL_PID), posts = true },
	{ name = "a process that ended", app = application(TERMINAL_PID, true), posts = false },
	{ name = "a process number used again", app = application(TERMINAL_PID, true), current = application(77), posts = false },
	{ name = "a replacement without a number", app = application(TERMINAL_PID, true), current = application(nil, true),
		posts = false },
	{ name = "a replacement whose number is unreadable", app = application(TERMINAL_PID), current = application(dead),
		posts = false },
	{ name = "a whole number read as a float", app = application(TERMINAL_PID + 0.0), current = application(TERMINAL_PID),
		posts = true },
	{ name = "no number, running", app = application(nil, true), posts = true },
	{ name = "no number, ended", app = application(nil, false), posts = false },
	{ name = "no number, unreadable state", app = application(nil, dead), posts = false },
	{ name = "no number, unclear state", app = application(nil, 1), posts = false },
	{ name = "no number and no state", app = application(nil, nil), posts = true },
	{ name = "a textual number, running", app = application("4242", true), posts = true },
	{ name = "an unreadable number, ended", app = application(dead, false), posts = false },
}


helpers.describe("synthetic input batches: which process receives the keys", function()
	helpers.it("posts only to the process the output was built for", function()
		for _, case in ipairs(TARGETS) do
			Batches.run(function(world)
				world.fixture.live_applications = { [TERMINAL_PID] = case.current }
				local outcome = type_return(world, case.app)
				world.settle()
				helpers.assert_eq(outcome.statuses[1], case.posts and "complete" or "failed", case.name .. " decides the end")
				helpers.assert_eq(world.fixture.key_posts, case.posts and 2 or 0, case.name .. " decides the posts")
				if case.posts then
					helpers.assert_true(world.fixture.key_attempts[1].posted_app == case.app, "the key goes to its target")
				else
					world.assert_one_line("error", "no longer live", case.name .. " is reported")
					helpers.assert_eq(world.input.stats().records, 0, case.name .. " leaves no mark")
				end
				world.assert_idle(case.name .. " leaves nothing behind")
			end)
		end
	end)

	helpers.it("falls back to the application's own state without a process lookup", function()
		for _, running in ipairs({ true, false }) do
			Batches.run(function(world)
				local outcome = type_return(world, application(TERMINAL_PID, running))
				world.settle()
				helpers.assert_eq(outcome.statuses[1], running and "complete" or "failed", "its own state decides")
			end, nil, function(fixture) fixture.hs_overrides.application.get = nil end)
		end
	end)

	helpers.it("treats a process lookup that raises as a lost target", function()
		Batches.run(function(world)
			local outcome = type_return(world, application(TERMINAL_PID, true))
			world.settle()
			helpers.assert_eq(outcome.statuses[1], "failed", "an unprovable target must receive nothing")
		end, nil, function(fixture) fixture.hs_overrides.application.get = dead end)
	end)
end)


helpers.describe("synthetic input batches: a post Quartz refuses", function()
	helpers.it("retries the exact key, reports the first refusal and completes", function()
		Batches.run(function(world)
			local outcome = type_return(world)
			world.settle()
			helpers.assert_eq(outcome.statuses[1], "complete", "a refusal that passes must not lose the key")
			local phases = {}
			for _, event in ipairs(world.fixture.key_attempts) do phases[#phases + 1] = event.isDown and "down" or "up" end
			helpers.assert_eq(table.concat(phases, " "), "down up up", "only the refused release may be tried again")
			world.assert_one_line("warn", "refused at ordinal 2", "the refused key is named")
			world.assert_one_line("warn", "key post exploded", "the native cause is named")
			helpers.assert_eq(#world.logged("error"), 0, "a refusal that passes is no failure")
		end, { key_post_throw_at = 2 })
	end)

	helpers.it("gives up after its budget, drops the rest and serves the next batch", function()
		Batches.run(function(world)
			local outcome = type_return(world)
			local successor = world.queue("n")
			world.settle()
			helpers.assert_eq(#world.fixture.key_attempts, world.input.SERIAL_POST_MAX_ATTEMPTS, "the budget bounds the attempts")
			helpers.assert_eq(table.concat(outcome.statuses, ","), "failed", "the refused output ends once, failed")
			helpers.assert_eq(#world.logged("warn"), 1, "a repeated refusal is reported once while it is retried")
			world.assert_one_line("error", "after " .. world.input.SERIAL_POST_MAX_ATTEMPTS .. " attempts: ", "giving up says how often")
			world.assert_one_line("error", "key post exploded", "giving up names the native cause")
			helpers.assert_contains(outcome.owner.tx.failure, "key post exploded", "the transaction keeps the cause")
			helpers.assert_eq(successor.completions[1], "complete", "the next batch must be delivered")
			helpers.assert_eq(world.input.stats().records, 2, "only the delivered batch keeps its marks")
			world.assert_idle("a refused batch leaves nothing behind")
		end, { key_post_always_throws = true })
	end)

	helpers.it("keeps the marks of the keys that did leave", function()
		Batches.run(function(world)
			local outcome = type_return(world)
			local attempts = 0
			local posted = {}
			for _, event in ipairs(outcome.owner.events) do
				posted[#posted + 1] = event
				if #posted == 2 then
					event.post = function() attempts = attempts + 1; error("release refused", 0) end
				end
			end
			world.settle()
			helpers.assert_eq(attempts, world.input.SERIAL_POST_MAX_ATTEMPTS, "the refused release keeps its whole budget")
			helpers.assert_eq(world.provenance_of(posted[1]).enriched, true, "the posted press stays recognizable")
			helpers.assert_eq(world.provenance_of(posted[2]).enriched, false, "the unposted release is forgotten")
			helpers.assert_eq(outcome.statuses[1], "failed", "half a key is a failure")
		end)
	end)
end)


helpers.describe("synthetic input batches: the end of a target-posted batch", function()
	helpers.it("tells its observers on the owner's turn, then starts the next batch", function()
		Batches.run(function(world)
			local outcome = type_return(world)
			local successor = world.queue("n")
			local turns = 0
			while #outcome.statuses == 0 and turns < 20 do
				world.fixture.fire_next_timer()
				turns = turns + 1
				if #outcome.statuses == 0 then
					helpers.assert_eq(world.fixture.trigger_posts, 0, "the next batch must wait for the end of this one")
				end
			end
			helpers.assert_eq(outcome.statuses[1], "complete", "the batch must complete")
			helpers.assert_eq(world.fixture.trigger_posts, 1, "the next batch starts in the same turn")
			helpers.assert_nil(outcome.owner.timer, "the finished owner must stop its timer")
			world.settle()
			helpers.assert_eq(successor.completions[1], "complete", "the next batch must be delivered")
			world.assert_idle("a finished queue leaves nothing behind")
		end)
	end)

	helpers.it("goes on when an observer breaks in a way that cannot be described", function()
		Batches.run(function(world)
			local outcome = type_return(world)
			world.input.on_dispatched(outcome.owner.tx, function() error(Batches.poison(1)) end)
			local successor = world.queue("n")
			world.settle()
			world.assert_one_line("error", "settlement failed - undescribable failure", "the broken end is reported")
			helpers.assert_eq(successor.completions[1], "complete", "the next batch must still be delivered")
			helpers.assert_eq(world.input.stats().pending, 0, "nothing may keep waiting")
			local later = world.queue("l")
			world.settle()
			helpers.assert_eq(#later.completions, 1, "later observers must still be told")
		end)
	end)
end)
