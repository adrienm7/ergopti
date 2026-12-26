--- tests/unit/ai/ui/menu/profiles/test_label_fallbacks.lua

--- ==============================================================================
--- MODULE: Profile Label Count Fallbacks
--- DESCRIPTION:
--- The count a label shows comes from the engine default when the setting is
--- unusable, and from one when the engine declares none.
--- ==============================================================================

local helpers = require("tests.helpers")

local function with_label(engine, scenario)
	helpers.with_fresh_modules({ "ai.ui.menu.profile_label", "ai.engine" }, function()
		package.loaded["ai.engine"] = engine
		scenario(require("ai.ui.menu.profile_label"))
	end)
end

helpers.describe("profile label count fallbacks", function()
	helpers.it("takes the engine default for an unusable count", function()
		with_label({ DEFAULT_STATE = { llm_num_predictions = 4 } }, function(label)
			helpers.assert_eq(label.format("{n} item{s}", nil), "4 items")
			helpers.assert_eq(label.format("{n} item{s}", "x"), "4 items")
		end)
	end)

	helpers.it("shows one when the engine declares no default", function()
		for _, engine in ipairs({ {}, { DEFAULT_STATE = {} } }) do
			with_label(engine, function(label)
				helpers.assert_eq(label.format("{n} item{s}", nil), "1 item")
			end)
		end
	end)

	helpers.it("returns a single value, even for a label with two placeholders", function()
		with_label({ DEFAULT_STATE = { llm_num_predictions = 2 } }, function(label)
			helpers.assert_eq(select("#", label.format("{n}{s}", 3)), 1)
			helpers.assert_eq(label.format("{n}{s}", 3), "3s")
		end)
	end)
end)
