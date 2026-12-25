--- tests/unit/ai/ui/test_backend_rows_entries_outcomes.lua

--- ==============================================================================
--- MODULE: AI Backend Rows Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/backend_rows.lua (the API group of the model selector page
--- and the tray's model button) with a fake provider client, entry store,
--- dialogs and engine, and checks the rows, what each action writes and in which
--- order it gives up.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.backend_rows_world")
local PROVIDERS = World.PROVIDERS
local entry = World.entry
local with_world = World.with_world
local names = World.names
local action_ids = World.action_ids
local logged = World.logged
local SAVE_FAILED = World.SAVE_FAILED

local Brands = require("ai.engine.api.backend_brands")

local STALE = {
	["the page is retired"] = function(w) w.page_ok = false end,
	["the entry was removed"] = function(w) w.entries = {} end,
	["the page probe raises"] = function(w) w.page_raises = true end,
}

helpers.describe("backend rows: the tray's model button", function()
	helpers.it("names Ollama's model, or says none", function()
		with_world(function(w)
			w.backend, w.model = "ollama", "qwen3:4b"
			helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("ollama", "qwen3:4b"))
			for _, none in ipairs({ "", 4 }) do
				w.model = none
				helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("ollama", "menu.llm.no_model_none"))
			end
			helpers.assert_eq(w.module.caption({}), Brands.selector_caption("ollama", "menu.llm.no_model_none"))
		end)
	end)

	helpers.it("names the active API entry by its provider and model", function()
		with_world(function(w)
			local cases = { { entry("a", "cloud", "m9"), "Cloud/m9" }, { entry("a", "cloud"), "Cloud/c-def" },
				{ entry("a", "custom"), "Custom" }, { entry("a", "unknown"), "menu.llm.no_model_none" } }
			for _, case in ipairs(cases) do
				w.active = case[1]
				helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("api", case[2]))
			end
			w.active = nil
			helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("api", "menu.llm.no_model_none"))
		end)
	end)

	helpers.it("shows no model for a provider without a display name", function()
		with_world(function(w)
			for _, label in ipairs({ "", 3 }) do
				w.remote.provider = function() return { label = label, default_model = "x" } end
				w.active = entry("a", "cloud", "m")
				helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("api", "menu.llm.no_model_none"))
			end
		end)
	end)
end)

