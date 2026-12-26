--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_actions_2.lua

--- ==============================================================================
--- MODULE: Model Selector Page Actions Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: actions. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, same, download, count, calls, lines = Kit.eq, Kit.same, Kit.download, Kit.count, Kit.calls, Kit.lines
local with, select_row, row_action, all_installed, api_setup, mtplx_catalogue = Kit.with, Kit.select_row, Kit.row_action, Kit.all_installed, Kit.api_setup, Kit.mtplx_catalogue
local ready, keyed = Kit.ready, Kit.keyed





helpers.describe("model selector page: local selection", function()
	helpers.it("refuses a model that cannot run or is not installed", function()
		with(function(f)
			f.switch_answer = true
			eq(select_row(f, "ollama", "A"), false)
			f.installed = { ollama = { A = true }, mlx = { A = true } }
			f.deps_state.mlx.installed = false
			eq(select_row(f, "mlx", "A"), false)
			eq(download(f, "ollama", "B"), true)
			f.installed.ollama.B = true
			eq(select_row(f, "ollama", "B"), false, "a pending row is not ready")
			eq(count(f, "switch_model"), 0)
			eq(lines(f, "warn"), { "Refused selecting 'A': it cannot run now or it is not installed.",
				"Refused selecting 'A': it cannot run now or it is not installed.",
				"Refused selecting 'B': it cannot run now or it is not installed." })
		end)
	end)

	helpers.it("switches the model on the active backend, refused only by a literal false", function()
		for _, case in ipairs({ { nil, true }, { false, false }, { true, true } }) do
			with(function(f)
				all_installed(f)
				f.switch_answer = case[1]
				eq(select_row(f, "ollama", "B"), case[2])
				eq(calls(f, "switch_model"), { { "B" } })
				eq(lines(f, "info"), { "Model selected via the selector page: ollama/B." })
			end)
		end
	end)

	helpers.it("switches to a custom model by its runtime name", function()
		with(function(f)
			f.custom_rows = { ollama = { { name = "mine" } } }
			f.installed = { ollama = { mine = true } }
			f.switch_answer = true
			eq(select_row(f, "ollama", "mine"), true)
			eq(calls(f, "switch_model"), { { "mine" } })
		end)
	end)

	helpers.it("switches backend with the model in that backend's slot", function()
		with(function(f)
			all_installed(f)
			local seen
			f.collected.select.mlx = function() seen = f.state.llm_model_mlx end
			eq(select_row(f, "mlx", "A"), true)
			eq(seen, "A")
			eq(f.state.llm_model_mlx, "A")
			eq(count(f, "switch_model"), 0)
			eq(lines(f, "info"), { "Backend and model selected via the selector page: mlx/A." })
			eq(calls(f, "callback")[1], { "Backend selection" })
		end)
	end)

	helpers.it("restores the slot when the backend selection fails", function()
		for index, hook in ipairs({ function() return false end, function() error("x") end }) do
			with(function(f)
				all_installed(f)
				f.state.llm_model_mlx = "before"
				f.collected.select.mlx = hook
				eq(select_row(f, "mlx", "A"), false, index)
				eq(f.state.llm_model_mlx, "before")
			end)
		end
		with(function(f)
			all_installed(f)
			f.state.llm_model_mlx = "before"
			f.collected.select.mlx = function() f.state.llm_model_mlx = "other"; return false end
			eq(select_row(f, "mlx", "A"), false)
			eq(f.state.llm_model_mlx, "other", "a slot someone else wrote is theirs")
		end)
	end)
end)

helpers.describe("model selector page: local selection", function()
	helpers.it("warns when the other backend cannot be selected", function()
		with(function(f)
			all_installed(f)
			eq(select_row(f, "mlx", "A"), false)
			eq(f.state.llm_model_mlx, nil)
			eq(lines(f, "warn"), { "Backend mlx cannot be selected now." })
		end)
	end)
end)

