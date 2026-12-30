--- tests/unit/updater/engine/archive/test_artifact_reentrancy.lua

--- ==============================================================================
--- MODULE: Native Artifact Reentrancy Tests
--- DESCRIPTION:
--- Native probes can call back into the registry. A refusal is reported only
--- once the artifact was released, and no disposal, adoption or reader check is
--- entered twice or trusted after its owner changed.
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

local function listen(world)
	world.heard = 0
	world.factory.on_artifact_settled(world.brand, function() world.heard = world.heard + 1 end)
end

helpers.describe("Refused adoption with a transaction still held", function()
	helpers.it("reports nothing while the refused artifact is not released", function()
		local refusals = {
			stage = function() return -1 end,
			commit = function() return -1 end,
			copy_display_path = function() return -1 end,
		}
		for name, answer in pairs(refusals) do
			reserved(function(world)
				Steps.commit(world)
				helpers.assert_eq(#world.delivered, 0, name)
				helpers.assert_eq(world.operation:is_settled(), false, name)
			end, function(w)
				w.on[name] = answer
				w.on.dispose_unpublished = function() return -1 end
			end)
		end
	end)

	--- The first cleanup of a refused adoption answers a retryable conflict.
	local function conflicted(body)
		reserved(function(world)
			Steps.commit(world)
			helpers.assert_eq(#world.delivered, 0)
			body(world)
		end, function(w)
			w.on.stage = function() return -1 end
			w.on.cleanup_with_disposition = function(world, _, out)
				if world.calls.cleanup_with_disposition == 1 then out[0] = 1; return -1 end
				world.native_closed, out[0] = true, 0
				return 0
			end
		end)
	end

	helpers.it("delivers the refusal when an explicit retry releases it", function()
		conflicted(function(world)
			helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), true)
			helpers.assert_eq(#world.delivered, 1)
			helpers.assert_eq(world.operation:is_settled(), true)
		end)
	end)

	helpers.it("delivers the refusal on the cancellation that follows a retirement", function()
		for _, cancel in ipairs({ function(w) w.factory.cancel_transfer(w.brand) end,
			function(w) w.operation:cancel() end, function(w) w.operation:request_cancel() end }) do
			conflicted(function(world)
				helpers.assert_eq(world.factory.retire_artifact(world.brand), true)
				cancel(world)
				helpers.assert_eq(#world.delivered, 1)
			end)
		end
	end)

	helpers.it("delivers a refusal for a lease that had already settled", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			world.lease:cancel()
			world.timer.ack()
			world.phase = false
			Steps.seal(world, World.DIGEST)
			helpers.assert_eq(#world.delivered, 1)
			helpers.assert_eq(world.operation:is_settled(), true)
		end)
	end)
end)

helpers.describe("Adoption reentrancy", function()
	helpers.it("lets the running adoption name the step a cancellation interrupted", function()
		for name, message in pairs({ commit = "verified archive commit refused",
			copy_display_path = "verified archive display unavailable" }) do
			reserved(function(world)
				Steps.commit(world)
				helpers.assert_eq(#world.delivered, 1)
				helpers.assert_eq(world.delivered[1].message, message)
			end, function(w)
				w.on[name] = function(world, _, buffer)
					world.operation:cancel()
					if buffer then buffer.text = "/tmp/a" end
					return 0
				end
			end)
		end
	end)

	helpers.it("delivers only after the sealing call returned", function()
		reserved(function(world)
			local returned, early = false, nil
			world.timer.settled = true
			world.on.hash = function(self)
				self.hash.settled = true
				self.hash_request.done(World.DIGEST)
				return self.hash
			end
			world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
				local operation = lease:seal_sha256(completion, expected, limit, callback)
				returned = true
				return operation
			end
			world.on_delivered = function() early = not returned end
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			Steps.seal(world, World.DIGEST)
			helpers.assert_eq(early, false)
		end)
	end)

end)

helpers.describe("Adoption of a withdrawn transfer", function()
	helpers.it("waits for the hash answer of a canceled adoption", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			Steps.seal(world, World.DIGEST)
			world.factory.cancel_transfer(world.brand)
			world.hash.settled = true
			for _, listener in ipairs(world.hash.listeners) do listener() end
			world.timer.ack()
			helpers.assert_eq(#world.delivered, 0)
			world.hash_request.done(World.DIGEST)
			for _, listener in ipairs(world.hash.listeners) do listener() end
			helpers.assert_eq(#world.delivered, 1)
			helpers.assert_nil(world.delivered[1].path)
		end)
	end)

	helpers.it("starts no sealing for a transfer whose phase ended", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			world.phase = false
			Steps.seal(world, World.DIGEST)
			helpers.assert_nil(world.calls.seal_owned)
		end)
	end)

	helpers.it("writes nothing of a pinned transfer once its phase ended", function()
		World.run(nil, function(world)
			Steps.reserve_pinned(world)
			assert(world.lease:bind(world.ticket, { is_settled = function() return false end,
				on_settled = function() return true end }))
			world.phase = false
			helpers.assert_eq(world.lease:write(world.ticket, "abc", function() end), false)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("binds the checksum once the withdrawn phase returns", function()
		reserved(function(world)
			world.phase = false
			helpers.assert_eq(world.factory.bind_checksum(world.brand, World.DIGEST), false)
			world.phase = true
			helpers.assert_eq(world.factory.bind_checksum(world.brand, World.DIGEST), true)
		end)
	end)
end)

helpers.describe("Disposal reentrancy", function()
	helpers.it("starts no native cleanup when the timer unsettles between the checks", function()
		reserved(function(world)
			listen(world)
			world.factory.cancel_transfer(world.brand)
			local asked = 0
			world.timer.is_settled = function()
				asked = asked + 1
				return asked < 3
			end
			world.timer.ack()
			world.factory.transfer_settled(world.brand)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
			helpers.assert_eq(world.heard, 0)
		end)
	end)

	helpers.it("starts no native cleanup when a reader unsettles between the checks", function()
		World.run(nil, function(world)
			Steps.installing(world)
			local asked = 0
			world.on.feed = function()
				world.child = World.owner()
				world.child.is_settled = function()
					asked = asked + 1
					return asked == 1
				end
				return world.child
			end
			world.factory.install_feed(world.token, "extract", "/work", function() end)
			listen(world)
			asked = 0
			world.factory.cancel_transfer(world.brand)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
			helpers.assert_eq(world.heard, 0)
		end)
	end)

	helpers.it("calls the library for no directory it never received", function()
		reserved(function(world)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
			helpers.assert_nil(world.calls.dispose_unpublished)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end, function(w) w.on.create_directory = function() return -1 end end)
	end)

	helpers.it("cancels the lease once however often the artifact is canceled", function()
		reserved(function(world)
			world.factory.cancel_transfer(world.brand)
			local signals = world.timer.cancels
			world.factory.cancel_transfer(world.brand)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(world.timer.cancels, signals)
		end)
	end)

	helpers.it("releases a disposed artifact's lineage for collection", function()
		World.run(nil, function(world)
			local weak = setmetatable({}, { __mode = "k" })
			do
				local factory = world.Output.native_artifact(World.BASENAME)
				local function lineage() return true end
				weak[lineage] = true
				local brand = factory.reserve_transfer(Steps.META, {}, lineage, lineage, 100)
				factory.cancel_transfer(brand)
				world.timer.ack()
				helpers.assert_eq(factory.artifact_settled(brand), true)
			end
			world.lease, world.expire, world.timer = nil, nil, World.owner()
			world.args, world.on = {}, {}
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(next(weak))
		end)
	end)
end)
