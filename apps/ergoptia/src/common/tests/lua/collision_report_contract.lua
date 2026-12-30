--- common/tests/lua/collision_report_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Collision Report Contract
--- DESCRIPTION:
--- Replays common/tests/corpus/hotstrings/collision_report_vectors.json through the
--- shared collision module on macOS and Linux: the line of the log, and what each
--- overridden and masked entry says. Windows replays it in test_collision_report.ahk.
--- ==============================================================================

local MIN_VECTORS = 10

--- @param helpers table Driver test helpers.
return function(helpers)
	local Collisions = require("hotstrings.engine.matcher.collisions")
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/hotstrings/collision_report_vectors.json"), "rb"))
	local corpus = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()

	helpers.describe("shared collision_report_vectors.json corpus", function()
		helpers.it("the corpus holds vectors (hotstring-collision-report)", function()
			helpers.assert_true(#corpus.vectors >= MIN_VECTORS, "got " .. #corpus.vectors)
		end)
		for _, vector in ipairs(corpus.vectors) do
			helpers.it(vector.id .. " (hotstring-collision-report)", function()
				local line, report = Collisions.report(vector.records)
				local expected = vector.expected
				helpers.assert_eq(line or "", expected.line, vector.description)
				local overrides, masks = {}, {}
				for index, entry in ipairs(report.overrides) do
					overrides[index] = { trigger = entry.trigger, winner = entry.winner, losers = entry.losers,
						reason = entry.reason }
				end
				for index, entry in ipairs(report.masks) do
					masks[index] = { trigger = entry.trigger, label = entry.label, hidden = entry.hidden,
						hidden_label = entry.hidden_label }
				end
				helpers.assert_eq(overrides, expected.overrides or {}, "overrides")
				helpers.assert_eq(masks, expected.masks or {}, "masks")
			end)
		end
	end)
end
