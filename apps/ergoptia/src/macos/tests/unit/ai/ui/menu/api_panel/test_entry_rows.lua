--- tests/unit/ai/ui/menu/api_panel/test_entry_rows.lua

--- ==============================================================================
--- MODULE: API Panel Entry Rows, Names And Selection
--- DESCRIPTION:
--- What the panel lists for the stored entries, how an entry is selected or
--- cleared, what each persistence verdict does to the runtime, and the names
--- the tray shows for the active entry.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, logged = world_lib.row, world_lib.logged

--- Two chat entries, the second active.
local function two()
	return { entries = { E("a", "openai", "m-a"), E("b", "anth", "m-b") }, active = "b" }
end

helpers.describe("API panel entry rows", function()
	helpers.it("builds nothing outside the API backend unless the model page collects", function()
		world_lib.run(two(), function(w)
			w.ctx.state.llm_backend = "ollama"
			local title, rows = w.panel.build(w.ctx)
			helpers.assert_nil(title)
			helpers.assert_nil(rows)
			w.ctx.collect = {}
			title, rows = w.panel.build(w.ctx)
			helpers.assert_eq(title, "API — anth/m-b")
			helpers.assert_true(row(rows, "openai/m-a") ~= nil)
		end)
	end)

	helpers.it("lists every entry with the active one checked and no disabled state", function()
		world_lib.run(two(), function(w)
			local rows, title = world_lib.build(w)
			helpers.assert_eq(title, "API — anth/m-b")
			local a, b = row(rows, "openai/m-a"), row(rows, "anth/m-b")
			helpers.assert_eq(a.checked, false)
			helpers.assert_eq(b.checked, true)
			helpers.assert_nil(a.disabled)
			helpers.assert_eq(type(a.action), "function")
		end)
	end)

	helpers.it("greys every entry without an action while paused", function()
		world_lib.run(two(), function(w)
			w.ctx.paused = true
			local rows = world_lib.build(w)
			helpers.assert_eq(row(rows, "openai/m-a").disabled, true)
			helpers.assert_nil(row(rows, "openai/m-a").action)
		end)
	end)

	helpers.it("titles the parent row for no active entry", function()
		world_lib.run({ entries = { E("a") } }, function(w)
			local _, title = world_lib.build(w)
			helpers.assert_eq(title, "API — menu.llm.api_no_entry")
		end)
	end)

	helpers.it("collects the entries, their actions and the providers for the model page", function()
		world_lib.run({ entries = { E("a", "openai", "m-a", ""), E("b", "anth", "m-b") }, active = "b",
			key_absent = { a = true } }, function(w)
			local collect = { entries = { "stale" }, select = { stale = 1 }, add = { stale = 1 } }
			w.ctx.collect = collect
			world_lib.build(w)
			helpers.assert_eq(collect.entries[1], { id = "a", name = "openai/m-a", provider = "openai", model = "m-a",
				active = false, key_missing = true, key_absent = true })
			helpers.assert_eq(collect.entries[2], { id = "b", name = "anth/m-b", provider = "anth", model = "m-b",
				active = true, key_missing = false, key_absent = false })
			helpers.assert_eq(#collect.entries, 2)
			helpers.assert_eq(type(collect.select.a), "function")
			helpers.assert_nil(collect.select.stale)
			helpers.assert_eq(type(collect.add.openai), "function")
			helpers.assert_eq(type(collect.add.anth), "function")
			helpers.assert_nil(collect.add.stale)
			helpers.assert_eq(collect.providers, { { id = "openai", label = "OpenAI" }, { id = "anth", label = "Anthropic" } })
			helpers.assert_eq(type(collect.test_active), "function")
			helpers.assert_eq(type(collect.remove_active), "function")
		end)
		-- A backend without the absence reader reports no absent key
		world_lib.run({ entries = { E("a") } }, function(w)
			local collect = {}
			w.ctx.collect = collect
			world_lib.build(w)
			helpers.assert_eq(collect.entries[1].key_absent, false)
			helpers.assert_nil(collect.test_active)
			helpers.assert_nil(collect.remove_active)
		end)
	end)
end)

helpers.describe("API panel entry rows (2)", function()
	helpers.it("lists only the providers of the order that the catalogue knows", function()
		world_lib.run({ order = { "ghost", "anth", "openai" } }, function(w)
			local collect = {}
			w.ctx.collect = collect
			local rows = world_lib.build(w)
			local group = row(rows, "➕ menu.llm.api_add_entry")
			helpers.assert_eq(#group.items, 2)
			helpers.assert_eq(group.items[1].label, "➕ Anthropic")
			helpers.assert_eq(group.items[2].label, "➕ OpenAI")
			helpers.assert_eq(#collect.providers, 2)
			helpers.assert_eq(collect.providers[1].id, "anth")
		end)
	end)

	helpers.it("puts a separator after Add only when an entry exists", function()
		world_lib.run({}, function(w)
			local rows = world_lib.build(w)
			local separators = 0
			for _, r in ipairs(rows) do if r.separator or r.label == "-" then separators = separators + 1 end end
			helpers.assert_eq(separators, 0)
			helpers.assert_eq(rows[1].label, "➕ menu.llm.api_add_entry")
		end)
		world_lib.run({ entries = { E("a") } }, function(w)
			local rows = world_lib.build(w)
			helpers.assert_eq(rows[1].label, "openai/a-model")
			helpers.assert_eq(rows[2].label, "➕ menu.llm.api_add_entry")
			helpers.assert_true(rows[3].separator or rows[3].label == "-", "a separator follows Add")
		end)
	end)

	helpers.it("greys the Add group and its providers while paused", function()
		world_lib.run({}, function(w)
			w.ctx.paused = true
			local rows = world_lib.build(w)
			local group = row(rows, "➕ menu.llm.api_add_entry")
			helpers.assert_eq(group.disabled, true)
			helpers.assert_eq(group.items[1].disabled, true)
			helpers.assert_nil(group.items[1].action)
		end)
	end)
end)

local function select_a(w)
	local rows = world_lib.build(w)
	return row(rows, "openai/m-a").action()
end

helpers.describe("API panel entry selection", function()
	helpers.it("resets, stages the entry and its model, persists, warms up and redraws", function()
		world_lib.run(two(), function(w)
			helpers.assert_eq(select_a(w), true)
			helpers.assert_eq(w.events, { "reset", "set_active:a", "persist", "warmup:api_set_active", "update" })
			helpers.assert_eq(w.ctx.state.llm_model, "m-a")
			helpers.assert_eq(w.persists[1].options, nil)
		end)
	end)

	helpers.it("keeps a durable selection whose cleanup failed, and says so", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "debt"
			select_a(w)
			helpers.assert_eq(w.active, "a")
			helpers.assert_eq(w.warmups, { "api_set_active" })
			helpers.assert_true(logged(w, "error"):find("cleanup debt: cleanup", 1, true) ~= nil)
		end)
	end)

	helpers.it("logs no debt for a clean selection", function()
		world_lib.run(two(), function(w)
			select_a(w)
			helpers.assert_eq(logged(w, "error"), "")
		end)
	end)

	helpers.it("restores the former entry and model when the save is refused", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "fail"
			select_a(w)
			helpers.assert_eq(w.active, "b")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices, { { title = "common.error_title",
				body = "dialog.bulk_toggle.save_failed", level = "error" } })
			helpers.assert_true(logged(w, "error"):find("Remote API entry selection was rejected", 1, true) ~= nil)
		end)
	end)

	helpers.it("treats a persistence that raises as a refusal", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "raise"
			select_a(w)
			helpers.assert_eq(w.active, "b")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_true(logged(w, "error"):find("raised before persistence started", 1, true) ~= nil)
		end)
	end)

	helpers.it("holds the lease until the save answers: other rows are greyed and refused", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "hold"
			local rows = world_lib.build(w)
			local a, b = row(rows, "openai/m-a"), row(rows, "anth/m-b")
			helpers.assert_eq(a.action(), true)
			helpers.assert_eq(b.action(), false)
			helpers.assert_eq(w.resets, 1, "a refused row touches nothing")
			local during = world_lib.build(w)
			helpers.assert_eq(row(during, "openai/m-a").disabled, true)
			helpers.assert_nil(row(during, "openai/m-a").action)
			helpers.assert_eq(row(during, "➕ menu.llm.api_add_entry").disabled, true)
			helpers.assert_eq(row(during, "➕ menu.llm.api_add_entry").items[1].disabled, true)
			w.persists[1].done(true, nil, true)
			helpers.assert_eq(row(world_lib.build(w), "openai/m-a").disabled, nil)
			-- A second answer of the same save is stale
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(w.active, "a")
			helpers.assert_eq(w.updates, 1)
		end)
	end)
