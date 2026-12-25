--- tests/unit/ai/engine/runtime/serving/test_serversc_inventory_reentrancy.lua

--- ==============================================================================
--- MODULE: Model Inventory Reentrancy
--- DESCRIPTION:
--- The engine, a native operation or a log sink can call the inventory back
--- while it settles a request: nothing is published twice, and an installation
--- announced at that moment still gets its own observation.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.inventory_ports_world")

local eq = helpers.assert_eq

local function case(name, body)
	helpers.it(name, function() World.run(body) end)
end
--- Brings a request to the point where only its own end is missing.
local function answered(world)
	world.inventory.get()
	world.deferred[1]:finish()
	world.http[1].result = World.answer({ { name = "model" } })
	return world.http[1]
end
--- How many times the engine is asked while a request ends.
local function checks_of(prepare)
	local count
	World.run(function(world)
		local request = answered(world)
		if prepare then prepare(world) end
		local before = world.checks
		request:finish()
		count = world.checks - before
	end)
	helpers.assert_true(count > 0)
	return count
end

helpers.describe("model inventory: called back while a request ends", function()
	helpers.it("publishes once when the end is reported again during it", function()
		for at = 1, checks_of() do
			World.run(function(world)
				local request = answered(world)
				local target = world.checks + at
				world.on_check = function(count) if count == target then request:close() end end
				request:finish()
				eq(world.changes, 1, "at check " .. at)
				-- The first two checks precede the judgement of the answer.
				if at > 2 then eq(request.cancels, 0, "at check " .. at) end
				eq(world.logged("info", "Fetched"), 1, "at check " .. at)
				eq(world.inventory.peek(), { "model" }, "at check " .. at)
			end)
		end
	end)
	case("cancels nothing when its end is reported again while it is judged", function(world)
		local request = answered(world)
		local reported = false
		world.inventory.refresh_after_mutation()
		world.on_capture = function() reported = true; request:close() end
		request:finish()
		eq(reported, true)
		eq(request.cancels, 0)
		eq(#world.deferred, 2)
	end)
	case("asks again for an installation announced as the list is logged", function(world)
		local request = answered(world)
		local refreshed, coalesced, peeked
		world.on_log = function()
			world.on_log = nil
			coalesced = world.inventory.refresh()
			refreshed = world.inventory.refresh_after_mutation()
			peeked = world.inventory.peek()
		end
		request:finish()
		eq(coalesced, { "model" }, "the list just fetched is still the answer")
		eq(refreshed, {}, "the list of before the installation is not")
		eq(peeked, {}, "and it is forgotten at once")
		eq(world.changes, 0)
		eq(#world.deferred, 2)
		world.acquire({ { name = "installed" } })
		eq(world.inventory.peek(), { "installed" })
		eq(world.changes, 1)
	end)
	case("drops a list not yet logged when an installation is announced", function(world)
		local request = answered(world)
		-- The logical answer, the physical end, then the judged answer.
		local judged = world.checks + 3
		world.on_check = function(count)
			if count ~= judged then return end
			world.on_check = nil
			world.inventory.refresh_after_mutation()
		end
		request:finish()
		eq(world.logged("info", "Fetched"), 0)
		eq(world.changes, 0)
		eq(#world.deferred, 2)
	end)
	case("announces no list cancelled as it is logged", function(world)
		local request = answered(world)
		world.on_log = function() world.on_log = nil; world.inventory.cancel() end
		request:finish()
		eq(world.changes, 0)
		eq(world.inventory.peek(), {})
		eq(world.inventory.pending(), false)
	end)
end)

helpers.describe("model inventory: following an installation", function()
	local function installed(world) world.inventory.refresh_after_mutation() end

	case("asks with the source captured after the earlier request ended", function(world)
		local request = answered(world)
		installed(world)
		local captures = world.captures
		request:finish()
		eq(world.captures, captures + 1)
		eq(world.asked.receipt, { number = captures + 1 })
	end)
	case("notices an end nobody reported", function(world)
		local request = answered(world)
		request.closed = true
		installed(world)
		eq(#world.deferred, 2)
	end)
	case("asks nothing when the source can no longer be captured", function(world)
		local request = answered(world)
		installed(world)
		world.on_capture = function() error("fixture capture") end
		request:finish()
		eq(world.asked, { origin = World.ORIGIN }, "no receipt is made up")
		eq(#world.deferred, 1)
		eq(world.inventory.pending(), false)
	end)
	helpers.it("asks the server nothing when any single check of the source fails", function()
		for at = 1, checks_of(installed) do
			World.run(function(world)
				local request = answered(world)
				installed(world)
				world.lost_at = world.checks + at
				request:finish()
				eq(world.inventory.pending(), false, "lost at check " .. at)
				eq(world.changes, 0, "lost at check " .. at)
				eq(#world.http, 1, "lost at check " .. at)
				helpers.assert_true(request.cancels <= 1, "lost at check " .. at)
			end)
		end
	end)
	helpers.it("frees a refused operation at its next end, wherever the source was lost", function()
		for _, prepare in ipairs({ function() end, installed }) do
			-- The last checks of a published list no longer own the operation.
			for at = 1, 2 do
				World.run(function(world)
					local request = answered(world)
					prepare(world)
					request.on_cancel = function() return false end
					world.lost_at = world.checks + at
					request.closed = true
					request.listeners[1]()
					eq(world.changes, 0, "lost at check " .. at)
					eq(world.inventory.pending(), true, "lost at check " .. at)
					request:close()
					eq(world.inventory.pending(), false, "lost at check " .. at)
				end)
			end
		end
	end)
end)
