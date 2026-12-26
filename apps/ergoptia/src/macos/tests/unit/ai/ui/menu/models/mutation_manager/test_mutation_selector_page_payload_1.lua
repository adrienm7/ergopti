--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_payload_1.lua

--- ==============================================================================
--- MODULE: Model Selector Page Payload Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: payload. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, same, ids, api_rows, names, entry = Kit.eq, Kit.same, Kit.ids, Kit.api_rows, Kit.names, Kit.entry
local checking = Kit.checking





helpers.describe("model selector page: collected panel actions", function()
	helpers.it("builds both panels against the live context in collection mode", function()
		Fixture.with({}, function(f)
			f.Page.collected()
			local ctx, panel = f.ctx, f.backend_ctx
			for _, pair in ipairs({ { panel.state, ctx.state }, { panel.keymap, ctx.keymap },
				{ panel.runtime_is_paused, ctx.is_paused }, { panel.models_mgr, ctx.models_mgr },
				{ panel.get_display_model_name, ctx.get_display_model_name }, { panel.switch_model, ctx.switch_model },
				{ panel.disable_model, ctx.disable_model }, { panel.save_prefs, ctx.save_prefs },
				{ panel.update_menu, ctx.update_menu }, { panel.WarmupCtrl, ctx.WarmupCtrl },
				{ panel.reset_llm_health_status, ctx.reset_llm_health_status },
				{ f.api_ctx.state, ctx.state }, { f.api_ctx.models_mgr, ctx.models_mgr } }) do
				same(pair[1], pair[2])
			end
			eq(panel.paused, false)
			eq(panel.is_paused(), false)
			eq(type(panel.collect), "table")
			eq(type(f.api_ctx.collect), "table")
			helpers.assert_true(panel.collect ~= f.api_ctx.collect)
			eq(f.api_ctx.local_server_rows, nil)
		end)
	end)

	helpers.it("admits a pause for configuration but not an unreadable one", function()
		for _, case in ipairs({ { true, false }, { false, false }, { "nil", true }, { "yes", true }, { "raise", true } }) do
			Fixture.with({}, function(f)
				f.ctx.is_paused = function()
					if case[1] == "raise" then error("unreadable") end
					if case[1] == "nil" then return nil end
					return case[1]
				end
				f.Page.collected()
				eq(f.backend_ctx.paused, case[2], tostring(case[1]))
				eq(f.backend_ctx.is_paused(), case[2], tostring(case[1]))
			end)
		end
	end)

	helpers.it("returns what the panels collected, the local rows under their own pause", function()
		Fixture.with({}, function(f)
			local activate = function() end
			local rows
			f.backend_build = function(panel)
				panel.collect.select = { "select" }
				rows = panel.local_server_rows(activate)
			end
			local test_active, remove_active = function() end, function() end
			f.api_build = function(panel)
				panel.collect.entries, panel.collect.select = { "entry" }, { "api_select" }
				panel.collect.add, panel.collect.providers = { "add" }, { "provider" }
				panel.collect.test_active, panel.collect.remove_active = test_active, remove_active
			end
			local collected = f.Page.collected()
			eq(rows, "ROWS")
			local local_ctx = collected.local_ctx
			same(Fixture.calls(f, "rows")[1][1], local_ctx)
			same(local_ctx.state, f.ctx.state)
			same(local_ctx.keymap, f.ctx.keymap)
			same(local_ctx.update_menu, f.ctx.update_menu)
			same(local_ctx.is_paused, f.ctx.native_is_paused)
			same(local_ctx.WarmupCtrl, f.ctx.WarmupCtrl)
			same(local_ctx.activate_api, activate)
			eq(collected.select, { "select" })
			eq(collected.entries, { "entry" })
			eq(collected.api_select, { "api_select" })
			eq(collected.add, { "add" })
			eq(collected.providers, { "provider" })
			same(collected.test_active, test_active)
			same(collected.remove_active, remove_active)
		end)
	end)
end)

