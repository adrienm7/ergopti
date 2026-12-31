--- tests/unit/ai/engine/backends/test_local_openai_backends_catalogue.lua

--- ==============================================================================
--- MODULE: Local OpenAI-Compatible Servers (macOS)
--- DESCRIPTION:
--- Drives the real catalogue (common/ai/data/local_servers.json), the
--- detection (ai/engine/local_servers/local_servers.lua), the remote backend that sends
--- their requests (ai/engine/api/remote.lua), the API entry persistence
--- (ai/engine/init.lua) and the AI menus (local_server_panel, agent_panel),
--- with the HTTP transport, the settings store and the dialogs faked:
--- - each server is a keyless provider of the openai format, outside the
---   remote catalogue's order, serving every use of provider_uses;
--- - a sweep lists only the servers whose models endpoint answers, with their
---   models, and a 401 as a server that wants a key;
--- - predictions and agent requests take the OpenAI chat shape with no key;
--- - a chosen model is stored as a keyless API entry that reads back;
--- - a failure is classified and reported once to the menu, which offers the fix.
---
--- ROOT CAUSE ENCODED:
--- The AI menu offered Ollama and MLX, which it installs, and remote
--- providers that need a key. A server the user already runs (oMLX, LM Studio,
--- llama.cpp, Jan) could not be chosen: none was detected, and every API entry
--- had to carry a key.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.ai.engine.backends.local_openai_backends_fixture"] = nil
local Fixture = require("tests.support.ai.engine.backends.local_openai_backends_fixture")
local SERVERS = Fixture.SERVERS
local answer_sweep = Fixture.answer_sweep
local completion_answer = Fixture.completion_answer
local json = Fixture.json
local models_answer = Fixture.models_answer
local read_json = Fixture.read_json
local row_starting = Fixture.row_starting
local with_backend = Fixture.with_backend
local with_panel = Fixture.with_panel





-- =====================================
-- =====================================
-- ======= 1/ Catalogue ================
-- =====================================
-- =====================================

helpers.describe("Local OpenAI-compatible servers: catalogue (local-openai-backends)", function()
	helpers.it("lists oMLX, LM Studio, llama.cpp / LocalAI and Jan at their documented ports (local-openai-backends)",
		function()
			local catalogue = read_json("ai/data/local_servers.json")
			-- The four first servers keep their place; the others follow them.
			for index, id in ipairs(SERVERS) do helpers.assert_eq(catalogue.server_order[index], id) end
			local expected = {
				omlx = "http://127.0.0.1:8000/v1", lmstudio = "http://127.0.0.1:1234/v1",
				llamacpp = "http://127.0.0.1:8080/v1", jan = "http://127.0.0.1:1337/v1",
			}
			local providers = read_json("ai/data/api_providers.json").providers
			for id, base_url in pairs(expected) do
				-- The IPv4 literal every server binds by default, never the name
				-- localhost, which may resolve to ::1 first or follow the system
				-- proxy: the Mac of #99 never saw a running oMLX through it
				helpers.assert_true(catalogue.servers[id].base_url:match("^http://127%.0%.0%.1:%d+/v1$") ~= nil,
					id .. " is probed at the IPv4 loopback literal (local-servers-ipv4-loopback-99)")
				helpers.assert_eq(catalogue.servers[id].base_url, base_url, id .. " default address")
				helpers.assert_true(type(catalogue.servers[id]._source) == "string", id .. " names its source")
				helpers.assert_eq(providers[id], nil, id .. " must not be a remote provider id")
			end
		end)

	helpers.it("registers each server as a keyless openai provider outside the remote order (local-openai-backends)",
		function()
			with_backend(function(api)
				local ProviderUses = require("ai.engine.api.provider_uses")
				for _, id in ipairs(SERVERS) do
					local provider = api.PROVIDERS[id]
					helpers.assert_true(provider ~= nil and provider.local_server == true, id .. " is registered")
					helpers.assert_eq(provider.format, "openai")
					helpers.assert_true(api.is_local_server(id))
					for _, listed in ipairs(api.PROVIDER_ORDER) do
						helpers.assert_true(listed ~= id, id .. " is listed only while it answers")
					end
					for _, use in ipairs({ ProviderUses.PREDICTION, ProviderUses.SYSTEM1, ProviderUses.SYSTEM2,
						ProviderUses.VISION }) do
						helpers.assert_true(api.provider_serves(id, use), id .. " serves " .. use)
					end
				end
				helpers.assert_true(not api.is_local_server("openai"), "a remote provider is not local")
			end)
		end)
end)




