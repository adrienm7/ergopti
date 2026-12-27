--- tests/unit/updater/engine/archive/test_output_verification.lua

--- ==============================================================================
--- MODULE: Archive Output Seal and Verification Tests
--- DESCRIPTION:
--- A file is verified only when the hash of the sealed descriptor matches the
--- captured checksum while the owner is live and inside both deadlines. An
--- unknown or running hash read keeps the descriptor open.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.output_world")

local DIGEST = World.DIGEST

local function filled(chunk, configure)
	local world = World.new(configure, true)
	world:fill(chunk or "abc")
	return world
end

local function sealed(configure)
	local world = filled(nil, configure)
	world.operation = world:seal()
	return world
end

--- Asserts that no byte of this seal can ever be called verified.
local function unverified(world, reason)
	helpers.assert_eq(#world.delivered, 1)
	helpers.assert_nil(world.delivered[1].digest)
	helpers.assert_nil(world.delivered[1].token)
	helpers.assert_eq(world.delivered[1].reason, reason)
end

helpers.describe("Archive output seal preconditions", function()
	helpers.it("starts no hash for any invalid argument and stays sealable", function()
		local world = World.new()
		local function noop() end
		helpers.assert_nil(world.lease:seal_sha256({}, DIGEST, 80, noop))
		world:fill("abc")
		local ticket = world.ticket
		local refused = {
			{ {}, DIGEST, 80, noop }, { ticket, nil, 80, noop }, { ticket, DIGEST:sub(2), 80, noop },
			{ ticket, DIGEST .. "0", 80, noop }, { ticket, DIGEST:sub(2) .. "G", 80, noop },
			{ ticket, DIGEST:upper(), 80, noop }, { ticket, DIGEST, nil, noop },
			{ ticket, DIGEST, 0 / 0, noop }, { ticket, DIGEST, -math.huge, noop },
			{ ticket, DIGEST, 101, noop }, { ticket, DIGEST, 80, nil }, { ticket, DIGEST, 80, true },
		}
		for index, call in ipairs(refused) do
			helpers.assert_nil(world.lease:seal_sha256(call[1], call[2], call[3], call[4]), "case " .. index)
		end
		helpers.assert_eq(#world.hashes, 0)
		helpers.assert_eq(world.timer_cancels, 0)
		helpers.assert_not_nil(world.lease:seal_sha256(ticket, DIGEST, 100, noop))
		helpers.assert_eq(world.hashes[1].deadline, 100)
	end)

	helpers.it("waits for the write and the stream end without retiring the lease", function()
		local world = World.new()
		world:begin()
		assert(world:write("abc"))
		helpers.assert_nil(world:seal())
		world:finish_stream()
		helpers.assert_nil(world:seal())
		helpers.assert_eq(world.timer_cancels, 0)
		world:ack(1, nil, 3)
		helpers.assert_not_nil(world:seal())

		local open = World.new()
		open:begin()
		assert(open:write("abc"))
		open:ack(1, nil, 3)
		helpers.assert_nil(open:seal())
		helpers.assert_eq(open.timer_cancels, 0)
		helpers.assert_eq(#open.hashes, 0)
	end)

	helpers.it("cannot be sealed from inside a successor's admission", function()
		local world = filled()
		local inner = "not asked"
		local ticket = world.lease:begin_continuation(world.ticket, world.producer, "resume", function()
			inner = world:seal()
			return true
		end)
		helpers.assert_nil(inner)
		helpers.assert_not_nil(ticket)
		helpers.assert_eq(#world.hashes, 0)
	end)

end)

helpers.describe("Archive output seal admission", function()
	helpers.it("needs a hash port", function()
		local world = World.new()
		world:fill("abc")
		world.ports.hash = nil
		helpers.assert_nil(world:seal())
		helpers.assert_eq(world.timer_cancels, 0)
	end)

	helpers.it("seals a one byte file and refuses an empty one", function()
		local world = filled("a")
		helpers.assert_not_nil(world:seal())
		helpers.assert_eq(world.hashes[1].length, 1)
		helpers.assert_eq(world.hashes[1].fd, 7)
		local empty = World.new()
		empty:begin()
		empty:finish_stream()
		helpers.assert_nil(empty:seal())
		helpers.assert_eq(#empty.hashes, 0)
	end)

	helpers.it("retires instead of hashing when the owner is gone or the hash deadline passed", function()
		for _, spoil in ipairs({ function(w) w.current = false end, function(w) w.now = 80 end,
			function(w) w.on_clock = function() return "79" end end }) do
			local world = filled()
			spoil(world)
			helpers.assert_nil(world:seal())
			helpers.assert_eq(#world.hashes, 0)
			helpers.assert_eq(world.closes, 1)
			world.timer:ack()
			helpers.assert_eq(world.observed:is_settled(), true)
		end
	end)

	helpers.it("keeps the file while the first owner probe runs", function()
		local world = filled()
		local inside
		world.on_current = function(w)
			w.on_current = nil
			w.lease:cancel()
			inside = w.closes
		end
		helpers.assert_nil(world:seal())
		helpers.assert_eq(inside, 0)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("seals only once", function()
		local world = sealed()
		helpers.assert_nil(world:seal())
		helpers.assert_eq(#world.hashes, 1)
		helpers.assert_eq(world.hashes[1].operation.cancels, 0)
	end)
end)

helpers.describe("Archive output hash ownership", function()
	local function unknown(hash)
		local world = sealed(function(w) w.hash = hash end)
		helpers.assert_eq(world.operation.is_settled(), false)
		helpers.assert_eq(world.operation.cancel(), false)
		helpers.assert_true(world.timer_cancels > 0)
		world.lease:cancel()
		helpers.assert_eq(world.closes, 0)
		helpers.assert_eq(world.observed:is_settled(), false)
		return world
	end

	helpers.it("never closes the file under an incomplete hash owner", function()
		for _, missing in ipairs({ "is_settled", "cancel", "on_settled" }) do
			local raw
			local world = unknown(function(_, request)
				raw = request.operation
				raw.settled, raw[missing] = true, nil
				return raw
			end)
			helpers.assert_true(world.operation ~= raw, missing)
		end
	end)

	helpers.it("never closes the file after a hash that returned no owner", function()
		unknown(function() return nil end)
		unknown(function() return "started" end)
		unknown(function() error("read submitted, then threw") end)
	end)

	helpers.it("retires when the hash owner refuses its listener", function()
		for _, answer in ipairs({ function() return false end, function() error("no listener") end }) do
			local world = sealed(function(w)
				w.hash = function(_, request)
					request.operation.on_settled = answer
					return request.operation
				end
			end)
			helpers.assert_eq(world.operation.cancels, 1)
			helpers.assert_true(world.timer_cancels > 0)
		end
	end)

	helpers.it("retires when the hash deadline passes while the hash is being built", function()
		local world = sealed(function(w)
			w.hash = function(self, request) self.now = 80; return request.operation end
		end)
		helpers.assert_eq(world.operation.cancels, 1)
		helpers.assert_true(world.timer_cancels > 0)
	end)

end)

helpers.describe("Archive output hash cancellation", function()
	helpers.it("signals the hash owner once through reentrant cancellations", function()
		local world = sealed()
		local nested = 0
		world.on_hash_cancel = function(w)
			nested = nested + 1
			if nested < 4 then w.lease:cancel() end
		end
		world.lease:cancel()
		world.lease:cancel()
		helpers.assert_eq(world.operation.cancels, 1)
	end)

	helpers.it("closes when a canceled hash settles without ever answering", function()
		local world = sealed()
		world.lease:cancel()
		world.operation.settled = true
		world.operation.fire()
		helpers.assert_eq(world.closes, 1)
		helpers.assert_eq(#world.delivered, 0)
	end)

	helpers.it("closes a hash owner that was canceled and settled during its construction", function()
		local world = sealed(function(w)
			w.hash = function(self, request)
				self.lease:cancel()
				request.operation.settled = true
				return request.operation
			end
		end)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("lets no hash owner question a retired producer again", function()
		local world = sealed()
		helpers.assert_eq(world.hashes[1].current(), true)
		world.lease:cancel()
		local probes = world.producer.probes
		helpers.assert_eq(world.hashes[1].current(), false)
		helpers.assert_eq(world.producer.probes, probes)
	end)
end)

helpers.describe("Archive output digest delivery", function()
	helpers.it("delivers an answer given while the hash was being built", function()
		local world = sealed(function(w)
			w.hash = function(_, request)
				request.operation.settled = true
				request.done(DIGEST)
				return request.operation
			end
		end)
		helpers.assert_eq(#world.delivered, 1)
		helpers.assert_eq(world.delivered[1].digest, DIGEST)
		helpers.assert_eq(world.closes, 0)
	end)

	helpers.it("delivers only once the seal itself released the file", function()
		local world = filled(nil, function(w)
			w.hash = function(_, request)
				request.operation.settled = true
				request.done(DIGEST)
				request.operation.on_settled = function(_, listener) listener(); return true end
				return request.operation
			end
		end)
		local inside
		world.on_delivered = function(w)
			w.lease:cancel()
			inside = w.closes
		end
		world:seal()
		helpers.assert_eq(inside, 1)
	end)

	helpers.it("waits for both the answer and the physical settlement", function()
		local world = sealed()
		world.operation.settled = true
		world.operation.fire()
		helpers.assert_eq(#world.delivered, 0)
		world.hashes[1].done(DIGEST)
		helpers.assert_eq(world.delivered[1].digest, DIGEST)
		world.operation.fire()
		world.operation.fire()
		helpers.assert_eq(#world.delivered, 1)
	end)

end)

helpers.describe("Archive output digest answers", function()
	helpers.it("closes a canceled lease when the settled hash finally answers", function()
		local world = sealed()
		world.lease:cancel()
		world.operation.settled = true
		world.hashes[1].done(nil, { native_errno = "EIO" })
		helpers.assert_eq(#world.delivered, 1)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("keeps the first answer of the hash", function()
		local world = sealed()
		world.hashes[1].done(nil, { native_errno = "EACCES" })
		world.hashes[1].done(DIGEST)
		world.operation.settled = true
		world.operation.fire()
		unverified(world)
		helpers.assert_eq(world.delivered[1].receipt.stage, "file_read")
		helpers.assert_eq(world.delivered[1].receipt.native_errno, "EACCES")
	end)

	helpers.it("delivers once when the delivery check itself re-announces settlement", function()
		local world = sealed()
		world.producer.probe = function(producer)
			producer.probe = nil
			world.operation.fire()
		end
		world:hashed(DIGEST)
		helpers.assert_eq(#world.delivered, 1)
		helpers.assert_eq(world.delivered[1].digest, DIGEST)
	end)

	helpers.it("retires a verification whose hash deadline passed before delivery", function()
		local world = sealed()
		world.now = 80
		world:hashed(DIGEST)
		unverified(world)
		helpers.assert_eq(world.closes, 1)
	end)

	helpers.it("accepts no malformed digest", function()
		for _, digest in ipairs({ DIGEST:sub(2), DIGEST:sub(2) .. "Z", 5, false }) do
			local world = sealed()
			world:hashed(digest)
			unverified(world)
		end
		local mismatch = sealed()
		mismatch:hashed(string.rep("0", 64))
		unverified(mismatch, "checksum_mismatch")
		helpers.assert_eq(mismatch.closes, 0)
	end)
end)

helpers.describe("Archive output verification admission", function()
	local function verified()
		local world = sealed()
		world:hashed(DIGEST)
		world.token = world.delivered[1].token
		return world
	end

	helpers.it("knows no token before a successful seal", function()
		local world = filled()
		helpers.assert_eq(world.lease:verified(nil), false)
		helpers.assert_eq(world.lease:adopt_verified(nil), false)
		world:seal()
		world:hashed(string.rep("0", 64))
		helpers.assert_eq(world.lease:verified(nil), false)
	end)

	helpers.it("probes nothing for a foreign token", function()
		local world = verified()
		local calls, clock = world.current_calls, world.clock_calls
		helpers.assert_eq(world.lease:verified({}), false)
		helpers.assert_eq(world.current_calls, calls)
		helpers.assert_eq(world.clock_calls, clock)
	end)

	helpers.it("expires with the owner, the clock or a cancellation", function()
		local world = verified()
		helpers.assert_eq(world.lease:verified(world.token), true)
		world.current = false
		helpers.assert_eq(world.lease:verified(world.token), false)
		local late = verified()
		late.now = 80
		helpers.assert_eq(late.lease:verified(late.token), false)
		local canceled = verified()
		canceled.lease:cancel()
		helpers.assert_eq(canceled.lease:verified(canceled.token), false)
	end)

	helpers.it("gives a public lease no adoption, without retiring it", function()
		local world = verified()
		helpers.assert_eq(world.lease:adopt_verified(world.token), false)
		helpers.assert_eq(world.timer_cancels, 0)
		helpers.assert_eq(world.lease:verified(world.token), true)
	end)
end)
