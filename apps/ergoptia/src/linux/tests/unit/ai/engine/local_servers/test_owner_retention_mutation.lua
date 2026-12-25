--- tests/unit/ai/engine/local_servers/test_owner_retention_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Owner Retention
--- DESCRIPTION:
--- A sweep that will never probe lets go of its caller and its credentials,
--- even while a detached loop callback or an old request still exists; an
--- unreadable native owner is kept.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local Steps = require("tests.support.ai.local_owner_steps")

local ALPHA_ONLY = { beta = { running = false } }

--- Starts a sweep and leaves its probes waiting for the loop.
local function queue(Servers, world, admit, states)
	helpers.assert_eq(Servers.rescan(admit or World.yes), true)
	world.scanned(states or ALPHA_ONLY)
end





-- =====================================
-- =====================================
-- ======= 1/ Deferred probes ==========
-- =====================================
-- =====================================

helpers.describe("local server deferred probes", function()
	helpers.it("let go of their caller once cancelled", function()
		World.run(function(Servers, world)
			local held = Steps.watch(function(admit) queue(Servers, world, admit) end)
			Servers.cancel()
			Steps.forget(world)
			helpers.assert_eq(#world.deferred, 1, "the loop still holds the callback")
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("let go of their caller once a newer sweep replaced them", function()
		World.run(function(Servers, world)
			local held = Steps.watch(function(admit) queue(Servers, world, admit) end)
			queue(Servers, world)
			Servers.cancel()
			Steps.forget(world)
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("stay revocable after the replaced callback ran", function()
		World.run(function(Servers, world)
			queue(Servers, world)
			local held = Steps.watch(function(admit) queue(Servers, world, admit) end)
			table.remove(world.deferred, 1)()
			Servers.cancel()
			Steps.forget(world)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(held(), false)
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("let go of their caller once the view changed", function()
		World.run(function(Servers, world)
			local held = Steps.watch(function(admit) queue(Servers, world, admit) end)
			local stale = world.deferred
			world.deferred = {}
			world.entries = { Steps.configured() }
			Servers.order()
			-- A later sweep without those servers serves the earlier callers
			queue(Servers, world, World.yes, Steps.STOPPED)
			world.pump()
			world.calls[#world.calls].finish(World.models("m"))
			Steps.forget(world)
			helpers.assert_eq(#stale, 1)
			helpers.assert_eq(held(), false)
		end)
	end)

end)

helpers.describe("local server finished probes", function()
	helpers.it("let go of their caller once they ran", function()
		World.run(function(Servers, world)
			local held = Steps.watch(function(admit)
				queue(Servers, world, admit)
				world.pump()
				world.calls[1].finish(World.models("m"))
			end)
			-- The next rescan retires the settled scan
			helpers.assert_eq(Servers.rescan(World.yes), true)
			Steps.forget(world)
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("let go of their caller when the loop refuses them", function()
		World.run(function(Servers, world)
			local kept = {}
			world.defer = function(fn) kept[#kept + 1] = fn; return false end
			local held = Steps.watch(function(admit) queue(Servers, world, admit) end)
			helpers.assert_eq(Servers.result("alpha").status, "down")
			helpers.assert_eq(Servers.rescan(World.yes), true)
			Steps.forget(world)
			helpers.assert_eq(#kept, 1)
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("survive the refusal of the probe they replaced during the hand-over", function()
		World.run(function(Servers, world)
			local handed = false
			world.defer = function(fn)
				if handed then world.deferred[#world.deferred + 1] = fn; return true end
				handed = true
				queue(Servers, world)
				return false
			end
			queue(Servers, world)
			world.pump()
			helpers.assert_eq(#world.calls, 1, "the newer sweep still probes")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Successors ===============
-- =====================================
-- =====================================

--- One probe in flight and a successor waiting behind it.
--- @return function held
local function waiting_successor(Servers, world)
	queue(Servers, world)
	world.pump()
	return Steps.watch(function(admit)
		queue(Servers, world, admit)
		world.pump()
		helpers.assert_eq(#world.calls, 1, "the successor waits behind the first request")
	end)
end

helpers.describe("local server waiting successors", function()
	helpers.it("are dropped by a cancellation", function()
		World.run(function(Servers, world)
			local held = waiting_successor(Servers, world)
			helpers.assert_eq(Servers.cancel(), false)
			Steps.forget(world)
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("are dropped by a view change", function()
		World.run(function(Servers, world)
			local held = waiting_successor(Servers, world)
			world.entries = { Steps.configured() }
			Servers.order()
			queue(Servers, world, World.yes, Steps.STOPPED)
			world.pump()
			world.calls[#world.calls].finish(World.models("m"))
			world.calls[#world.calls] = nil
			world.scans = {}
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("are not kept by the request they followed", function()
		World.run(function(Servers, world)
			local held = waiting_successor(Servers, world)
			local first = world.calls[1]
			first.finish(World.models("m"))
			helpers.assert_eq(#world.calls, 2)
			world.calls[2].finish(World.models("m"))
			world.calls[2] = nil
			Servers.cancel()
			world.scans = {}
			helpers.assert_type(first.callback, "function")
			helpers.assert_eq(held(), false)
		end)
	end)

	helpers.it("keep an unreadable native owner alive", function()
		World.run(function(Servers, world)
			local weak = setmetatable({}, { __mode = "v" })
			world.during_get = function()
				local partial = { started = true }
				weak[1] = partial
				return partial
			end
			queue(Servers, world)
			world.pump()
			world.calls = {}
			Steps.collect()
			helpers.assert_type(weak[1], "table", "a handle that may be open is never collected")
			helpers.assert_eq(Servers.cancel(), false)
		end)
	end)
end)