helpers.describe("model selector page: collected panel actions", function()
	helpers.it("answers empty lists when the panels collected nothing", function()
		Fixture.with({}, function(f)
			eq(f.Page.collected(), { select = {}, entries = {}, api_select = {}, add = {}, providers = {} })
		end)
	end)

	helpers.it("collects for a payload built without collected actions", function()
		Fixture.with({}, function(f)
			f.api_build = function(panel) panel.collect.providers = { { id = "p" } } end
			local payload = f.Page.build_payload(f.ctx, f.probes)
			eq(Fixture.backend(payload, "api").providers, { { id = "p" } })
		end)
	end)
end)

helpers.describe("model selector page: backend groups", function()
	helpers.it("lists the three local backends then the API with their labels and tools", function()
		Fixture.with({}, function(f)
			local payload = Fixture.build(f)
			eq(ids(payload.backends), { "ollama", "mlx", "mtplx", "api" })
			for _, b in ipairs(payload.backends) do
				eq(b.emoji, "E:" .. b.id)
				eq(b.brand, "N:" .. b.id)
				eq(b.kind, b.id == "api" and "remote" or "local")
				eq(b.available, true, b.id)
				eq(b.reason_key, nil, b.id)
			end
			eq(Fixture.backend(payload, "ollama").add_model, true)
			eq(Fixture.backend(payload, "mlx").add_model, true)
			eq(Fixture.backend(payload, "mtplx").add_model, nil)
			eq(Fixture.backend(payload, "api").add_model, nil)
			eq(Fixture.backend(payload, "ollama").actions, {})
			eq(Fixture.backend(payload, "mtplx").actions, {})
			eq(Fixture.backend(payload, "api").actions, { { id = "rescan", text = "menu.llm.local_servers.rescan" } })
			eq(Fixture.backend(payload, "api").providers, { "providers" })
			eq(Fixture.backend(payload, "ollama").providers, nil)
			eq(payload.capabilities, { disable = true })
			eq(payload.backend, "ollama")
			eq(payload.active, "A")
		end)
	end)

	helpers.it("greys an unavailable backend without an add field", function()
		Fixture.with({}, function(f)
			f.deps_state.ollama.available = false
			local b = Fixture.backend(Fixture.build(f), "ollama")
			eq(b.available, false)
			eq(b.reason_key, "model_browser.reason_ollama_missing")
			eq(b.add_model, nil)
			eq(b.install, { state = "available" })
		end)
	end)

	helpers.it("offers MLX its token and port tools", function()
		Fixture.with({}, function(f)
			local function actions() return Fixture.backend(Fixture.build(f), "mlx").actions end
			eq(actions(), { { id = "hf_token", text = "HF menu.llm.hf_token_unset" },
				{ id = "mlx_port", text = "PORT MLX 3460" } })
			f.hf, f.port = true, 9999
			eq(actions(), { { id = "hf_token", text = "HF menu.llm.hf_token_set" },
				{ id = "mlx_port", text = "PORT MLX 9999" }, { id = "mlx_port_reset", text = "RESET 3460" } })
			f.api_mlx.get_port = nil
			eq(ids(actions()), { "hf_token" })
			package.loaded["ai.engine.api.mlx"] = nil
			local saved = package.preload["ai.engine.api.mlx"]
			package.preload["ai.engine.api.mlx"] = function() error("no server module") end
			eq(ids(actions()), { "hf_token" })
			package.preload["ai.engine.api.mlx"] = saved
		end)
	end)
end)

