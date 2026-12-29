--- tests/unit/updater/engine/archive/test_review_artifact_gates.lua

--- ==============================================================================
--- MODULE: Native Artifact Gate Tests
--- DESCRIPTION:
--- The last clock check before staging, the refusals of a reservation, the
--- native backend's capability checks and the readers of an installation.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

--- Runs `poison` right before the clock read that precedes the adopter.
local function at_adoption(world, poison)
	local adopting = false
	world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
		return lease:seal_sha256(completion, expected, limit, function(...)
			adopting = true
			callback(...)
		end)
	end
	local settled = world.hash.is_settled
	world.hash.is_settled = function()
		if adopting then
			adopting = false
			poison()
		end
		return settled()
	end
end

helpers.describe("Native artifact staging clock", function()
	helpers.it("stages nothing on a clock that stopped answering numbers", function()
		World.run(nil, function(world)
			local now_ms = world.monotonic.now_ms
			world.monotonic.now_ms = function()
				if world.poison then
					local value = world.poison
					world.poison = nil
					return value
				end
				return now_ms()
			end
			Steps.reserve(world)
			at_adoption(world, function() world.poison = 0 / 0 end)
			Steps.verify(world)
			helpers.assert_nil(world.calls.stage)
		end)
	end)

	helpers.it("asks no phase question once the hash deadline is reached", function()
		World.run(nil, function(world)
			local phases, reached = 0, nil
			world.factory = assert(world.Output.native_artifact(World.BASENAME))
			world.brand, world.target = world.factory.reserve_transfer(Steps.META, {},
				function() return true end, function() phases = phases + 1; return true end, World.DEADLINE)
			at_adoption(world, function() world.now, reached = World.HASH_DEADLINE, phases end)
			Steps.verify(world)
			helpers.assert_true(reached ~= nil, "the adoption was reached")
			helpers.assert_eq(phases - reached, 0)
			helpers.assert_nil(world.calls.stage)
		end)
	end)

	helpers.it("refuses to adopt an archive before it was sealed", function()
		World.run(nil, function(world)
			Steps.reserve(world)
			helpers.assert_eq(world.lease:adopt_verified({}), false)
		end)
	end)

	helpers.it("answers false for an archive of another size than the pinned asset", function()
		World.run(nil, function(world)
			local asset = {}
			for key, value in pairs(Steps.ASSET) do asset[key] = value end
			asset.bytes = 4
			Steps.reserve_pinned(world, asset)
			local answer
			world.on.seal_owned = function(_, completion, expected, limit, lease, callback)
				return lease:seal_sha256(completion, expected, limit, function(_, _, proof)
					answer = lease:adopt_verified(proof)
					callback(nil)
				end)
			end
			Steps.verify(world)
			helpers.assert_eq(answer, false)
			helpers.assert_nil(world.calls.stage)
		end)
	end)
end)

--- Reserves the pinned flow with `arrange` run first; no error may escape.
local function refused_reservation(arrange)
	World.run(nil, function(world)
		arrange(world)
		Steps.reserve_pinned(world)
		helpers.assert_true(world.brand ~= nil)
		helpers.assert_nil(world.target)
		helpers.assert_nil(world.calls.create_target)
	end)
end

