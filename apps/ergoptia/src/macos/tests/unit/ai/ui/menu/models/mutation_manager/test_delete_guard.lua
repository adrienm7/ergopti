--- tests/unit/ai/ui/menu/models/mutation_manager/test_delete_guard.lua

--- ==============================================================================
--- MODULE: Model Selector Refused Row Actions
--- DESCRIPTION:
--- A message the page offers no control for must do nothing: deletion of a row
--- without a button (an MTPLX pack used to delete the Ollama model), and any
--- action of a greyed backend.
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

helpers.describe("model selector page: blocked backends", function()
	helpers.it("runs no API row action while the configuration refuses writes", function()
		Fixture.with(nil, function(f)
			f.collected.entries = { { id = "e1", name = "P/m", model = "m", active = true } }
			f.collected.test_active = function() f.log("test_active") end
			f.read_only = "config.read_only"
			f.prompt_answer = { "button.ok", "other" }
			f.set_model_answer = true
			for _, id in ipairs({ "other_model", "test" }) do
				helpers.assert_eq(Fixture.act(f,
					{ action = "row_action", backend = "api", name = "P/m", id = id }), false, id)
			end
			helpers.assert_eq(Fixture.count(f, "prompt"), 0)
			helpers.assert_eq(Fixture.count(f, "test_active"), 0)
		end)
	end)
end)
