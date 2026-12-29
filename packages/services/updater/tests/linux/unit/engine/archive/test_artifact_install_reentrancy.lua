--- tests/unit/updater/engine/archive/test_artifact_install_reentrancy.lua

--- ==============================================================================
--- MODULE: Installation Reentrancy Tests
--- DESCRIPTION:
--- Readers and probes can call back into a running installation. No child is
--- signaled twice, no result is delivered before it exists, and an installation
--- reports its end only after the artifact's fate is settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

local installing, finish = Steps.run_installing, Steps.finish

local function feed(world, callback) return Steps.feed(world, "extract", callback) end

helpers.describe("Installation admission reentrancy", function()
	helpers.it("consults neither execution nor admission for a dead installation", function()
		World.run(nil, function(world)
			Steps.commit(Steps.reserve(world))
			local asked = 0
			local function execution() asked = asked + 1; return true end
			local token = world.factory.begin_install(world.brand, world.transaction, {}, execution, execution)
			world.factory.finish_install(token, true, function() end)
			asked = 0
			helpers.assert_eq(world.factory.install_current(token), false)
			helpers.assert_eq(asked, 0)
		end)
		World.run(nil, function(world)
			Steps.commit(Steps.reserve(world))
			world.on.dispose_unpublished = function() return -1 end
			world.factory.cancel_transfer(world.brand)
			local asked = 0
			local function admission() asked = asked + 1; return true end
			helpers.assert_nil(world.factory.begin_install(world.brand, world.transaction, {}, admission,
				admission))
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("consults no execution once finishing or canceled", function()
		for _, stop in ipairs({ function(world) finish(world, true) end,
			function(world) world.factory.cancel_transfer(world.brand) end }) do
			installing(function(world)
				feed(world)
				stop(world)
				local asked = 0
				world.execution = nil
				world.on.admit = function() asked = asked + 1; return true end
				helpers.assert_eq(world.factory.install_current(world.token), false)
				helpers.assert_eq(asked, 0)
			end)
		end
	end)

	helpers.it("keeps the budget policy it first captured", function()
		installing(function(world)
			finish(world, true)
			package.loaded["updater.engine.install_budget"].capture = function() return nil end
			helpers.assert_not_nil(world.factory.begin_install(world.brand, world.transaction, {},
				function() return true end, function() return true end))
		end)
	end)

	helpers.it("leaves the updater's reader to its installation when the artifact is canceled", function()
		installing(function(world)
			feed(world)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(world.child.cancels, 0)
		end)
	end)
end)

helpers.describe("Reader child reentrancy", function()
	helpers.it("delivers nothing before the child reported, however it settled", function()
		installing(function(world)
			feed(world)
			world.child.ack()
			helpers.assert_eq(#world.results, 0)
			world.args.feed[7]({ ok = true })
			helpers.assert_eq(world.results, { { ok = true } })
		end)
	end)

	helpers.it("delivers after the subscription, so a finishing callback cancels nothing", function()
		installing(function(world)
			world.on.feed = function(_, ...)
				local args = { ... }
				world.child = World.owner()
				world.child.settled = true
				args[7]({ ok = true })
				world.child.on_settled = function(_, listener) listener(); return true end
				return world.child
			end
			feed(world, function() finish(world, true) end)
			helpers.assert_eq(world.child.cancels, 0)
			helpers.assert_eq(world.finished, { { ok = true } })
		end)
	end)

	helpers.it("signals once a child whose installation finished while it started", function()
		installing(function(world)
			local operation
			world.on.feed = function()
				operation = finish(world, true)
				world.child = World.owner()
				return world.child
			end
			feed(world)
			helpers.assert_eq(world.child.cancels, 1)
			operation:cancel()
			helpers.assert_eq(world.child.cancels, 1)
		end)
	end)

end)

helpers.describe("Installation finish reentrancy", function()
	helpers.it("disposes nothing while a reader child is still being acquired", function()
		installing(function(world)
			local inside
			world.on.feed = function()
				finish(world, false)
				inside = { #world.finished, world.calls.cleanup_with_disposition or 0 }
				world.child = World.owner()
				return world.child
			end
			feed(world)
			helpers.assert_eq(inside, { 0, 0 })
		end)
	end)

	helpers.it("never nests the finishing checks", function()
		installing(function(world)
			feed(world)
			local operation = finish(world, true)
			local depth, deepest = 0, 0
			local settled = world.child.is_settled
			world.on.retire = function()
				depth = depth + 1
				deepest = math.max(deepest, depth)
				if depth < 3 then operation:cancel() end
				depth = depth - 1
				return true
			end
			world.args.feed[7]({ ok = true })
			world.child.ack()
			helpers.assert_eq(deepest, 1)
			helpers.assert_eq(settled(), true)
		end)
	end)

	helpers.it("reports no end while the disposal it interrupted is still running", function()
		installing(function(world)
			local inside
			world.on.dispose_unpublished = function()
				finish(world, false)
				inside = #world.finished
				return 0
			end
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(inside, 0)
		end)
	end)
end)
