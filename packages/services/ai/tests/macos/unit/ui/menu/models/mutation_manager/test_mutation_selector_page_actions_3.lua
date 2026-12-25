--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_actions_3.lua

--- ==============================================================================
--- MODULE: Model Selector Page Actions Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: actions. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, same, count, calls, lines, with = Kit.eq, Kit.same, Kit.count, Kit.calls, Kit.lines, Kit.with
local group, row_action, keyed = Kit.group, Kit.row_action, Kit.keyed





helpers.describe("model selector page: API row actions", function()
	helpers.it("prompts for a key, secure, and keeps only a non-empty one", function()
		for _, case in ipairs({
			{ { "button.ok", "k" }, true, "k" }, { { "k", "button.ok" }, true, "k" },
			{ { "button.cancel", "k" }, false }, { { "k", "button.cancel" }, false },
			{ { "button.ok", "" }, false }, { { "button.ok" }, false }, { { "button.ok", 5 }, false },
		}) do
			with(function(f)
				keyed(f, { key_missing = true, key_absent = true })
				f.prompt_answer, f.set_token_answer = case[1], true
				eq(row_action(f, "P/m", "set_key"), case[2])
				local call = calls(f, "prompt")[1]
				eq(call, { "P", "menu.llm.api_prompt_token", "", "button.ok", "button.cancel", true })
				if case[3] then
					local set = calls(f, "set_entry_token")[1]
					same(set[1], f.ctx)
					eq({ set[2], set[3] }, { "e1", case[3] })
				else
					eq(count(f, "set_entry_token"), 0)
				end
			end)
		end
		with(function(f)
			keyed(f, { key_missing = true, key_absent = true })
			f.prompt_answer, f.set_token_answer = { "button.ok", "k" }, "yes"
			eq(row_action(f, "P/m", "set_key"), false)
		end)
		with(function(f)
			keyed(f, { key_missing = true, key_absent = true })
			f.prompt_hook = function() error("button.ok", 0) end
			eq(row_action(f, "P/m", "set_key"), false)
			eq(count(f, "set_entry_token"), 0)
		end)
	end)

	helpers.it("offers nothing on a greyed or local row, and no test of a typed row", function()
		with(function(f)
			keyed(f, { key_missing = true })
			eq(row_action(f, "P/m", "other_model"), false)
			eq(row_action(f, "P/m", "set_key"), false)
			eq(row_action(f, "A", "other_model", "ollama"), false)
			eq(count(f, "prompt"), 0)
		end)
		with(function(f)
			keyed(f)
			f.plans.m = { models = {}, typed = { hint_key = "h" } }
			f.collected.test_active = function() f.log("test") end
			f.collected.remove_active = function() f.log("remove") end
			eq(row_action(f, "P", "test"), false)
			eq(row_action(f, "P", "remove"), false)
			eq(count(f, "test") + count(f, "remove"), 0)
			f.prompt_answer, f.set_model_answer = { "button.ok", "t" }, true
			eq(row_action(f, "P", "other_model"), true, "a greyed typed row still takes an id")
		end)
	end)
end)

helpers.describe("model selector page: API row actions", function()
	helpers.it("runs the collected test and remove actions, refused only by a literal false", function()
		for _, id in ipairs({ "test", "remove" }) do
			local field = id .. "_active"
			for _, case in ipairs({ { nil, true }, { false, false }, { "x", true } }) do
				with(function(f)
					keyed(f)
					f.collected.test_active = function() f.log("test"); return case[1] end
					f.collected.remove_active = function() f.log("remove"); return case[1] end
					eq(row_action(f, "P/m", id), case[2], id)
					eq(count(f, id), 1)
					eq(count(f, id == "test" and "remove" or "test"), 0)
				end)
			end
			with(function(f)
				keyed(f)
				f.collected[field] = nil
				eq(row_action(f, "P/m", id), false)
			end)
		end
		with(function(f)
			keyed(f)
			f.collected.test_active = function() f.log("test") end
			f.collected.remove_active = function() f.log("remove") end
			eq(row_action(f, "P/m", "bogus"), false)
			eq(count(f, "test") + count(f, "remove"), 0)
		end)
	end)
end)

helpers.describe("model selector page: group tools", function()
	helpers.it("answers false for a group it does not list", function()
		with(function(f)
			f.hf_answer = true
			eq(group(f, "nowhere", "hf_token"), false)
			eq(count(f, "hf_login"), 0)
		end)
	end)

	helpers.it("asks for the Hugging Face token and saves it when the prompt ends", function()
		for _, case in ipairs({ { nil, true }, { false, false } }) do
			with(function(f)
				f.hf_answer = case[1]
				eq(group(f, "mlx", "hf_token"), case[2])
				eq(count(f, "save_prefs"), 0)
				f.save_answer = "yes"
				eq(f.hf_done(), false)
				eq(count(f, "update_menu"), 0)
				eq(count(f, "refresh"), 0)
				f.save_answer = true
				f.hf_done()
				eq(count(f, "update_menu"), 1)
				eq(count(f, "refresh"), 1)
			end)
		end
	end)

	helpers.it("changes or resets the MLX port with the restart, refused only by a literal false", function()
		for _, case in ipairs({ { "mlx_port", "set_mlx_port" }, { "mlx_port_reset", "reset_mlx_port" } }) do
			for _, answer in ipairs({ { nil, true }, { false, false } }) do
				with(function(f)
					f.port_answer = answer[1]
					eq(group(f, "mlx", case[1]), answer[2])
					eq(count(f, case[2]), 1)
					same(calls(f, case[2])[1][1], f.ctx.restart_mlx_for_current_port)
				end)
			end
		end
	end)

	helpers.it("rescans the local servers and refreshes when done", function()
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				f.rescan_answer = case[1]
				eq(group(f, "api", "rescan"), case[2])
				same(calls(f, "rescan")[1][1], f.collected.local_ctx)
				eq(count(f, "refresh"), 0)
				f.rescan_done()
				eq(count(f, "refresh"), 1)
			end)
		end
	end)

	helpers.it("warns about an unknown tool", function()
		with(function(f)
			eq(group(f, "api", "bogus"), false)
			eq(lines(f, "warn"), { "Unknown model selector group action 'bogus'." })
		end)
	end)
end)
