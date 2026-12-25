--- tests/unit/ai/engine/bootstrap/test_pause_owner_staging.lua

--- ==============================================================================
--- MODULE: Dependency Bootstrap Pause Owner Staging Timer
--- DESCRIPTION:
--- The staging timer is native and may refuse to start, to be observed or to stop.
--- Each refusal must fail the resume, leave no replay behind it, and block the next
--- stage or intent until the exact timer is gone.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.bootstrap_pause_owner_world")

--- Pauses one committed intent; the scenario resumes it.
local function paused(callback)
	World.run(function(controller, world)
		local token = World.committed(controller)
		world.owner.pause()
		callback(controller, world, token)
	end)
end

--- Asserts that a later resume still replays the intent.
local function assert_recovers(controller, world, token, message)
	world.cancel_answer, world.observe_answer = nil, nil
	helpers.assert_eq(world.owner.resume(), true, message)
	world.fire()
	helpers.assert_eq(#world.replays, 1, message)
	helpers.assert_not_nil(controller.capture(token), message)
end

helpers.describe("bootstrap staging timer acquisition", function()
	helpers.it("fails the resume when the timer did not start", function()
		for label, script in pairs({
			["uncommitted"] = function(handle) return handle, false end,
			["truthy commit"] = function(handle) return handle, 1 end,
			["called back while starting"] = function(handle) handle.callback(); return handle, true end,
			["already stopped"] = function(handle) handle.timer = nil; return handle, true end,
		}) do
			paused(function(controller, world, token)
				world.after = script
				helpers.assert_eq(world.owner.resume(), false, label)
				helpers.assert_eq(world.handles[1].timer, nil, label)
				world.fire(1)
				helpers.assert_eq(world.replays, {}, label)
				assert_recovers(controller, world, token, label)
			end)
		end
	end)

	helpers.it("logs what the refused start answered", function()
		paused(function(_, world)
			world.after = function(handle) return handle, "queued" end
			world.owner.resume()
			helpers.assert_contains(world.records[#world.records].text, "acquisition refused: queued.")
		end)
		paused(function(_, world)
			world.after = function(handle) return handle, false end
			world.owner.resume()
			local said = {}
			for _, record in ipairs(world.records) do said[#said + 1] = record.text end
			helpers.assert_contains(table.concat(said, "\n"), "acquisition refused: false.")
		end)
	end)

	helpers.it("fails the resume when no handle came back", function()
		for label, script in pairs({
			["throw"] = function() error("no timer") end,
			["thrown handle"] = function(handle) error(handle, 0) end,
			["nothing"] = function() return nil, true end,
		}) do
			paused(function(controller, world, token)
				world.after = script
				-- The adapter refuses to observe anything but a handle table.
				world.observe_answer = function(handle) return type(handle) == "table" end
				helpers.assert_eq(world.owner.resume(), false, label)
				helpers.assert_eq(world.replays, {}, label)
				helpers.assert_eq(world.cancels, {}, "no timer was acquired")
				assert_recovers(controller, world, token, label)
			end)
		end
	end)
end)

helpers.describe("bootstrap staging timer after its start", function()
	helpers.it("fails the resume when the timer cannot be observed", function()
		for label, answer in pairs({
			["false"] = function() return false end, ["truthy"] = function() return 1 end,
			["throw"] = function() error("no observer") end, ["thrown true"] = function() error(true, 0) end,
		}) do
			paused(function(controller, world, token)
				world.observe_answer = answer
				helpers.assert_eq(world.owner.resume(), false, label)
				helpers.assert_eq(world.cancels, { world.handles[1] }, label)
				helpers.assert_eq(World.errors(world), 1, label)
				world.fire(1)
				helpers.assert_eq(world.replays, {}, label)
				assert_recovers(controller, world, token, label)
			end)
		end
	end)

	helpers.it("fails the resume when the control state changed while the timer started", function()
		for label, change in pairs({
			["another epoch"] = function(world) world.epoch = 9 end,
			["unreadable"] = function(world) world.epoch = "unknown" end,
		}) do
			paused(function(controller, world, token)
				world.after = function(handle) change(world); return handle, true end
				helpers.assert_eq(world.owner.resume(), false, label)
				helpers.assert_eq(world.handles[1].timer, nil, label)
				world.epoch = 6
				assert_recovers(controller, world, token, label)
			end)
		end
	end)

	helpers.it("drops the stage of a token completed while the timer started", function()
		paused(function(controller, world, token)
			world.after = function(handle)
				world.completed = controller.complete(token)
				return handle, true
			end
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(world.completed, false, "the acquisition is still on the stack")
			helpers.assert_eq(world.handles[1].timer, nil)
			world.fire(1)
			helpers.assert_eq(world.replays, {})
			helpers.assert_nil(controller.current_for_test(), "the settled stage frees the completed token")
		end)
	end)

	helpers.it("never replays from an uncommitted timer that settles late", function()
		paused(function(controller, world, token)
			world.after = function(handle) return handle, false end
			world.cancel_answer = function() return false end
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(world.owner.resume(), false, "the live timer blocks its successor")
			helpers.assert_eq(#world.delays, 1)
			world.settle(world.handles[1])
			helpers.assert_eq(world.replays, {})
			helpers.assert_eq(controller.current_for_test(), token)
			assert_recovers(controller, world, token)
		end)
	end)
end)

helpers.describe("bootstrap staging timer cancellation", function()
	local REFUSALS = {
		["false"] = function() return false end, ["truthy"] = function() return 1 end,
		["throw"] = function() error("busy") end, ["thrown true"] = function() error(true, 0) end,
	}

	helpers.it("reports a pause whose stage did not stop, and retries it", function()
		for label, refusal in pairs(REFUSALS) do
			paused(function(controller, world, token)
				world.owner.resume()
				world.cancel_answer = refusal
				helpers.assert_eq(world.owner.pause(), false, label)
				helpers.assert_eq(world.quiesced, 3, "the work is quiesced even so")
				helpers.assert_eq(world.owner.resume(), false, label)
				helpers.assert_eq(World.errors(world), 2, label)
				world.cancel_answer = nil
				helpers.assert_eq(world.owner.pause(), true, label)
				helpers.assert_eq(world.replays, {}, label)
				assert_recovers(controller, world, token, label)
			end)
		end
	end)
end)

helpers.describe("bootstrap staging timer of a completed intent", function()
	helpers.it("blocks a new intent until the stage of the completed one is gone", function()
		paused(function(controller, world, token)
			world.owner.resume()
			world.cancel_answer = function() return false end
			helpers.assert_eq(controller.complete(token), false)
			helpers.assert_nil(controller.begin())
			helpers.assert_eq(controller.is_committed(token), false)
			world.settle(world.handles[1])
			helpers.assert_eq(world.replays, {})
			helpers.assert_eq(world.failures, {})
			helpers.assert_not_nil(controller.begin())
		end)
	end)

	helpers.it("refuses to resume over the live stage of a completed intent", function()
		paused(function(controller, world, token)
			world.owner.resume()
			world.cancel_answer = function() return false end
			controller.complete(token)
			local quiesced = world.quiesced
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(world.quiesced, quiesced, "the stage is joined before the work")
		end)
	end)

	helpers.it("does not free an intent begun while the completed one's stage stopped", function()
		paused(function(controller, world, token)
			world.owner.resume()
			local successor
			world.on_cancel = function()
				controller.complete(token)
				successor = controller.begin()
			end
			helpers.assert_eq(controller.complete(token), true)
			helpers.assert_not_nil(successor)
			helpers.assert_eq(controller.current_for_test(), successor)
		end)
	end)

	helpers.it("completes the intent on a retry once its stage stops", function()
		paused(function(controller, world, token)
			world.owner.resume()
			world.cancel_answer = function() return false end
			helpers.assert_eq(controller.complete(token), false)
			world.observe_answer, world.cancel_answer = nil, function(handle) handle.timer = nil; return true end
			helpers.assert_eq(controller.complete(token), true)
			helpers.assert_not_nil(controller.begin())
		end)
	end)

	helpers.it("keeps a paused intent owned when its cancelled stage settles late", function()
		paused(function(controller, world, token)
			world.owner.resume()
			world.cancel_answer = function() return false end
			world.owner.pause()
			world.settle(world.handles[1])
			helpers.assert_eq(controller.current_for_test(), token)
			local cancels = #world.cancels
			assert_recovers(controller, world, token)
			helpers.assert_eq(#world.cancels, cancels, "a settled stage is not cancelled again")
		end)
	end)
end)
