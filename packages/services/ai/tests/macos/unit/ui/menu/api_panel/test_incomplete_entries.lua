--- tests/unit/ai/ui/menu/api_panel/test_incomplete_entries.lua

--- ==============================================================================
--- MODULE: API Panel Incomplete Entries And Answers
--- DESCRIPTION:
--- An entry from a hand-edited or older settings file can miss its provider,
--- model, address or key, and a provider can answer without text. The panel
--- reads each missing part as empty.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local row = world_lib.row
local DEFAULT = "http://127.0.0.1:1234/v1"

--- A world with one stored local server entry, in use.
--- @param entry table|nil The server's entry.
local function local_server(entry)
	return { servers = { lmstudio = { id = "lmstudio", label = "LM Studio", base_url = DEFAULT, auth = "optional" } },
		server_entry_ids = { lmstudio = "local-lmstudio" }, entries = { entry }, active = entry and entry.id }
end

--- Tests the active entry and answers its probe.
--- @return table notice The notice shown.
local function probed(w, answer)
	row(world_lib.build(w), "menu.llm.api_test_entry").action()
	answer(w.tests[1])
	return w.notices[1]
end

helpers.describe("API panel incomplete entries", function()
	helpers.it("names entries by the parts they have", function()
		world_lib.run({ entries = {
			{ id = "1", model = "m" }, { id = "2", provider = "gone" },
			{ id = "3", provider = "old", model = "x" }, { id = "4", provider = "old", model = "x" },
		} }, function(w)
			w.ctx.collect = {}
			world_lib.build(w)
			local names, models = {}, {}
			for index, entry in ipairs(w.ctx.collect.entries) do
				names[index], models[index] = entry.name, entry.model
			end
			helpers.assert_eq(names, { "/m", "gone/", "old/x", "old/x (2)" })
			helpers.assert_eq(models, { "m", "", "x", "x" })
		end)
	end)

	helpers.it("empties the model slot when the chosen or remaining entry has no model", function()
		local function entries() return { { id = "1", provider = "openai", model = "m" }, { id = "2", provider = "openai" } } end
		world_lib.run({ entries = entries(), active = "1" }, function(w)
			helpers.assert_eq(row(world_lib.build(w), "openai/gpt-d").action(), true)
			helpers.assert_eq(w.ctx.state.llm_model, "")
		end)
		world_lib.run({ entries = entries(), active = "1" }, function(w)
			w.alert_choice = "first"
			helpers.assert_eq(row(world_lib.build(w), "🗑️ menu.llm.api_remove_entry").action(), true)
			helpers.assert_eq(w.active, "2")
			helpers.assert_eq(w.ctx.state.llm_model, "")
		end)
		world_lib.run({ entries = { entries()[1] }, active = "1" }, function(w)
			w.alert_choice = "first"
			row(world_lib.build(w), "🗑️ menu.llm.api_remove_entry").action()
			helpers.assert_eq(w.entries, {})
			helpers.assert_eq(w.ctx.state.llm_model, "")
		end)
	end)

	helpers.it("reads an answer without text and an unknown placeholder as empty", function()
		world_lib.run({ entries = { world_lib.entry("a", "openai", "m") }, active = "a" }, function(w)
			local i18n = package.loaded["core.i18n.engine.i18n"]
			local get = i18n.get
			i18n.get = function(key)
				if key == "menu.llm.api_test_ok_body" then return "{1}|{2}|{3}|{4}|" end
				return get(key)
			end
			helpers.assert_eq(probed(w, function(test) test.ok(nil, 12) end),
				{ title = "menu.llm.api_test_ok_title", body = "openai/m|12|||", level = "success" })
		end)
	end)

	helpers.it("shows any status the provider gave, and none when it gave none", function()
		for status, line in pairs({ [0] = "bad", [1] = "[1] bad" }) do
			world_lib.run({ entries = { world_lib.entry("a", "openai", "m") }, active = "a" }, function(w)
				helpers.assert_eq(probed(w, function(test) test.fail("x", { status = status, message = "bad" }) end).body,
					"openai/m is unreachable\n" .. line)
			end)
		end
	end)
end)

helpers.describe("API panel incomplete local server entries", function()
	helpers.it("completes a stored entry that has neither model nor key", function()
		world_lib.run(local_server({ id = "local-lmstudio", provider = "lmstudio" }), function(w)
			helpers.assert_eq(w.panel.apply_local_server(w.ctx, "lmstudio", { base_url = "http://localhost:99/v1" }), true)
			helpers.assert_eq(w.entries, { { id = "local-lmstudio", provider = "lmstudio",
				base_url = "http://localhost:99/v1", token = "", model = "" } })
			helpers.assert_nil(w.persists[1].options, "there was no key to delete")
			helpers.assert_eq(w.ctx.state.llm_model, "")
		end)
	end)

	helpers.it("creates an entry with an empty address and key when only a model was chosen", function()
		world_lib.run(local_server(nil), function(w)
			helpers.assert_eq(w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" }), true)
			helpers.assert_eq(w.entries, { { id = "local-lmstudio", provider = "lmstudio", base_url = "", token = "",
				model = "m" } })
		end)
	end)

	helpers.it("leaves the caller's fields as they were", function()
		world_lib.run(local_server(nil), function(w)
			local fields = { base_url = DEFAULT, model = "m" }
			helpers.assert_eq(w.panel.apply_local_server(w.ctx, "lmstudio", fields), true)
			helpers.assert_eq(w.entries[1].base_url, "")
			helpers.assert_eq(fields, { base_url = DEFAULT, model = "m" })
		end)
	end)
end)