helpers.describe("backend rows: the page binding", function()
	helpers.it("binds the dialogs, the Ollama install ports and the listing port", function()
		with_world(function(w)
			local bound, listener
			package.loaded["ai.ui.model_browser.bridge"] = {
				bind = function(options) bound = options end,
				on_download_progress = function(tag, percent) return tag .. "=" .. percent end,
			}
			package.loaded["ai.engine.ollama.install_state"] = { capture = function(engine) return engine, "why" end }
			package.loaded["ai.engine.local_servers.model_download"] = {
				set_progress_listener = function(fn) listener = fn end }
			local options = { dialogs = {}, on_changed = {}, delete_model = {}, context = {} }
			w.module.bind_page(w.llm, options)
			helpers.assert_true(bound.llm == w.llm)
			helpers.assert_true(bound.dialogs == options.dialogs)
			helpers.assert_true(bound.on_changed == options.on_changed)
			helpers.assert_true(bound.delete_model == options.delete_model)
			helpers.assert_true(bound.context == options.context)
			helpers.assert_eq({ bound.ollama_state("engine") }, { "engine", "why" })
			helpers.assert_eq(listener("m", 4), "m=4")
			local function engine(pending, enabled)
				return { runtime_pending = function() return pending end, is_enabled = function() return enabled end,
					enable = function(callback) return callback() end }
			end
			helpers.assert_eq(bound.ollama_install_phase(engine(true, true)), "running")
			helpers.assert_eq(bound.ollama_install_phase(engine(false, true)), "ai_on")
			helpers.assert_eq(bound.ollama_install_phase(engine(nil, false)), "idle")
			helpers.assert_eq(bound.install_ollama(engine(), function() return true end), true)
			helpers.assert_eq(bound.install_ollama(engine(), function() return "no" end), false)
			helpers.assert_true(bound.listing.targets == w.module.listing_targets)
			helpers.assert_eq(bound.listing.list("entry", "done"), "listing")
			helpers.assert_eq(w.listed, { "entry", "done" })
		end)
	end)

	helpers.it("lists only chat entries of listing providers whose key is accepted", function()
		with_world(function(w)
			local good, jev, unknown, no_key = entry("a", "cloud"), entry("b", "jev"), entry("c", "nope"),
				entry("d", "openai")
			no_key.token = ""
			local mute = entry("e", "custom")
			w.chat.custom = false
			w.entries = { jev, unknown, no_key, mute, good }
			local targets = w.module.listing_targets()
			helpers.assert_eq(#targets, 1)
			helpers.assert_true(targets[1] == good)
			helpers.assert_eq(w.served_use, "chat")
			helpers.assert_eq(w.allowed_asked, { "cloud", "t-a", "" })
		end)
	end)

	helpers.it("lists at most the shared entry limit", function()
		with_world(function(w)
			local max = require("ai.engine.api.model_listing").MAX_ENTRIES
			for index = 1, max + 2 do w.entries[index] = entry("e" .. index, "cloud") end
			helpers.assert_eq(#w.module.listing_targets(), max)
		end)
	end)

	for _, gone in ipairs({ "ai.engine.api.api_remote", "ai.engine.settings.api_entries" }) do
		helpers.it("lists nothing without " .. gone, function()
			with_world(function(w)
				w.entries = { entry("a", "cloud") }
				package.loaded[gone] = nil
				package.preload[gone] = function() error("absent") end
				local targets = w.module.listing_targets()
				local page = w.page()
				package.preload[gone] = nil
				helpers.assert_eq(targets, {})
				helpers.assert_eq(page, { rows = {}, providers = {}, tools = {} })
				helpers.assert_true(logged(w, "error: ") ~= nil)
			end)
		end)
	end
end)

helpers.describe("backend rows: the entries of the page (1/5)", function()
	helpers.it("lists each entry's models, then its other models and typed row", function()
		with_world(function(w)
			local cloud, jev = entry("a", "cloud"), entry("b", "jev")
			w.entries, w.active = { cloud, jev }, cloud
			local api = w.page()
			helpers.assert_eq(names(api.rows), { "cloud/c-def", "jev/jev-1", "cloud/c-extra", "cloud" })
			local own, other, typed, decisions = w.row("cloud/c-def"), w.row("cloud/c-extra"), w.row("cloud"),
				w.row("jev/jev-1")
			helpers.assert_eq({ own.runtime_name, own.provider, own.installed, own.available, own.current },
				{ "c-def", "cloud", true, true, true })
			helpers.assert_nil(own.alternative)
			helpers.assert_eq(action_ids(own), { "test", "remove" })
			helpers.assert_eq({ other.runtime_name, other.alternative, other.current, other.available },
				{ "c-extra", true, false, true })
			helpers.assert_eq(other.actions, {})
			helpers.assert_eq({ typed.runtime_name, typed.typed, typed.available, typed.installed },
				{ "c-def", true, false, true })
			helpers.assert_eq(typed.hint_key, "model_browser.hint_api_listing_unavailable")
			helpers.assert_eq(action_ids(typed), { "other_model" })
			helpers.assert_eq({ decisions.available, decisions.current, decisions.runtime_name },
				{ false, false, "jev-1" })
			helpers.assert_nil(decisions.run)
			helpers.assert_eq(action_ids(decisions), { "test", "remove" })
			local providers = {}
			for index, provider in ipairs(api.providers) do providers[index] = provider.id .. "/" .. provider.label end
			helpers.assert_eq(providers[1], "cloud/Cloud")
			helpers.assert_eq(#providers, #PROVIDERS)
			helpers.assert_eq(api.tools, {})
		end)
	end)

	helpers.it("gives an inactive chat entry no action and no current mark", function()
		with_world(function(w)
			w.entries, w.active = { entry("a", "cloud"), entry("b", "openai") }, nil
			w.page()
			helpers.assert_eq(w.row("cloud/c-def").current, false)
			helpers.assert_eq(w.row("cloud/c-def").actions, {})
		end)
	end)

	helpers.it("shows the listed models once the provider answered", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud", "kept") }
			w.page({ a = { state = "listed", ids = { "one", "kept" } } })
			helpers.assert_eq(names(w.api_page.rows), { "cloud/kept", "cloud/one" })
		end)
	end)

	helpers.it("keeps one row when two entries share a name, the entry's own model first", function()
		with_world(function(w)
			local first, second = entry("a", "cloud", "m1", "https://h.test"), entry("b", "cloud", "m2", "https://h.test")
			w.entries = { first, second }
			w.page({ a = { state = "listed", ids = { "m1", "m2" } }, b = { state = "listed", ids = { "m1", "m2" } } })
			local seen = names(w.api_page.rows)
			helpers.assert_eq(seen, { "cloud/m1", "cloud/m2" })
			w.row("cloud/m2").run()
			helpers.assert_eq(w.sets, { { "active", "b" } })
		end)
	end)

	helpers.it("names entries apart by address, falling back to the provider's", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud"), entry("b", "cloud", "c-def", "https://other.test/v1") }
			w.page()
			helpers.assert_true(w.row("cloud/c-def (cloud.test)") ~= nil)
			helpers.assert_true(w.row("cloud/c-def (other.test)") ~= nil)
		end)
	end)
end)

helpers.describe("backend rows: the entries of the page (2/5)", function()
	helpers.it("selects an entry's own model", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			helpers.assert_eq(w.row("cloud/c-def").run(), true)
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.sets, { { "active", "a" } })
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("selects another of an entry's models", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			helpers.assert_eq(w.row("cloud/c-extra").run(), true)
			helpers.assert_eq(w.sets, { { "model", "a", "c-extra" } })
		end)
	end)

	helpers.it("uses a typed model, trimmed", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			w.answers = { "  typed-1 " }
			helpers.assert_eq(w.act("cloud", "other_model"), true)
			helpers.assert_eq(w.prompts[1], { title = "cloud/c-def", text = "menu.llm.api_prompt_model",
				initial = "c-def" })
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.sets, { { "model", "a", "typed-1" } })
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("ignores a cancelled or blank typed model", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			for _, answer in ipairs({ "   ", "", false }) do
				w.answers = { answer or nil }
				helpers.assert_eq(w.act("cloud", "other_model"), false)
			end
			helpers.assert_eq(#w.backends, 0)
			helpers.assert_eq(#w.sets, 0)
		end)
	end)

	helpers.it("tests and removes the active entry", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			helpers.assert_eq(w.act("cloud/c-def", "test"), true)
			helpers.assert_true(w.tests[1].entry == cloud)
			helpers.assert_eq(w.tests[1].admit(), true)
			helpers.assert_eq(w.act("cloud/c-def", "remove"), true)
			helpers.assert_eq(w.confirms[1], { "Remove cloud/c-def?", "menu.llm.api_remove_confirm_body" })
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.sets, { { "remove", "a" } })
			helpers.assert_eq(w.changes, 1)
			w.active = nil
			helpers.assert_eq(w.tests[1].admit(), false)
			helpers.assert_eq(w.act("cloud/c-def", "test"), false)
			helpers.assert_eq(w.act("cloud/c-def", "remove"), false)
			helpers.assert_eq(#w.sets, 1)
		end)
	end)
end)

