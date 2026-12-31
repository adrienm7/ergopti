--- tests/unit/ai/engine/prediction/engine_output/test_engine_d_interrupted_endings.lua

--- ==============================================================================
--- MODULE: Engine Runtime, Endings That Were Interrupted
--- DESCRIPTION:
--- A port that raises or refuses can stop an ending halfway: a shutdown that
--- never reached the managed runtime, a timer that did not stop. What was
--- already ended stays ended, and an offer made meanwhile is left alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Offers = require("tests.support.ai.engine.output.offers_world")
local Runtime = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")

local ORIGIN = "http://ollama"

--- Shuts the engine down while its enable admission raises, before the managed
--- runtime is reached.
--- @param world table
local function interrupted_shutdown(world)
	world.on_admission_cancel = function() error("admission lost") end
	local finished = pcall(world.engine.shutdown_runtime)
	world.on_admission_cancel = nil
	helpers.assert_eq(finished, false, "the fixture's interruption")
	helpers.assert_eq(world.engine.can_configure_local_servers(), false, "the engine is closed all the same")
end

helpers.describe("engine runtime: a shutdown interrupted halfway", function()
	helpers.it("gives no receipt to a request that was being prepared", function()
		Runtime.with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(type(world.engine.capture_runtime_response()), "table")
			world.on_capture = function() interrupted_shutdown(world); return { app = true } end
			local stops = world.stops
			helpers.assert_nil(world.engine.capture_runtime_response())
			helpers.assert_eq(world.stops, stops, "the managed runtime was never reached")
		end)
	end)

	helpers.it("asks the managed runtime nothing more about an earlier receipt", function()
		Runtime.with_engine({ enabled = false }, function(world)
			world.build_owner()
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(world.engine.runtime_response_current(receipt, ORIGIN), true)
			helpers.assert_eq(world.response.origin, ORIGIN)
			interrupted_shutdown(world)
			world.response = nil
			helpers.assert_eq(world.engine.runtime_response_current(receipt, ORIGIN), false)
			helpers.assert_nil(world.response)
		end)
	end)
end)

helpers.describe("engine runtime: a settings change interrupted halfway", function()
	helpers.it("copies nothing until the typing pause that did not stop is quieted", function()
		Offers.with_engine(nil, function(world)
			local cancel, refusals = world.scheduler.cancel, 0
			world.scheduler.cancel = function(timer)
				if refusals < 1 then refusals = refusals + 1; return false end
				return cancel(timer)
			end
			world.engine.on_char(" ", "Bonjour ", { app_id = "editor" })
			local owner = Core.settled_owner()
			helpers.assert_eq(world.engine.acquire_configuration(owner), true)
			helpers.assert_eq(world.engine.quiesce_configuration(owner), false)
			helpers.assert_eq(refusals, 1)
			helpers.assert_nil(world.engine.configuration_snapshot(owner))
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
			helpers.assert_eq(world.engine.configuration_snapshot(owner), { enabled = true })
		end)
	end)

	helpers.it("a published API selection is not finished again, whoever holds the configuration", function()
		Runtime.with_engine({ prefs = { [Runtime.BACKEND] = "api" } }, function(world)
			local acquire, holder = world.engine.acquire_configuration, nil
			world.engine.acquire_configuration = function(owner) holder = owner; return acquire(owner) end
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
			helpers.assert_eq(acquire(holder), true)
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), false)
			helpers.assert_eq(world.engine.can_configure_local_servers(), false, "the configuration stays held")
		end)
	end)
end)

helpers.describe("engine offers: what an ending leaves to others", function()
	helpers.it("a privacy refusal leaves the offer made while it was asked", function()
		Offers.with_engine(nil, function(world)
			world.offer_translation()
			world.on_guard = function()
				world.on_guard = nil
				world.offer(1)
				world.private = true
			end
			helpers.assert_eq(Offers.accept(world, 1), false)
			helpers.assert_eq(#world.replaces, 0, "nothing is written")
			helpers.assert_contains(world.offered(), Offers.WORDS[1])
			helpers.assert_not_nil(world.shown, "the newer offer stays on screen")
		end)
	end)

	helpers.it("an accepted translation is recorded as chosen, whoever observes the output", function()
		for _, observed in ipairs({ false, true }) do
			local offered
			local init = { on_offer = function(context) offered = context end }
			if not observed then init.on_output = false end
			Offers.with_engine({ init = init }, function(world)
				world.offer_translation()
				helpers.assert_eq(Offers.accept(world, 1), true)
				helpers.assert_eq(world.completed, { { true } })
				helpers.assert_eq(offered.acceptance.chosen_index, 1, tostring(observed))
			end)
		end
	end)
end)
