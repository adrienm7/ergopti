--- tests/unit/updater/engine/archive/test_artifact_cleanup.lua

--- ==============================================================================
--- MODULE: Native Artifact Cleanup Tests
--- DESCRIPTION:
--- A canceled artifact is disposed once, after every physical ACK and only when
--- the library proves its descriptors closed and no name left. A refused or
--- unknown cleanup keeps the transaction and is never retried on its own.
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

local function counts(world)
	return { world.calls.cleanup_with_disposition or 0, world.calls.cleanup or 0,
		world.calls.dispose_unpublished or 0 }
end

local function cancel(world)
	helpers.assert_eq(world.factory.cancel_transfer(world.brand), true)
	world.timer.ack()
end

local function listen(world)
	local heard = { transfer = 0, artifact = 0 }
	helpers.assert_eq(world.factory.on_transfer_settled(world.brand, function()
		heard.transfer = heard.transfer + 1
	end), true)
	helpers.assert_eq(world.factory.on_artifact_settled(world.brand, function()
		heard.artifact = heard.artifact + 1
	end), true)
	return heard
end

helpers.describe("Native artifact disposal", function()
	helpers.it("disposes once after the descriptor and the timer, and tells each listener once", function()
		reserved(function(world)
			local heard = listen(world)
			helpers.assert_eq(world.factory.cancel_transfer(world.brand), true)
			helpers.assert_eq(counts(world), { 0, 0, 0 })
			helpers.assert_eq(heard, { transfer = 0, artifact = 0 })
			world.timer.ack()
			helpers.assert_eq(counts(world), { 1, 0, 1 })
			helpers.assert_true(rawequal(world.args.dispose_unpublished[1], world.pointer))
			helpers.assert_eq(heard, { transfer = 1, artifact = 1 })
			world.timer.ack()
			cancel(world)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
			helpers.assert_eq(world.factory.transfer_settled(world.brand), true)
			helpers.assert_eq(counts(world), { 1, 0, 1 })
			helpers.assert_eq(heard, { transfer = 1, artifact = 1 })
			local late = listen(world)
			helpers.assert_eq(late, { transfer = 1, artifact = 1 })
		end)
	end)

	helpers.it("uses the plain cleanup of a library without dispositions", function()
		reserved(function(world)
			cancel(world)
			helpers.assert_eq(counts(world), { 0, 1, 1 })
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end, function(w) w.missing.cleanup_with_disposition = "nil" end)
		reserved(function(world)
			cancel(world)
			helpers.assert_eq(counts(world), { 0, 1, 1 })
		end, function(w) w.missing.cleanup_with_disposition = "error" end)
	end)

	helpers.it("knows nothing about a foreign brand", function()
		reserved(function(world)
			local factory = world.factory
			for _, name in ipairs({ "cancel_transfer", "transfer_settled", "artifact_settled",
				"retire_artifact", "retry_transfer_cleanup", "install_current" }) do
				helpers.assert_eq(factory[name]({}), false, name)
			end
			helpers.assert_nil(factory.sealed_size({}))
			helpers.assert_eq(factory.on_transfer_settled({}, function() end), false)
			helpers.assert_eq(factory.on_artifact_settled({}, function() end), false)
			helpers.assert_eq(factory.on_transfer_settled(world.brand, 5), false)
			helpers.assert_eq(factory.on_artifact_settled(world.brand, 5), false)
			helpers.assert_nil(factory.seal_and_adopt({}, 1, nil, 1, function() end))
			helpers.assert_eq(factory.bind_checksum({}, World.DIGEST), false)
		end)
	end)

end)