-- =====================================
-- =====================================
-- ======= 2/ Detection ================
-- =====================================
-- =====================================

helpers.describe("Local OpenAI-compatible servers: detection (local-openai-backends)", function()
	helpers.it("lists only the servers whose models endpoint answers, with their models (local-openai-backends)",
		function()
			with_backend(function(api, LocalServers, world)
				local done = {}
				helpers.assert_eq(LocalServers.is_stale(), true, "nothing was swept yet")
				helpers.assert_eq(api.detect_local_servers(function(changed) done[#done + 1] = changed end), true)
				helpers.assert_eq(#world.probes, 4, "every server is probed at once")
				helpers.assert_eq(world.probe("omlx").url, "http://127.0.0.1:8000/v1/models")
				helpers.assert_eq(world.probe("lmstudio").url, "http://127.0.0.1:1234/v1/models")
				helpers.assert_eq(world.probe("llamacpp").url, "http://127.0.0.1:8080/v1/models")
				helpers.assert_eq(world.probe("jan").url, "http://127.0.0.1:1337/v1/models")
				helpers.assert_eq(world.probe("omlx").headers.Authorization, nil, "no key unless the user gives one")
				helpers.assert_true(LocalServers.is_sweeping())

				world.probe("omlx").callback(models_answer({ "Qwen3-8B-4bit", "gemma-3-4b-it" }))
				world.probe("lmstudio").callback({ ok = false, status = 0, error = "connection refused" })
				world.probe("llamacpp").callback({ ok = false, status = 401, body = "{}" })
				helpers.assert_eq(#done, 0, "the verdicts publish together")
				world.probe("jan").callback({ ok = true, status = 200, body = "<html>another service</html>" })

				helpers.assert_eq(#done, 1)
				helpers.assert_eq(done[1], true, "the verdicts changed")
				helpers.assert_eq(table.concat(LocalServers.detected(), ","), "omlx,llamacpp")
				helpers.assert_eq(LocalServers.result("omlx").status, LocalServers.STATUS_UP)
				helpers.assert_eq(table.concat(LocalServers.result("omlx").models, ","), "Qwen3-8B-4bit,gemma-3-4b-it")
				helpers.assert_eq(LocalServers.result("llamacpp").status, LocalServers.STATUS_NEEDS_KEY)
				helpers.assert_eq(LocalServers.result("jan").status, LocalServers.STATUS_DOWN,
					"a 200 that is not a models list is another service")
				helpers.assert_eq(LocalServers.is_stale(), false)

				-- The same verdicts again change nothing, and a late answer of an
				-- older sweep is dropped
				local first_omlx = world.probe("omlx")
				api.detect_local_servers(function(changed) done[#done + 1] = changed end)
				first_omlx.callback(models_answer({ "stale" }))
				answer_sweep(world, {
					omlx = models_answer({ "Qwen3-8B-4bit", "gemma-3-4b-it" }),
					llamacpp = { ok = false, status = 401 },
				})
				helpers.assert_eq(#done, 2)
				helpers.assert_eq(done[2], false, "nothing changed")
				helpers.assert_eq(table.concat(LocalServers.result("omlx").models, ","), "Qwen3-8B-4bit,gemma-3-4b-it")
			end)
		end)

	helpers.it("probes a server at its entry's address, with its key (local-openai-backends)", function()
		with_backend(function(api, LocalServers, world)
			api.set_entries({ {
				id = "local-lmstudio", provider = "lmstudio", base_url = "http://127.0.0.1:4321/v1",
				token = "lm-key", model = "qwen2.5-7b-instruct",
			} })
			LocalServers.set_pending("jan", { base_url = "http://127.0.0.1:1400/v1" })
			api.detect_local_servers()
			helpers.assert_eq(world.probe("lmstudio").url, "http://127.0.0.1:4321/v1/models")
			helpers.assert_eq(world.probe("lmstudio").headers.Authorization, "Bearer lm-key")
			helpers.assert_eq(world.probe("jan").url, "http://127.0.0.1:1400/v1/models",
				"an address typed before any model is chosen is probed")
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 3/ Requests =================
-- =====================================
-- =====================================

helpers.describe("Local OpenAI-compatible servers: requests (local-openai-backends)", function()
	helpers.it("sends a prediction in the OpenAI chat shape, with no key (local-openai-backends)", function()
		with_backend(function(api, _, world)
			api.set_entries({ {
				id = "local-lmstudio", provider = "lmstudio", base_url = "", token = "", model = "qwen2.5-7b-instruct",
			} })
			api.set_active_entry_id("local-lmstudio")
			local answers, failures = {}, 0
			api.request_raw(nil, "Complete the text.", "Bonjour, je", "", 0.2, 32,
				function(text) answers[#answers + 1] = text end, function() failures = failures + 1 end)
			helpers.assert_eq(#world.posts, 1, "a keyless local entry is sent")
			local post = world.posts[1]
			helpers.assert_eq(post.client, "_infer_client")
			helpers.assert_eq(post.url, "http://127.0.0.1:1234/v1/chat/completions")
			helpers.assert_eq(post.headers.Authorization, nil)
			helpers.assert_eq(post.headers["Content-Type"], "application/json")
			helpers.assert_eq(post.body.model, "qwen2.5-7b-instruct")
			helpers.assert_eq(post.body.stream, false)
			helpers.assert_eq(post.body.max_tokens, 32)
			helpers.assert_eq(post.body.messages[1].role, "system")
			helpers.assert_eq(post.body.messages[1].content, "Complete the text.")
			helpers.assert_eq(post.body.messages[2].role, "user")
			helpers.assert_eq(post.body.messages[2].content, "Bonjour, je")
			post.callback(completion_answer("suis là"))
			helpers.assert_eq(answers[1], "suis là")
			helpers.assert_eq(failures, 0)
		end)
	end)

	helpers.it("sends an agent request to a server that has no entry (local-openai-backends)", function()
		with_backend(function(api, _, world)
			local ProviderUses = require("ai.engine.api.provider_uses")
			helpers.assert_eq(api.provider_status("omlx", ProviderUses.SYSTEM2), true)
			helpers.assert_eq(select(2, api.provider_status("openai", ProviderUses.SYSTEM2)), "no_entry",
				"a remote provider still needs its entry")
			local texts = {}
			local body = { model = "Qwen3-8B-4bit", stream = false,
				messages = { { role = "system", content = "S" }, { role = "user", content = "T" } } }
			helpers.assert_eq(api.request_chat("omlx", "Qwen3-8B-4bit", body,
				function(text) texts[#texts + 1] = text end, function() end), true)
			local post = world.posts[1]
			helpers.assert_eq(post.client, "_vision_client")
			helpers.assert_eq(post.url, "http://127.0.0.1:8000/v1/chat/completions")
			helpers.assert_eq(post.headers.Authorization, nil)
			helpers.assert_eq(post.body.model, "Qwen3-8B-4bit")
			post.callback(completion_answer("ACTIONS: []"))
			helpers.assert_eq(texts[1], "ACTIONS: []")
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 4/ Failures =================
-- =====================================
-- =====================================

helpers.describe("Local OpenAI-compatible servers: failures (local-openai-backends)", function()
	helpers.it("classifies what the user can fix (local-openai-backends)", function()
		with_backend(function(_, LocalServers)
			helpers.assert_eq(LocalServers.classify_failure(0), LocalServers.FAILURE_NOT_RUNNING)
			helpers.assert_eq(LocalServers.classify_failure(401), LocalServers.FAILURE_NEEDS_KEY)
			helpers.assert_eq(LocalServers.classify_failure(403), LocalServers.FAILURE_NEEDS_KEY)
			helpers.assert_eq(LocalServers.classify_failure(404, "Not Found"), LocalServers.FAILURE_MODEL_MISSING)
			helpers.assert_eq(LocalServers.classify_failure(400, "Model 'x' not found"),
				LocalServers.FAILURE_MODEL_MISSING)
			helpers.assert_eq(LocalServers.classify_failure(400, "Invalid temperature"), nil)
			helpers.assert_eq(LocalServers.classify_failure(500, "boom"), nil)
		end)
	end)

	helpers.it("reports a failed prediction once to the menu's handler (local-openai-backends)", function()
		with_backend(function(api, LocalServers, world)
			local reports = {}
			helpers.assert_eq(LocalServers.report_failure("lmstudio", 404, "", "gone-model"),
				LocalServers.FAILURE_MODEL_MISSING)
			LocalServers.set_failure_handler(function(id, kind, detail)
				reports[#reports + 1] = { id = id, kind = kind, detail = detail }
			end)
			api.set_entries({ { id = "local-lmstudio", provider = "lmstudio", token = "", model = "gone-model" } })
			api.set_active_entry_id("local-lmstudio")
			local function predict()
				api.request_raw(nil, "S", "text", "", 0.2, 16, function() end, function() end)
				return world.posts[#world.posts]
			end
			predict().callback({ ok = false, status = 404, headers = {},
				body = json.encode({ error = { message = "Model gone-model not found" } }) })
			helpers.assert_eq(#reports, 1, "a failure before the menu registered its handler is not swallowed")
			helpers.assert_eq(reports[1].id, "lmstudio")
			helpers.assert_eq(reports[1].kind, LocalServers.FAILURE_MODEL_MISSING)
			helpers.assert_eq(reports[1].detail.model, "gone-model")
			predict().callback({ ok = false, status = 404, headers = {}, body = "" })
			helpers.assert_eq(#reports, 1, "the same failure is reported once")
			predict().callback({ ok = false, status = 0, headers = {} })
			helpers.assert_eq(reports[2].kind, LocalServers.FAILURE_NOT_RUNNING)
			predict().callback(completion_answer("ok"))
			predict().callback({ ok = false, status = 0, headers = {} })
			helpers.assert_eq(#reports, 3, "an answer clears the report")
			LocalServers.set_failure_handler(nil)
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 5/ Persistence ==============
-- =====================================
-- =====================================

--- Runs the real LLM core's API entry persistence over a faked settings store
--- and Keychain.
--- @param store table The settings store.
--- @param entries table Runtime entries.
--- @param active_id string Runtime active entry.
--- @param body function Receives (llm, fixture).
local function with_persistence(store, entries, active_id, body)
	local owned = {
		"ai.engine", "ai.engine.settings.profiles", "ai.engine.api.ollama", "ai.engine.api.mlx",
		"ai.engine.api.remote", "ai.engine.api.token_crypto", "ai.engine.api.common",
		"core.logger.engine.logger", "core.fs.engine.paths", "core.events.timer_scheduler", "core.fs.adapters.storage",
	}
	helpers.with_fresh_modules(owned, function()
		local fixture = { encrypt_jobs = {}, errors = {} }
		package.loaded["ai.engine.api.remote"] = {
			set_entries = function(value) entries = value end,
			get_entries = function() return entries end,
			set_active_entry_id = function(value) active_id = value end,
			get_active_entry_id = function() return active_id end,
			prewarm_active_entry_decrypt = function() end,
			is_local_server = function(id) return id == "lmstudio" end,
		}
		package.loaded["ai.engine.settings.profiles"] = { BUILTIN_PROFILES = {} }
		package.loaded["ai.engine.api.ollama"] = {}
		package.loaded["ai.engine.api.mlx"] = {}
		package.loaded["ai.engine.api.common"] = {}
		package.loaded["ai.engine.api.token_crypto"] = {
			is_encrypted = function(value) return type(value) == "string" and value:sub(1, 9) == "keychain:" end,
			encrypt_async = function(id, _, callback)
				fixture.encrypt_jobs[#fixture.encrypt_jobs + 1] = id
				callback(true, "keychain:" .. id, nil)
				return { cancel = function() return true end }
			end,
			delete_async = function(_, callback) callback(true, nil); return { cancel = function() return true end } end,
		}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, fmt, ...) fixture.errors[#fixture.errors + 1] = string.format(tostring(fmt), ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(relative) return require("core.text._generated.repo_paths").ids["ergoptia.shared"] .. "/" .. relative end }
		package.loaded["core.events.timer_scheduler"] = {
			after = function() return { timer = true }, true end, cancel = function() return true end,
			now = function() return 0 end,
		}
		package.loaded["core.fs.adapters.storage"] = {
			set = function(key, value) store[key] = value; return true end,
			read_exact = function(key) return true, store[key] end,
			delete_exact = function(key) store[key] = nil; return true end,
		}
		local settings = {
			get = function(key) return store[key] end,
			set = function(key, value) store[key] = value end,
			clear = function(key) store[key] = nil end,
		}
		local llm = helpers.load_with_stubs("ai.engine", { settings = settings })
		fixture.entries = function() return entries end
		fixture.active_id = function() return active_id end
		body(llm, fixture)
	end)
end

helpers.describe("Local OpenAI-compatible servers: persistence (local-openai-backends)", function()
	helpers.it("stores a chosen local model as a keyless API entry that reads back (local-openai-backends)", function()
		local store = {}
		local entry = {
			id = "local-lmstudio", provider = "lmstudio", base_url = "", token = "",
			model = "qwen2.5-7b-instruct", label = "LM Studio/qwen2.5-7b-instruct",
		}
		local outcome = nil
		with_persistence(store, { entry }, "local-lmstudio", function(llm, fixture)
			llm.persist_api_entries(function(ok, reason) outcome = { ok = ok, reason = reason } end)
			helpers.assert_eq(#fixture.encrypt_jobs, 0, "no key, nothing for the Keychain")
			helpers.assert_eq(#fixture.errors, 0, table.concat(fixture.errors, " | "))
		end)
		helpers.assert_eq(outcome and outcome.ok, true, "the keyless local entry persists")
		local state = store.llm_api_state_v1
		helpers.assert_eq(state.active_id, "local-lmstudio")
		helpers.assert_eq(state.entries[1].token, "")

		with_persistence(store, {}, "", function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true, "the stored state reads back")
			helpers.assert_eq(fixture.active_id(), "local-lmstudio")
			helpers.assert_eq(fixture.entries()[1].provider, "lmstudio")
			helpers.assert_eq(fixture.entries()[1].model, "qwen2.5-7b-instruct")
		end)
	end)

	helpers.it("still refuses a remote provider entry without a key (local-openai-backends)", function()
		local store = {}
		local outcome = nil
		with_persistence(store, { { id = "e", provider = "openai", token = "", model = "gpt" } }, "e", function(llm)
			llm.persist_api_entries(function(ok, reason) outcome = { ok = ok, reason = reason } end)
		end)
		helpers.assert_eq(outcome and outcome.ok, false)
		helpers.assert_eq(outcome.reason, "invalid_api_state")
		helpers.assert_eq(store.llm_api_state_v1, nil)
	end)
end)




-- =====================================
-- =====================================
-- ======= 6/ Menus ====================
-- =====================================
-- =====================================

--- Runs a scenario over the real local server panel and remote backend, with
--- the persistence, dialogs and notices faked.
--- @param scenario function Receives (Panel, api, LocalServers, world, ctx).

--- The row whose label starts with a prefix.
--- @param rows table
--- @param prefix string
--- @return table|nil row

helpers.describe("Local OpenAI-compatible servers: AI menu (local-openai-backends)", function()
	helpers.it("(local-server-selection-ack) refuses a backend setter that mutates then returns false", function()
		with_panel(function(Panel, api, _, world, ctx)
			ctx.activate_api = function() ctx.state.llm_backend = "api"; return false end
			local selected
			helpers.assert_true(Panel.select_model(ctx, "omlx", "model-a", function(value) selected = value end))
			helpers.assert_eq(world.persists, 1, "entry persistence is independent of backend activation")
			helpers.assert_eq(api.get_active_entry().model, "model-a")
			helpers.assert_eq(selected, false, "an unacknowledged setter cannot publish a selected backend")
		end)
	end)

	helpers.it("(local-server-selection-ack) rejects a selected model superseded during backend activation", function()
		with_panel(function(Panel, api, _, _, ctx)
			ctx.activate_api = function()
				ctx.state.llm_backend = "api"
				api.set_entries({ { id = "newer", provider = "openai", token = "fixture", model = "model-b" } })
				api.set_active_entry_id("newer")
				return true
			end
			local selected
			helpers.assert_true(Panel.select_model(ctx, "omlx", "model-a", function(value) selected = value end))
			helpers.assert_eq(api.get_active_entry().id, "newer", "the newer entry remains authoritative")
			helpers.assert_eq(selected, false, "API mode alone cannot acknowledge the originally selected model")
		end)
	end)

	helpers.it("(local-server-selection-ack) acknowledges the exact persisted model after a true backend setter", function()
		with_panel(function(Panel, api, _, _, ctx)
			ctx.activate_api = function() ctx.state.llm_backend = "api"; return true end
			local selected
			helpers.assert_true(Panel.select_model(ctx, "omlx", "model-a", function(value) selected = value end))
			helpers.assert_eq(selected, true)
			helpers.assert_eq(api.get_active_entry().provider, "omlx")
			helpers.assert_eq(api.get_active_entry().model, "model-a")
		end)
	end)

	helpers.it("lists the answering servers and makes a chosen model the backend (local-openai-backends)", function()
		with_panel(function(Panel, api, LocalServers, world, ctx)
			local rows = Panel.rows(ctx)
			helpers.assert_eq(#world.probes, 4, "a stale menu sweeps without waiting")
			helpers.assert_true(row_starting(rows, "oMLX") == nil, "nothing is listed before it answers")
			helpers.assert_true(row_starting(rows, "menu.llm.local_servers.searching") ~= nil)

			answer_sweep(world, { omlx = models_answer({ "Qwen3-8B-4bit", "gemma-3-4b-it" }) })
			helpers.assert_eq(world.menus, 1, "a changed verdict redraws the menu")
			rows = Panel.rows(ctx)
			helpers.assert_eq(#world.probes, 4, "fresh verdicts are not swept again")
			local omlx = row_starting(rows, "oMLX 🖥️ — 127.0.0.1:8000")
			helpers.assert_true(omlx ~= nil, "the answering server is listed")
			helpers.assert_true(row_starting(rows, "LM Studio") == nil, "a silent server is not")
			helpers.assert_eq(omlx.items[1].label, "Qwen3-8B-4bit")
			helpers.assert_eq(omlx.items[2].label, "gemma-3-4b-it")

			omlx.items[2].action()
			local entry = api.get_active_entry()
			helpers.assert_true(entry ~= nil, "the chosen model's entry is active")
			helpers.assert_eq(entry.provider, "omlx")
			helpers.assert_eq(entry.model, "gemma-3-4b-it")
			helpers.assert_eq(entry.token, "", "no key was given")
			helpers.assert_eq(entry.base_url, "", "the default address is inherited")
			helpers.assert_eq(ctx.state.llm_model, "", "the Ollama model slot is the backend switch's to change")
			helpers.assert_eq(world.persists, 1)
			helpers.assert_eq(world.activations, 1, "the API backend is selected")

			-- The acknowledged new source needs its own models receipt before reuse.
			ctx.state.llm_backend = "api"
			rows = Panel.rows(ctx)
			helpers.assert_eq(#world.probes, 8, "the stored entry identity starts one fresh joint sweep")
			answer_sweep(world, { omlx = models_answer({ "Qwen3-8B-4bit", "gemma-3-4b-it" }) })
			rows = Panel.rows(ctx)
			omlx = row_starting(rows, "oMLX")
			helpers.assert_eq(omlx.checked, true)
			helpers.assert_eq(omlx.items[2].checked, true)
			omlx.items[1].action()
			helpers.assert_eq(#api.get_entries(), 1)
			helpers.assert_eq(api.get_active_entry().model, "Qwen3-8B-4bit")
			helpers.assert_eq(ctx.state.llm_model, "Qwen3-8B-4bit")
			helpers.assert_eq(world.activations, 1, "the backend already was the API")
			helpers.assert_eq(world.warmups, 1, "the new model is warmed up")
		end)
	end)

	helpers.it("starts the stale sweep only after the menu build returns (issue #95)", function()
		with_panel(function(Panel, _, _, world, ctx)
			world.hold_deferred = true
			Panel.rows(ctx)
			Panel.rows(ctx)
			helpers.assert_eq(#world.probes, 0,
				"no probe deadline may start while the menu build holds the run loop")
			helpers.assert_eq(#world.deferred, 1, "repeated builds queue one sweep")
			helpers.assert_eq(world.deferred[1].delay, 0)
			world.deferred[1].callback()
			helpers.assert_eq(#world.probes, 4, "the sweep probes every server once the build returned")
			answer_sweep(world, { omlx = models_answer({ "Qwen3-8B-4bit" }) })
			helpers.assert_true(row_starting(Panel.rows(ctx), "oMLX 🖥️") ~= nil)
			helpers.assert_eq(#world.deferred, 1, "fresh verdicts queue no new sweep")
		end)
	end)

	helpers.it("sweeps nothing and keeps the rows inert while the AI is off (issue #97)", function()
		with_panel(function(Panel, _, _, world, ctx)
			ctx.state.llm_enabled = false
			local rows = Panel.rows(ctx)
			helpers.assert_eq(#world.deferred, 0, "no sweep is queued behind a disabled AI")
			helpers.assert_eq(#world.probes, 0, "no local server is probed while the AI is off")
			local live = 0
			for _, row in ipairs(rows) do
				if type(row.action) == "function" then live = live + 1 end
			end
			helpers.assert_eq(live, 0, "every local server row is inert while the AI is off")
			-- A sweep queued while on is dropped when the AI is switched off first.
			ctx.state.llm_enabled = true
			world.hold_deferred = true
			Panel.rows(ctx)
			helpers.assert_eq(#world.deferred, 1)
			ctx.state.llm_enabled = false
			world.deferred[1].callback()
			helpers.assert_eq(#world.probes, 0, "the queued sweep cannot outlive the switch-off")
			-- Switching the AI on resumes the sweep.
			ctx.state.llm_enabled = true
			Panel.rows(ctx)
			world.deferred[#world.deferred].callback()
			helpers.assert_eq(#world.probes, 4, "the switch-on sweeps every server")
		end)
	end)

	helpers.it("asks for the key a server wants and probes it with the key (local-openai-backends)", function()
		with_panel(function(Panel, api, LocalServers, world, ctx)
			Panel.rows(ctx)
			answer_sweep(world, { llamacpp = { ok = false, status = 401 } })
			local row = row_starting(Panel.rows(ctx), "menu.llm.local_servers.needs_key")
			helpers.assert_true(row ~= nil, "a server that wants a key is listed as such")
			world.dialog_answer = { "OK", "  secret-key  " }
			row.items[1].action()
			helpers.assert_eq(LocalServers.pending("llamacpp").token, "secret-key",
				"the key waits for the chosen model")
			helpers.assert_eq(world.probe("llamacpp").headers.Authorization, "Bearer secret-key")
			answer_sweep(world, { llamacpp = models_answer({ "llama-3.2-3b" }) })
			local server = row_starting(Panel.rows(ctx), "llama.cpp")
			server.items[1].action()
			helpers.assert_eq(api.get_active_entry().token, "secret-key", "the chosen model's entry carries the key")
			helpers.assert_eq(LocalServers.pending("llamacpp").token, nil)
		end)
	end)

	helpers.it("offers the fix of each failure in its notice (local-openai-backends)", function()
		with_panel(function(Panel, api, LocalServers, world, ctx)
			Panel.rows(ctx)
			answer_sweep(world, { omlx = models_answer({ "a", "b" }) })
			local probes = #world.probes
			LocalServers.report_failure("omlx", 0, nil, "a")
			local notice = world.notices[#world.notices]
			helpers.assert_eq(notice.title, "llm.local_servers.not_running_title")
			helpers.assert_true(type(notice.on_click) == "function", "the notice offers its fix")
			notice.on_click()
			helpers.assert_eq(#world.probes, probes + 4, "a click searches again")

			answer_sweep(world, { omlx = models_answer({ "b" }) })
			api.set_entries({ { id = "local-omlx", provider = "omlx", token = "", model = "a" } })
			api.set_active_entry_id("local-omlx")
			LocalServers.report_failure("omlx", 404, "model a not found", "a")
			notice = world.notices[#world.notices]
			helpers.assert_eq(notice.title, "llm.local_servers.model_missing_title")
			world.dialog_answer = { "OK", "b" }
			notice.on_click()
			answer_sweep(world, { omlx = models_answer({ "b" }) })
			helpers.assert_eq(world.last_default, "b", "the served model is proposed")
			helpers.assert_eq(api.get_active_entry().model, "b", "the missing model is replaced")
		end)
	end)

	helpers.it("offers the answering servers' models to the agent's Systems (local-openai-backends)", function()
		with_backend(function(api, LocalServers, world)
			helpers.with_fresh_modules({ "ai.ui.menu.panels.agent_panel", "ai.ui.menu.panels.local_server_panel" }, function()
				local Panel = require("ai.ui.menu.panels.agent_panel")
				local before = #Panel.backends("system2")
				api.detect_local_servers()
				answer_sweep(world, { lmstudio = models_answer({ "qwen2.5-7b-instruct" }) })
				local choices = Panel.backends("system2")
				helpers.assert_eq(#choices, before + 1)
				helpers.assert_eq(choices[2].id, "lmstudio", "after the local server, before the providers")
				helpers.assert_eq(choices[2].label, "LM Studio 🖥️")
			end)
		end)
	end)
end)


helpers.describe("Local API typed optional authentication (local-api-optional-auth)", function()
	helpers.it("refuses a non-string local token before the actual request", function()
		local observed = {}
		with_backend(function(api, _, world)
			api.set_entries({ { id = "typed-local", provider = "lmstudio", token = {},
				model = "fixture-model", base_url = "http://127.0.0.1:19273/v1" } })
			api.set_active_entry_id("typed-local")
			api.resolve_active_entry(function(ok, entry, reason)
				observed.ok, observed.entry, observed.reason = ok, entry, reason
			end)
			observed.posts = #world.posts
		end)
		helpers.assert_eq(observed.ok, false)
		helpers.assert_eq(observed.entry, nil)
		helpers.assert_eq(observed.posts, 0)
	end)

	helpers.it("keeps a configured keyless local address as a supported request", function()
		local observed = {}
		with_backend(function(api, _, world)
			api.set_entries({ { id = "custom-local", provider = "lmstudio", token = "",
				model = "fixture-model", base_url = "http://127.0.0.1:19273/v1" } })
			api.set_active_entry_id("custom-local")
			api.request_raw(nil, "Continue.", "hello", "", 0.2, 16,
				function(text) observed.text = text end, function(reason) observed.reason = reason end)
			observed.posts, observed.post = #world.posts, world.posts[1]
		end)
		helpers.assert_eq(observed.posts, 1)
		helpers.assert_eq(observed.post.url, "http://127.0.0.1:19273/v1/chat/completions")
		helpers.assert_eq(observed.post.headers.Authorization, nil)
	end)
end)