helpers.describe("backend rows: the entries of the page (3/5)", function()
	for _, id in ipairs({ "jev", "missing" }) do
		helpers.it("removes a " .. id .. " entry after confirmation", function()
			with_world(function(w)
				local held = entry("a", "jev")
				w.entries = { held }
				if id == "missing" then w.missing.a = true end
				w.page()
				local name = "jev/jev-1"
				w.confirm = false
				helpers.assert_eq(w.act(name, "remove"), false)
				w.confirm = "yes"
				helpers.assert_eq(w.act(name, "remove"), false)
				helpers.assert_eq(#w.sets, 0)
				w.confirm = true
				helpers.assert_eq(w.act(name, "remove"), true)
				helpers.assert_eq(w.sets, { { "remove", "a" } })
				helpers.assert_eq(w.changes, 1)
				helpers.assert_eq(w.confirms[1], { "Remove jev/jev-1?", "menu.llm.api_remove_confirm_body" })
				w.store_ok = false
				helpers.assert_eq(w.act(name, "remove"), false)
				helpers.assert_eq(w.errors[1], { SAVE_FAILED, "common.error_title" })
				helpers.assert_eq(w.changes, 1)
				w.store_ok = true
				w.on_confirm = function() w.entries = {} end
				helpers.assert_eq(w.act(name, "remove"), false)
				w.on_confirm = nil
				helpers.assert_eq(w.act(name, "remove"), false)
				helpers.assert_eq(#w.sets, 2)
			end)
		end)
	end

	helpers.it("greys an entry restored without its key and takes the key again", function()
		with_world(function(w)
			w.entries, w.active = { entry("a", "cloud") }, nil
			w.missing.a = true
			w.page()
			helpers.assert_eq(#w.api_page.rows, 1)
			local row = w.row("cloud/c-def")
			helpers.assert_eq({ row.provider, row.installed, row.available, row.hint_key },
				{ "cloud", true, false, "model_browser.hint_api_key_reenter" })
			helpers.assert_eq(action_ids(row), { "set_key", "remove" })
			helpers.assert_eq(row.actions[1].text, "menu.llm.local_servers.api_key")
			helpers.assert_eq(row.actions[2].text, "menu.llm.api_remove_entry")
			w.answers = { "fresh" }
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), true)
			helpers.assert_eq(w.prompts[1], { title = "cloud/c-def", text = "menu.llm.api_prompt_token",
				initial = "", hidden = true })
			helpers.assert_eq(w.sets, { { "token", "a", "fresh" } })
			helpers.assert_eq(w.changes, 1)
			for _, answer in ipairs({ "", 5 }) do
				w.answers = { answer }
				helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			end
			w.answers = { "k" }
			w.on_prompt = function() w.entries = {} end
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			w.on_prompt = nil
			w.answers = { "k" }
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			helpers.assert_eq(#w.sets, 1)
		end)
	end)
end)

helpers.describe("backend rows: the entries of the page (4/5)", function()
	helpers.it("names why a key was not stored", function()
		local Store = require("ai.engine.settings.api_token_store")
		local cases = { { Store.TOOL_MISSING, "menu.llm.api_key_secret_tool_missing" },
			{ "no collection", "menu.llm.api_key_no_secret_store" }, { false, SAVE_FAILED } }
		for _, case in ipairs(cases) do
			with_world(function(w)
				w.entries = { entry("a", "cloud") }
				w.missing.a, w.store_ok, w.refusal = true, false, case[1] or nil
				w.page()
				w.answers = { "k" }
				helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
				helpers.assert_eq(w.errors, { { case[2], "common.error_title" } })
				helpers.assert_eq(w.changes, 0)
				if case[1] then helpers.assert_true(logged(w, case[1]) ~= nil) end
			end)
		end
	end)

	for name, make_stale in pairs(STALE) do
		helpers.it("does nothing from a row once " .. name, function()
			with_world(function(w)
				local jev = entry("b", "jev")
				w.entries, w.page_ok = { entry("a", "cloud"), jev }, true
				w.page_current = function()
					if w.page_raises then error("gone") end
					return w.page_ok
				end
				w.page()
				make_stale(w)
				w.answers = { "x", "x" }
				helpers.assert_eq(w.row("cloud/c-def").run(), false)
				helpers.assert_eq(w.row("cloud/c-extra").run(), false)
				helpers.assert_eq(w.act("cloud", "other_model"), false)
				helpers.assert_eq(w.act("jev/jev-1", "remove"), false)
				helpers.assert_eq(#w.backends + #w.sets + #w.confirms + #w.prompts, 0)
			end)
		end)
	end

	helpers.it("gives up when the entry leaves while the backend switches", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			local held = w.entries[1]
			w.on_backend = function() w.entries = {} end
			helpers.assert_eq(w.row("cloud/c-def").run(), false)
			w.entries = { held }
			w.answers = { "typed" }
			helpers.assert_eq(w.act("cloud", "other_model"), false)
			helpers.assert_eq(#w.sets, 0)
			helpers.assert_eq(#w.errors, 0)
		end)
	end)

	helpers.it("gives up when the entry leaves during the typed model dialog", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			w.answers = { "typed" }
			w.on_prompt = function() w.entries = {} end
			helpers.assert_eq(w.act("cloud", "other_model"), false)
			helpers.assert_eq(#w.backends, 0)
		end)
	end)
end)

helpers.describe("backend rows: the entries of the page (5/5)", function()
	helpers.it("reports a refused backend switch or selection save", function()
		for _, case in ipairs({ "backend", "store" }) do
			with_world(function(w)
				local cloud = entry("a", "cloud")
				w.entries = { cloud }
				w.page()
				if case == "backend" then w.backend_refused = true else w.store_ok = false end
				w.answers = { "typed" }
				helpers.assert_eq(w.row("cloud/c-def").run(), false)
				helpers.assert_eq(w.act("cloud", "other_model"), false)
				helpers.assert_eq(w.changes, 0)
				helpers.assert_eq(#w.errors, 2)
				helpers.assert_eq(w.errors[1], { SAVE_FAILED, "common.error_title" })
				helpers.assert_eq(#w.sets, case == "backend" and 0 or 2)
			end)
		end
	end)

	for _, case in ipairs({ "backend", "store" }) do
		helpers.it("keeps the active entry when its removal is refused by the " .. case, function()
			with_world(function(w)
				local cloud = entry("a", "cloud")
				w.entries, w.active = { cloud }, cloud
				w.page()
				if case == "backend" then w.backend_refused = true else w.store_ok = false end
				helpers.assert_eq(w.act("cloud/c-def", "remove"), false)
				helpers.assert_eq(w.errors, { { SAVE_FAILED, "common.error_title" } })
				helpers.assert_eq(w.changes, 0)
				helpers.assert_eq(#w.sets, case == "backend" and 0 or 1)
			end)
		end)
	end

	helpers.it("rechecks the active entry around the removal dialog and backend switch", function()
		for _, moment in ipairs({ "confirm", "on_backend", "declined", "page" }) do
			with_world(function(w)
				local cloud = entry("a", "cloud")
				w.entries, w.active, w.page_ok = { cloud }, cloud, true
				w.page_current = function() return w.page_ok end
				w.page()
				if moment == "confirm" then w.on_confirm = function() w.active = nil end
				elseif moment == "on_backend" then w.on_backend = function() w.active = nil end
				elseif moment == "declined" then w.confirm = 1
				else w.on_confirm = function() w.page_ok = false end end
				helpers.assert_eq(w.act("cloud/c-def", "remove"), false, moment)
				helpers.assert_eq(#w.sets, 0, moment)
				helpers.assert_eq(#w.backends, moment == "on_backend" and 1 or 0, moment)
				helpers.assert_eq(#w.errors, 0, moment)
			end)
		end
	end)
end)
