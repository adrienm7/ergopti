--- tests/unit/updater/engine/archive/test_review_artifact_records.lua

--- ==============================================================================
--- MODULE: Native Artifact Record Probe Tests
--- DESCRIPTION:
--- A canceled, unknown or disposed record asks nothing more of its owners, and
--- its physical debt is released or retained exactly as before.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

local function reserved(body, configure)
	World.run(configure, function(world)
		Steps.reserve(world)
		body(world)
	end)
end

--- Counts every settlement question asked of the deadline timer.
local function count_timer(world)
	local settled = world.timer.is_settled
	world.timer_probes = 0
	world.timer.is_settled = function()
		world.timer_probes = world.timer_probes + 1
		return settled()
	end
end

--- Reserves the pinned flow counting every lineage question.
local function reserved_pinned(world)
	world.pinned, world.lineages = true, 0
	world.factory = assert(world.Output.native_ollama_artifact(Steps.ASSET))
	world.transaction = {}
	local master = Steps.master(world)
	master.current = function()
		if world.cancel_in_master then
			world.cancel_in_master = false
			world.factory.cancel_transfer(world.brand)
		end
		return true
	end
	world.brand, world.target = world.factory.reserve_ollama(world.transaction, function()
		world.lineages = world.lineages + 1
		return true
	end, function() return world.phase end, master)
	Steps.commit(world)
end

helpers.describe("Native artifact admission of a canceled record", function()
	helpers.it("asks no phase question once the transfer is canceled", function()
		World.run(nil, function(world)
			local phases = 0
			world.factory = assert(world.Output.native_artifact(World.BASENAME))
			local brand = world.factory.reserve_transfer(Steps.META, {}, function() return true end,
				function() phases = phases + 1; return true end, World.DEADLINE)
			assert(world.factory.cancel_transfer(brand))
			local before = phases
			helpers.assert_eq(world.factory.bind_checksum(brand, World.DIGEST), false)
			helpers.assert_eq(phases - before, 0)
		end)
	end)

	helpers.it("asks no lineage question after the master probe canceled", function()
		World.run(nil, function(world)
			reserved_pinned(world)
			local before = world.lineages
			world.cancel_in_master = true
			helpers.assert_nil(world.factory.begin_ollama_install(world.brand, world.transaction,
				function() return true end, function() return true end))
			helpers.assert_eq(world.lineages - before, 0)
		end)
	end)
end)

helpers.describe("Native artifact left unknown by a failed adoption", function()
	helpers.it("probes no lease again and signals the lease once", function()
		reserved(function(world)
			local new = world.ffi.new
			world.ffi.new = function(kind, initial)
				if kind == "char[4352]" then error("no memory for the display path") end
				return new(kind, initial)
			end
			Steps.commit(world)
			helpers.assert_eq(world.timer.cancels, 2)
			count_timer(world)
			world.operation:cancel()
			helpers.assert_eq(world.timer_probes, 0)
			helpers.assert_eq(world.operation:is_settled(), false)
		end)
	end)
end)

helpers.describe("Native artifact cleanup gates", function()
	helpers.it("starts no cleanup probe when a live lease settles", function()
		reserved(function(world)
			Steps.verify(world)
			count_timer(world)
			world.timer.ack()
			helpers.assert_eq(world.timer_probes, 2)
			helpers.assert_eq(#world.delivered, 1)
		end)
	end)

	helpers.it("retires an unsettled lease with one cleanup pass", function()
		reserved(function(world)
			count_timer(world)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), false)
			helpers.assert_eq(world.timer_probes, 2)
		end)
	end)

	helpers.it("asks an unsettled reader once per cleanup", function()
		Steps.run_installing(function(world)
			local probes = 0
			world.on.feed = function()
				local child = World.owner()
				local settled = child.is_settled
				child.is_settled = function() probes = probes + 1; return settled() end
				world.child = child
				return child
			end
			Steps.feed(world)
			probes = 0
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(probes, 1)
		end)
	end)

	helpers.it("finishes an installation whose artifact was already released", function()
		Steps.run_installing(function(world)
			assert(world.factory.cancel_transfer(world.brand))
			helpers.assert_true(world.factory.artifact_settled(world.brand))
			local operation = Steps.finish(world, false)
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(#world.finished, 1)
		end)
	end)

	helpers.it("answers false to a retry that conflicts again after commit", function()
		reserved(function(world)
			Steps.commit(world)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), false)
			helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), false)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 2)
		end, function(w)
			w.on.cleanup_with_disposition = function(_, _, out) out[0] = 1; return -1 end
		end)
	end)

	helpers.it("drops the retry receipt taken under a released installation", function()
		World.run(function(w)
			w.on.cleanup_with_disposition = function(world, _, out)
				if world.calls.cleanup_with_disposition == 1 then out[0] = 1; return -1 end
				world.native_closed, out[0] = true, 0
				return 0
			end
		end, function(world)
			Steps.installing(world)
			world.finished = {}
			assert(world.factory.cancel_transfer(world.brand))
			Steps.finish(world, true)
			helpers.assert_eq(#world.finished, 1)
			helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), false)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
		end)
	end)
end)
