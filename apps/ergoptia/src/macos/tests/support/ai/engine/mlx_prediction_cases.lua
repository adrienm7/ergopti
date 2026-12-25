--- tests/support/ai/engine/mlx_prediction_cases.lua

--- ==============================================================================
--- MODULE: Shared cases — predictions of one MLX answer
--- DESCRIPTION:
--- A plain POST and a stream parse their text the same way. Each suite registers
--- these cases over its own transport, inside its own describe block.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local M = {}

--- Registers the reading cases both transports share.
--- @param predictions function (world, request, text) returning the typed texts and the counters.
--- @param summary string Log line announcing two results.
function M.reading(predictions, summary)
	helpers.it("corrects against the tail it was given", function()
		World.inference(function(world)
			helpers.assert_eq(predictions(world, { system = "REWRITE:", full = "Hi. jd", tail = "jd" },
				"REWRITE: jeudi"), { "jeudi" })
			helpers.assert_eq(world.successes[1][1][1].deletes, 2)
		end)
	end)

	helpers.it("keeps one prediction of a separated answer that is not a batch", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { count = 3 }, "one\n===\ntwo")
			helpers.assert_eq({ typed, stats }, { { " one" }, { candidates = 1, kept = 1 } })
		end)
	end)

	helpers.it("splits a batch, skips an unusable block and drops a repeated one", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { batch = true, count = 3 }, "one===http://x===one===two")
			helpers.assert_eq({ typed, stats }, { { " one", " two" }, { candidates = 3, kept = 2, duplicates = 1 } })
			helpers.assert_true(world.logged_exactly("debug", summary))
		end)
	end)

	helpers.it("stops at the requested count", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { batch = true, count = 2 }, "one===two===three")
			helpers.assert_eq({ typed, stats.candidates }, { { " one", " two" }, 2 })
		end)
	end)
end

--- Checks the one metrics record of a corrected answer and returns its prompt.
--- @param world table
--- @return table prompt
function M.recorded_prompt(world)
	local entry = world.metrics[1]
	helpers.assert_eq({ #world.metrics, entry.n, entry[1], entry[3] }, { 1, 4, "jd", nil })
	helpers.assert_true(rawequal(entry[2], world.successes[1][1]))
	return entry[4]
end

return M
