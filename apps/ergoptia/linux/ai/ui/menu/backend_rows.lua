--- ai/ui/menu/backend_rows.lua

--- ==============================================================================
--- MODULE: AI Backend Choice (Linux)
--- DESCRIPTION:
--- Who answers a prediction: the local Ollama, or a hosted API (Cerebras,
--- OpenAI, Mistral, …) entered by the user. The tray shows one button with the
--- backend's emoji and the model (caption); the model selector page lists the
--- API entries and providers (api_page). Mirrors the macOS backend and API
--- panels, with the same translated labels and the same shared probe.
---
--- FEATURES & RATIONALE:
--- 1. The tray builds no list (maintainer, 2026-10-27): the page offers the
---    entries, the providers and the local servers, and runs these actions.
--- 2. Adding an API asks for the key in a hidden native entry, stores it in the
---    private entries file, selects it, then tests it at once so a wrong key is
---    reported while the user is still looking, with the provider's own reason.
--- 3. Dialogs are handed in by the menu builder, so this module never opens a
---    window the keyboard grab would starve (core/ui/ui/modal.lua).
--- 4. A provider that is no chat model (Jev, for the agent's System 1 only) is
---    offered for its key like any other, but its entry never becomes the
---    predictions' one: it is listed with its own test and removal, and adding
---    it keeps the entry predictions already use.
--- 5. Every entry reads <provider>/<model>, told apart by host then order when
---    two share it (_shared/ai/engine/api/entry_names.lua), on every driver. The
---    label an entry stores is written for older builds and never read.
--- ==============================================================================

local M = {}
local SaveFailure = require("settings.engine.publication.save_failure")
local TextUtils = require("core.text.engine.utils_core")

local Logger = require("core.logger.engine.shim")
local EntryNames = require("ai.engine.api.entry_names")
local ApiModelListing = require("ai.engine.api.model_listing")
local UrlTemplate = require("ai.engine.api.url_template")
local BackendBrands = require("ai.engine.api.backend_brands")

local LOG = "ai.ui.menu.backend_rows"

-- The canonical managed-network contract: a failed test's native receipt names
-- its cause, and an offline PC gets a calm notice instead of an error.
local network_contract = require("core.network.engine.failure").canonical_loader(
	function(rel) return require("core.fs.engine.paths").shared(rel) end,
	function(path) return require("core.fs.adapters.file_system").read(path) end)

--- The managed-network report of a failed test, or nil without a receipt.
--- @param receipt any The transport's private failure receipt.
--- @return table|nil report { cause, message_key, kind, ... }
local function network_report(receipt)
	if type(receipt) ~= "table" or next(receipt) == nil then return nil end
	local ok, report = pcall(function() return network_contract().classify(receipt, {}) end)
	if not ok then
		Logger.error(LOG, "The API test's failure receipt could not be classified: %s.", tostring(report))
		return nil
	end
	return report
end
-- The characters of a test reply shown in the verdict, as on macOS.
local TEST_REPLY_PREVIEW = 120

--- A translated string, or its key when the catalogue cannot answer.
--- @param key string
--- @return string
local function tr(key)
	local ok, i18n = pcall(require, "core.i18n.engine.i18n")
	local value = ok and type(i18n.get) == "function" and i18n.get(key) or nil
	return type(value) == "string" and value ~= "" and value or key
end

--- Replaces {1}, {2}, … with values, without reading "%" in them.
--- @param template string
--- @param values table
--- @return string
local function fill(template, values)
	return (template:gsub("{(%d+)}", function(index) return tostring(values[tonumber(index)] or "") end))
end

--- Says why an API entry was not saved: the secret service's refusal when it
--- refused the key (a key is never written in plaintext instead), else the
--- generic save failure.
--- @param dialogs table
--- @param entries table api_entries
--- @param title string
local function save_failed(dialogs, entries, title)
	local called, refusal = pcall(entries.store_refusal)
	if called and type(refusal) == "string" then
		-- The refusal is secret-tool's English detail: the log keeps it.
		Logger.error(LOG, "The secret service refused the API key: %s.", refusal)
		local missing = refusal == require("ai.engine.settings.api_token_store").TOOL_MISSING
		dialogs.error(tr(missing and "menu.llm.api_key_secret_tool_missing" or "menu.llm.api_key_no_secret_store"), title)
	else
		SaveFailure.present(tr, function(message) dialogs.error(message, title) end)
	end
end

--- The automatic name of every entry, by id: <provider>/<model>, with the
--- model and address its requests use.
--- @param remote table api_remote
--- @param list table The entries, in their order.
--- @return table names Entry id -> name.
local function entry_names(remote, list)
	local resolved = {}
	for index, entry in ipairs(list) do
		local provider = remote.provider(entry.provider) or {}
		resolved[index] = {
			provider = entry.provider,
			model = entry.model ~= "" and entry.model or (provider.default_model or ""),
			base_url = entry.base_url ~= "" and entry.base_url or (provider.base_url or ""),
		}
	end
	local names = {}
	for index, name in ipairs(EntryNames.names(resolved)) do names[list[index].id] = name end
	return names
end

--- Reports a test verdict.
--- @param dialogs table
--- @param name string The entry's automatic name.
--- @param ok boolean
--- @param detail string
--- @param elapsed_ms number
--- @param report table|nil The managed-network report of a failed transfer.
local function report_test(dialogs, name, ok, detail, elapsed_ms, report)
	if ok then
		local reply = tostring(detail or "")
		if #reply > TEST_REPLY_PREVIEW then reply = reply:sub(1, TEST_REPLY_PREVIEW) .. "..." end
		dialogs.info(tr("menu.llm.api_test_ok_title"),
			fill(tr("menu.llm.api_test_ok_body"), { name, math.floor(elapsed_ms or 0), reply }))
		return
	end
	-- api_remote prefixes HTTP failures with "HTTP <status>"; 401/403 prove the server answered.
	local text = tostring(detail or "")
	local kind = (text:match("^HTTP 401") or text:match("^HTTP 403")) and "api_key_refused_" or "api_unreachable_"
	local body = (tr("menu.llm." .. kind .. "body"):gsub("%%s", function() return name end))
	-- A server that answered names its own refusal ("HTTP 401: Wrong API Key"),
	-- quoted under the localized sentence as Windows and macOS quote the
	-- provider's message. Any other detail is this driver's English (transport,
	-- empty reply...): the log keeps it, the dialog does not.
	-- An offline PC is no fault (maintainer report 2026-12-18): a calm notice
	-- naming the network, and INFO, as the update check does for this kind
	if type(report) == "table" and report.kind == "offline" then
		Logger.info(LOG, "API test of '%s' found no network (cause %s): %s.", name, tostring(report.cause), text)
		dialogs.info(tr("menu.llm.api_unreachable_title"), body .. "\n" .. tr(report.message_key))
		return
	end
	Logger.warn(LOG, "API test of '%s' failed: %s.", name, text)
	local provider = text:match("^HTTP %d+") and ("\n" .. text) or ""
	dialogs.error(body .. provider, tr("menu.llm." .. kind .. "title"))
end

--- Whether the exact entry that started a test is still present.
local function entry_retained(entries, entry)
	for _, current in ipairs(entries.list()) do
		if current == entry then return true end
	end
	return false
end

--- Tests one entry and reports the verdict when the answer arrives.
--- @param remote table api_remote
--- @param dialogs table
--- @param entry table
--- @param name string The entry's automatic name.
--- @param admit function|nil Exact source-bound runtime admission.
--- @param page_current function|nil Whether this page may still display a result.
local function run_test(remote, dialogs, entry, name, admit, page_current)
	local function allowed()
		if admit == nil then return true end
		local ok, value = pcall(admit)
		return ok and value == true
	end
	local function visible()
		if page_current == nil then return true end
		local ok, value = pcall(page_current)
		return ok and value == true
	end
	if not allowed() or not visible() then return false end
	local dispatched = remote.test(entry, function(ok, detail, elapsed_ms, receipt)
		if not allowed() or not visible() then return end
		Logger.info(LOG, "API test of '%s': %s.", name, ok and "answered" or "failed")
		local report = not ok and network_report(receipt) or nil
		if not allowed() or not visible() then return end
		report_test(dialogs, name, ok, detail, elapsed_ms, report)
	end, admit)
	if not dispatched then Logger.warn(LOG, "API test of '%s' could not be sent.", name) end
	return dispatched
end

--- Asks for a provider's key (and URL and model where needed), stores the
--- entry under the already-selected API backend and tests it.
--- @param llm table Prediction engine.
--- @param remote table api_remote
--- @param entries table api_entries
--- @param dialogs table { prompt, error, info }
--- @param provider table
--- @param on_changed function|nil
local function add_entry(llm, remote, entries, dialogs, provider, on_changed, page_current)
	local function page_owned()
		if page_current == nil then return true end
		local ok, current = pcall(page_current)
		return ok and current == true
	end
	if not page_owned() then return false end
	local starting_backend = llm.get_backend()
	local heading = tr("menu.llm.api_dialog_title") .. " — " .. provider.label
	local base_url = ""
	local fields = UrlTemplate.fields(provider.base_url)
	if #fields > 0 then
		-- A per-account address: one value per placeholder, filled into the entry's own URL
		local values = {}
		for _, name in ipairs(fields) do
			local label = tr("menu.llm.api_prompt_field." .. name)
			local value = dialogs.prompt(heading, label, "")
			if not value or not page_owned() then return false end
			values[name] = TextUtils.trim(value)
			if not UrlTemplate.valid_value(values[name]) then
				dialogs.error(label .. " " .. tr("menu.llm.api_prompt_field_invalid"), heading)
				return
			end
		end
		base_url = assert(UrlTemplate.expand(provider.base_url, values))
		Logger.info(LOG, "API entry address filled for provider '%s' (%d account field(s)).", provider.id, #fields)
	elseif provider.optional_address then
		-- The catalogue's address works; one optional value replaces it
		local optional = provider.optional_address
		local value = dialogs.prompt(heading, tr("menu.llm.api_prompt_field." .. optional.field), "")
		if not value or not page_owned() then return false end
		local filled = UrlTemplate.optional_url(optional, TextUtils.trim(value))
		if not filled then
			Logger.error(LOG, "API entry address refused: the '%s' value cannot fill it.", optional.field)
			dialogs.error(tr("menu.llm.api_prompt_field_invalid." .. optional.field), heading)
			return
		end
		base_url = filled
	-- OpenAI selects the wire schema, not a fixed host. Keep its declared
	-- default visible while allowing the same custom endpoint as the generic form.
	elseif provider.base_url == "" or provider.id == "openai" then
		base_url = dialogs.prompt(heading, tr("menu.llm.api_prompt_url"), provider.base_url)
		if not base_url or base_url == "" or not page_owned() then return false end
		if not remote.normalize_base_url(base_url) then
			dialogs.error(tr("menu.llm.api_prompt_url") .. " " .. base_url, heading)
			return
		end
	end
	local prompt = type(remote.token_allowed) == "function" and remote.token_allowed(provider.id, "", base_url) == true
		and fill(tr("dialog.local_servers.key_prompt"), { provider.label }) or tr("menu.llm.api_prompt_token")
	local token = dialogs.prompt(heading, prompt, "", true)
	if not token or not page_owned() then return false end
	-- The actual provider owns optional authentication; never trim secret bytes.
	if token == "" and (type(remote.token_allowed) ~= "function"
		or remote.token_allowed(provider.id, token, base_url) ~= true) then return end
	local model = dialogs.prompt(heading, tr("menu.llm.api_prompt_model"), provider.default_model)
	if not model or not page_owned() then return false end
	model = TextUtils.trim(model)
	if model == "" then model = provider.default_model end
	if model == "" then return end

	local chat = remote.serves(provider.id, "chat")
	if not page_owned() then return false end
	if chat then
		if llm.get_backend() ~= starting_backend then
			if page_owned() then SaveFailure.present(tr, function(message) dialogs.error(message, heading) end) end
			return false
		end
		if starting_backend ~= "api" and llm.set_backend("api", page_owned) ~= true then
			if page_owned() then SaveFailure.present(tr, function(message) dialogs.error(message, heading) end) end
			return false
		end
		if not page_owned() then return false end
	end
	local ticket, current, finish
	if chat then
		local begin = llm.begin_api_selection
		current, finish = llm.api_selection_is_current, llm.finish_api_selection
		if type(begin) ~= "function" or type(current) ~= "function" or type(finish) ~= "function" then
			SaveFailure.present(tr, function(message) dialogs.error(message, heading) end)
			return false
		end
		local captured, receipt = pcall(begin)
		if not captured or type(receipt) ~= "table" then
			SaveFailure.present(tr, function(message) dialogs.error(message, heading) end)
			return false
		end
		ticket = receipt
	end
	if not page_owned() then
		if chat then
			local retired, ack = pcall(finish, ticket, false, true)
			if not retired or ack ~= true then Logger.error(LOG, "The API selection owner could not retire after the page closed.") end
		end
		return false
	end
	local function admitted()
		local ok, value = pcall(current, ticket)
		return ok and value == true
	end
	-- The label is required by the builds before 2026-10 that read this file;
	-- it holds the automatic name and no tray reads it.
	local called, entry, _, settled, source = pcall(entries.add, {
		provider = provider.id,
		token = token,
		label = provider.id .. "/" .. model,
		model = model ~= provider.default_model and model or "",
		base_url = base_url,
	}, chat, chat and admitted or nil)
	if chat then
		local retired, ack = pcall(finish, ticket, called and type(entry) == "table", called and settled == true)
		if not retired or ack ~= true then
			SaveFailure.present(tr, function(message) dialogs.error(message, heading) end)
			return false
		end
	end
	if not called or not entry then
		save_failed(dialogs, entries, heading)
		return false
	end
	local function published_current()
		if not admitted() then return false end
		local checked, fresh = pcall(current, ticket, function()
			return entries.source_is_current(source) == true and entries.active() == entry
		end)
		return checked and fresh == true
	end
	if chat and not published_current() then return false end
	if not chat then
		-- Only the agent's System 1 reads this key: predictions keep their entry.
		Logger.info(LOG, "API entry '%s' serves the agent's System 1 only; predictions keep their entry.",
			entry.id)
	end
	if type(on_changed) == "function" then
		local notified = pcall(on_changed)
		if not notified then Logger.warn(LOG, "The API entry was saved but its menu could not refresh.") end
	end
	if chat and not published_current() then return false end
	-- The entry has already been published. A refused optional connection test
	-- must not report that durable addition as a failed operation.
	local tested = pcall(function()
		return run_test(remote, dialogs, entry, entry_names(remote, entries.list())[entry.id],
			chat and published_current or function() return entry_retained(entries, entry) end, page_current)
	end)
	if not tested then Logger.warn(LOG, "The optional API entry test raised after the entry was saved.") end
	if chat then
		if not published_current() then return false end
	elseif not entry_retained(entries, entry) then
		return false
	end
	return true
end

--- The name of the model that answers predictions: the active API entry's
--- automatic name under the API backend, as macOS and Windows show it, else
--- Ollama's model.
--- @param llm table Prediction engine.
--- @param backend string The selected backend.
--- @param remote table|nil The api_remote module, nil when it cannot load.
--- @param entries table|nil The API entries module, nil when it cannot load.
--- @return string|nil name Nil when no model is selected.
local function selected_model_name(llm, backend, remote, entries)
	if backend == "api" then
		-- The button names the provider by its display name, then the model
		-- its requests use; the page lists entries by their automatic name.
		local active = entries and entries.active() or nil
		if type(active) ~= "table" or not remote then return nil end
		local provider = remote.provider(active.provider)
		if type(provider) ~= "table" or type(provider.label) ~= "string" or provider.label == "" then return nil end
		local model = (type(active.model) == "string" and active.model ~= "") and active.model or provider.default_model
		if type(model) ~= "string" or model == "" then return provider.label end
		return provider.label .. "/" .. model
	end
	local model = type(llm.get_current_model) == "function" and llm.get_current_model() or nil
	return type(model) == "string" and model ~= "" and model or nil
end

--- The tray's model button: the backend's emoji, then the model that answers
--- ("🦙 qwen3:4b", "🌐 OpenAI/gpt-4o-mini"), from the shared brand table.
--- @param llm table Prediction engine (get_backend, get_current_model).
--- @return string caption
function M.caption(llm)
	local backend = type(llm.get_backend) == "function" and llm.get_backend() or "ollama"
	local ok_remote, remote = pcall(require, "ai.engine.api.api_remote")
	local ok_entries, entries = pcall(require, "ai.engine.settings.api_entries")
	local selected = selected_model_name(llm, backend, ok_remote and remote or nil, ok_entries and entries or nil)
	return BackendBrands.selector_caption(backend, selected or tr("menu.llm.no_model_none"))
end

--- Binds the model selector page to this tray build: the engine, the dialogs
--- its transactions open, and the refresh after a change.
--- @param llm table Prediction engine.
--- @param options table { dialogs, on_changed, delete_model, context }
function M.bind_page(llm, options)
	require("ai.ui.model_browser.bridge").bind({
		llm = llm, dialogs = options.dialogs, on_changed = options.on_changed,
		delete_model = options.delete_model, context = options.context,
		-- Ollama's install state greys its group (ai/engine/ollama/install_state.lua).
		ollama_state = function(engine) return require("ai.engine.ollama.install_state").capture(engine) end,
		-- The page's "Install Ollama" runs the AI enable, which offers Ergopti's
		-- own Ollama download when it is missing (prediction_engine.enable).
		ollama_install_phase = function(engine)
			if engine.runtime_pending() == true then return "running" end
			return engine.is_enabled() == true and "ai_on" or "idle"
		end,
		install_ollama = function(engine, on_changed) return engine.enable(on_changed) == true end,
		listing = {
			targets = M.listing_targets,
			list = function(entry, on_done) return require("ai.engine.api.api_remote").list_models(entry, on_done) end,
		},
	})
	-- A pull's percentage reaches the page's row of that model.
	require("ai.engine.local_servers.model_download").set_progress_listener(function(tag, percent)
		return require("ai.ui.model_browser.bridge").on_download_progress(tag, percent)
	end)
end

--- The API entries the page asks for their provider's models: chat entries
--- whose provider lists models and whose key its endpoint accepts, at most
--- api_model_listing.MAX_ENTRIES of them.
--- @return table entries
function M.listing_targets()
	local ok_remote, remote = pcall(require, "ai.engine.api.api_remote")
	local ok_entries, entries = pcall(require, "ai.engine.settings.api_entries")
	local targets = {}
	if not ok_remote or not ok_entries then
		Logger.error(LOG, "Remote API modules unavailable — the page lists no provider model.")
		return targets
	end
	for _, entry in ipairs(entries.list()) do
		if #targets >= ApiModelListing.MAX_ENTRIES then break end
		local provider = remote.provider(entry.provider)
		if provider and ApiModelListing.supported(provider.format) and remote.serves(entry.provider, "chat")
			and remote.token_allowed(entry.provider, entry.token, entry.base_url) then
			targets[#targets + 1] = entry
		end
	end
	return targets
end

--- The API group of the model selector page: one row per saved entry, the
--- providers an entry can be added for, the local servers that answer, and
--- their tools. Each `run` is this module's own transaction (the tray's former
--- API rows); the page bridge keeps it and sends the page the rest.
--- @param llm table Prediction engine.
--- @param dialogs table { prompt, error, info, confirm }
--- @param on_changed function|nil Called after a change (menu and page refresh).
--- @param context table|nil { paused, is_paused } for the local servers.
--- @param listings table|nil Provider listing state by entry id (llm.api_model_listing); nil when never asked.
--- @param page_current function|nil Exact page projection owner.
--- @return table api { rows, providers, tools }
function M.api_page(llm, dialogs, on_changed, context, listings, page_current)
	local function page_owned()
		if page_current == nil then return true end
		local ok, current = pcall(page_current)
		return ok and current == true
	end
	local function changed() if type(on_changed) == "function" then on_changed() end end
	local function report_save_failure()
		if page_owned() then
			SaveFailure.present(tr, function(message) dialogs.error(message, tr("common.error_title")) end)
		end
		return false
	end
	local ok_remote, remote = pcall(require, "ai.engine.api.api_remote")
	local ok_entries, entries = pcall(require, "ai.engine.settings.api_entries")
	local api = { rows = {}, providers = {}, tools = {} }
	if not ok_remote or not ok_entries then
		Logger.error(LOG, "Remote API modules unavailable — the page lists no API entry.")
		return api
	end
	local active = entries.active()
	local list = entries.list()
	local names = entry_names(remote, list)
	local active_name = active and names[active.id] or nil
	--- The entry the page was drawn with is still the active one.
	local function active_commands_ready()
		local current = entries.active()
		return active ~= nil and current == active
	end
	-- Two entries of one provider and host can share a model name: each
	-- entry's own model wins, then the first entry keeps a shared known model
	-- or typed-id row (the bridge keys rows by name).
	local named, later = {}, {}
	local function push(row)
		if named[row.name] then return end
		named[row.name] = true
		api.rows[#api.rows + 1] = row
	end
	local function queue(row)
		if row.alternative or row.typed then later[#later + 1] = row else push(row) end
	end
	--- The row of an entry restored without its key: greyed, saying the key
	--- must be entered again, with that action and the removal.
	--- @param entry table
	--- @param label string
	local function key_missing_row(entry, label)
		push({ name = label, provider = entry.provider, installed = true, available = false,
			hint_key = "model_browser.hint_api_key_reenter", actions = {
				{ id = "set_key", text = tr("menu.llm.local_servers.api_key"), run = function()
					if not page_owned() or not entry_retained(entries, entry) then return false end
					local token = dialogs.prompt(label, tr("menu.llm.api_prompt_token"), "", true)
					if type(token) ~= "string" or token == "" or not page_owned()
						or not entry_retained(entries, entry) then return false end
					if entries.set_token(entry.id, token) ~= true then
						save_failed(dialogs, entries, tr("common.error_title"))
						return false
					end
					changed()
					return true
				end },
				{ id = "remove", text = tr("menu.llm.api_remove_entry"), run = function()
					if not page_owned() or not entry_retained(entries, entry) then return false end
					local heading = (tr("menu.llm.api_remove_confirm_title"):gsub("%%s", function() return label end))
					if dialogs.confirm(heading, tr("menu.llm.api_remove_confirm_body")) ~= true then return false end
					if not page_owned() or not entry_retained(entries, entry) then return false end
					if entries.remove(entry.id) ~= true then return report_save_failure() end
					changed()
					return true
				end },
			} })
	end
	for _, entry in ipairs(list) do
		local label = names[entry.id]
		if type(entries.key_missing) == "function" and entries.key_missing(entry.id) then
			key_missing_row(entry, label)
			goto continue
		end
		local chat = remote.serves(entry.provider, "chat")
		local is_active = chat and active ~= nil and entry.id == active.id
		local actions = {}
		if is_active then
			-- The active entry's Test and Remove, as the tray drew them: each
			-- rechecks that the entry is still the active one, and Remove
			-- retires the running request (set_backend) before deleting it.
			actions[1] = { id = "test", text = tr("menu.llm.api_test_entry"), run = function()
				if not active_commands_ready() then return false end
				return run_test(remote, dialogs, active, active_name, function() return entries.active() == active end, page_current)
			end }
			actions[2] = { id = "remove", text = tr("menu.llm.api_remove_entry"), run = function()
				if not page_owned() then return false end
				local heading = (tr("menu.llm.api_remove_confirm_title"):gsub("%%s", function() return active_name end))
				if dialogs.confirm(heading, tr("menu.llm.api_remove_confirm_body")) ~= true then return false end
				if not page_owned() or not active_commands_ready() then return false end
				if llm.set_backend("api") ~= true then return report_save_failure() end
				if not page_owned() or not active_commands_ready() then return false end
				if entries.remove(active.id) ~= true then return report_save_failure() end
				changed()
				return true
			end }
		elseif not chat then
			-- Never the predictions' entry: its own test and removal instead.
			actions[1] = { id = "test", text = tr("menu.llm.api_test_entry"),
				run = function() return run_test(remote, dialogs, entry, label, function() return entry_retained(entries, entry) end, page_current) end }
			actions[2] = { id = "remove", text = tr("menu.llm.api_remove_entry"), run = function()
				if not page_owned() or not entry_retained(entries, entry) then return false end
				local heading = (tr("menu.llm.api_remove_confirm_title"):gsub("%%s", function() return label end))
				if dialogs.confirm(heading, tr("menu.llm.api_remove_confirm_body")) ~= true then return false end
				if not page_owned() or not entry_retained(entries, entry) then return false end
				if entries.remove(entry.id) ~= true then return report_save_failure() end
				changed()
				return true
			end }
		end
		local provider = remote.provider(entry.provider) or {}
		local configured = entry.model ~= "" and entry.model or (provider.default_model or "")
		local extras = {}
		for id in pairs(type(provider.model_extras) == "table" and provider.model_extras or {}) do extras[#extras + 1] = id end
		-- One row per model the provider listed, or its known models and a
		-- typed-id row while that listing is pending, refused or unavailable.
		local plan = ApiModelListing.plan({ model = configured, default_model = provider.default_model or "",
			extras = extras, format = provider.format }, type(listings) == "table" and listings[entry.id] or nil)
		local base, suffix = ApiModelListing.name_parts(label, configured)
		for _, item in ipairs(plan.models) do
			local model = item.model
			local own = model == configured
			queue({
				name = own and label or (base .. "/" .. model .. suffix), runtime_name = model,
				provider = entry.provider, installed = true, alternative = not own or nil,
				-- A provider that is no chat model never answers predictions.
				available = chat or false, current = is_active and own, actions = own and actions or {},
				-- Selecting goes through set_backend("api") even under the API
				-- backend: it retires the running request of the previous entry.
				run = chat and function()
					if not page_owned() or not entry_retained(entries, entry) then return false end
					if llm.set_backend("api") ~= true then return report_save_failure() end
					if not page_owned() or not entry_retained(entries, entry) then return false end
					local saved
					if own then saved = entries.set_active(entry.id) else saved = entries.set_model(entry.id, model) end
					if saved ~= true then
						save_failed(dialogs, entries, tr("common.error_title"))
						return false
					end
					changed()
					return true
				end or nil,
			})
		end
		if plan.typed and chat then
			-- Not a model: the place to type one the provider serves, with the
			-- reason its list is missing; named by the provider and host.
			queue({
				name = base .. suffix, runtime_name = configured, provider = entry.provider, installed = true,
				available = false, typed = true, hint_key = plan.typed.hint_key,
				actions = { { id = "other_model", text = tr("model_browser.api_other_model"), run = function()
					if not page_owned() or not entry_retained(entries, entry) then return false end
					local typed = dialogs.prompt(label, tr("menu.llm.api_prompt_model"), configured)
					typed = type(typed) == "string" and TextUtils.trim(typed) or ""
					if typed == "" or not page_owned() or not entry_retained(entries, entry) then return false end
					if llm.set_backend("api") ~= true then return report_save_failure() end
					if not page_owned() or not entry_retained(entries, entry) then return false end
					if entries.set_model(entry.id, typed) ~= true then
						save_failed(dialogs, entries, tr("common.error_title"))
						return false
					end
					changed()
					return true
				end } },
			})
		end
		::continue::
	end
	for _, row in ipairs(later) do push(row) end
	for _, provider in ipairs(remote.providers()) do
		local function add() return add_entry(llm, remote, entries, dialogs, provider, on_changed, page_current) end
		api.providers[#api.providers + 1] = { id = provider.id, label = provider.label, run = add }
	end
	if type(context) == "table" and type(context.is_paused) == "function"
		and type(llm.can_configure_local_servers) == "function" then
		local local_context = setmetatable({ page_current = page_current }, { __index = context })
		local rows, tools = require("ai.ui.menu.local_server_rows").page_rows(llm, dialogs, changed, local_context)
		for _, row in ipairs(rows) do api.rows[#api.rows + 1] = row end
		for _, tool in ipairs(tools) do api.tools[#api.tools + 1] = tool end
	end
	return api
end

return M