helpers.describe("model selector page: backend groups", function()
	helpers.it("marks the installed and default rows of each local backend", function()
		Fixture.with({}, function(f)
			f.installed = { ollama = { A = true, B = "yes" }, mlx = { B = true, A = "raise" } }
			f.mtp.packs[Fixture.MTP_REPO] = true
			local payload = Fixture.build(f)
			local function flags(backend, name)
				local row = Fixture.row(payload, backend, name)
				return { row.installed, row.is_default == true }
			end
			eq(flags("ollama", "A"), { true, true })
			eq(flags("ollama", "B"), { false, false })
			eq(flags("mlx", "A"), { false, false })
			eq(flags("mlx", "B"), { true, true })
			eq(flags("mtplx", "A"), { true, false })
			eq(Fixture.row(payload, "mtplx", "A").deletable, false)
			eq(Fixture.row(payload, "ollama", "A").deletable, nil)
			eq(Fixture.calls(f, "model_installed")[1], { Fixture.MTP_REPO })
			f.mtp.packs[Fixture.MTP_REPO] = "yes"
			eq(Fixture.row(Fixture.build(f), "mtplx", "A").installed, false)
		end)
	end)

	helpers.it("adds the user's models to their backend, never to MTPLX", function()
		Fixture.with({}, function(f)
			f.custom_rows = { ollama = { { name = "mine" }, { name = "lost" }, { name = "odd" } },
				mlx = { { name = "o/mine" } }, mtplx = { { name = "o/never" } } }
			f.installed = { ollama = { mine = true, lost = "raise", odd = "yes" } }
			local payload = Fixture.build(f)
			eq(Fixture.row(payload, "ollama", "mine"),
				{ name = "mine", runtime_name = "mine", custom = true, installed = true, deletable = false,
					backend = "ollama" })
			eq(Fixture.row(payload, "ollama", "lost").installed, false)
			eq(Fixture.row(payload, "ollama", "odd").installed, false)
			eq(Fixture.row(payload, "mlx", "o/mine").installed, false)
			eq(Fixture.row(payload, "mtplx", "o/never"), nil)
		end)
	end)
end)

