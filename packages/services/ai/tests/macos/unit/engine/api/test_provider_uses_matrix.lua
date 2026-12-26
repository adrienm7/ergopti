--- tests/unit/ai/engine/api/test_provider_uses_matrix.lua

--- ==============================================================================
--- MODULE: Remote Provider Uses Tests
--- DESCRIPTION:
--- Pins every format-by-use verdict of ai.engine.api.provider_uses and the
--- catalogue listing built from it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Uses = require("ai.engine.api.provider_uses")

-- Columns: prediction, system1, system2, vision
local MATRIX = {
	openai = { true, true, true, true },
	anthropic = { true, true, true, true },
	gemini = { true, true, true, true },
	perplexity_agent = { true, true, true, false },
	backboard = { true, true, true, false },
	decisions = { false, true, false, false },
}





-- =====================================
-- =====================================
-- ======= 1/ Verdicts and Lists =======
-- =====================================
-- =====================================

helpers.describe("provider uses", function()
	helpers.it("serves exactly the documented use of each format", function()
		local columns = { Uses.PREDICTION, Uses.SYSTEM1, Uses.SYSTEM2, Uses.VISION }
		helpers.assert_eq(columns, { "prediction", "system1", "system2", "vision" })
		for format, row in pairs(MATRIX) do
			for index, use in ipairs(columns) do
				helpers.assert_eq(Uses.format_serves(format, use), row[index], format .. "/" .. use)
			end
		end
	end)

	helpers.it("serves nothing for an unknown format or use", function()
		helpers.assert_eq(Uses.format_serves("smtp", "prediction"), false)
		helpers.assert_eq(Uses.format_serves(nil, "prediction"), false)
		helpers.assert_eq(Uses.format_serves("openai", "audio"), false)
	end)

	helpers.it("answers false for an unknown provider or catalogue", function()
		local providers = { a = { format = "openai" }, bad = "openai" }
		helpers.assert_eq(Uses.provider_serves(providers, "a", "vision"), true)
		helpers.assert_eq(Uses.provider_serves(providers, "missing", "vision"), false)
		helpers.assert_eq(Uses.provider_serves(providers, "bad", "vision"), false)
		helpers.assert_eq(Uses.provider_serves(nil, "a", "vision"), false)
	end)

	helpers.it("lists the serving providers in catalogue order", function()
		local providers = { z = { format = "openai" }, m = { format = "decisions" }, a = { format = "gemini" } }
		helpers.assert_eq(Uses.provider_ids({ "z", "m", "a" }, providers, "prediction"), { "z", "a" })
		helpers.assert_eq(Uses.provider_ids({ "a", "m", "z" }, providers, "system1"), { "a", "m", "z" })
		helpers.assert_eq(Uses.provider_ids(nil, providers, "system1"), {})
	end)
end)