helpers.describe("Native artifact refused disposal", function()
	helpers.it("keeps the transaction when the library cannot prove it released", function()
		local answers = {
			{ "cleanup_with_disposition", function() return -1 end },
			{ "cleanup_with_disposition", function(_, _, out) out[0] = 2; return 0 end },
			{ "cleanup_with_disposition", function(_, _, out) out[0] = 2; return -1 end },
			{ "cleanup_with_disposition", function(_, _, out) out[0] = 1; return 0 end },
			{ "cleanup_with_disposition", function() error("cleanup threw") end },
			{ "descriptors_closed", function() return 0 end },
			{ "descriptors_closed", function() error("no answer") end },
			{ "named_remaining", function() return 1 end },
			{ "named_remaining", function() error("no answer") end },
			{ "dispose_unpublished", function() return -1 end },
			{ "dispose_unpublished", function() error("no answer") end },
		}
		for index, case in ipairs(answers) do
			reserved(function(world)
				local heard = listen(world)
				cancel(world)
				cancel(world)
				helpers.assert_eq(heard, { transfer = 0, artifact = 0 }, "case " .. index)
				helpers.assert_eq(world.factory.artifact_settled(world.brand), false, "case " .. index)
				helpers.assert_eq(world.factory.transfer_settled(world.brand), false, "case " .. index)
				helpers.assert_eq(world.calls.cleanup_with_disposition, 1, "no retry on its own")
				helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), false)
				helpers.assert_eq(world.factory.retire_artifact(world.brand), false)
				helpers.assert_eq(world.calls.cleanup_with_disposition, 1, "case " .. index)
			end, function(w) w.on[case[1]] = case[2] end)
		end
	end)

	helpers.it("keeps the transaction of a plain cleanup that failed", function()
		reserved(function(world)
			cancel(world)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			helpers.assert_eq(world.calls.dispose_unpublished, nil)
		end, function(w)
			w.missing.cleanup_with_disposition = "nil"
			w.on.cleanup = function(world) world.native_closed = true; return -1 end
		end)
	end)
end)

--- The first cleanup answers a retryable conflict.
local function conflicted(body)
	reserved(function(world)
		cancel(world)
		body(world)
	end, function(w)
		w.on.cleanup_with_disposition = function(world, _, out)
			if world.calls.cleanup_with_disposition == 1 then
				out[0] = 1
				return -1
			end
			world.native_closed, out[0] = true, 0
			return 0
		end
	end)
end

helpers.describe("Native artifact cleanup retry", function()
	helpers.it("waits for one explicit retry", function()
		conflicted(function(world)
			helpers.assert_eq(world.factory.transfer_settled(world.brand), false)
			helpers.assert_eq(world.factory.cancel_transfer(world.brand), true)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), true)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 2)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
		end)
	end)

	helpers.it("retires on the call that follows the conflict, not the one that saw it", function()
		conflicted(function(world)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), true)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 2)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), true)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 2)
		end)
		reserved(function(world)
			Steps.commit(world)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), false)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), true)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 2)
		end, function(w)
			w.on.cleanup_with_disposition = function(world, _, out)
				if world.calls.cleanup_with_disposition == 1 then out[0] = 1; return -1 end
				world.native_closed, out[0] = true, 0
				return 0
			end
		end)
	end)

	helpers.it("has no retry before a cancellation or a conflict", function()
		reserved(function(world)
			helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), false)
			helpers.assert_eq(counts(world), { 0, 0, 0 })
			cancel(world)
			helpers.assert_eq(world.factory.retry_transfer_cleanup(world.brand), false)
		end)
	end)
end)

helpers.describe("Native artifact retirement", function()
	helpers.it("disposes a committed artifact", function()
		reserved(function(world)
			Steps.commit(world)
			local heard = listen(world)
			helpers.assert_eq(heard, { transfer = 1, artifact = 0 })
			helpers.assert_eq(world.factory.retire_artifact(world.brand), true)
			helpers.assert_eq(heard.artifact, 1)
			helpers.assert_eq(counts(world), { 1, 0, 1 })
		end)
	end)

	helpers.it("never cleans a transaction whose allocation is unknown", function()
		reserved(function(world)
			cancel(world)
			helpers.assert_eq(world.factory.retire_artifact(world.brand), false)
			helpers.assert_eq(counts(world), { 0, 0, 0 })
		end, function(w)
			w.on.allocate_output = function() error("allocated, then threw") end
		end)
	end)

	helpers.it("signals the lease once through repeated cancellations", function()
		reserved(function(world)
			local signals = 0
			world.lease.cancel = function() signals = signals + 100; return true end
			world.factory.cancel_transfer(world.brand)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(signals, 0, "the captured method is the one called")
			helpers.assert_eq(world.calls.close, 1)
		end)
	end)

	helpers.it("cleans once from a listener that asks again", function()
		reserved(function(world)
			world.factory.on_transfer_settled(world.brand, function()
				world.factory.cancel_transfer(world.brand)
				world.factory.retire_artifact(world.brand)
			end)
			cancel(world)
			helpers.assert_eq(counts(world), { 1, 0, 1 })
		end)
	end)

	helpers.it("never nests a cleanup inside another", function()
		reserved(function(world)
			cancel(world)
			helpers.assert_eq(counts(world), { 1, 0, 1 })
			helpers.assert_eq(world.nested, false)
		end, function(w)
			w.on.descriptors_closed = function(world)
				world.nested = world.factory.retire_artifact(world.brand)
				return 1
			end
		end)
	end)
end)