end)

helpers.describe("API panel entry selection (2)", function()
	helpers.it("refuses when the prediction identity cannot be reset", function()
		for _, broken in ipairs({ "absent", "refused", "raised" }) do
			world_lib.run(two(), function(w)
				if broken == "absent" then w.ctx.keymap = {}
				elseif broken == "refused" then w.reset_result = "yes"
				else w.ctx.keymap = { reset_predictions_for_configuration = function() error("boom") end } end
				helpers.assert_eq(select_a(w), false)
				helpers.assert_eq(w.active, "b")
				helpers.assert_eq(#w.persists, 0)
				helpers.assert_eq(w.notices, { { title = "common.error_title", body = "healthcheck.status.failed",
					level = "error" } })
			end)
		end
		world_lib.run(two(), function(w)
			w.ctx.keymap = nil
			helpers.assert_eq(select_a(w), false)
			helpers.assert_true(logged(w, "error"):find("Cannot select remote API entry", 1, true) ~= nil)
		end)
	end)

	helpers.it("logs a notice or a redraw that raises instead of failing", function()
		world_lib.run(two(), function(w)
			w.ctx.update_menu = function() error("redraw boom") end
			helpers.assert_eq(select_a(w), true)
			helpers.assert_true(logged(w, "error"):find("update_menu(set_active)", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("API panel No Model", function()
	helpers.it("clears the active entry and the model, then redraws", function()
		world_lib.run(two(), function(w)
			helpers.assert_eq(w.panel.clear_active_entry(w.ctx), true)
			helpers.assert_eq(w.events, { "reset", "set_active:", "persist", "update" })
			helpers.assert_eq(w.ctx.state.llm_model, "")
		end)
	end)

	helpers.it("keeps a durable clear whose cleanup failed", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "debt"
			w.panel.clear_active_entry(w.ctx)
			helpers.assert_eq(w.active, "")
			helpers.assert_true(logged(w, "error"):find("No Model selection committed with cleanup debt: cleanup", 1, true) ~= nil)
		end)
		world_lib.run(two(), function(w)
			w.panel.clear_active_entry(w.ctx)
			helpers.assert_eq(logged(w, "error"), "")
		end)
	end)

	helpers.it("restores the entry and model on a refused save", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "fail"
			w.panel.clear_active_entry(w.ctx)
			helpers.assert_eq(w.active, "b")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices[1].level, "error")
		end)
	end)

	helpers.it("needs a readable unpaused owner and a backend that can clear", function()
		local faults = {
			function(w) w.ctx.is_paused = nil end,
			function(w) w.paused = true end,
			function(w) w.ctx.is_paused = function() error("boom") end end,
			function(w) w.ctx.is_paused = function() return nil end end,
			function(w) package.loaded["ai.engine"].api_remote.set_active_entry_id = nil end,
			function(w) w.reset_result = false end,
		}
		for _, fault in ipairs(faults) do
			world_lib.run(two(), function(w)
				fault(w)
				helpers.assert_eq(w.panel.clear_active_entry(w.ctx), false)
				helpers.assert_eq(w.active, "b")
				helpers.assert_eq(#w.persists, 0)
			end)
		end
	end)

	helpers.it("refuses while another change is in flight and ignores a stale answer", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "hold"
			helpers.assert_eq(w.panel.clear_active_entry(w.ctx), true)
			helpers.assert_eq(w.panel.clear_active_entry(w.ctx), false)
			helpers.assert_eq(w.resets, 1)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(w.active, "")
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.panel.clear_active_entry(w.ctx), true)
		end)
	end)
end)

helpers.describe("API panel active entry names", function()
	helpers.it("names the active entry, or nothing", function()
		world_lib.run(two(), function(w)
			helpers.assert_eq(w.panel.active_entry_display_name(), "anth/m-b")
			helpers.assert_eq(w.panel.active_entry_caption_text(), "Anthropic/m-b")
			w.active = ""
			helpers.assert_nil(w.panel.active_entry_display_name())
			helpers.assert_nil(w.panel.active_entry_caption_text())
		end)
	end)

	helpers.it("names an empty model or address after the provider's defaults", function()
		world_lib.run({ entries = { E("a", "openai", ""), E("b", "openai", "gpt-d", "k", "https://other.test/v1") },
			active = "a" }, function(w)
			helpers.assert_eq(w.panel.active_entry_display_name(), "openai/gpt-d (api.openai.test)")
			w.active = "b"
			helpers.assert_eq(w.panel.active_entry_display_name(), "openai/gpt-d (other.test)")
		end)
	end)

	helpers.it("captions a provider without a model or label", function()
		world_lib.run({ entries = { E("a", "openai_compat", "") }, active = "a" }, function(w)
			helpers.assert_eq(w.panel.active_entry_caption_text(), "Compatible")
			local remote = package.loaded["ai.engine"].api_remote
			remote.PROVIDERS.openai_compat.label = ""
			helpers.assert_nil(w.panel.active_entry_caption_text())
			remote.PROVIDERS.openai_compat.label = 3
			helpers.assert_nil(w.panel.active_entry_caption_text())
			remote.PROVIDERS.openai_compat = nil
			helpers.assert_nil(w.panel.active_entry_caption_text())
			remote.get_active_entry = nil
			helpers.assert_nil(w.panel.active_entry_caption_text())
		end)
	end)

	helpers.it("answers nothing without a remote backend or its readers", function()
		world_lib.run(two(), function(w)
			local engine = package.loaded["ai.engine"]
			local remote = engine.api_remote
			engine.api_remote = nil
			helpers.assert_nil(w.panel.active_entry_display_name())
			helpers.assert_nil(w.panel.active_entry_caption_text())
			engine.api_remote = remote
			for _, reader in ipairs({ "get_active_entry_id", "get_entries" }) do
				local original = remote[reader]
				remote[reader] = nil
				helpers.assert_nil(w.panel.active_entry_display_name())
				remote[reader] = original
			end
		end)
	end)
end)
