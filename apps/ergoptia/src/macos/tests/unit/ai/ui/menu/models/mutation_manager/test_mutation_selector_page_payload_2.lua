--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_payload_2.lua

--- ==============================================================================
--- MODULE: Model Selector Page Payload Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: payload. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, checking = Kit.eq, Kit.checking





helpers.describe("model selector page: refusal and probe in flight", function()
	helpers.it("keeps a recheck that ran before its scheduler refused it", function()
		Fixture.with({}, function(f)
			checking(f)
			f.defer_hook = function(fn)
				f.defer_hook = nil
				fn()
				Fixture.build(f)
				return false
			end
			Fixture.build(f)
			eq(#f.deferred, 2)
			f.deferred[2].fn()
			eq(Fixture.count(f, "refresh"), 2, "the newer recheck survives the older refusal")
		end)
	end)

	helpers.it("states the MTPLX server starting on its row only", function()
		Fixture.with({}, function(f)
			f.mtp.packs[Fixture.MTP_REPO] = true
			eq(Fixture.row(Fixture.build(f), "mtplx", "A").hint_key, nil)
			eq(Fixture.act(f, { action = "select_model", backend = "mtplx", name = "A" }), true)
			local payload = Fixture.build(f)
			eq(Fixture.row(payload, "mtplx", "A").hint_key, "model_browser.hint_mtplx_starting")
			eq(Fixture.row(payload, "mlx", "A").hint_key, nil)
			eq(payload.active, "A")
			eq(payload.backend, "ollama")
		end)
	end)

	helpers.it("shows the served MTPLX row as active while the API backend serves it", function()
		Fixture.with({}, function(f)
			f.catalogue = { { families = { { models = {
				{ name = "Other", urls = { mtplx = "https://huggingface.co/org/Other" } },
				{ name = "Served", urls = { mtplx = "https://huggingface.co/org/Served", ollama = "https://ollama.com/library/s" } },
			} } } } }
			f.mtp.packs["org/Served"] = true
			eq(Fixture.act(f, { action = "select_model", backend = "mtplx", name = "Served" }), true)
			f.mtp.starts[1].on_ready(true, nil, { model_id = "served" })
			f.state.llm_backend, f.state.llm_model = "api", "stored"
			local payload = Fixture.build(f)
			eq(payload.backend, "mtplx")
			eq(payload.active, "Served")
			f.state.llm_backend, f.state.llm_model = "ollama", "stored"
			payload = Fixture.build(f)
			eq(payload.backend, "ollama")
			eq(payload.active, "stored")
		end)
	end)

	helpers.it("keeps a pending download marked on its row only", function()
		Fixture.with({}, function(f)
			eq(Fixture.act(f, { action = "download_model", backend = "ollama", name = "B" }), true)
			local payload = Fixture.build(f)
			eq(Fixture.row(payload, "ollama", "B").pending, "download")
			eq(Fixture.row(payload, "ollama", "B").progress, nil)
			eq(Fixture.row(payload, "mlx", "B").pending, nil)
			eq(Fixture.row(payload, "ollama", "A").pending, nil)
		end)
	end)
end)