helpers.describe("model selector page: API selection", function()
	helpers.it("selects a local server's model without switching the backend first", function()
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				api_setup(f)
				f.select_answer = case[1]
				f.collected.select.api = function() f.log("activate") end
				eq(select_row(f, "api", "Up/lm"), case[2])
				local call = calls(f, "select_model")[1]
				same(call[1], f.collected.local_ctx)
				eq({ call[2], call[3] }, { "up", "lm" })
				eq(count(f, "activate"), 0)
			end)
		end
	end)

	helpers.it("runs the entry's own selection for its model, on a literal true", function()
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				api_setup(f)
				f.state.llm_backend = "api"
				f.entry_answer = case[1]
				eq(select_row(f, "api", "P/m"), case[2])
				eq(count(f, "api_select"), 1)
				eq(count(f, "set_entry_model"), 0)
			end)
		end
		with(function(f)
			api_setup(f)
			f.state.llm_backend = "api"
			f.collected.api_select.e1 = nil
			eq(select_row(f, "api", "P/m"), false)
		end)
	end)

	helpers.it("moves the entry to another of its listed models", function()
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				api_setup(f)
				f.state.llm_backend = "api"
				f.set_model_answer = case[1]
				eq(select_row(f, "api", "P/n"), case[2])
				local call = calls(f, "set_entry_model")[1]
				same(call[1], f.ctx)
				eq({ call[2], call[3] }, { "e1", "n" })
				eq(count(f, "api_select"), 0)
			end)
		end
	end)

	helpers.it("answers false for a row whose entry is gone", function()
		with(function(f)
			f.state.llm_backend = "api"
			f.entries[1] = { id = "e1", name = "P/m", provider = "p", model = "m" }
			local shown = Fixture.build(f)
			local Catalogue = require("ai.engine.local_servers.model_catalogue")
			local build = Catalogue.build_selector
			Catalogue.build_selector = function(...)
				local payload = build(...)
				f.entries[1] = nil
				return payload
			end
			local answer = select_row(f, "api", "P/m")
			Catalogue.build_selector = build
			helpers.assert_true(shown ~= nil)
			eq(answer, false)
		end)
	end)
end)

helpers.describe("model selector page: API selection", function()
	helpers.it("switches to the API backend first, handing it the row's own action", function()
		for _, case in ipairs({ { nil, true }, { false, false }, { "raise", false } }) do
			with(function(f)
				api_setup(f)
				f.entry_answer = true
				local ran
				f.collected.select.api = function(run)
					ran = run()
					if case[1] == "raise" then error("x") end
					return case[1]
				end
				eq(select_row(f, "api", "P/m"), case[2], tostring(case[1]))
				eq(ran, true)
				eq(lines(f, "info"), { "API backend selected via the selector page for P/m." })
				eq(calls(f, "callback")[1], { "API backend selection" })
			end)
		end
		with(function(f)
			api_setup(f)
			eq(select_row(f, "api", "P/m"), false)
			eq(count(f, "api_select"), 0)
		end)
	end)
end)

