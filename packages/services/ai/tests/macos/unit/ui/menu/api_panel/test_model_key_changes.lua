--- tests/unit/ai/ui/menu/api_panel/test_model_key_changes.lua

--- ==============================================================================
--- MODULE: API Panel Entry Model And Key Changes
--- DESCRIPTION:
--- The model selector page's model and key changes of a stored entry: their
--- refusals, staging, persistence verdicts and rollback.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local logged = world_lib.logged

local function two()
	return { entries = { E("a", "openai", "m-a"), E("b", "anth", "m-b") }, active = "b" }
end

local function set(w, id, model) return w.panel.set_entry_model(w.ctx, id, model) end

helpers.describe("API panel entry model change", function()
	helpers.it("copies the entry with the trimmed model, activates it and saves", function()
		world_lib.run(two(), function(w)
			local original = w.entries[1]
			helpers.assert_eq(set(w, "a", "  new-m  "), true)
			helpers.assert_eq(w.events, { "reset", "set_entries", "set_active:a", "persist", "warmup:api_set_model", "update" })
			helpers.assert_eq(w.entries[1], { id = "a", provider = "openai", model = "new-m", token = "key-a", base_url = "" })
			helpers.assert_eq(original.model, "m-a", "the stored entry is copied, not edited")
			helpers.assert_true(rawequal(w.entries[2], w.entries[2]))
			helpers.assert_eq(w.entries[2].model, "m-b")
			helpers.assert_eq(w.ctx.state.llm_model, "new-m")
			helpers.assert_eq(w.persists[1].options, nil)
			helpers.assert_true(logged(w, "info"):find("staged (entry=a, model=new-m)", 1, true) ~= nil)
			helpers.assert_eq(logged(w, "error"), "")
		end)
	end)

	helpers.it("refuses an empty model, a missing entry, a pause and a refused reset", function()
		local faults = {
			{ model = "" }, { model = "   " }, { model = nil },
			{ model = "x", id = "ghost", log = "entry 'ghost' is gone" },
			{ model = "x", fault = function(w) w.ctx.is_paused = nil end },
			{ model = "x", fault = function(w) w.paused = true end },
			{ model = "x", fault = function(w) w.ctx.is_paused = function() error("x") end end },
			{ model = "x", fault = function(w) w.ctx.is_paused = function() return nil end end },
			{ model = "x", fault = function(w) w.reset_result = false end },
		}
		for _, case in ipairs(faults) do
			world_lib.run(two(), function(w)
				if case.fault then case.fault(w) end
				helpers.assert_eq(set(w, case.id or "a", case.model), false)
				helpers.assert_eq(#w.persists, 0)
				helpers.assert_eq(w.entries[1].model, "m-a")
				helpers.assert_eq(w.active, "b")
				if case.log then helpers.assert_true(logged(w, "warn"):find(case.log, 1, true) ~= nil) end
				if case.model == "" then helpers.assert_true(logged(w, "warn"):find("model id is empty", 1, true) ~= nil) end
			end)
		end
	end)

	helpers.it("restores entries, selection and model on a refused save", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "fail"
			local before = w.entries
			set(w, "a", "x")
			helpers.assert_true(rawequal(w.entries, before))
			helpers.assert_eq(w.active, "b")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices[1].body, "dialog.bulk_toggle.save_failed")
			helpers.assert_true(logged(w, "error"):find("Remote API model change", 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps a durable change with a debt, and serialises changes", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "debt"
			set(w, "a", "x")
			helpers.assert_eq(w.warmups, { "api_set_model" })
			helpers.assert_true(logged(w, "error"):find("cleanup debt: cleanup", 1, true) ~= nil)
		end)
		world_lib.run(two(), function(w)
			w.persist_mode = "hold"
			helpers.assert_eq(set(w, "a", "x"), true)
			helpers.assert_eq(set(w, "a", "y"), false)
			helpers.assert_eq(w.resets, 1)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(w.entries[1].model, "x")
			helpers.assert_eq(w.updates, 1)
		end)
	end)
end)

local function set(w, id, token) return w.panel.set_entry_token(w.ctx, id, token) end

helpers.describe("API panel entry key change", function()
	helpers.it("copies the entry with the new key, saves and warms up without selecting it", function()
		world_lib.run(two(), function(w)
			local original = w.entries[1]
			helpers.assert_eq(set(w, "a", " new-key "), true)
			helpers.assert_eq(w.events, { "set_entries", "persist", "warmup:api_set_token", "update" })
			helpers.assert_eq(w.entries[1].token, " new-key ")
			helpers.assert_eq(w.entries[1].model, "m-a")
			helpers.assert_eq(w.entries[2].token, "key-b")
			helpers.assert_eq(original.token, "key-a")
			helpers.assert_eq(w.active, "b")
			helpers.assert_eq(w.resets, 0)
			helpers.assert_true(logged(w, "info"):find("staged (entry=a)", 1, true) ~= nil)
			helpers.assert_eq(logged(w, "info"):find("new-key", 1, true), nil, "the key is never logged")
		end)
	end)

	helpers.it("refuses an empty or non-string key, a missing entry and a pause", function()
		local faults = {
			{ token = "" }, { token = nil }, { token = 5 },
			{ token = "k", id = "ghost", log = "entry 'ghost' is gone" },
			{ token = "k", fault = function(w) w.ctx.is_paused = nil end },
			{ token = "k", fault = function(w) w.paused = true end },
			{ token = "k", fault = function(w) w.ctx.is_paused = function() error("x") end end },
			{ token = "k", fault = function(w) w.ctx.is_paused = function() return nil end end },
		}
		for _, case in ipairs(faults) do
			world_lib.run(two(), function(w)
				if case.fault then case.fault(w) end
				helpers.assert_eq(set(w, case.id or "a", case.token), false)
				helpers.assert_eq(#w.persists, 0)
				helpers.assert_eq(w.entries[1].token, "key-a")
				if case.log then helpers.assert_true(logged(w, "warn"):find(case.log, 1, true) ~= nil) end
				if case.token == "" then helpers.assert_true(logged(w, "warn"):find("key is empty", 1, true) ~= nil) end
			end)
		end
	end)

	helpers.it("restores the entries on a refused save and keeps a durable debt", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "fail"
			local before = w.entries
			set(w, "a", "k2")
			helpers.assert_true(rawequal(w.entries, before))
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.updates, 1)
			helpers.assert_true(logged(w, "error"):find("Remote API key change", 1, true) ~= nil)
		end)
		world_lib.run(two(), function(w)
			w.persist_mode = "debt"
			set(w, "a", "k2")
			helpers.assert_eq(w.entries[1].token, "k2")
			helpers.assert_eq(w.warmups, { "api_set_token" })
			helpers.assert_true(logged(w, "error"):find("cleanup debt: cleanup", 1, true) ~= nil)
		end)
		world_lib.run(two(), function(w)
			set(w, "a", "k2")
			helpers.assert_eq(logged(w, "error"), "")
		end)
	end)

	helpers.it("serialises changes and ignores a late answer", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "hold"
			helpers.assert_eq(set(w, "a", "k2"), true)
			helpers.assert_eq(set(w, "a", "k3"), false)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(w.entries[1].token, "k2")
			helpers.assert_eq(w.updates, 1)
		end)
	end)
end)


helpers.describe("API panel mutation generations", function()
	helpers.it("does not let a settled change's late answer settle the next one", function()
		world_lib.run(two(), function(w)
			w.persist_mode = "hold"
			w.panel.set_entry_token(w.ctx, "a", "k2")
			w.persists[1].done(true, nil, true)
			helpers.assert_eq(w.panel.set_entry_token(w.ctx, "a", "k3"), true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(w.entries[1].token, "k3", "the pending change is not rolled back")
			helpers.assert_eq(w.panel.set_entry_token(w.ctx, "a", "k4"), false, "it still holds the lease")
		end)
	end)
end)
