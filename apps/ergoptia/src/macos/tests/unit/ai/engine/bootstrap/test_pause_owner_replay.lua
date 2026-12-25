--- tests/unit/ai/engine/bootstrap/test_pause_owner_replay.lua

--- ==============================================================================
--- MODULE: Dependency Bootstrap Pause Owner Replay
--- DESCRIPTION:
--- A pause that interrupts a committed bootstrap owes one replay, after the exact
--- resume it belongs to is public. These cases walk the staging timer through its
--- refusals and re-entries and count the replays the checker receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.bootstrap_pause_owner_world")

--- Pauses one committed intent and resumes it up to its staging timer.
local function staged(callback)
	World.run(function(controller, world)
		local token, authorization = World.committed(controller)
		helpers.assert_eq(world.owner.pause(), true)
		world.epoch = 6
		helpers.assert_eq(world.owner.resume(), true)
		helpers.assert_eq(world.delays, { 0 })
		helpers.assert_eq(world.replays, {})
		callback(controller, world, token, authorization)
	end)
end

--- Asserts that the intent is still owed: the next resume replays it once.
local function assert_owed(controller, world, token)
	local replayed = #world.replays
	world.replay, world.cancel_answer, world.observe_answer = true, nil, nil
	world.paused, world.pending = false, false
	helpers.assert_eq(controller.is_committed(token), true)
	helpers.assert_eq(world.owner.resume(), true)
	world.fire()
	helpers.assert_eq(#world.replays, replayed + 1)
	helpers.assert_not_nil(controller.capture(token))
end

helpers.describe("bootstrap pause owner replay", function()
	helpers.it("replays the committed intent once under the resumed epoch", function()
		staged(function(controller, world, token, authorization)
			world.replay = function()
				world.authorized = controller.capture(token)
				return true
			end
			world.fire()
			helpers.assert_eq(world.replays, { { n = 2, token, 6 } })
			helpers.assert_not_nil(world.authorized, "the replay runs with a live authorization")
			helpers.assert_eq(controller.capture(token), world.authorized)
			helpers.assert_eq(controller.is_current(token, authorization), false,
				"work started before the pause must stay fenced")
			helpers.assert_eq(world.owner.resume(), true)
			helpers.assert_eq(#world.delays, 1, "a paid replay is not owed again")
			helpers.assert_eq(World.errors(world), 0)
		end)
	end)

	helpers.it("pauses and resumes without any intent", function()
		World.run(function(_, world)
			helpers.assert_eq(world.owner.pause(), true)
			helpers.assert_eq(world.owner.resume(), true)
			helpers.assert_eq(world.quiesced, 2, "retained work is joined even so")
			helpers.assert_eq(world.delays, {})
		end)
	end)

	helpers.it("owes nothing for an intent that never committed", function()
		World.run(function(controller, world)
			controller.begin()
			world.owner.pause()
			helpers.assert_eq(world.owner.resume(), true)
			helpers.assert_eq(world.delays, {})
		end)
	end)

	helpers.it("owes nothing for a committed intent that no pause interrupted", function()
		World.run(function(controller, world)
			World.committed(controller)
			helpers.assert_eq(world.owner.resume(), true)
			helpers.assert_eq(world.delays, {})
			helpers.assert_eq(world.quiesced, 1)
		end)
	end)

	helpers.it("keeps one owed replay across repeated pauses", function()
		World.run(function(controller, world)
			local token = World.committed(controller)
			world.owner.pause()
			world.owner.pause()
			world.owner.resume()
			world.fire()
			helpers.assert_eq(#world.replays, 1)
			helpers.assert_not_nil(controller.capture(token))
		end)
	end)
end)

helpers.describe("bootstrap pause owner resume publication", function()
	helpers.it("waits for the native stop of the fired timer", function()
		staged(function(_, world)
			world.handles[1].callback()
			helpers.assert_eq(world.replays, {})
			world.settle(world.handles[1])
			helpers.assert_eq(#world.replays, 1)
			world.handles[1].callback()
			helpers.assert_eq(#world.replays, 1)
		end)
	end)

	helpers.it("stages again while the resume is not public yet", function()
		staged(function(_, world)
			world.pending = true
			world.fire(1)
			helpers.assert_eq(world.delays, { 0, 0 })
			world.paused = true
			world.fire(2)
			helpers.assert_eq(world.delays, { 0, 0, 0 }, "an open transition is awaited whatever it leaves")
			world.paused, world.pending = false, false
			world.fire(3)
			helpers.assert_eq(#world.replays, 1)
		end)
	end)

	helpers.it("parks the intent when the resume was rolled back to a pause", function()
		staged(function(controller, world, token)
			world.paused = true
			world.fire()
			helpers.assert_eq(world.replays, {})
			helpers.assert_eq(world.failures, {})
			helpers.assert_eq(#world.delays, 1)
			assert_owed(controller, world, token)
		end)
	end)

	helpers.it("revokes the token of an intent that failed outside a replay", function()
		staged(function(_, world, token, authorization)
			local parked = token.authorization
			world.epoch = 7
			world.fire()
			helpers.assert_eq(token.authorized, false)
			helpers.assert_true(token.authorization ~= authorization, "work started before the pause must stay fenced")
			helpers.assert_true(token.authorization ~= parked)
		end)
	end)

	helpers.it("fails the intent when its resume epoch is lost", function()
		for label, epoch in pairs({ ["another epoch"] = 7, ["unreadable"] = function() error("x") end }) do
			staged(function(controller, world, token)
				world.epoch = epoch
				world.fire()
				helpers.assert_eq(world.replays, {}, label)
				helpers.assert_eq(world.failures, { { n = 2, token, "resume stage lost its exact epoch" } }, label)
				helpers.assert_nil(controller.current_for_test(), label)
				helpers.assert_eq(token.cancelled, true, label)
				helpers.assert_eq(World.errors(world), 1, label)
			end)
		end
	end)
end)

helpers.describe("bootstrap pause owner refused replay", function()
	local REFUSALS = {
		["false"] = false, ["truthy"] = 1, ["throw"] = function() error("no replay") end,
		["thrown true"] = function() error(true, 0) end,
	}

	helpers.it("hands the refused intent to the checker and frees the backend", function()
		for label, refusal in pairs(REFUSALS) do
			staged(function(controller, world, token)
				world.replay = refusal
				world.replay_failure = function() world.refused_authorization = token.authorization; return true end
				world.fire()
				-- The Ollama checker compares these two fields of a token it kept.
				helpers.assert_eq(token.authorized, false, label)
				helpers.assert_true(token.authorization ~= world.refused_authorization, label)
				helpers.assert_eq(world.failures, { { n = 2, token, "replay refused" } }, label)
				helpers.assert_nil(controller.current_for_test(), label)
				helpers.assert_eq(controller.is_committed(token), false, label)
				helpers.assert_not_nil(controller.begin(), label)
			end)
		end
	end)

	helpers.it("keeps the intent owed and revoked while the checker does not take it", function()
		for label, refusal in pairs(REFUSALS) do
			staged(function(controller, world, token)
				local during
				world.replay = function() during = controller.capture(token); return false end
				world.replay_failure = refusal
				world.fire()
				helpers.assert_eq(controller.current_for_test(), token, label)
				helpers.assert_nil(controller.capture(token), label)
				helpers.assert_eq(World.errors(world), 2, label)
				assert_owed(controller, world, token)
				helpers.assert_eq(controller.is_current(token, during), false, "a refused replay must stay fenced")
			end)
		end
	end)

	helpers.it("keeps the intent when the checker supplied no failure hook", function()
		World.run(function(controller, world)
			local token = World.committed(controller)
			world.owner.pause()
			world.owner.resume()
			world.fire()
			helpers.assert_eq(controller.current_for_test(), token)
			helpers.assert_eq(controller.is_committed(token), true)
		end, { options = { owner_name = "bare", replay = function() return false end } })
	end)

	helpers.it("asks the checker nothing when the replay completed the token itself", function()
		staged(function(controller, world, token)
			world.replay = function() controller.complete(token); return false end
			world.fire()
			helpers.assert_eq(world.failures, {})
			helpers.assert_nil(controller.current_for_test())
		end)
	end)

	helpers.it("does not free a successor begun by the failure hook", function()
		staged(function(controller, world, token)
			local successor
			world.replay = false
			world.replay_failure = function()
				controller.complete(token)
				successor = controller.begin()
				return true
			end
			world.fire()
			helpers.assert_not_nil(successor)
			helpers.assert_eq(controller.current_for_test(), successor)
		end)
	end)
end)

helpers.describe("bootstrap pause owner nested pause", function()
	helpers.it("owes a new replay when the replay itself was paused", function()
		staged(function(controller, world, token)
			world.replay = function() world.owner.pause(); return true end
			world.fire()
			helpers.assert_nil(controller.capture(token))
			assert_owed(controller, world, token)
		end)
	end)

	helpers.it("keeps the replay owed when admission closed during it", function()
		for field, value in pairs({ pending = true, epoch = 8 }) do
			staged(function(controller, world, token)
				world.replay = function() world[field] = value; return true end
				world.fire()
				assert_owed(controller, world, token)
			end)
		end
	end)

	helpers.it("cancels the staged replay when the script pauses again", function()
		staged(function(controller, world, token)
			helpers.assert_eq(world.owner.pause(), true)
			helpers.assert_eq(world.cancels, { world.handles[1] })
			world.fire(1)
			helpers.assert_eq(world.replays, {})
			assert_owed(controller, world, token)
			helpers.assert_eq(#world.replays, 1)
		end)
	end)

	helpers.it("keeps the stage of a resume that ran while the old stage stopped", function()
		staged(function(_, world)
			world.on_cancel = function() world.resumed = world.owner.resume() end
			world.owner.pause()
			helpers.assert_eq(world.resumed, true)
			helpers.assert_eq(#world.delays, 2)
			world.fire(2)
			helpers.assert_eq(#world.replays, 1)
		end)
	end)

	helpers.it("refuses a stage that a pause interrupted during its acquisition", function()
		World.run(function(controller, world)
			local token = World.committed(controller)
			world.owner.pause()
			world.after = function(handle)
				world.nested = world.owner.pause()
				return handle, true
			end
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(world.nested, false, "the acquisition is still on the stack")
			helpers.assert_contains(world.records[1].text, "cancellation joined acquisition")
			helpers.assert_eq(world.handles[1].timer, nil)
			world.fire(1)
			helpers.assert_eq(world.replays, {})
			assert_owed(controller, world, token)
		end)
	end)
end)

helpers.describe("bootstrap pause owner quiescence", function()
	local REFUSALS = {
		["false"] = false, ["truthy"] = 1, ["throw"] = function() error("task alive") end,
		["thrown true"] = function() error(true, 0) end,
	}

	helpers.it("reports a pause and a resume whose work did not settle", function()
		for label, refusal in pairs(REFUSALS) do
			World.run(function(controller, world)
				local token = World.committed(controller)
				world.quiesce = refusal
				helpers.assert_eq(world.owner.pause(), false, label)
				helpers.assert_eq(world.owner.resume(), false, label)
				helpers.assert_eq(world.delays, {}, "no replay over live work")
				helpers.assert_eq(World.errors(world), 2, label)
				world.quiesce = true
				assert_owed(controller, world, token)
			end)
		end
	end)

	helpers.it("refuses a resume whose epoch cannot be read", function()
		World.run(function(controller, world)
			local token = World.committed(controller)
			world.owner.pause()
			world.epoch = "unknown"
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(world.delays, {})
			world.epoch = 6
			assert_owed(controller, world, token)
		end)
	end)
end)
