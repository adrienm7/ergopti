--- tests/unit/updater/engine/archive/test_artifact_feed.lua

--- ==============================================================================
--- MODULE: Native Artifact Feed and Finish Tests
--- DESCRIPTION:
--- One reader child at a time consumes the committed archive. An installation
--- finishes, and the artifact is kept or disposed, only after every child
--- physically settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

local function installing(body, pinned)
	World.run(nil, function(world)
		if pinned then Steps.installing_pinned(world) else Steps.installing(world) end
		world.results, world.finished = {}, {}
		world.done = function(result) world.results[#world.results + 1] = result end
		body(world)
	end)
end

local function feed(world, mode, callback)
	return world.factory.install_feed(world.token, mode or "extract", "/work", callback or world.done)
end

--- The child reports `result`, then settles physically.
local function child_done(world, result)
	world.args.feed[7](result)
	world.child.ack()
end

local function finish(world, keep)
	return world.factory.finish_install(world.token, keep, function(result)
		world.finished[#world.finished + 1] = result
	end)
end

helpers.describe("Artifact reader children", function()
	helpers.it("hands the feeder the sealed length, deadline and a live admission", function()
		installing(function(world)
			local operation = feed(world, "list")
			helpers.assert_true(rawequal(operation, world.child))
			local args = world.args.feed
			helpers.assert_eq({ args[2], args[3], args[4], args[6] }, { "list", "/work", 3, 900 })
			helpers.assert_eq(args[1].sealed_length, 3)
			helpers.assert_eq(args[5](), true)
			world.execution = false
			helpers.assert_eq(args[5](), false)
		end)
	end)

	helpers.it("delivers one copied result only after the child settled", function()
		installing(function(world)
			feed(world)
			local receipt = { stage = "tar", code = 2, fatal = false, nested = {}, [1] = "positional" }
			world.args.feed[7]({ ok = true, stdout = "a\n", exit_code = 0, receipt = receipt, private = 1 })
			helpers.assert_eq(#world.results, 0)
			world.args.feed[7]({ ok = false })
			helpers.assert_nil(feed(world), "one child at a time")
			world.child.ack()
			helpers.assert_eq(world.results, { { ok = true, stdout = "a\n",
				receipt = { stage = "tar", code = 2, fatal = false } } })
			helpers.assert_true(world.results[1].receipt ~= receipt)
			world.child.ack()
			helpers.assert_eq(#world.results, 1)
			helpers.assert_not_nil(feed(world))
		end)
	end)

	helpers.it("copies only true success and textual output", function()
		for _, case in ipairs({ { { ok = "true", stdout = 5, receipt = "text" }, { ok = false } },
			{ "done", { ok = false } }, { nil, { ok = false } } }) do
			installing(function(world)
				feed(world)
				child_done(world, case[1])
				helpers.assert_eq(world.results[1], case[2])
			end)
		end
	end)

	helpers.it("copies an integer exit code for the pinned extraction only", function()
		installing(function(world)
			helpers.assert_nil(feed(world, "list"))
			helpers.assert_not_nil(feed(world, "extract"))
			child_done(world, { ok = false, exit_code = 2 })
			helpers.assert_eq(world.results[1], { ok = false, exit_code = 2 })
			feed(world)
			child_done(world, { ok = false, exit_code = 1.5 })
			helpers.assert_eq(world.results[2], { ok = false })
			feed(world)
			child_done(world, { ok = false, exit_code = "2" })
			helpers.assert_eq(world.results[3], { ok = false })
		end, true)
	end)

	helpers.it("starts no child for a bad token, callback or lapsed installation", function()
		installing(function(world)
			helpers.assert_nil(world.factory.install_feed({}, "extract", "/work", world.done))
			helpers.assert_nil(world.factory.install_feed(world.token, "extract", "/work", true))
			world.execution = false
			helpers.assert_nil(feed(world))
			helpers.assert_nil(world.calls.feed)
		end)
	end)

end)

helpers.describe("Artifact reader child acquisition", function()
	helpers.it("reports an unstarted child as failed once, and takes another", function()
		installing(function(world)
			world.on.feed = function() return nil end
			local operation = feed(world)
			helpers.assert_eq(world.results, { { ok = false } })
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(operation:cancel(), true)
			local heard = 0
			helpers.assert_eq(operation:on_settled(function() heard = heard + 1 end), true)
			helpers.assert_eq(heard, 1)
			world.on.feed = nil
			helpers.assert_not_nil(feed(world))
		end)
	end)

	helpers.it("delivers a result given before the feeder returned its child", function()
		installing(function(world)
			world.on.feed = function(_, ...)
				local args = { ... }
				world.child = World.owner()
				world.child.settled = true
				args[7]({ ok = true })
				helpers.assert_eq(#world.results, 0)
				return world.child
			end
			feed(world)
			helpers.assert_eq(world.results, { { ok = true } })
		end)
	end)

	--- A child whose physical settlement cannot be known: nothing may finish.
	local function unknown(start)
		installing(function(world)
			world.on.feed = function()
				world.child = World.owner()
				return start(world.child)
			end
			local operation = feed(world)
			local ending = finish(world, false)
			if world.child and operation then
				world.child.settled = true
				world.args.feed[7]({ ok = true })
				world.child.ack()
			end
			ending:cancel()
			helpers.assert_eq(ending:is_settled(), false)
			helpers.assert_eq(#world.results, 0)
			helpers.assert_eq(#world.finished, 0)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
		end)
	end

	helpers.it("never finishes over a child it cannot observe", function()
		unknown(function() error("spawned, then threw") end)
		unknown(function() return "child" end)
		for _, name in ipairs({ "is_settled", "cancel", "on_settled" }) do
			unknown(function(child) child[name] = nil; return child end)
		end
		unknown(function(child) child.on_settled = function() return "yes" end; return child end)
		unknown(function(child) child.on_settled = function() error("no listener") end; return child end)
	end)

	helpers.it("cancels at once a child it cannot subscribe to", function()
		installing(function(world)
			world.on.feed = function()
				world.child = World.owner()
				world.child.on_settled = function() return false end
				return world.child
			end
			feed(world)
			helpers.assert_eq(world.child.cancels, 1)
		end)
	end)

end)

helpers.describe("Artifact reader child cancellation", function()
	helpers.it("cancels a child whose artifact was canceled while it started", function()
		for _, pinned in ipairs({ false, true }) do
			installing(function(world)
				world.on.feed = function()
					world.factory.cancel_transfer(world.brand)
					world.child = World.owner()
					return world.child
				end
				feed(world)
				helpers.assert_eq(world.child.cancels, 1)
			end, pinned)
		end
	end)

	helpers.it("cancels pinned children with the artifact, once", function()
		installing(function(world)
			feed(world)
			world.factory.cancel_transfer(world.brand)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(world.child.cancels, 1)
			helpers.assert_eq(world.calls.cleanup_with_disposition, nil)
			child_done(world, { ok = false })
		end, true)
	end)

	helpers.it("disposes a canceled artifact only after its child settled", function()
		installing(function(world)
			feed(world)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
			world.child.settled = true
			helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end)
	end)
end)

helpers.describe("Installation finish", function()
	helpers.it("keeps the artifact, retires the budget and tells listeners once", function()
		installing(function(world)
			local operation = finish(world, true)
			helpers.assert_eq(world.finished, { { ok = true } })
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(world.args.retire, { world.budget })
			helpers.assert_nil(world.calls.cleanup_with_disposition)
			helpers.assert_eq(world.factory.install_current(world.token), false)
			local heard = 0
			helpers.assert_eq(operation:on_settled(function() heard = heard + 1 end), true)
			helpers.assert_eq(operation:on_settled(5), false)
			helpers.assert_eq(heard, 1)
			operation:cancel()
			helpers.assert_nil(finish(world, true))
			helpers.assert_eq(#world.finished, 1)
			helpers.assert_eq(world.calls.retire, 1)
			helpers.assert_not_nil(world.factory.begin_install(world.brand, world.transaction, {},
				function() return true end, function() return true end))
		end)
	end)

	helpers.it("disposes a discarded artifact before it reports", function()
		installing(function(world)
			local operation = finish(world, false)
			helpers.assert_eq(world.finished, { { ok = true } })
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end)
	end)

	helpers.it("waits for the running child, refusing new ones", function()
		installing(function(world)
			feed(world)
			local operation = finish(world, true)
			local heard = 0
			operation:on_settled(function() heard = heard + 1 end)
			helpers.assert_eq(operation:is_settled(), false)
			helpers.assert_eq(world.factory.install_current(world.token), false)
			helpers.assert_nil(feed(world))
			helpers.assert_nil(finish(world, true))
			helpers.assert_eq(world.child.cancels, 0)
			child_done(world, { ok = true })
			helpers.assert_eq(world.results, { { ok = true } })
			helpers.assert_eq(world.finished, { { ok = true } })
			helpers.assert_eq(heard, 1)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
		end)
	end)

	helpers.it("turns a cancel into disposal, signaling the child once", function()
		installing(function(world)
			feed(world)
			local operation = finish(world, true)
			helpers.assert_eq(operation:cancel(), true)
			helpers.assert_eq(operation:cancel(), true)
			helpers.assert_eq(world.child.cancels, 1)
			child_done(world, { ok = false })
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end)
	end)

end)

helpers.describe("Installation finish refusals", function()
	helpers.it("refuses an unknown token, choice or callback", function()
		installing(function(world)
			local end_install = world.factory.finish_install
			helpers.assert_nil(end_install({}, true, function() end))
			helpers.assert_nil(end_install(world.token, "true", function() end))
			helpers.assert_nil(end_install(world.token, nil, function() end))
			helpers.assert_nil(end_install(world.token, true, true))
			helpers.assert_eq(world.factory.install_current(world.token), true)
		end)
	end)

	helpers.it("stays open until the budget is retired", function()
		for _, retire in ipairs({ function() return false end, function() error("kept") end }) do
			installing(function(world)
				world.on.retire = retire
				local operation = finish(world, true)
				helpers.assert_eq(operation:is_settled(), false)
				helpers.assert_eq(#world.finished, 0)
				world.on.retire = nil
				operation:cancel()
				helpers.assert_eq(operation:is_settled(), true)
			end)
		end
	end)

	helpers.it("finishes a pinned installation without any install budget", function()
		installing(function(world)
			finish(world, true)
			helpers.assert_eq(world.finished, { { ok = true } })
			helpers.assert_nil(world.calls.retire)
		end, true)
	end)

	helpers.it("stays open while the discarded artifact cannot be disposed", function()
		installing(function(world)
			world.on.dispose_unpublished = function() return -1 end
			local operation = finish(world, false)
			helpers.assert_eq(operation:is_settled(), false)
			helpers.assert_eq(#world.finished, 0)
		end)
	end)
end)
