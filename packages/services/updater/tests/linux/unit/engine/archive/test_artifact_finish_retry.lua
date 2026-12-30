--- tests/unit/updater/engine/archive/test_artifact_finish_retry.lua

--- ==============================================================================
--- MODULE: Native Artifact Finish Retry Tests
--- DESCRIPTION:
--- A discarded artifact whose disposal meets a retryable conflict (a foreign file
--- in its private folder) is retried a fixed number of times, further apart each
--- time, and the installation then finishes with a named failure. It never waits
--- without end, and deletes nothing the library refused to delete.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

--- Runs `body` over an accepted installation whose first `conflicts` disposals
--- meet a retryable conflict. Every timer armed afterwards is recorded.
local function conflicting(conflicts, body, pinned)
	Steps.run_installing(function(world)
		world.retries = {}
		world.on.deadline = function(_, limit, expire)
			local item = World.owner()
			world.retries[#world.retries + 1] = { limit = limit, expire = expire, timer = item }
			return item
		end
		world.on.cleanup_with_disposition = function(_, _, out)
			if world.calls.cleanup_with_disposition <= conflicts then
				out[0] = 1
				return -1
			end
			world.native_closed, out[0] = true, 0
			return 0
		end
		body(world)
	end, pinned)
end

--- The retry timer expires, as the event loop would make it.
local function expire(world)
	local armed = world.retries[#world.retries]
	armed.expire()
	armed.timer.ack()
end

helpers.describe("Installation finish over a disposal conflict", function()
	helpers.it("retries after a delay and reports success once the folder is free", function()
		conflicting(1, function(world)
			local operation = Steps.finish(world, false)
			helpers.assert_eq(operation:is_settled(), false)
			helpers.assert_eq(#world.retries, 1)
			helpers.assert_eq(world.retries[1].limit, world.now + 250)
			expire(world)
			helpers.assert_eq(world.finished, { { ok = true } })
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(world.factory.artifact_settled(world.brand), true)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 2)
		end)
	end)

	helpers.it("marks the folder it gives up for the next start", function()
		conflicting(100, function(world)
			local Abandoned = require("updater.engine.archive_abandoned")
			local mark, marked = Abandoned.mark, {}
			Abandoned.mark = function(path, name) marked[#marked + 1] = { path, name }; return true end
			local ok, err = pcall(function()
				Steps.finish(world, false)
				for _ = 1, 3 do expire(world) end
			end)
			Abandoned.mark = mark
			assert(ok, err)
			helpers.assert_eq(marked, { { World.DISPLAY, World.BASENAME } })
		end)
	end)

	helpers.it("waits further each time, then finishes with a named failure", function()
		conflicting(100, function(world)
			local heard = 0
			local operation = Steps.finish(world, false)
			operation:on_settled(function() heard = heard + 1 end)
			for _, delay in ipairs({ 250, 1000, 4000 }) do
				helpers.assert_eq(world.retries[#world.retries].limit, world.now + delay)
				helpers.assert_eq(operation:is_settled(), false)
				expire(world)
			end
			helpers.assert_eq(world.finished, { { ok = false, detail = "archive cleanup conflict" } })
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(heard, 1)
			helpers.assert_eq(#world.retries, 3)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 4)
			helpers.assert_nil(world.calls.dispose_unpublished, "nothing the library kept is released")
			helpers.assert_eq(world.factory.artifact_settled(world.brand), false)
			helpers.assert_eq(world.factory.install_current(world.token), false)
		end)
	end)
end)

helpers.describe("Installation finish retries given up or refused", function()
	helpers.it("spends no retry on a cancellation received while it waits", function()
		conflicting(100, function(world)
			local operation = Steps.finish(world, false)
			operation:cancel()
			operation:cancel()
			helpers.assert_eq(#world.retries, 1)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			helpers.assert_eq(#world.finished, 0)
		end)
	end)

	helpers.it("fails at once when no retry timer can be armed", function()
		for _, refused in ipairs({ function() return { started = false } end,
			function() return nil end, function() error("no timer") end }) do
			conflicting(100, function(world)
				world.on.deadline = refused
				local operation = Steps.finish(world, false)
				helpers.assert_eq(operation:is_settled(), true)
				helpers.assert_eq(world.finished, { { ok = false, detail = "archive cleanup conflict" } })
				helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			end)
		end
	end)

	helpers.it("ends when a retry is refused with no further retry", function()
		conflicting(1, function(world)
			world.on.dispose_unpublished = function() return -1 end
			local operation = Steps.finish(world, false)
			expire(world)
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(world.finished, { { ok = false, detail = "archive cleanup conflict" } })
			helpers.assert_eq(#world.retries, 1)
		end)
	end)

	helpers.it("retries the same way for the pinned installation", function()
		conflicting(1, function(world)
			Steps.finish(world, false)
			expire(world)
			helpers.assert_eq(world.finished, { { ok = true } })
		end, true)
	end)
end)

helpers.describe("Installation finish retry pace and report", function()
	helpers.it("waits its first delay when the master had already met the conflict", function()
		conflicting(100, function(world)
			world.master.listener()
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			Steps.finish(world, false)
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			helpers.assert_eq(world.retries[1].limit, world.now + 250)
		end, true)
	end)

	helpers.it("waits its first delay when it was asked while the conflict was being met", function()
		conflicting(100, function(world)
			local conflict, operation = world.on.cleanup_with_disposition, nil
			world.on.cleanup_with_disposition = function(...)
				world.on.cleanup_with_disposition = conflict
				operation = Steps.finish(world, false)
				return conflict(...)
			end
			world.master.listener()
			helpers.assert_eq(#world.retries, 0)
			operation:cancel()
			helpers.assert_eq(world.calls.cleanup_with_disposition, 1)
			helpers.assert_eq(world.retries[1].limit, world.now + 250)
		end, true)
	end)

	helpers.it("names itself and its retries in the log when it gives up", function()
		local Logger = require("core.logger.engine.shim")
		local error_line, said = Logger.error, {}
		Logger.error = function(tag, message, ...) said[#said + 1] = { tag, string.format(message, ...) } end
		local ok, problem = pcall(conflicting, 100, function(world)
			Steps.finish(world, false)
			for _ = 1, 3 do expire(world) end
		end)
		Logger.error = error_line
		assert(ok, problem)
		helpers.assert_eq(said, { { "updater.engine.archive_output",
			"Archive disposal refused after 3 retries: archive cleanup conflict." } })
	end)
end)
