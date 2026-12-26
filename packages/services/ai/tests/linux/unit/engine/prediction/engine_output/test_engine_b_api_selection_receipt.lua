--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_api_selection_receipt.lua

--- ==============================================================================
--- MODULE: Engine Runtime, The Life Of An API Selection Receipt
--- DESCRIPTION:
--- A receipt holds the configuration until an acknowledged commit or rollback.
--- A committed one stays current, a rolled back one is spent, and a stale one
--- is refused before the caller's own source check runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local with_engine, BACKEND = World.with_engine, World.BACKEND

local API = { prefs = { [BACKEND] = "api" } }

helpers.describe("engine runtime: the life of an API selection receipt", function()
	helpers.it("stays current once its commit is acknowledged, and is finished once", function()
		with_engine(API, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true)
			helpers.assert_eq(world.engine.finish_api_selection(receipt, false, true), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true)
		end)
	end)

	helpers.it("is spent by a rollback", function()
		with_engine(API, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, false, true), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false)
		end)
	end)

	helpers.it("keeps the configuration while the publication is unknown or misreported", function()
		with_engine(API, function(world)
			local receipt = world.engine.begin_api_selection()
			for _, call in ipairs({ { true, false }, { "yes", true }, { true, "yes" } }) do
				helpers.assert_eq(world.engine.finish_api_selection(receipt, call[1], call[2]), false)
				helpers.assert_eq(world.engine.begin_api_selection(), nil, "the gate is still held")
			end
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true)
		end)
	end)

	helpers.it("refuses to finish a receipt it never issued", function()
		with_engine(API, function(world)
			world.engine.begin_api_selection()
			for _, forged in ipairs({ {}, "receipt" }) do
				helpers.assert_eq(world.engine.finish_api_selection(forged, true, true), false)
				helpers.assert_eq(world.engine.api_selection_is_current(forged), false)
			end
		end)
	end)

	helpers.it("runs no source check for a receipt an earlier pause made stale", function()
		with_engine(API, function(world)
			local receipt = world.engine.begin_api_selection()
			world.engine.on_pause_change(false)
			local checks = 0
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function()
				checks = checks + 1
				return true
			end), false)
			helpers.assert_eq(checks, 0)
		end)
	end)

	helpers.it("a backend change stops when its admission restarts the runtime", function()
		with_engine(nil, function(world)
			local phases = {}
			helpers.assert_eq(world.engine.set_backend("api", function(phase)
				phases[#phases + 1] = phase
				world.engine.stop_runtime()
				return true
			end), false)
			helpers.assert_eq(phases, { "before" })
			helpers.assert_eq(world.preferences.get_many({ BACKEND })[BACKEND], "ollama")
		end)
	end)
end)
