--- tests/unit/updater/engine/archive/test_artifact_adoption.lua

--- ==============================================================================
--- MODULE: Native Artifact Adoption Tests
--- DESCRIPTION:
--- An archive is named and committed only when the sealed descriptor matches the
--- captured checksum, the original owner is live at every step and each native
--- answer is exact. Anything else publishes no path and releases the file.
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

--- No path was published and the native transaction was released.
local function refused(world, message)
	world.timer.ack()
	helpers.assert_eq(#world.delivered, 1)
	helpers.assert_nil(world.delivered[1].path)
	helpers.assert_eq(world.delivered[1].message, message or "verified archive adoption refused")
	helpers.assert_eq(world.operation:is_settled(), true)
	helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
	helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
end

helpers.describe("Native artifact adoption", function()
	helpers.it("stages the sealed descriptor, waits for the physical ACKs, then commits", function()
		reserved(function(world)
			Steps.verify(world)
			local stage = world.args.stage
			helpers.assert_true(rawequal(stage[1], world.pointer))
			helpers.assert_eq({ stage[2], stage[3], stage[4], stage[5] },
				{ 97, { int64 = 3 }, World.BASENAME, 80 })
			helpers.assert_eq(world.args.close, { 97 })
			helpers.assert_nil(world.calls.commit)
			helpers.assert_eq(#world.delivered, 0)
			helpers.assert_eq(world.operation.started, true)
			helpers.assert_eq(world.operation:is_settled(), false)
			helpers.assert_eq(world.factory.transfer_settled(world.brand), false)
			helpers.assert_eq(world.factory.sealed_size(world.brand), 3)
			local transferred, finished = 0, 0
			world.factory.on_transfer_settled(world.brand, function() transferred = transferred + 1 end)
			helpers.assert_eq(world.operation:on_settled(function() finished = finished + 1 end), true)
			helpers.assert_eq(world.operation:on_settled(5), false)
			helpers.assert_eq(finished, 0)
			world.timer.ack()
			helpers.assert_eq(world.delivered, { { path = World.DISPLAY } })
			helpers.assert_true(rawequal(world.args.commit[1], world.pointer))
			helpers.assert_eq(world.args.copy_display_path[3], 4352)
			helpers.assert_eq({ transferred, finished }, { 1, 1 })
			helpers.assert_eq(world.operation:is_settled(), true)
			helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			helpers.assert_eq(world.operation:on_settled(function() finished = finished + 10 end), true)
			helpers.assert_eq(finished, 11)
			world.timer.ack()
			helpers.assert_eq(#world.delivered, 1)
			helpers.assert_eq(world.calls.commit, 1)
			helpers.assert_eq(world.operation:cancel(), true)
			helpers.assert_eq(world.operation:request_cancel(), true)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
		end)
	end)

	helpers.it("binds the checksum once and only as a canonical digest", function()
		reserved(function(world)
			local bind = world.factory.bind_checksum
			for _, value in ipairs({ 5, World.DIGEST:sub(2), World.DIGEST:upper(), World.DIGEST:sub(2) .. "g",
				World.DIGEST .. "0" }) do
				helpers.assert_eq(bind(world.brand, value), false)
			end
			helpers.assert_eq(bind({}, World.DIGEST), false)
			helpers.assert_eq(bind(world.brand, World.DIGEST), true)
			helpers.assert_eq(bind(world.brand, string.rep("0", 64)), false)
		end)
		reserved(function(world)
			world.phase = false
			helpers.assert_eq(world.factory.bind_checksum(world.brand, World.DIGEST), false)
		end)
	end)

	helpers.it("refuses a checksum bound from inside its own admission", function()
		World.run(nil, function(world)
			local factory = world.Output.native_artifact(World.BASENAME)
			local brand, nested
			local armed = false
			brand = factory.reserve_transfer(Steps.META, {}, function() return true end, function()
				if armed then
					armed = false
					nested = factory.bind_checksum(brand, World.DIGEST)
				end
				return true
			end, 100)
			armed = true
			helpers.assert_eq(factory.bind_checksum(brand, World.DIGEST), true)
			helpers.assert_eq(nested, false)
		end)
	end)

end)

helpers.describe("Native artifact adoption preconditions", function()
	helpers.it("starts no adoption for a foreign checksum, bound or callback", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			local seal = world.factory.seal_and_adopt
			local function noop() end
			helpers.assert_nil(seal({}, world.ticket, World.DIGEST, 80, noop))
			helpers.assert_nil(seal(world.brand, world.ticket, string.rep("0", 64), 80, noop))
			helpers.assert_nil(seal(world.brand, world.ticket, nil, 80, noop))
			helpers.assert_nil(seal(world.brand, world.ticket, World.DIGEST, 80, true))
			helpers.assert_nil(seal(world.brand, world.ticket, World.DIGEST, 101, noop))
			helpers.assert_nil(seal(world.brand, world.ticket, World.DIGEST, 0 / 0, noop))
			helpers.assert_nil(seal(world.brand, world.ticket, World.DIGEST, nil, noop))
			helpers.assert_nil(world.calls.seal_owned)
			helpers.assert_not_nil(seal(world.brand, world.ticket, World.DIGEST, 100, noop))
			helpers.assert_nil(seal(world.brand, world.ticket, World.DIGEST, 100, noop))
			helpers.assert_eq(world.calls.seal_owned, 1)
		end)
	end)

	helpers.it("hashes nothing when the hash bound has already passed", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			Steps.seal(world, World.DIGEST, 0.25)
			helpers.assert_nil(world.calls.seal_owned)
			helpers.assert_nil(world.operation.started and true or nil)
			refused(world)
		end)
	end)

	helpers.it("refuses an archive whose hash owner cannot be started", function()
		for _, start in ipairs({ function() return nil end, function() return "hash" end,
			function() error("no hash") end }) do
			reserved(function(world)
				Steps.verify(world)
				helpers.assert_eq(world.operation.started, false)
				refused(world)
				helpers.assert_nil(world.calls.stage)
			end, function(w) w.on.seal_owned = start end)
		end
	end)

	helpers.it("names nothing whose content differs from the release checksum", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			Steps.seal(world, World.DIGEST)
			Steps.hashed(world, string.rep("0", 64))
			refused(world)
			helpers.assert_nil(world.calls.stage)
			helpers.assert_nil(world.calls.commit)
		end)
	end)

	helpers.it("keeps the read failure receipt of the hash", function()
		reserved(function(world)
			assert(world.factory.bind_checksum(world.brand, World.DIGEST))
			Steps.stream(world)
			Steps.seal(world, World.DIGEST)
			Steps.hashed(world, nil, { native_errno = "EIO" })
			refused(world)
			helpers.assert_eq(world.delivered[1].receipt.native_errno, "EIO")
		end)
	end)

end)

