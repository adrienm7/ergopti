--- tests/unit/ai/ui/menu/models/mutation_manager/test_delete_guard.lua

--- ==============================================================================
--- MODULE: Model Selector Deletion Guard
--- DESCRIPTION:
--- A row the page offers no deletion for must delete nothing, whatever message
--- reaches the handler: an MTPLX pack used to delete the Ollama model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")

helpers.describe("model selector page: undeletable rows", function()
	helpers.it("deletes no model for an installed MTPLX pack", function()
		Fixture.with(nil, function(f)
			f.mtp.packs[Fixture.MTP_REPO] = true
			f.installed = { ollama = { A = true }, mlx = { A = true } }
			f.alert_answer, f.delete_answer = "button.delete", true
			local row = Fixture.row(Fixture.build(f), "mtplx", "A")
			helpers.assert_eq(row.installed, true)
			helpers.assert_eq(row.deletable, false)
			helpers.assert_eq(Fixture.act(f, { action = "delete_model", backend = "mtplx", name = "A" }), false)
			helpers.assert_eq(Fixture.count(f, "delete_ollama_model"), 0)
			helpers.assert_eq(Fixture.count(f, "delete_mlx_model"), 0)
			helpers.assert_eq(Fixture.count(f, "alert"), 0)
		end)
	end)
end)
