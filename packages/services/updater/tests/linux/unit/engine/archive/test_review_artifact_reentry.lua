--- tests/unit/updater/engine/archive/test_review_artifact_reentry.lua

--- ==============================================================================
--- MODULE: Native Artifact Cleanup Reentry Tests
--- DESCRIPTION:
--- An installation released by a probe in the middle of a cleanup stops that
--- cleanup at its next gate: no further native call, disposal or listener.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

--- Releases the installation, keeping the artifact, the first time armed.
local function release(world)
	if not world.armed_release then return end
	world.armed_release = false
	Steps.finish(world, true)
end

--- A committed installation with listeners counted and one settled reader.
local function installing(body, configure)
	World.run(configure, function(world)
		Steps.installing(world)
		world.finished, world.heard, world.results = {}, 0, {}
		world.done = function(result) world.results[#world.results + 1] = result end
		world.factory.on_artifact_settled(world.brand, function() world.heard = world.heard + 1 end)
		body(world)
	end)
end

local function cancel(world)
	world.armed_release = true
	assert(world.factory.cancel_transfer(world.brand))
	helpers.assert_eq(#world.finished, 1, "the probe released the installation")
	helpers.assert_eq(world.heard, 0)
	helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
end

helpers.describe("Native artifact installation released during a cleanup", function()
	helpers.it("starts no native cleanup when a reader probe released it", function()
		installing(function(world)
			world.on.feed = function()
				local child = World.owner()
				local settled = child.is_settled
				child.is_settled = function() release(world); return settled() end
				world.child = child
				return child
			end
			Steps.feed(world)
			world.args.feed[7]({ ok = true })
			world.child.ack()
			local new, buffers = world.ffi.new, 0
			world.ffi.new = function(kind, initial)
				if kind == "int[1]" then buffers = buffers + 1 end
				return new(kind, initial)
			end
			cancel(world)
			helpers.assert_eq(buffers, 0, "no receipt buffer is even prepared")
			helpers.assert_nil(world.calls.cleanup_with_disposition)
		end)
	end)

	helpers.it("starts no native cleanup when the receipt buffer released it", function()
		installing(function(world)
			local new = world.ffi.new
			world.ffi.new = function(kind, initial)
				if kind == "int[1]" then release(world) end
				return new(kind, initial)
			end
			cancel(world)
			helpers.assert_nil(world.calls.cleanup_with_disposition)
		end)
	end)

	helpers.it("disposes nothing when the native cleanup released it", function()
		installing(function(world)
			cancel(world)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			helpers.assert_nil(world.calls.dispose_unpublished)
		end, function(w)
			w.on.cleanup_with_disposition = function(world, _, out)
				release(world)
				world.native_closed, out[0] = true, 0
				return 0
			end
		end)
	end)
end)