helpers.describe("Native artifact adoption refusals", function()
	helpers.it("adopts nothing but the exact digest, proof and clean receipt", function()
		local spoilt = {
			function(deliver, _, receipt, token) deliver(string.rep("0", 64), receipt, token) end,
			function(deliver, digest, receipt) deliver(digest, receipt, nil) end,
			function(deliver, digest, _, token) deliver(digest, { stage = "file_read" }, token) end,
		}
		for _, spoil in ipairs(spoilt) do
			reserved(function(world)
				Steps.verify(world)
				refused(world)
				helpers.assert_nil(world.calls.stage)
			end, function(w)
				w.on.seal_owned = function(_, completion, expected, limit, lease, callback)
					return lease:seal_sha256(completion, expected, limit, function(digest, receipt, token)
						spoil(callback, digest, receipt, token)
					end)
				end
			end)
		end
	end)

	helpers.it("refuses when the library cannot stage the descriptor", function()
		for _, stage in ipairs({ function() return -1 end, function() error("stage threw") end }) do
			reserved(function(world)
				Steps.verify(world)
				helpers.assert_nil(world.factory.sealed_size(world.brand))
				refused(world)
				helpers.assert_nil(world.calls.commit)
			end, function(w) w.on.stage = stage end)
		end
	end)

	helpers.it("refuses a lineage withdrawn after staging, before any commit", function()
		reserved(function(world)
			Steps.verify(world)
			world.source = false
			refused(world)
			helpers.assert_nil(world.calls.commit)
		end)
		reserved(function(world)
			Steps.verify(world)
			world.now = 80
			refused(world)
			helpers.assert_nil(world.calls.commit)
		end)
	end)

	helpers.it("commits after the transfer phase alone has ended", function()
		reserved(function(world)
			Steps.verify(world)
			world.phase = false
			world.timer.ack()
			helpers.assert_eq(world.delivered, { { path = World.DISPLAY } })
		end)
	end)
end)

