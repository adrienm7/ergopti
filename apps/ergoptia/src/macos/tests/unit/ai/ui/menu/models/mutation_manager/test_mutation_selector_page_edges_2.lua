--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_edges_2.lua

--- ==============================================================================
--- MODULE: Model Selector Page Action Edges
--- DESCRIPTION:
--- Refusals the mutation campaign showed unpinned: a missing collected action,
--- a greyed row, a custom row shadowed by the catalogue, dialog answers and a
--- missing API owner.
---
--- FEATURES & RATIONALE:
--- 1. A refusal is witnessed by what it must not log or call.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")

local eq = helpers.assert_eq
local act, count, calls, lines = Fixture.act, Fixture.count, Fixture.calls, Fixture.lines

local function api_entry(f, extra)
	local e = { id = "e1", name = "P/m", provider = "p", model = "m" }
	for k, v in pairs(extra or {}) do e[k] = v end
	f.entries[1] = e
end

local function row_action(f, name, id)
	return act(f, { action = "row_action", backend = "api", name = name, id = id })
end





helpers.describe("model selector page: missing collected actions", function()
	helpers.it("starts nothing when the other backend cannot be selected", function()
		Fixture.with({}, function(f)
			f.installed = { mlx = { A = true } }
			api_entry(f)
			eq(act(f, { action = "select_model", backend = "mlx", name = "A" }), false)
			eq(act(f, { action = "select_model", backend = "api", name = "P/m" }), false)
			f.collected.add.p = function() end
			eq(act(f, { action = "add_provider", provider = "p" }), false)
			eq(count(f, "callback"), 0)
			eq(lines(f, "info"), {})
		end)
	end)

	helpers.it("adds nothing for an unknown provider on the API backend", function()
		Fixture.with({}, function(f)
			f.state.llm_backend = "api"
			eq(act(f, { action = "add_provider", provider = "nope" }), false)
			eq(lines(f, "warn"), { "API provider 'nope' cannot be added now." })
		end)
	end)

	helpers.it("offers no add field to the remote group, silently", function()
		Fixture.with({}, function(f)
			eq(act(f, { action = "add_model", backend = "api", name = "x" }), false)
			eq(lines(f, "warn"), {})
		end)
	end)
end)

helpers.describe("model selector page: greyed and shadowed rows", function()
	helpers.it("selects no greyed API row", function()
		Fixture.with({}, function(f)
			f.state.llm_backend = "api"
			api_entry(f, { key_missing = true })
			f.collected.api_select.e1 = function() f.log("api_select"); return true end
			eq(act(f, { action = "select_model", backend = "api", name = "P/m" }), false)
			eq(count(f, "api_select"), 0)
		end)
	end)

	helpers.it("removes the custom row a catalogue row shadows", function()
		Fixture.with({}, function(f)
			f.custom_rows = { ollama = { { name = "A" } } }
			f.remove_answer = true
			eq(act(f, { action = "remove_custom_model", backend = "ollama", name = "A" }), true)
			eq(calls(f, "custom.remove"), { { "ollama", "A" } })
		end)
	end)

	helpers.it("removes a key-less entry without asking for its key, and stays silent on an unknown tool", function()
		Fixture.with({}, function(f)
			api_entry(f, { key_missing = true, key_absent = true, active = true })
			f.collected.remove_active = function() f.log("remove") end
			eq(row_action(f, "P/m", "remove"), false, "a greyed row offers no removal")
			eq(count(f, "prompt"), 0)
		end)
		Fixture.with({}, function(f)
			api_entry(f)
			eq(row_action(f, "P/m", "bogus"), false)
			eq(lines(f, "warn"), {})
		end)
	end)
end)

helpers.describe("model selector page: dialog answers", function()
	helpers.it("takes Cancel over a typed text that reads like the confirmation", function()
		for _, extra in ipairs({ {}, { key_missing = true, key_absent = true } }) do
			Fixture.with({}, function(f)
				api_entry(f, extra)
				f.prompt_answer = { "button.cancel", "button.ok" }
				f.set_model_answer, f.set_token_answer = true, true
				eq(row_action(f, "P/m", extra.key_absent and "set_key" or "other_model"), false)
				eq(count(f, "set_entry_model") + count(f, "set_entry_token"), 0)
			end)
		end
	end)

	helpers.it("prompts with an empty id for an entry without a model", function()
		Fixture.with({}, function(f)
			f.entries[1] = { id = "e1", name = "P", provider = "p", key_missing = false }
			package.loaded["ai.engine.api.model_listing"].name_parts = function() return "P", "" end
			package.loaded["ai.engine.api.model_listing"].plan = function()
				return { models = {}, typed = { hint_key = "h" } }
			end
			f.prompt_answer = { "button.cancel", "" }
			eq(row_action(f, "P", "other_model"), false)
			eq(calls(f, "prompt")[1][3], "")
		end)
	end)

	helpers.it("lists no models without an API owner", function()
		Fixture.with({}, function(f)
			package.loaded["ai.engine"].api_remote = nil
			f.Page.open()
			eq(f.deferred[1].fn(), true)
		end)
	end)
end)
