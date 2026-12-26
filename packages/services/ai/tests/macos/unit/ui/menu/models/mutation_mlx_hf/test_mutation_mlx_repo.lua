--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_repo.lua

--- ==============================================================================
--- MODULE: MLX Repository Grammar Mutation Guards
--- DESCRIPTION:
--- Pins each clause of the HuggingFace `owner/model` grammar at its boundary.
--- ==============================================================================

local helpers = require("tests.helpers")
local repo = require("ai.ui.menu.models.manager_mlx_repo")

local accepted = {
	"o/m", "org/model", "Org_1.x-y/Model_2.5-b", "o/a.b-c_d",
	".o/m", "o./m", "-o/m", "o-/m", "o..p/m", "o--p/m", ".../m",
	"org/_model_", "org/" .. string.rep("a", 96), string.rep("o", 200) .. "/m",
}

local refused = {
	"", "org", "org/", "/model", "org//model", "a/b/c", "org /model", "org/mo del",
	"org/model\n", "\norg/model", "org/model;x", "o$g/model", "org/mod*l",
	"./model", "../model", "org/.", "org/..",
	"org/.model", "org/-model", "org/model.", "org/model-",
	"org/mo..del", "org/mo--del", "org/" .. string.rep("a", 97),
}

helpers.describe("MLX repository identifier grammar", function()
	for _, value in ipairs(accepted) do
		helpers.it("accepts " .. value, function()
			helpers.assert_eq(repo.is_valid(value), true)
		end)
	end

	for index, value in ipairs(refused) do
		helpers.it("refuses case " .. index, function()
			helpers.assert_eq(repo.is_valid(value), false, value)
		end)
	end

	helpers.it("refuses every non-string without raising", function()
		helpers.assert_eq(repo.is_valid(nil), false)
		helpers.assert_eq(repo.is_valid(12), false)
		helpers.assert_eq(repo.is_valid(true), false)
		helpers.assert_eq(repo.is_valid({}), false)
	end)
end)
