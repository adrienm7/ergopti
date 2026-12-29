--- tests/unit/updater/engine/archive/test_artifact_sealed_adoption.lua

--- ==============================================================================
--- MODULE: Sealed Descriptor Adoption Tests
--- DESCRIPTION:
--- The private adoption of a verified descriptor. It stages only while the
--- lease, the producer, the hash owner and the captured bounds all still hold,
--- and a lease lost while staging is never committed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

--- Lets a test act inside the settlement questions the adoption asks.
local function hooked(world)
	world.hash.is_settled = function()
		if world.on_hash_probe then
			local answer = world.on_hash_probe()
			if answer ~= nil then return answer end
		end
		return world.hash.settled
	end
end

--- Runs a full adoption, arming `during` when the digest is about to be used.
local function adopting(during, configure)
	World.run(configure, function(world)
		Steps.reserve(world)
		hooked(world)
		world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
			return lease:seal_sha256(completion, expected, limit, function(digest, receipt, token)
				during(world)
				callback(digest, receipt, token)
			end)
		end
		Steps.commit(world)
	end)
end

--- Seals the lease directly and returns the private verification token.
local function sealed(body)
	World.run(nil, function(world)
		Steps.reserve(world)
		hooked(world)
		Steps.stream(world)
		local token
		assert(world.lease:seal_sha256(world.ticket, World.DIGEST, World.HASH_DEADLINE,
			function(_, _, value) token = value end))
		Steps.hashed(world, World.DIGEST)
		body(world, assert(token))
	end)
end

local function never_staged(world)
	helpers.assert_nil(world.calls.stage)
	helpers.assert_nil(world.calls.commit)
	helpers.assert_eq(#world.delivered, 1)
	helpers.assert_nil(world.delivered[1].path)
	helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
end

helpers.describe("Sealed descriptor adoption", function()
	helpers.it("stages nothing once the lease is lost during its own checks", function()
		adopting(function(world)
			world.on_hash_probe = function()
				world.on_hash_probe = nil
				world.lease:cancel()
				helpers.assert_nil(world.calls.close, "the descriptor is held across the checks")
			end
		end)
		for _, spoil in ipairs({
			function(world) world.on_hash_probe = function() world.lease:cancel() end end,
			function(world) world.producer.settled = false end,
			function(world) world.on_hash_probe = function() return false end end,
		}) do
			adopting(function(world)
				spoil(world)
				world.after = true
			end)
		end
	end)

	helpers.it("releases the artifact whose descriptor checks failed", function()
		for _, spoil in ipairs({
			function(world) world.on_hash_probe = function() world.lease:cancel() end end,
			function(world) world.producer.settled = false end,
			function(world) world.on_hash_probe = function() return false end end,
		}) do
			World.run(nil, function(world)
				Steps.reserve(world)
				hooked(world)
				world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
					return lease:seal_sha256(completion, expected, limit, function(digest, receipt, token)
						spoil(world)
						callback(digest, receipt, token)
						world.on_hash_probe = nil
						world.hash.settled, world.producer.settled = true, true
					end)
				end
				Steps.commit(world)
				never_staged(world)
			end)
		end
	end)

	helpers.it("refuses and retires a direct adoption whose hash owner is not settled", function()
		sealed(function(world, token)
			world.on_hash_probe = function()
				world.on_hash_probe = nil
				return false
			end
			helpers.assert_eq(world.lease:adopt_verified(token), false)
			helpers.assert_true(world.timer.cancels > 0)
			helpers.assert_eq(world.calls.close, 1)
			helpers.assert_nil(world.calls.stage)
		end)
	end)

	helpers.it("stages nothing without the adoption the registry started", function()
		sealed(function(world, token)
			helpers.assert_eq(world.lease:adopt_verified(token), false)
			helpers.assert_nil(world.calls.stage)
		end)
	end)
end)

helpers.describe("Private adoption identity", function()
	helpers.it("refuses a second adoption entered from inside the first", function()
		sealed(function(world, token)
			local nested
			world.on_hash_probe = function()
				world.on_hash_probe = nil
				nested = world.lease:adopt_verified(token)
			end
			world.lease:adopt_verified(token)
			helpers.assert_eq(nested, false)
		end)
	end)

	helpers.it("stages once when the adoption is asked again during its checks", function()
		World.run(nil, function(world)
			Steps.reserve(world)
			hooked(world)
			local nested
			world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
				return lease:seal_sha256(completion, expected, limit, function(digest, receipt, token)
					world.on_hash_probe = function()
						world.on_hash_probe = nil
						nested = lease:adopt_verified(token)
					end
					callback(digest, receipt, token)
				end)
			end
			Steps.commit(world)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(world.calls.stage, 1)
			helpers.assert_eq(world.delivered, { { path = World.DISPLAY } })
		end)
	end)

	helpers.it("refuses a foreign receiver or token without retiring the lease", function()
		sealed(function(world, token)
			helpers.assert_eq(world.lease.adopt_verified({}, token), false)
			helpers.assert_eq(world.lease:adopt_verified({}), false)
			helpers.assert_eq(world.timer.cancels, 0)
			helpers.assert_eq(world.lease:verified(token), true)
		end)
	end)
end)

helpers.describe("Staging admission", function()
	helpers.it("stages nothing under another hash bound", function()
		World.run(nil, function(world)
			Steps.reserve(world)
			world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
				return lease:seal_sha256(completion, expected, limit - 1, callback)
			end
			Steps.commit(world)
			never_staged(world)
		end)
	end)

	helpers.it("stages nothing when the phase ends during the descriptor checks", function()
		adopting(function(world)
			world.on_hash_probe = function() world.phase = false end
		end)
		World.run(nil, function(world)
			Steps.reserve(world)
			hooked(world)
			world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
				return lease:seal_sha256(completion, expected, limit, function(digest, receipt, token)
					world.on_hash_probe = function() world.phase = false end
					callback(digest, receipt, token)
				end)
			end
			Steps.commit(world)
			never_staged(world)
		end)
	end)

	helpers.it("never commits an archive whose phase or lease ended while staging", function()
		for _, lose in ipairs({ function(world) world.phase = false end,
			function(world) world.lease:cancel() end }) do
			World.run(nil, function(world)
				Steps.reserve(world)
				world.on.stage = function() lose(world); return 0 end
				Steps.commit(world)
				helpers.assert_nil(world.calls.commit)
				helpers.assert_nil(world.delivered[1].path)
			end)
		end
	end)
end)
