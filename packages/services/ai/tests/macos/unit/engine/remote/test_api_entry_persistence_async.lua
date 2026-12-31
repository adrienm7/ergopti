--- tests/unit/ai/engine/remote/test_api_entry_persistence_async.lua

--- ==============================================================================
--- MODULE: Regression — transactional remote API credential persistence
--- DESCRIPTION:
--- Drives the real modules.llm persistence coordinator with controllable
--- Keychain and settings ports. The assertions prove plaintext exclusion,
--- exact readback, supersession fencing, and durable delete tombstones.
--- ==============================================================================

local helpers = require("tests.helpers")

local API_STATE_KEY = "llm_api_state_v1"
local API_CLEANUP_JOURNAL_KEY = "llm_api_keychain_cleanup_v1"

local function contains_string(value, needle, seen)
	if type(value) == "string" then return value:find(needle, 1, true) ~= nil end
	if type(value) ~= "table" then return false end
	seen = seen or {}
	if seen[value] then return false end
	seen[value] = true
	for key, child in pairs(value) do
		if contains_string(key, needle, seen) or contains_string(child, needle, seen) then return true end
	end
	return false
end

local function with_persistence_fixture(options, body)
	options = options or {}
	local module_names = {
		"ai.engine", "ai.engine.settings.profiles", "ai.engine.api.ollama",
		"ai.engine.api.mlx", "ai.engine.api.remote",
		"ai.engine.api.token_crypto", "ai.engine.api.common",
		"core.logger.engine.logger", "core.fs.engine.paths", "core.events.timer_scheduler", "core.fs.adapters.storage",
	}
	local saved = {}
	for _, name in ipairs(module_names) do saved[name] = package.loaded[name] end

	local store = options.initial_store or {}
	local setting_writes = 0
	local fixture = {
		store = store,
		encrypt_jobs = {},
		delete_jobs = {},
		cancel_calls = 0,
		cancel_attempt_ids = {},
		errors = {},
	}
	local entries = options.entries or {}
	local active_id = options.active_id or ""
	local api_remote = {
		set_entries = function(value) entries = value end,
		get_entries = function() return entries end,
		set_active_entry_id = function(value) active_id = value end,
		get_active_entry_id = function() return active_id end,
		prewarm_active_entry_decrypt = function() end,
		-- Only a scenario that names its canonical local owner grants keyless auth.
		is_local_server = function(provider) return provider == options.local_provider end,
	}

	package.loaded["ai.engine.settings.profiles"] = { BUILTIN_PROFILES = {} }
	package.loaded["ai.engine.api.ollama"] = {}
	package.loaded["ai.engine.api.mlx"] = {}
	package.loaded["ai.engine.api.remote"] = api_remote
	package.loaded["ai.engine.api.common"] = {}
	package.loaded["ai.engine.api.token_crypto"] = {
		is_encrypted = function(value)
			return type(value) == "string" and value:sub(1, 9) == "keychain:"
		end,
		encrypt_async = function(entry_id, cleartext, callback)
			local job = { id = entry_id, cleartext = cleartext, cancelled = false }
			job.callback = function(ok, reference, reason)
				if job.cancelled then
					callback(false, nil, "cancelled")
				else
					callback(ok, reference, reason)
				end
			end
			fixture.encrypt_jobs[#fixture.encrypt_jobs + 1] = job
			local operation = {
				cancel = function()
					if job.cancelled then return false, "pending" end
					fixture.cancel_calls = fixture.cancel_calls + 1
					fixture.cancel_attempt_ids[#fixture.cancel_attempt_ids + 1] = job.id
					if options.cancel_mode == "refused" then return false, "refused" end
					job.cancelled = true
					if options.cancel_mode == "synchronous" then
						job.callback(false, nil, "cancelled")
						return true, "settled"
					end
					return false, "pending"
				end,
			}
			job.operation = operation
			if type(options.on_encrypt_start) == "function" then
				options.on_encrypt_start(job, #fixture.encrypt_jobs, fixture)
			end
			return operation
		end,
		delete_async = function(entry_id, callback)
			local job = { id = entry_id, callback = callback }
			fixture.delete_jobs[#fixture.delete_jobs + 1] = job
			if options.delete_immediately ~= false then callback(true, nil) end
			return { cancel = function() return true end }
		end,
	}
	package.loaded["core.logger.engine.logger"] = {
		debug = function() end, info = function() end, warn = function() end,
		start = function() end, success = function() end, done = function() end,
		error = function(_, fmt, ...)
			fixture.errors[#fixture.errors + 1] = string.format(tostring(fmt), ...)
		end,
		pcall = function(_, fn, ...) return pcall(fn, ...) end,
		callback = function(_, _, fn, ...) return xpcall(fn, debug.traceback, ...) end,
	}
	package.loaded["core.fs.engine.paths"] = {
		shared = function(relative)
			return require("core.text._generated.repo_paths").ids["ergoptia.shared"] .. "/" .. relative
		end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function() return { timer = true, committed = true }, true end,
		cancel = function() return true end,
		now = function() return 0 end,
	}

	local settings = {
		get = function(key) return store[key] end,
		set = function(key, value)
			setting_writes = setting_writes + 1
			if options.throw_on_write == setting_writes then error("settings write exploded") end
			if options.corrupt_on_write == setting_writes and key == API_STATE_KEY then
				store[key] = { corrupt = true }
			else
				store[key] = value
			end
		end,
		clear = function(key) store[key] = nil end,
	}
	package.loaded["core.fs.adapters.storage"] = {
		set = function(key, value)
			local ok = pcall(settings.set, key, value)
			return ok
		end,
		read_exact = function(key)
			local ok, value = pcall(settings.get, key)
			return ok, ok and value or nil
		end,
		delete_exact = function(key)
			return pcall(settings.clear, key)
		end,
	}

	package.loaded["ai.engine"] = nil
	local ok, err = xpcall(function()
		local llm = helpers.load_with_stubs("ai.engine", { settings = settings })
		fixture.llm = llm
		fixture.api_remote = api_remote
		fixture.get_entries = function() return entries end
		fixture.get_active_id = function() return active_id end
		body(llm, fixture)
	end, debug.traceback)
	for _, name in ipairs(module_names) do package.loaded[name] = saved[name] end
	if not ok then error(err) end
end

helpers.describe("LLM API persistence transaction", function()
	for _, provider in ipairs({ "openai", "openai_compat", "omlx" }) do
		for _, endpoint in ipairs({ "http://127.0.0.1:8000/v1", "http://localhost:8517/v1" }) do
			helpers.it("persists and reloads keyless " .. provider .. " at " .. endpoint
				.. " without credential work (api-local-keyless-persistence)", function()
				local foreign = { nested = { private = "untouched" } }
				local entry = {
					id = "local-entry", provider = provider, token = "", model = "local-model",
					base_url = endpoint, label = "personal label", private_annotation = { retained = true },
				}
				local result
				local store = { foreign_setting = foreign }
				with_persistence_fixture({ entries = { entry }, active_id = entry.id,
					initial_store = store, local_provider = provider == "omlx" and provider or nil }, function(llm, fixture)
					llm.persist_api_entries(function(ok, reason, durable)
						result = { ok = ok, reason = reason, durable = durable }
					end)
					helpers.assert_eq(result.ok, true, "explicit keyless loopback must enter the real durable owner")
					helpers.assert_eq(result.durable, true)
					helpers.assert_eq(#fixture.encrypt_jobs, 0, "an absent key must never create a Keychain account")
					helpers.assert_eq(#fixture.delete_jobs, 0, "keyless publication cannot delete foreign credentials")
					helpers.assert_eq(store[API_STATE_KEY].active_id, entry.id)
					helpers.assert_eq(store[API_STATE_KEY].entries[1].token, "")
					helpers.assert_eq(store[API_STATE_KEY].entries[1].base_url, endpoint)
					helpers.assert_eq(store[API_STATE_KEY].entries[1].provider, provider)
					helpers.assert_eq(store[API_STATE_KEY].entries[1].label, entry.label)
					helpers.assert_true(store[API_STATE_KEY].entries[1].private_annotation.retained)
					helpers.assert_eq(store.foreign_setting, foreign)
				end)
				with_persistence_fixture({ initial_store = store,
					local_provider = provider == "omlx" and provider or nil }, function(llm, fixture)
					helpers.assert_eq(llm.load_api_entries(), true, "the exact durable keyless record must survive restart")
					helpers.assert_eq(fixture.get_active_id(), entry.id)
					helpers.assert_eq(fixture.get_entries()[1].token, "")
					helpers.assert_eq(fixture.get_entries()[1].base_url, endpoint)
					helpers.assert_eq(fixture.get_entries()[1].provider, provider)
					helpers.assert_eq(#fixture.encrypt_jobs, 0)
					helpers.assert_eq(#fixture.delete_jobs, 0)
					helpers.assert_eq(store.foreign_setting, foreign)
				end)
			end)
		end
	end
	for _, endpoint in ipairs({ "https://api.openai.com/v1", "http://example.invalid:8000/v1",
		"http://127.0.0.1:8000/v1?token=private", "http://personal@localhost:8000/v1", "" }) do
		for _, provider in ipairs({ "openai", "openai_compat" }) do
			helpers.it("refuses keyless " .. provider .. " outside the explicit local grant " .. endpoint
				.. " (api-local-keyless-persistence)", function()
				local entry = { id = "entry-a", provider = provider, token = "", model = "model-a", base_url = endpoint }
				local result
				with_persistence_fixture({ entries = { entry }, active_id = entry.id }, function(llm, fixture)
					llm.persist_api_entries(function(ok, reason, durable)
						result = { ok = ok, reason = reason, durable = durable }
					end)
					helpers.assert_eq(result.ok, false)
					helpers.assert_eq(result.reason, "invalid_api_state")
					helpers.assert_eq(result.durable, false)
					helpers.assert_eq(fixture.store[API_STATE_KEY], nil)
					helpers.assert_eq(#fixture.encrypt_jobs, 0)
					helpers.assert_eq(#fixture.delete_jobs, 0)
				end)
				with_persistence_fixture({ initial_store = { [API_STATE_KEY] = {
					version = 1, entries = { entry }, active_id = entry.id, pending_keychain_deletes = {},
				} } }, function(llm, fixture)
					helpers.assert_eq(llm.load_api_entries(), false)
					helpers.assert_eq(#fixture.get_entries(), 0)
					helpers.assert_eq(#fixture.encrypt_jobs, 0)
					helpers.assert_eq(#fixture.delete_jobs, 0)
				end)
			end)
		end
	end

	for _, provider_id in ipairs({ "openai", "openai_compat" }) do
		helpers.it("commits accepted menu fields through the actual credential transaction " .. provider_id .. " (api-add-quarantined-persistence)", function()
			local foreign = { private_setting = "untouched", nested = { retained = true } }
			with_persistence_fixture({ initial_store = { foreign_setting = foreign } }, function(llm, fixture)
				local remote = fixture.api_remote
				local file = assert(io.open(helpers.driver_root() .. "../common/ai/data/api_providers.json", "rb"))
				local raw = file:read("*a"); assert(file:close())
				local catalogue = assert(require("core.fs.adapters.json_codec").decode(raw))
				remote.PROVIDER_ORDER = { provider_id }
				remote.PROVIDERS = { [provider_id] = assert(catalogue.providers[provider_id]) }
				remote.get_active_entry = function()
					for _, entry in ipairs(remote.get_entries()) do
						if entry.id == remote.get_active_entry_id() then return entry end
					end
				end
				remote.check_availability = function(_, callback) callback(); return true end
				helpers.with_fresh_modules({ "ai.ui.menu.panels.api_panel", "core.ui.engine.dialog_util",
					"core.i18n.engine.i18n", "menu.engine.manifest_menu", "core.ui.engine.notifications" }, function()
					local prompts, updates, warmups = 0, 0, 0
					local notices = {}
					package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
					package.loaded["core.ui.engine.dialog_util"] = {
						text_prompt = function()
							prompts = prompts + 1
							return "button.ok", ({ "http://127.0.0.1:8000/v1", "inert-form-secret", "selected-model" })[prompts]
						end,
						block_alert = function() return "button.cancel" end,
					}
					package.loaded["core.ui.engine.notifications"] = { notify = function(_, _, kind)
						notices[#notices + 1] = kind
						return true
					end }
					local renderer = assert(require("menu.engine.renderer").new({
						platform = "hs",
						manifest_path = function() return helpers.driver_root() .. "../common/menu/_generated/menu_manifest.json" end,
						json_decode = require("core.fs.adapters.json_codec").decode,
						i18n = { get = package.loaded["core.i18n.engine.i18n"].get, section = function() return {} end },
						logger = helpers.make_logger_stub(),
					}))
					package.loaded["menu.engine.manifest_menu"] = {
						command_row = renderer.command_row, template_rows = renderer.template_rows,
						get_array = renderer.get_array, render_rows = function(rows) return rows end,
					}
					local panel = require("ai.ui.menu.panels.api_panel")
					local context = {
						state = { llm_backend = "api", llm_model = "previous-model" },
						paused = false, is_paused = function() return false end,
						keymap = { reset_predictions_for_configuration = function() return true end },
						update_menu = function() updates = updates + 1 end,
						WarmupCtrl = { warmup = function() warmups = warmups + 1 end },
					}
					local _, rows = panel.build(context)
					local add
					for _, row in ipairs(rows) do
						if row.items and row.items[1] then add = row.items[1].action end
					end
					helpers.assert_type(add, "function")
					add()
					helpers.assert_eq(prompts, 3)
					helpers.assert_eq(#fixture.encrypt_jobs, 1, "the real persistence coordinator owns the exact token")
					helpers.assert_eq(fixture.encrypt_jobs[1].cleartext, "inert-form-secret")
					helpers.assert_eq(fixture.store[API_STATE_KEY], nil, "no durable entry before Keychain ACK")
					helpers.assert_eq(updates, 0)
					helpers.assert_eq(warmups, 0)
					helpers.assert_eq(#notices, 0)
					local id = fixture.encrypt_jobs[1].id
					fixture.encrypt_jobs[1].callback(true, "keychain:" .. id, nil)
					helpers.assert_eq(fixture.store[API_STATE_KEY].active_id, id)
					helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].token, "keychain:" .. id)
					helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].model, "selected-model")
					helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].provider, provider_id)
					helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].base_url, "http://127.0.0.1:8000/v1")
					helpers.assert_eq(fixture.get_entries()[1].id, id, "the exact staged entry remains the committed runtime identity")
					helpers.assert_eq(context.state.llm_model, "selected-model")
					helpers.assert_eq(updates, 1)
					helpers.assert_eq(warmups, 1)
					helpers.assert_eq(notices[1], "success")
					helpers.assert_eq(fixture.store.foreign_setting, foreign, "foreign settings keep their original identity")
					helpers.assert_true(not contains_string(fixture.store, "inert-form-secret"),
						"personal settings never acquire plaintext credentials")
				end)
			end)
		end)

	end

	helpers.it("migrates legacy plaintext without copying it into the combined state", function()
		local initial = {
			llm_api_entries = {
				{ id = "entry-a", provider = "openai", token = "legacy-plain-secret", model = "gpt" },
			},
			llm_api_entry_id = "entry-a",
		}
		with_persistence_fixture({ initial_store = initial }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true)
			helpers.assert_eq(#fixture.encrypt_jobs, 1,
				"legacy plaintext must migrate automatically without a later menu action")
			helpers.assert_eq(fixture.store[API_STATE_KEY], nil,
				"combined state must remain absent until legacy plaintext reaches Keychain")
			helpers.assert_true(not contains_string(
				fixture.store[API_CLEANUP_JOURNAL_KEY], "legacy-plain-secret"),
				"the crash journal may contain identifiers only")

			fixture.encrypt_jobs[1].callback(true, "keychain:entry-a", nil)
			helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].token, "keychain:entry-a")
			helpers.assert_eq(fixture.store.llm_api_entries, nil,
				"successful migration must erase the obsolete plaintext-bearing key")
			helpers.assert_eq(fixture.store.llm_api_entry_id, nil)
			helpers.assert_eq(fixture.store[API_CLEANUP_JOURNAL_KEY], nil)
		end)
	end)

	helpers.it("migrates reference-only legacy keys into one combined snapshot", function()
		local initial = {
			llm_api_entries = {
				{ id = "entry-a", provider = "openai", token = "keychain:entry-a", model = "gpt" },
			},
			llm_api_entry_id = "entry-a",
		}
		with_persistence_fixture({ initial_store = initial }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true)
			helpers.assert_eq(#fixture.encrypt_jobs, 0,
				"an opaque reference needs no redundant Keychain writer")
			helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].token, "keychain:entry-a")
			helpers.assert_eq(fixture.store[API_STATE_KEY].active_id, "entry-a")
			helpers.assert_eq(fixture.store.llm_api_entries, nil)
			helpers.assert_eq(fixture.store.llm_api_entry_id, nil)
		end)
	end)

	helpers.it("refuses a malformed combined state instead of resurrecting stale legacy keys", function()
		local initial = {
			[API_STATE_KEY] = { corrupt = true },
			llm_api_entries = {
				{ id = "deleted-entry", token = "legacy-plain-secret" },
			},
			llm_api_entry_id = "deleted-entry",
		}
		with_persistence_fixture({ initial_store = initial }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), false)
			helpers.assert_eq(#fixture.get_entries(), 0,
				"stale legacy entries must not reappear after combined-state corruption")
			helpers.assert_eq(fixture.get_active_id(), "")
		end)
	end)

	helpers.it("rejects sparse arrays before a hidden plaintext token can bypass validation", function()
		local initial = {
			[API_STATE_KEY] = {
				version = 1,
				entries = {
					[2] = { id = "hidden-entry", token = "hidden-plain-secret" },
				},
				active_id = "hidden-entry",
				pending_keychain_deletes = {},
			},
		}
		with_persistence_fixture({ initial_store = initial }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), false,
				"a sparse persisted entry array must fail closed")
			helpers.assert_eq(#fixture.get_entries(), 0,
				"the hidden plaintext entry must never enter runtime state")
		end)
	end)

	helpers.it("rejects a dense combined entry missing canonical identity fields", function()
		local initial = {
			[API_STATE_KEY] = {
				version = 1,
				entries = {
					{ id = "entry-a", token = "keychain:entry-a", model = "gpt" },
				},
				active_id = "entry-a",
				pending_keychain_deletes = {},
			},
		}
		with_persistence_fixture({ initial_store = initial }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), false)
			helpers.assert_eq(#fixture.get_entries(), 0,
				"an entry without provider identity must never reach menu/network state")
		end)
	end)

	helpers.it("rejects malformed, duplicate, and inconsistent combined identities", function()
		local function entry(overrides)
			local value = {
				id = "entry-a", provider = "openai", token = "keychain:entry-a", model = "gpt",
			}
			for key, child in pairs(overrides or {}) do value[key] = child end
			return value
		end
		local cases = {
			{ label = "empty id", entries = { entry({ id = "" }) }, active_id = "" },
			{ label = "non-string id", entries = { entry({ id = 9 }) }, active_id = "" },
			{ label = "non-string provider", entries = { entry({ provider = 7 }) }, active_id = "entry-a" },
			{ label = "empty provider", entries = { entry({ provider = "" }) }, active_id = "entry-a" },
			{ label = "non-string model", entries = { entry({ model = false }) }, active_id = "entry-a" },
			{ label = "empty model", entries = { entry({ model = "" }) }, active_id = "entry-a" },
			{ label = "non-string token", entries = { entry({ token = {} }) }, active_id = "entry-a" },
			{ label = "empty token", entries = { entry({ token = "" }) }, active_id = "entry-a" },
			{ label = "plaintext combined token", entries = { entry({ token = "plain-secret" }) }, active_id = "entry-a" },
			{
				label = "duplicate id",
				entries = { entry(), entry({ provider = "anthropic", token = "keychain:entry-b" }) },
				active_id = "entry-a",
			},
			{ label = "unknown active id", entries = { entry() }, active_id = "missing" },
		}
		for _, case in ipairs(cases) do
			local initial = {
				[API_STATE_KEY] = {
					version = 1,
					entries = case.entries,
					active_id = case.active_id,
					pending_keychain_deletes = {},
				},
			}
			with_persistence_fixture({ initial_store = initial }, function(llm, fixture)
				helpers.assert_eq(llm.load_api_entries(), false,
					"combined corruption must fail closed: " .. case.label)
				helpers.assert_eq(#fixture.get_entries(), 0,
					"invalid combined entry reached runtime: " .. case.label)
			end)
		end
	end)

	helpers.it("rejects cross-entry Keychain references in combined and legacy snapshots", function()
		local cases = {
			{
				label = "combined",
				initial_store = {
					[API_STATE_KEY] = {
						version = 1,
						entries = {
							{ id = "entry-a", provider = "openai", token = "keychain:entry-b", model = "gpt" },
						},
						active_id = "entry-a",
						pending_keychain_deletes = {},
					},
				},
			},
			{
				label = "legacy",
				initial_store = {
					llm_api_entries = {
						{ id = "entry-a", provider = "openai", token = "keychain:entry-b", model = "gpt" },
					},
					llm_api_entry_id = "entry-a",
				},
			},
		}
		for _, case in ipairs(cases) do
			with_persistence_fixture({ initial_store = case.initial_store }, function(llm, fixture)
				helpers.assert_eq(llm.load_api_entries(), false,
					"cross-entry Keychain reference must fail closed: " .. case.label)
				helpers.assert_eq(#fixture.get_entries(), 0,
					"corrupt credential identity reached runtime: " .. case.label)
				helpers.assert_eq(#fixture.encrypt_jobs, 0,
					"corrupt Keychain reference must not be treated as migratable plaintext: " .. case.label)
			end)
		end
	end)

	helpers.it("never writes plaintext and reports encryption failure without success", function()
		with_persistence_fixture({
			entries = { { id = "entry-a", provider = "openai", token = "plain-secret", model = "gpt" } },
			active_id = "entry-a",
		}, function(llm, fixture)
			local results = {}
			llm.persist_api_entries(function(...) results[#results + 1] = table.pack(...) end)
			helpers.assert_eq(#fixture.encrypt_jobs, 1)
			helpers.assert_eq(fixture.store[API_CLEANUP_JOURNAL_KEY], { "entry-a" },
				"cleanup tombstone must be durable before Keychain receives plaintext")
			helpers.assert_true(not contains_string(fixture.store, "plain-secret"),
				"no intermediate settings value may contain the cleartext token")

			fixture.encrypt_jobs[1].callback(false, nil, "denied")
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(results[1][1], false)
			helpers.assert_eq(results[1][3], false,
				"an encryption failure must never be reported as durable success")
			helpers.assert_true(not contains_string(fixture.store, "plain-secret"))
		end)
	end)

	helpers.it("keeps ownership of the live second writer after synchronous first completion", function()
		with_persistence_fixture({
			entries = {
				{ id = "entry-a", provider = "openai", token = "secret-a", model = "gpt-a" },
				{ id = "entry-b", provider = "anthropic", token = "secret-b", model = "gpt-b" },
			},
			active_id = "entry-a",
			on_encrypt_start = function(job, launch_index)
				if launch_index == 1 then
					job.callback(true, "keychain:" .. job.id, nil)
				end
			end,
		}, function(llm, fixture)
			local first, second = {}, {}
			llm.persist_api_entries(function(...) first[#first + 1] = table.pack(...) end)
			helpers.assert_eq(#fixture.encrypt_jobs, 2)
			helpers.assert_eq(#first, 0)

			llm.persist_api_entries(function(...) second[#second + 1] = table.pack(...) end)
			helpers.assert_eq(fixture.cancel_attempt_ids[1], "entry-b",
				"the returned handle for completed job 1 must not overwrite live job 2 ownership")
			helpers.assert_true(fixture.encrypt_jobs[2].cancelled,
				"supersession must logically cancel the exact live second writer")
			helpers.assert_eq(#first, 0,
				"an accepted cancellation request is not native mutation settlement")
			helpers.assert_eq(#fixture.encrypt_jobs, 2,
				"the successor must not overlap the still-live second writer")

			fixture.encrypt_jobs[2].callback(true, "keychain:entry-b", nil)
			helpers.assert_eq(#first, 1)
			helpers.assert_eq(#fixture.encrypt_jobs, 3)

			fixture.encrypt_jobs[3].callback(true, "keychain:entry-a", nil)
			helpers.assert_eq(#fixture.encrypt_jobs, 4)
			fixture.encrypt_jobs[4].callback(true, "keychain:entry-b", nil)
			helpers.assert_eq(#second, 1)
			helpers.assert_eq(second[1][1], true)
		end)
	end)

	helpers.it("does not retain or cancel handles for synchronously completed writers", function()
		with_persistence_fixture({
			entries = {
				{ id = "entry-a", provider = "openai", token = "secret-a", model = "gpt-a" },
				{ id = "entry-b", provider = "anthropic", token = "secret-b", model = "gpt-b" },
			},
			active_id = "entry-a",
			on_encrypt_start = function(job)
				job.callback(true, "keychain:" .. job.id, nil)
			end,
		}, function(llm, fixture)
			local results = {}
			llm.persist_api_entries(function(...) results[#results + 1] = table.pack(...) end)
			helpers.assert_eq(#fixture.encrypt_jobs, 2)
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(results[1][1], true)
			helpers.assert_eq(fixture.cancel_calls, 0,
				"already-completed native handles must never be reacquired then canceled during stack unwind")
			helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].token, "keychain:entry-a")
			helpers.assert_eq(fixture.store[API_STATE_KEY].entries[2].token, "keychain:entry-b")
			helpers.assert_true(not contains_string(fixture.store, "secret-a"))
			helpers.assert_true(not contains_string(fixture.store, "secret-b"))
		end)
	end)

	helpers.it("finishes exactly once when encryption fails synchronously", function()
		with_persistence_fixture({
			entries = {
				{ id = "entry-a", provider = "openai", token = "secret-a", model = "gpt-a" },
				{ id = "entry-b", provider = "anthropic", token = "secret-b", model = "gpt-b" },
			},
			active_id = "entry-a",
			on_encrypt_start = function(job)
				job.callback(false, nil, "synchronous_denial")
			end,
		}, function(llm, fixture)
			local results = {}
			llm.persist_api_entries(function(...) results[#results + 1] = table.pack(...) end)
			helpers.assert_eq(#fixture.encrypt_jobs, 1,
				"a synchronous first failure must prevent the second writer from starting")
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(results[1][1], false)
			helpers.assert_eq(results[1][2], "synchronous_denial")
			helpers.assert_eq(fixture.cancel_calls, 0,
				"a synchronously failed handle must not be reacquired during stack unwind")
			helpers.assert_true(not contains_string(fixture.store, "secret-a"))
			helpers.assert_true(not contains_string(fixture.store, "secret-b"))
		end)
	end)

	helpers.it("rejects a successful encryption callback for a different Keychain account", function()
		with_persistence_fixture({
			entries = {
				{ id = "entry-a", provider = "openai", token = "secret-a", model = "gpt-a" },
			},
			active_id = "entry-a",
			on_encrypt_start = function(job)
				job.callback(true, "keychain:entry-b", nil)
			end,
		}, function(llm, fixture)
			local results = {}
			llm.persist_api_entries(function(...) results[#results + 1] = table.pack(...) end)
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(results[1][1], false)
			helpers.assert_eq(results[1][2], "keychain_encrypt_failed")
			helpers.assert_eq(fixture.store[API_STATE_KEY], nil,
				"a cross-entry credential reference must never become durable")
			helpers.assert_eq(fixture.cancel_calls, 0)
			helpers.assert_true(not contains_string(fixture.store, "secret-a"))
		end)
	end)

	helpers.it("rejects a mismatched final readback and restores the tombstoned prior state", function()
		with_persistence_fixture({
			entries = { { id = "entry-a", provider = "openai", token = "plain-secret", model = "gpt" } },
			active_id = "entry-a",
			corrupt_on_write = 2,
			delete_immediately = false,
		}, function(llm, fixture)
			local result = nil
			llm.persist_api_entries(function(...) result = table.pack(...) end)
			fixture.encrypt_jobs[1].callback(true, "keychain:entry-a", nil)
			helpers.assert_true(result ~= nil)
			helpers.assert_eq(result[1], false)
			helpers.assert_eq(result[2], "settings_readback_failed")
			helpers.assert_eq(fixture.store[API_STATE_KEY], nil,
				"failed first combined publication must leave the legacy/new state key absent")
			helpers.assert_eq(fixture.store[API_CLEANUP_JOURNAL_KEY], { "entry-a" },
				"rollback must retain the plaintext-free orphan-cleanup journal")
			helpers.assert_true(not contains_string(fixture.store, "plain-secret"))
		end)
	end)

	helpers.it("waits for superseded native completion and cleanup before starting a successor", function()
		with_persistence_fixture({
			entries = { { id = "entry-a", provider = "openai", token = "new-secret", model = "gpt" } },
			active_id = "entry-a",
			delete_immediately = false,
		}, function(llm, fixture)
			local first, second = {}, {}
			llm.persist_api_entries(function(...) first[#first + 1] = table.pack(...) end)
			llm.persist_api_entries(function(...) second[#second + 1] = table.pack(...) end)
			helpers.assert_eq(fixture.cancel_calls, 1,
				"starting a newer save must cancel the exact older encryption owner")
			helpers.assert_eq(#first, 0,
				"SIGTERM/cancellation request must not settle a native Keychain mutation")
			helpers.assert_eq(#fixture.encrypt_jobs, 1,
				"the successor must wait for the old helper's native completion")
			helpers.assert_eq(#fixture.delete_jobs, 0,
				"orphan cleanup cannot race the still-running writer")

			fixture.encrypt_jobs[1].callback(true, "keychain:entry-a", nil)
			helpers.assert_eq(#first, 1)
			helpers.assert_eq(first[1][2], "cancelled")
			helpers.assert_eq(#fixture.delete_jobs, 1,
				"cleanup starts only after the canceled helper naturally settles")
			helpers.assert_eq(#fixture.encrypt_jobs, 1,
				"cleanup must commit before a successor can reuse the account")
			fixture.delete_jobs[1].callback(true, nil)
			helpers.assert_eq(#fixture.encrypt_jobs, 2)

			fixture.encrypt_jobs[2].callback(true, "keychain:entry-a", nil)
			helpers.assert_eq(#second, 1)
			helpers.assert_eq(second[1][1], true)
			fixture.encrypt_jobs[2].callback(true, "keychain:entry-a", nil)
			helpers.assert_eq(#second, 1,
				"duplicate encryption callbacks must not republish persistence completion")
			helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].token, "keychain:entry-a")
		end)
	end)

	helpers.it("never starts a successor while exact writer termination is refused", function()
		with_persistence_fixture({
			entries = { { id = "entry-a", provider = "openai", token = "secret-a", model = "gpt" } },
			active_id = "entry-a",
			cancel_mode = "refused",
		}, function(llm, fixture)
			local first, second = {}, {}
			llm.persist_api_entries(function(...) first[#first + 1] = table.pack(...) end)
			fixture.api_remote.set_entries({
				{ id = "entry-a", provider = "openai", token = "secret-b", model = "gpt" },
			})
			llm.persist_api_entries(function(...) second[#second + 1] = table.pack(...) end)

			helpers.assert_eq(fixture.cancel_calls, 1)
			helpers.assert_eq(#fixture.encrypt_jobs, 1,
				"a refused termination must prevent overlapping writes for the same account")
			helpers.assert_eq(#second, 1)
			helpers.assert_eq(second[1][1], false)
			helpers.assert_eq(second[1][2], "prior_cancellation_refused")
			helpers.assert_eq(#first, 0,
				"the old operation must remain owned until its native completion arrives")

			fixture.encrypt_jobs[1].callback(true, "keychain:entry-a", nil)
			helpers.assert_eq(#first, 1)
			helpers.assert_eq(first[1][1], false,
				"the now-stale old write must not publish settings after it finally settles")
			helpers.assert_eq(#fixture.encrypt_jobs, 1)
		end)
	end)

	helpers.it("keeps a durable delete tombstone until Keychain deletion succeeds", function()
		local initial = {
			[API_STATE_KEY] = {
				version = 1,
				entries = { { id = "entry-a", provider = "openai", token = "keychain:entry-a", model = "gpt" } },
				active_id = "entry-a",
				pending_keychain_deletes = {},
			},
		}
		with_persistence_fixture({ initial_store = initial, delete_immediately = false }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true)
			fixture.api_remote.set_entries({})
			fixture.api_remote.set_active_entry_id("")
			local result = nil
			llm.persist_api_entries(function(...) result = table.pack(...) end,
				{ delete_entry_ids = { "entry-a" } })
			helpers.assert_eq(#fixture.delete_jobs, 1)
			helpers.assert_eq(fixture.store[API_STATE_KEY].pending_keychain_deletes, { "entry-a" })
			fixture.delete_jobs[1].callback(false, "locked")
			helpers.assert_eq(result[1], false)
			helpers.assert_eq(result[3], true,
				"entry removal is durable even while cleanup remains pending")
			helpers.assert_eq(fixture.store[API_STATE_KEY].pending_keychain_deletes, { "entry-a" },
				"failed cleanup must leave a retryable durable tombstone")
			fixture.delete_jobs[1].callback(true, nil)
			helpers.assert_eq(fixture.store[API_STATE_KEY].pending_keychain_deletes, { "entry-a" },
				"a duplicate completion must not erase a tombstone after the first failure")

			llm.retry_pending_api_token_deletes()
			helpers.assert_eq(#fixture.delete_jobs, 2)
			fixture.delete_jobs[2].callback(true, nil)
			helpers.assert_eq(#fixture.store[API_STATE_KEY].pending_keychain_deletes, 0,
				"tombstone may clear only after delete and settings readback both commit")
		end)
	end)

	--- A committed entry whose Keychain account holds OLD, plus an in-memory
	--- Keychain that the fixture's write and delete jobs mutate.
	local function replacement_world(extra)
		local keychain = { ["entry-a"] = "OLD" }
		local options = {
			initial_store = {
				[API_STATE_KEY] = {
					version = 1, active_id = "entry-a", pending_keychain_deletes = {},
					entries = { { id = "entry-a", provider = "openai", token = "keychain:entry-a", model = "gpt" } },
				},
			},
			on_encrypt_start = function(job)
				keychain[job.id] = job.cleartext
				job.callback(true, "keychain:" .. job.id, nil)
			end,
		}
		for key, value in pairs(extra or {}) do options[key] = value end
		return keychain, options
	end

	--- Applies the fixture's recorded delete jobs to the in-memory Keychain.
	local function apply_deletes(fixture, keychain)
		for _, job in ipairs(fixture.delete_jobs) do keychain[job.id] = nil end
	end

	helpers.it("(api-token-replacement-revision) a refused publication keeps the old secret behind the restored reference", function()
		local keychain, options = replacement_world({ corrupt_on_write = 2 })
		with_persistence_fixture(options, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true)
			fixture.api_remote.set_entries({ { id = "entry-a", provider = "openai", token = "NEW", model = "gpt" } })
			fixture.api_remote.set_active_entry_id("entry-a")
			local result
			llm.persist_api_entries(function(ok, reason, durable) result = { ok, reason, durable } end)
			apply_deletes(fixture, keychain)
			helpers.assert_eq(result[1], false)
			helpers.assert_eq(result[2], "settings_readback_failed")
			helpers.assert_eq(fixture.store[API_STATE_KEY].entries[1].token, "keychain:entry-a",
				"the rolled-back metadata keeps its reference")
			helpers.assert_eq(#fixture.encrypt_jobs, 1)
			helpers.assert_true(fixture.encrypt_jobs[1].id ~= "entry-a",
				"the new secret is never written over the referenced account")
			helpers.assert_eq(keychain["entry-a"], "OLD", "the restored reference still resolves to the old secret")
			helpers.assert_nil(keychain[fixture.encrypt_jobs[1].id], "the unpublished revision is cleaned up")
			for _, job in ipairs(fixture.delete_jobs) do
				helpers.assert_true(job.id ~= "entry-a", "the referenced account is never deleted")
			end
		end)
	end)

	helpers.it("(api-token-replacement-revision) a committed replacement retires the superseded account", function()
		local keychain, options = replacement_world()
		with_persistence_fixture(options, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true)
			fixture.api_remote.set_entries({ { id = "entry-a", provider = "openai", token = "NEW", model = "gpt" } })
			fixture.api_remote.set_active_entry_id("entry-a")
			local result
			llm.persist_api_entries(function(ok, reason, durable) result = { ok, reason, durable } end)
			apply_deletes(fixture, keychain)
			helpers.assert_eq(result[1], true, tostring(result[2]))
			local reference = fixture.store[API_STATE_KEY].entries[1].token
			helpers.assert_eq(reference, "keychain:entry-a#r1")
			helpers.assert_eq(keychain["entry-a#r1"], "NEW")
			helpers.assert_nil(keychain["entry-a"], "the superseded secret is deleted after the commit")
			helpers.assert_eq(#fixture.store[API_STATE_KEY].pending_keychain_deletes, 0)
		end)
		with_persistence_fixture({ initial_store = options.initial_store }, function(llm, fixture)
			helpers.assert_eq(llm.load_api_entries(), true, "a revision reference reloads")
			helpers.assert_eq(fixture.get_entries()[1].token, "keychain:entry-a#r1")
		end)
	end)

	helpers.it("(api-token-replacement-revision) refuses a revision of another entry or a shared account", function()
		for _, entries in ipairs({
			{ { id = "entry-a", provider = "openai", token = "keychain:entry-b#r1", model = "gpt" } },
			{ { id = "entry-a", provider = "openai", token = "keychain:entry-a#r0", model = "gpt" } },
			{
				{ id = "entry-a", provider = "openai", token = "keychain:entry-a#r1", model = "gpt" },
				{ id = "entry-a#r1", provider = "openai", token = "keychain:entry-a#r1", model = "gpt" },
			},
		}) do
			local store = { [API_STATE_KEY] = {
				version = 1, active_id = "entry-a", pending_keychain_deletes = {}, entries = entries,
			} }
			with_persistence_fixture({ initial_store = store }, function(llm)
				helpers.assert_eq(llm.load_api_entries(), false)
			end)
		end
	end)
end)