helpers.describe("Native artifact reservation refusals", function()
	helpers.it("refuses a master cancel before the output, without reading the lease clock", function()
		local reads = 0
		refused_reservation(function(world)
			local cdef, now_ms = world.ffi.cdef, world.monotonic.now_ms
			world.ffi.cdef = function(source)
				cdef(source)
				if source:find("ftruncate", 1, true) and world.master.listener then
					world.master.listener()
					world.monotonic.now_ms = function() reads = reads + 1; return now_ms() end
				end
			end
		end)
		helpers.assert_eq(reads, 0)
	end)

	helpers.it("builds no target when the output was not allocated", function()
		refused_reservation(function(world)
			world.on.allocate_output = function() return 1 end
		end)
	end)

	helpers.it("builds no target once the phase left after the deadline was armed", function()
		World.run(nil, function(world)
			local calls, armed = 0, false
			world.on.deadline = function(w) armed = true; return w.timer end
			world.factory = assert(world.Output.native_artifact(World.BASENAME))
			local brand, target = world.factory.reserve_transfer(Steps.META, {}, function() return true end,
				function()
					if not armed then return true end
					calls = calls + 1
					return calls == 1
				end, World.DEADLINE)
			helpers.assert_true(brand ~= nil)
			helpers.assert_nil(target)
			helpers.assert_nil(world.calls.create_target)
		end)
	end)

	helpers.it("admits an updater lease with its transaction as owner", function()
		World.run(nil, function(world)
			local transaction, asked = {}, false
			world.factory = assert(world.Output.native_artifact(World.BASENAME))
			world.factory.reserve_transfer(Steps.META, transaction, function() return true end,
				function(owner)
					asked = asked or rawequal(owner, transaction)
					return true
				end, World.DEADLINE)
			helpers.assert_true(asked)
		end)
	end)

	helpers.it("refuses a release field that starts with a NUL byte", function()
		World.run(nil, function(world)
			world.factory = assert(world.Output.native_artifact(World.BASENAME))
			for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
				local meta = {}
				for name, value in pairs(Steps.META) do meta[name] = value end
				meta[key] = "\0" .. meta[key]
				helpers.assert_nil(world.factory.reserve_transfer(meta, {}, function() return true end,
					function() return true end, World.DEADLINE), key)
			end
		end)
	end)

	helpers.it("hands the native allocator an invalid descriptor slot", function()
		local slot
		World.run(function(w)
			w.on.allocate_output = function(_, _, _, out) slot, out[0] = out[0], 97; return 0 end
		end, Steps.reserve)
		helpers.assert_eq(slot, -1)
	end)
end)

helpers.describe("Native artifact backend capability checks", function()
	helpers.it("probes and loads nothing without a monotonic clock function", function()
		for _, case in ipairs({ { "uv", "hrtime" }, { "monotonic", "backend" } }) do
			World.run(nil, function(world)
				world[case[1]][case[2]] = nil
				helpers.assert_nil(world.Output.native_artifact(World.BASENAME))
				helpers.assert_nil(world.calls.has_hires, case[2])
				helpers.assert_nil(world.calls.load, case[2])
			end)
		end
	end)

	helpers.it("reads errno at the failed system call", function()
		for _, call in ipairs({ "ftruncate", "close" }) do
			local reads = 0
			World.run(function(w) w.on[call] = function() return -1 end end, function(world)
				local errno = world.ffi.errno
				world.ffi.errno = function() reads = reads + 1; return errno() end
				Steps.reserve(world)
				world.factory.cancel_transfer(world.brand)
			end)
			helpers.assert_eq(reads, 1, call)
		end
	end)

	helpers.it("starts no capture for an install without its admission", function()
		World.run(nil, function(world)
			Steps.commit(Steps.reserve(world))
			local clock = world.calls.hrtime
			helpers.assert_nil(world.factory.begin_install(world.brand, world.transaction, {}, nil,
				function() return true end))
			helpers.assert_eq(world.calls.hrtime, clock)
		end)
	end)
end)

helpers.describe("Native artifact installation readers", function()
	--- The delivered reader answers and then confirms its retirement.
	local function deliver(world, child)
		world.args.feed[7]({ ok = true })
		child.ack()
	end

	--- One delivered reader, then one of unknown physical state.
	local function unknown_second(world, answer)
		local probes = 0
		world.on.feed = function()
			local child = World.owner()
			local settled = child.is_settled
			child.is_settled = function() probes = probes + 1; return settled() end
			world.child = child
			return child
		end
		Steps.feed(world)
		deliver(world, world.child)
		world.on.feed = answer
		Steps.feed(world)
		probes = 0
		world.factory.cancel_transfer(world.brand)
		return probes
	end

	helpers.it("probes no reader while another one is unknown", function()
		for name, answer in pairs({ methodless = function() return {} end,
			thrown = function() error("helper acquisition failed") end }) do
			Steps.run_installing(function(world)
				helpers.assert_eq(unknown_second(world, answer), 0, name)
				helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			end)
		end
	end)

	helpers.it("releases nothing while a reader is still subscribing", function()
		Steps.run_installing(function(world)
			local seen = "not asked"
			world.on.feed = function()
				local child = World.owner()
				child.settled = true
				local subscribe = child.on_settled
				child.on_settled = function(...)
					world.factory.cancel_transfer(world.brand)
					seen = world.calls.cleanup_with_disposition
					return subscribe(...)
				end
				return child
			end
			Steps.feed(world)
			helpers.assert_nil(seen)
		end)
	end)

	helpers.it("asks a delivered reader nothing more", function()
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
			deliver(world, world.child)
			probes = 0
			world.child.ack()
			helpers.assert_eq(probes, 0)
			helpers.assert_eq(#world.results, 1)
		end)
	end)
end)