helpers.describe("Native artifact commit", function()
	local function committing(name, answer, message)
		reserved(function(world)
			Steps.commit(world)
			refused(world, message)
		end, function(w) w.on[name] = answer end)
	end

	helpers.it("publishes no path for a refused or withdrawn commit", function()
		committing("commit", function() return -1 end, "verified archive commit refused")
		committing("commit", function() error("commit threw") end, "verified archive commit refused")
		committing("commit", function(w) w.source = false; return 0 end, "verified archive commit refused")
	end)

	helpers.it("publishes no path it cannot read back exactly", function()
		local message = "verified archive display unavailable"
		committing("copy_display_path", function(_, _, buffer) buffer.text = "/tmp/a"; return -1 end, message)
		committing("copy_display_path", function() error("copy threw") end, message)
		committing("copy_display_path", function(_, _, buffer) buffer.text = ""; return 0 end, message)
		committing("copy_display_path", function(_, _, buffer)
			buffer.text = string.rep("x", 4352)
			return 0
		end, message)
		committing("copy_display_path", function(w, _, buffer)
			buffer.text, w.source = "/tmp/a", false
			return 0
		end, message)
	end)

	helpers.it("reads a one character path up to its terminator", function()
		reserved(function(world)
			Steps.commit(world)
			helpers.assert_eq(world.delivered[1].path, "/")
		end, function(w) w.on.copy_display_path = function(_, _, buffer) buffer.text = "/"; return 0 end end)
	end)

	helpers.it("never reports released a transaction whose adoption threw", function()
		reserved(function(world)
			Steps.verify(world)
			local new = world.ffi.new
			world.ffi.new = function(kind, initial)
				assert(kind ~= "char[4352]", "no buffer")
				return new(kind, initial)
			end
			world.timer.ack()
			helpers.assert_eq(#world.delivered, 0)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(world.factory.transfer_settled(world.brand), false)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			helpers.assert_nil(world.calls.cleanup)
		end)
	end)

	helpers.it("delivers once through a callback that cancels", function()
		reserved(function(world)
			world.on_delivered = function(w) w.operation:cancel() end
			Steps.commit(world)
			helpers.assert_eq(#world.delivered, 1)
			helpers.assert_eq(world.calls.commit, 1)
		end)
	end)

	helpers.it("cancels through either name while the adoption is pending", function()
		for _, method in ipairs({ "cancel", "request_cancel" }) do
			reserved(function(world)
				assert(world.factory.bind_checksum(world.brand, World.DIGEST))
				Steps.stream(world)
				Steps.seal(world, World.DIGEST)
				local result = world.operation[method](world.operation)
				helpers.assert_eq(result, method == "request_cancel")
				Steps.hashed(world, World.DIGEST)
				refused(world)
				helpers.assert_nil(world.calls.stage)
				helpers.assert_eq(world.hash.cancels, 1)
			end)
		end
	end)
end)

helpers.describe("Native pinned adoption", function()
	helpers.it("accepts only the pinned length", function()
		World.run(nil, function(world)
			Steps.commit(Steps.reserve_pinned(world))
			helpers.assert_eq(world.delivered, { { path = World.DISPLAY } })
			helpers.assert_eq(world.args.stage[4], "ollama-linux-amd64.tar.zst")
		end)
		World.run(nil, function(world)
			local asset = {}
			for key, value in pairs(Steps.ASSET) do asset[key] = value end
			asset.bytes = 4
			Steps.verify(Steps.reserve_pinned(world, asset))
			helpers.assert_nil(world.calls.stage)
			refused(world)
		end)
	end)

	helpers.it("keeps the pinned checksum immutable", function()
		World.run(nil, function(world)
			Steps.reserve_pinned(world)
			helpers.assert_eq(world.factory.bind_checksum(world.brand, string.rep("0", 64)), false)
		end)
	end)

	helpers.it("requires the master at the commit", function()
		World.run(nil, function(world)
			Steps.verify(Steps.reserve_pinned(world))
			world.master.alive = false
			refused(world)
			helpers.assert_nil(world.calls.commit)
		end)
	end)
end)
