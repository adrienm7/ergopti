--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_refused_replacement_retried.lua

--- ==============================================================================
--- MODULE: Engine Offers, Retrying A Refused Translation From Its Refusal
--- DESCRIPTION:
--- A completion callback told of a refused replacement can accept the offer
--- again before the first call returns. The first call's way out must leave the
--- second replacement pending, or that replacement is refused when it commits.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")

local with_engine = World.with_engine

helpers.describe("engine offers: a translation retried from its own refusal", function()
	helpers.it("keeps the second replacement authorized after the first returns", function()
		with_engine(nil, function(world)
			world.offer_translation()
			local calls = 0
			world.on_replace = function(callback)
				calls = calls + 1
				if calls == 1 then
					callback(false)
					return false
				end
				return true
			end
			local second = {}
			world.engine.accept(1, function(committed)
				helpers.assert_eq(committed, false)
				world.engine.accept(1, function(result) second[#second + 1] = result end)
			end)
			helpers.assert_eq(#world.replaces, 2)
			helpers.assert_eq(world.replaces[2].authorized(), true)
			world.replaces[2].callback(true)
			helpers.assert_eq(second, { true })
		end)
	end)
end)