helpers.describe("model selector page: MTPLX server", function()
	helpers.it("starts the pack's server behind its prelude and refreshes", function()
		with(function(f)
			mtplx_catalogue(f)
			eq(select_row(f, "mtplx", "A"), true)
			eq(f.mtp.starts[1].repo, "org/A")
			eq(f.mtp.starts[1].options, { prelude = "SERVE-PRELUDE" })
			eq(calls(f, "prelude"), { { "MTPLX-SERVE" } })
			eq(lines(f, "start"), { "Model selected via the selector page: mtplx/org/A." })
			eq(count(f, "refresh"), 1)
			eq(count(f, "select_model"), 0)
		end)
	end)

	helpers.it("refuses a second selection while a server starts", function()
		with(function(f)
			mtplx_catalogue(f)
			select_row(f, "mtplx", "A")
			eq(select_row(f, "mtplx", "B"), false)
			eq(#f.mtp.starts, 1)
			eq(lines(f, "warn"), { "MTPLX selection of org/B refused: org/A is still starting." })
		end)
	end)

	helpers.it("forgets a server that did not start", function()
		for _, answer in ipairs({ false, "yes" }) do
			with(function(f)
				mtplx_catalogue(f)
				f.mtp.start_answer = answer
				eq(select_row(f, "mtplx", "A"), false)
				eq(count(f, "refresh"), 1)
				f.mtp.start_answer = true
				eq(select_row(f, "mtplx", "B"), true)
			end)
		end
	end)

	helpers.it("logs a server that never answers and allows another start", function()
		with(function(f)
			mtplx_catalogue(f)
			select_row(f, "mtplx", "A")
			f.mtp.starts[1].on_ready(false, "timeout")
			eq(lines(f, "error"), { "The MTPLX server of org/A did not answer: timeout." })
			eq(count(f, "refresh"), 2)
			eq(count(f, "rescan"), 0)
			eq(select_row(f, "mtplx", "A"), true)
			eq(#f.mtp.starts, 2)
		end)
	end)

	helpers.it("hands the answering server to the API backend after a sweep", function()
		with(function(f)
			mtplx_catalogue(f)
			select_row(f, "mtplx", "A")
			ready(f, 1, "id-a")
			eq(count(f, "stop"), 0)
			same(calls(f, "rescan")[1][1], f.collected.local_ctx)
			eq(count(f, "select_model"), 0)
			f.rescan_done()
			local call = calls(f, "select_model")[1]
			same(call[1], f.collected.local_ctx)
			eq({ call[2], call[3] }, { "mtplx", "id-a" })
			f.on_selected(true)
			eq(lines(f, "success"), { "MTPLX serves org/A as the API backend." })
			eq(lines(f, "error"), {})
			eq(count(f, "refresh"), 2)
			f.on_selected(false)
			eq(lines(f, "error"), { "MTPLX answers for org/A but the API backend did not take it." })
		end)
	end)
end)

helpers.describe("model selector page: MTPLX server", function()
	helpers.it("reselects the running server without starting it again", function()
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				mtplx_catalogue(f)
				select_row(f, "mtplx", "A")
				ready(f, 1, "id-a")
				f.select_answer = case[1]
				eq(select_row(f, "mtplx", "A"), case[2])
				eq(#f.mtp.starts, 1)
				local call = calls(f, "select_model")[1]
				same(call[1], f.collected.local_ctx)
				eq({ call[2], call[3] }, { "mtplx", "id-a" })
				eq(count(f, "stop"), 0, "the running server is not retired")
			end)
		end
		with(function(f)
			mtplx_catalogue(f)
			select_row(f, "mtplx", "A")
			ready(f, 1, nil)
			eq(select_row(f, "mtplx", "A"), true)
			eq(#f.mtp.starts, 2, "a session without a model id is started again")
		end)
	end)

	helpers.it("stops the previous server only once the next one answers", function()
		with(function(f)
			mtplx_catalogue(f)
			select_row(f, "mtplx", "A")
			ready(f, 1, "id-a")
			select_row(f, "mtplx", "B")
			eq(count(f, "stop"), 0)
			eq(#f.mtp.starts, 2)
			ready(f, 2, "id-b")
			eq(f.mtp.stops, { { model_id = "id-a" } })
			eq(lines(f, "info")[#lines(f, "info")], "Stopping the MTPLX server of org/A: replaced by org/B.")
		end)
	end)

	helpers.it("retires the server when another model is selected", function()
		with(function(f)
			mtplx_catalogue(f)
			select_row(f, "mtplx", "A")
			ready(f, 1, "id-a")
			eq(select_row(f, "ollama", "A"), true)
			eq(f.mtp.stops, { { model_id = "id-a" } })
			eq(lines(f, "info")[1], "Stopping the MTPLX server of org/A: another model was selected.")
			select_row(f, "ollama", "A")
			eq(#f.mtp.stops, 1, "a retired server is not stopped twice")
		end)
	end)

	helpers.it("uses the live MTPLX runtime when no probes are passed", function()
		with(function(f)
			mtplx_catalogue(f)
			eq(f.Page.handle_action(f.ctx, { action = "select_model", backend = "mtplx", name = "A" }, nil,
				f.collected), true)
			eq(f.mtp.starts[1].repo, "org/A")
		end)
	end)
end)

helpers.describe("model selector page: API row actions", function()
	helpers.it("asks a local server for its key", function()
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				f.views = { { id = "locked", display_name = "Locked", status = "needs_key" } }
				f.key_answer = case[1]
				eq(row_action(f, "Locked", "set_key"), case[2])
				local call = calls(f, "prompt_key")[1]
				same(call[1], f.collected.local_ctx)
				eq(call[2], "locked")
			end)
		end
		with(function(f)
			f.views = { { id = "up", display_name = "Up", status = "up", models = { "m" } } }
			eq(row_action(f, "Up/m", "test"), false)
			eq(count(f, "prompt_key"), 0)
		end)
	end)

	helpers.it("refuses a row of a greyed group", function()
		with(function(f)
			f.custom_rows = { ollama = { { name = "mine" } } }
			f.deps_state.ollama.available = false
			keyed(f)
			eq(row_action(f, "mine", "other_model", "ollama"), false)
			eq(count(f, "prompt"), 0)
		end)
	end)

	helpers.it("prompts for a typed model id and keeps only an accepted one", function()
		for _, case in ipairs({
			{ { "button.ok", "typed" }, true, "typed" }, { { "typed", "button.ok" }, true, "typed" },
			{ { "button.cancel", "typed" }, false }, { { "typed", "button.cancel" }, false },
		}) do
			with(function(f)
				keyed(f)
				f.prompt_answer, f.set_model_answer = case[1], true
				eq(row_action(f, "P/m", "other_model"), case[2])
				eq(calls(f, "prompt"), { { "P", "menu.llm.api_prompt_model", "m", "button.ok", "button.cancel" } })
				if case[3] then
					local call = calls(f, "set_entry_model")[1]
					same(call[1], f.ctx)
					eq({ call[2], call[3] }, { "e1", case[3] })
				else
					eq(count(f, "set_entry_model"), 0)
				end
			end)
		end
		with(function(f)
			keyed(f)
			f.prompt_answer, f.set_model_answer = { "button.ok", "t" }, "yes"
			eq(row_action(f, "P/m", "other_model"), false)
		end)
		with(function(f)
			keyed(f)
			f.prompt_hook = function() error("button.ok", 0) end
			eq(row_action(f, "P/m", "other_model"), false)
			eq(count(f, "set_entry_model"), 0)
		end)
	end)
end)