helpers.describe("model selector page: API rows", function()
	helpers.it("asks the listing plan with the provider's defaults, extras and format", function()
		Fixture.with({}, function(f)
			f.api_remote.PROVIDERS = {
				p = { default_model = "def", model_extras = { x1 = {}, x2 = {} }, format = "openai" },
				q = { default_model = "qd", model_extras = "none" },
				bad = "text",
			}
			f.listing = { e1 = { state = "pending" } }
			f.entries[1] = entry("e1", "m1")
			f.entries[2] = entry("e2", "m2", { provider = "q" })
			f.entries[3] = entry("e3", "m3", { provider = "bad" })
			f.entries[4] = entry("e4", "m4", { provider = "unknown" })
			Fixture.build(f)
			local plans = Fixture.calls(f, "plan")
			local view = plans[1][1]
			table.sort(view.extras)
			eq(view, { model = "m1", default_model = "def", extras = { "x1", "x2" }, format = "openai" })
			eq(plans[1][2], { state = "pending" })
			eq(plans[2][1], { model = "m2", default_model = "qd", extras = {} })
			eq(plans[3][1], { model = "m3", default_model = "", extras = {} })
			eq(plans[4][1], { model = "m4", default_model = "", extras = {} })
			eq(Fixture.calls(f, "name_parts")[1], { "Prov/m1", "m1" })
			f.api_remote.PROVIDERS = "none"
			Fixture.build(f)
			eq(Fixture.calls(f, "plan")[5][1].default_model, "")
		end)
	end)

	helpers.it("draws each listed model of an entry, its own first, with its actions", function()
		Fixture.with({}, function(f)
			f.plans.m1 = { models = { { model = "other" }, { model = "m1" } } }
			f.entries[1] = entry("e1", "m1", { active = true, name = "Prov/m1 (host)" })
			local rows = api_rows(Fixture.build(f))
			local other = { id = "other_model", text = "model_browser.api_other_model" }
			eq(rows, {
				{ name = "Prov/m1 (host)", runtime_name = "m1", provider = "Prov", installed = true, entry_id = "e1",
					model = "m1", available = true, backend = "api", actions = { other,
						{ id = "test", text = "menu.llm.api_test_entry" },
						{ id = "remove", text = "menu.llm.api_remove_entry" } } },
				{ name = "Prov/other (host)", runtime_name = "other", provider = "Prov", installed = true,
					entry_id = "e1", model = "other", available = true, backend = "api", actions = { other } },
			})
		end)
	end)

	helpers.it("greys an entry without its key, and offers a new key only when the Keychain item is gone", function()
		Fixture.with({}, function(f)
			f.plans.m1 = { models = { { model = "x" }, { model = "m1" } } }
			f.entries[1] = entry("e1", "m1", { key_missing = true })
			f.entries[2] = entry("e2", "m2", { key_missing = true, key_absent = true, active = true })
			local rows = api_rows(Fixture.build(f))
			eq(Fixture.count(f, "plan"), 0, "a missing key asks no listing")
			eq(#rows, 2)
			eq(rows[1].available, false)
			eq(rows[1].hint_key, "model_browser.hint_api_no_key")
			eq(rows[1].key_absent, nil)
			eq(ids(rows[1].actions), { "other_model" })
			eq(rows[2].hint_key, "model_browser.hint_api_key_reenter")
			eq(rows[2].key_absent, true)
			eq(rows[2].actions[1], { id = "set_key", text = "menu.llm.local_servers.api_key" })
			eq(ids(rows[2].actions), { "set_key", "test", "remove" })
		end)
		Fixture.with({}, function(f)
			f.entries[1] = entry("e1", "m1", { key_absent = false, active = false })
			local row = api_rows(Fixture.build(f))[1]
			eq(row.key_absent, nil)
			eq(row.hint_key, nil)
			eq(row.available, true)
		end)
	end)
end)

helpers.describe("model selector page: API rows", function()
	helpers.it("keeps one row per name: each entry's own first, then the first known or typed one", function()
		Fixture.with({}, function(f)
			f.plans.a = { models = { { model = "a" }, { model = "b" }, { model = "c" } }, typed = { hint_key = "h1" } }
			f.plans.b = { models = { { model = "b" }, { model = "c" } }, typed = { hint_key = "h2" } }
			f.entries[1] = entry("e1", "a")
			f.entries[2] = entry("e2", "b")
			local rows = api_rows(Fixture.build(f))
			eq(names(rows), { "Prov/a", "Prov/b", "Prov/c", "Prov" })
			eq(rows[2].entry_id, "e2")
			eq(rows[3].entry_id, "e1")
			eq(rows[4], { name = "Prov", provider = "Prov", installed = true, entry_id = "e1", model = "a",
				typed = true, available = false, hint_key = "h1", backend = "api",
				actions = { { id = "other_model", text = "model_browser.api_other_model" } } })
		end)
		Fixture.with({}, function(f)
			f.plans.a = { models = { { model = "a" } }, typed = { hint_key = "h" } }
			f.entries[1] = entry("e1", "a", { name = "Prov/a (h:1)" })
			eq(names(api_rows(Fixture.build(f))), { "Prov/a (h:1)", "Prov (h:1)" })
		end)
	end)

	helpers.it("lists the discovered local servers after the entries", function()
		Fixture.with({}, function(f)
			f.entries[1] = entry("e1", "a")
			f.views = {
				{ id = "up", display_name = "Up", status = "up", models = { "m", "n" } },
				{ id = "bare", display_name = "Bare", status = "up" },
				{ id = "locked", display_name = "Locked", status = "needs_key" },
				{ id = "down", display_name = "Down", status = "down", models = { "z" } },
			}
			local rows = api_rows(Fixture.build(f))
			eq(names(rows), { "Prov/a", "Up/m", "Up/n", "Locked" })
			eq(rows[2], { name = "Up/m", runtime_name = "m", provider = "Up", installed = true, local_server = "up",
				model = "m", backend = "api" })
			eq(rows[4], { name = "Locked", provider = "Locked", installed = true, local_server = "locked",
				available = false, hint_key = "model_browser.hint_api_no_key", backend = "api",
				actions = { { id = "set_key", text = "menu.llm.local_servers.api_key" } } })
		end)
	end)

	helpers.it("names the active entry's own row as the active model of the API backend", function()
		Fixture.with({}, function(f)
			f.state.llm_backend, f.state.llm_model = "api", "stored"
			f.plans.a = { models = { { model = "other" }, { model = "a" } } }
			f.plans.z = { models = { { model = "z" } } }
			f.entries[1] = entry("e0", "z", { active = false })
			f.entries[2] = entry("e1", "a", { active = true, name = "Named/a" })
			f.views = { { id = "up", display_name = "Up", status = "up", models = { "a" } } }
			local payload = Fixture.build(f)
			eq(payload.active, "Named/a")
			eq(payload.backend, "api")
			f.entries[2].active = false
			eq(Fixture.build(f).active, "stored")
			f.entries[2].active = true
			f.state.llm_backend = "ollama"
			eq(Fixture.build(f).active, "stored", "a local backend keeps its stored model")
		end)
	end)

	helpers.it("names no row for an active entry whose model is not the row's", function()
		Fixture.with({}, function(f)
			f.state.llm_backend, f.state.llm_model = "api", "stored"
			f.plans.a = { models = { { model = "other" } } }
			f.entries[1] = entry("e1", "a", { active = true })
			eq(Fixture.build(f).active, "stored")
		end)
	end)
end)

helpers.describe("model selector page: refusal and probe in flight", function()
	helpers.it("greys every group with the config.toml cause", function()
		Fixture.with({}, function(f)
			f.read_only = "read.only"
			local payload = Fixture.build(f)
			for _, b in ipairs(payload.backends) do
				eq(b.available, false, b.id)
				eq(b.reason_key, "read.only", b.id)
				if b.id ~= "api" then eq(b.install, { state = "unsupported", reason_key = "read.only" }, b.id) end
			end
		end)
	end)

	helpers.it("treats an unreadable pause as paused on the install buttons", function()
		for _, case in ipairs({ { false, "available" }, { true, "unsupported" }, { "nil", "unsupported" } }) do
			Fixture.with({}, function(f)
				f.deps_state.ollama.available = false
				f.ctx.is_paused = function() if case[1] == "nil" then return nil end return case[1] end
				eq(Fixture.backend(Fixture.build(f), "ollama").install.state, case[2], tostring(case[1]))
			end)
		end
	end)

	helpers.it("asks again once while a probe is in flight, after the shared delay", function()
		Fixture.with({}, function(f)
			checking(f)
			local b = Fixture.backend(Fixture.build(f), "ollama")
			eq(b.install, { state = "checking" })
			eq(b.reason_key, nil)
			eq(b.available, false)
			eq(#f.deferred, 1)
			eq(f.deferred[1].delay, "ui/webview_ready_safety_flush_ms")
			eq(f.deferred[1].label, "model_selector_page.runtime_probe")
			Fixture.build(f)
			eq(#f.deferred, 1, "one recheck at a time")
			eq(Fixture.count(f, "refresh"), 0)
			f.deferred[1].fn()
			eq(Fixture.count(f, "refresh"), 1)
			f.deferred[1].fn()
			eq(Fixture.count(f, "refresh"), 1, "a fired recheck fires once")
			Fixture.build(f)
			eq(#f.deferred, 2)
			f.deferred[1].fn()
			eq(Fixture.count(f, "refresh"), 1, "a stale recheck stays silent")
			eq(Fixture.lines(f, "error"), {})
		end)
	end)

	helpers.it("logs a recheck it cannot schedule and tries again", function()
		for _, hook in ipairs({ function() return "yes" end, function() error("timer") end }) do
			Fixture.with({}, function(f)
				checking(f)
				f.defer_hook = hook
				Fixture.build(f)
				eq(Fixture.lines(f, "error"), { "Runtime probe refresh could not be scheduled." })
				f.defer_hook = nil
				Fixture.build(f)
				eq(#f.deferred, 2)
				f.deferred[1].fn()
				eq(Fixture.count(f, "refresh"), 0, "the refused attempt owns nothing")
			end)
		end
	end)
end)
