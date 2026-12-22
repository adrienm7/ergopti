--- ai/ui/menu/panels/api_panel.lua

--- ==============================================================================
--- MODULE: LLM API Panel
--- DESCRIPTION:
--- Builds the remote-API entries submenu (list, add per-provider, remove active)
--- for the LLM tray menu.
---
--- FEATURES & RATIONALE:
--- 1. Isolated panel: all CRUD logic for the remote-API entries (list, add,
---    remove, validate) lives here so ../init.lua stays free of dialog scaffolding.
--- 2. Optimistic UI with rollback: a new entry is staged in memory, the menu
---    refreshes immediately, and the entry is only persisted to Keychain if the
---    availability probe succeeds — on failure the in-memory state is rolled back.
--- 3. Automatic names: every entry reads <provider>/<model>, told apart by host
---    then order when two share it (_shared/ai/engine/api/entry_names.lua). Adding
---    an entry asks no name, and a `label` an earlier build stored is not read.
--- ==============================================================================

local M = {}

local SaveFailure = require("settings.engine.publication.save_failure")
local llm_mod       = require("ai.engine")
local i18n          = require("core.i18n.engine.i18n")
local Logger        = require("core.logger.engine.logger")
local dialog        = require("core.ui.engine.dialog_util")
local notifications = require("core.ui.engine.notifications")
local ManifestMenu   = require("menu.engine.manifest_menu")
local ProviderUses   = require("ai.engine.api.provider_uses")
local EntryNames     = require("ai.engine.api.entry_names")
local EntryIdentity  = require("ai.engine.api.entry_identity")
local LocalAuth      = require("ai.engine.local_servers.auth")
local UrlTemplate    = require("ai.engine.api.url_template")
local TextUtils = require("core.text.engine.utils_core")

local LOG = "api_panel"

-- Monotone counter for unique entry IDs.  os.time() alone has 1-second
-- resolution, so two entries created within the same second get the same id.
-- The seq suffix makes every id distinct regardless of wall-clock resolution.
local _entry_seq = 0

-- Monotone counter for every remote-entry mutation. A validation or persistence
-- callback from A must not publish after the user selected/deleted B.
local _add_gen = 0
local _mutation_owner = nil

--- Acquires the one remote-entry mutation lease. Menu rows can outlive the
--- menu build that created them, so every action checks this at invocation as
--- well as exposing a disabled row while async validation/persistence runs.
--- @return number|nil generation
local function begin_mutation()
	if _mutation_owner ~= nil then return nil end
	_add_gen = _add_gen + 1
	_mutation_owner = _add_gen
	return _mutation_owner
end

local function mutation_is_current(generation)
	return generation == _add_gen and _mutation_owner == generation
end

local function finish_mutation(generation)
	if mutation_is_current(generation) then _mutation_owner = nil end
end

--- Wraps pcall and logs Logger.error when the wrapped call fails.
--- @param name string Short label identifying the call site.
--- @param fn function The function to call.
--- @vararg any Arguments forwarded to ``fn``.
local function pcall_log(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		Logger.error(LOG, "pcall '%s' failed: %s", tostring(name), tostring(err))
	end
	return ok, err
end

--- Fills ``{1}``-style placeholders shared with the Windows driver (whose
--- formatter cannot do positional ``%s``). Translators may reorder the
--- placeholders; only the set matters.
--- @param template string Locale template.
--- @param args table Positional values.
--- @return string
local function fill_placeholders(template, args)
	return (tostring(template or ""):gsub("{(%d+)}", function(index)
		return tostring(args[tonumber(index)] or "")
	end))
end

--- Starts the callback-based persistence transaction and converts an immediate
--- throw into the same explicit failure result as an async rejection.
--- @param label string Diagnostic label.
--- @param callback function Receives (ok, reason, durable).
--- @param options table|nil Persistence options.
local function persist_entries(label, callback, options)
	local ok, err = xpcall(function()
		llm_mod.persist_api_entries(callback, options)
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "%s raised before persistence started: %s", tostring(label), tostring(err))
		pcall_log(label .. " failure callback", callback, false, "launch_raised", false)
	end
end

local function notify_persistence_failure(label)
	Logger.error(LOG, "%s was rejected; runtime state was restored.", tostring(label))
	pcall_log("notify(api persistence failure)", SaveFailure.present, i18n.get, function(message)
		notifications.notify(i18n.get("common.error_title"), message, "error")
	end)
end

--- The automatic name of every entry, by id: <provider>/<model>, with the
--- model and address its requests use (the provider's defaults for empty
--- fields), told apart as the shared rule tells them apart.
--- @param api_remote table The remote backend, for its provider catalogue.
--- @param entries table The entries to name, in their order.
--- @return table names Entry id -> name.
local function entry_names(api_remote, entries)
	local providers = type(api_remote) == "table" and type(api_remote.PROVIDERS) == "table"
		and api_remote.PROVIDERS or {}
	local resolved = {}
	for index, e in ipairs(entries or {}) do
		local provider = providers[e.provider] or {}
		resolved[index] = {
			provider = tostring(e.provider or ""),
			model = (type(e.model) == "string" and e.model ~= "") and e.model or (provider.default_model or ""),
			base_url = (type(e.base_url) == "string" and e.base_url ~= "") and e.base_url
				or (provider.base_url or ""),
		}
	end
	local names = {}
	for index, name in ipairs(EntryNames.names(resolved)) do names[entries[index].id] = name end
	return names
end

--- Revokes the prediction-engine identity before a remote-entry mutation.
--- ApiRemote fences callbacks and readiness, while the keymap bridge owns the
--- already-visible tooltip and request counters; both halves must transition.
--- @param keymap table Keymap facade injected by menu_llm.
--- @param label string Mutation label for diagnostics.
--- @return boolean committed
local function reset_prediction_identity(keymap, label)
	if type(keymap) ~= "table" or type(keymap.reset_predictions_for_configuration) ~= "function" then
		Logger.error(LOG, "Cannot %s: keymap.reset_predictions_for_configuration is unavailable.", tostring(label))
		pcall_log("notify(api configuration unavailable)", notifications.notify,
			i18n.get("common.error_title"), i18n.get("healthcheck.status.failed"), "error")
		return false
	end
	local ok, committed = xpcall(function()
		return keymap.reset_predictions_for_configuration()
	end, debug.traceback)
	if not ok or committed ~= true then
		Logger.error(LOG, "Cannot %s: prediction identity reset did not commit (result: %s).",
			tostring(label), tostring(committed))
		pcall_log("notify(api configuration reset refusal)", notifications.notify,
			i18n.get("common.error_title"), i18n.get("healthcheck.status.failed"), "error")
		return false
	end
	return true
end





-- =============================
-- =============================
-- ======= 1/ Public API =======
-- =============================
-- =============================

--- Display name for the active API entry: its automatic name, as the entry
--- picker shows it, else nil. Used by the model parent row so backend api
--- never shows the stale local-model slot.
--- @return string|nil Display name or nil.
function M.active_entry_display_name()
	local remote = llm_mod and llm_mod.api_remote
	if type(remote) ~= "table" then return nil end
	if type(remote.get_active_entry_id) ~= "function"
		or type(remote.get_entries) ~= "function" then
		return nil
	end
	local active_id = remote.get_active_entry_id()
	if type(active_id) ~= "string" or active_id == "" then return nil end
	return entry_names(remote, remote.get_entries() or {})[active_id]
end

--- The active entry as the tray's model button names it: the provider's
--- display name from api_providers.json, then the model its requests use
--- ("OpenAI/gpt-4o-mini"). The page lists entries by their automatic name.
--- @return string|nil text Nil when no entry is active.
function M.active_entry_caption_text()
	local remote = llm_mod and llm_mod.api_remote
	if type(remote) ~= "table" or type(remote.get_active_entry) ~= "function" then return nil end
	local entry = remote.get_active_entry()
	if type(entry) ~= "table" then return nil end
	local provider = type(remote.PROVIDERS) == "table" and remote.PROVIDERS[entry.provider] or nil
	if type(provider) ~= "table" or type(provider.label) ~= "string" or provider.label == "" then return nil end
	local model = (type(entry.model) == "string" and entry.model ~= "") and entry.model or provider.default_model
	if type(model) ~= "string" or model == "" then return provider.label end
	return provider.label .. "/" .. model
end

-- Shared probe-verdict rendering for the Test action and the post-add
-- probe: success carries excerpt + latency, failure appends the provider's
-- own "[status] message" line (no locale key needed for it). Module-level:
-- the add action's closure is built before any later local of M.build, so a
-- helper declared there resolved to a nil global when the probe answered.
local function excerpt_reply(text)
	local s = tostring(text or "")
	if #s > 120 then return s:sub(1, 120) .. "..." end
	return s
end
local function probe_fail_body(label, detail)
	local fail_body = string.format(i18n.get("menu.llm.api_unreachable_body"), label)
	if type(detail) == "table" then
		local status = tonumber(detail.status) or 0
		local message = type(detail.message) == "string"
			and TextUtils.trim(detail.message) or ""
		if message ~= "" then
			fail_body = fail_body .. "\n"
				.. (status > 0 and string.format("[%d] %s", status, message) or message)
		end
	end
	return fail_body
end
local function notify_probe_verdict(ok, label, reply, ms, detail)
	if ok then
		pcall_log("notify(api_test_ok)", notifications.notify,
			i18n.get("menu.llm.api_test_ok_title"),
			fill_placeholders(i18n.get("menu.llm.api_test_ok_body"),
				{ label, tostring(ms), excerpt_reply(reply) }),
			"success")
	else
		-- An offline Mac is no fault (maintainer report 2026-12-18): the probe's
		-- managed-network report (its worker receipt) names the network calmly,
		-- as Windows and Linux do for the same report kind
		local report = type(detail) == "table" and detail.network_report or nil
		local offline = type(report) == "table" and report.kind == "offline" and type(report.message_key) == "string"
		if offline then
			Logger.info(LOG, "API test of '%s' found no network (cause %s).", tostring(label), tostring(report.cause))
		end
		pcall_log("notify(api_test_fail)", notifications.notify,
			i18n.get("menu.llm.api_unreachable_title"),
			probe_fail_body(label, detail) .. (offline and ("\n" .. i18n.get(report.message_key)) or ""),
			offline and "info" or "error")
	end
end

--- Tells whether an entry's provider serves the agent's System 1 only (a
--- decisions provider such as TypeSafe's Jev): such an entry is never the
--- prediction backend, so it is kept out of the entry pickers and managed by
--- its own Test and Remove rows.
--- @param api_remote table The remote backend.
--- @param entry table API entry.
--- @return boolean system1_only
local function is_system1_only(api_remote, entry)
	local providers = type(api_remote) == "table" and api_remote.PROVIDERS or nil
	local provider = type(providers) == "table" and type(entry) == "table" and providers[entry.provider] or nil
	if type(provider) ~= "table" or type(provider.format) ~= "string" then return false end
	return not ProviderUses.format_serves(provider.format, ProviderUses.PREDICTION)
end

--- Asks whether to probe a just-created entry end to end. Existing
--- locale strings only (no new keys): the action label as question,
--- OK/Cancel buttons. A declined answer is any non-OK choice.
--- @return boolean True when the user confirmed.
local function probe_offer_accepted()
	local ok_c, choice = pcall(dialog.block_alert,
		i18n.get("menu.llm.api_dialog_title"),
		i18n.get("menu.llm.api_test_entry"),
		i18n.get("button.ok"), i18n.get("button.cancel"), "informational")
	return ok_c and choice == i18n.get("button.ok")
end

--- Adds an entry whose provider serves System 1 only (a decisions provider).
--- It never becomes the prediction backend: the active entry is kept, the
--- entry is proven by the shared decisions probe (api_providers.json
--- decisions_test), and only a proven entry is persisted; a refused one is
--- rolled back with the provider's verdict.
--- @param add table { api_remote, keymap, update_menu, WarmupCtrl, new_entry,
---        entries (with the new one), previous_entries, previous_active_id, admit }.
--- @return boolean started True when the probe was sent.
local function add_system1_entry(add)
	local api_remote, new_entry = add.api_remote, add.new_entry
	local label = entry_names(api_remote, add.entries)[new_entry.id]
	if reset_prediction_identity(add.keymap, "stage System 1 API entry") ~= true then return false end
	if add.admit() ~= true then return false end
	local my_add_gen = begin_mutation()
	if not my_add_gen then return false end
	--- Restores the entries, and the prediction backend the staging invalidated.
	local function restore_entries()
		api_remote.set_entries(add.previous_entries)
		if add.previous_active_id ~= "" then add.WarmupCtrl.warmup("api_add_entry_rollback") end
	end
	api_remote.set_entries(add.entries)
	Logger.info(LOG, "API test dispatched for new System 1 entry '%s' (model %s).",
		label, tostring(new_entry.model or ""))
	local call_ok, dispatched = xpcall(function()
		return api_remote.test_request(new_entry, nil, function(reply, ms)
			if not mutation_is_current(my_add_gen) then return end
			persist_entries("persist_api_entries(add_system1_entry)", function(ok, reason, durable)
				if not mutation_is_current(my_add_gen) then return end
				finish_mutation(my_add_gen)
				if ok == true or durable == true then
					if ok ~= true then
						Logger.error(LOG, "System 1 API entry committed with cleanup debt: %s", tostring(reason))
					end
					if add.previous_active_id ~= "" then add.WarmupCtrl.warmup("api_add_entry") end
					pcall_log("update_menu(add system1 committed)", add.update_menu)
					notify_probe_verdict(true, label, reply, ms, nil)
					return
				end
				restore_entries()
				notify_persistence_failure("System 1 API entry creation")
				pcall_log("update_menu(add system1 persistence rollback)", add.update_menu)
			end)
		end, function(_, detail)
			if not mutation_is_current(my_add_gen) then return end
			finish_mutation(my_add_gen)
			restore_entries()
			notify_probe_verdict(false, label, "", 0, detail)
			pcall_log("update_menu(add system1 rollback)", add.update_menu)
		end)
	end, debug.traceback)
	if not call_ok then
		Logger.error(LOG, "System 1 API entry probe raised: %s", tostring(dispatched))
		if mutation_is_current(my_add_gen) then
			finish_mutation(my_add_gen)
			restore_entries()
			pcall_log("update_menu(add system1 raised)", add.update_menu)
		end
		return false
	end
	return dispatched == true
end

--- Builds the Test and Remove rows of one System 1-only entry, which no
--- entry picker lists: they name the entry, since it is never the active one.
--- @param ctx table Context with fields: state, paused, is_paused, keymap, update_menu, WarmupCtrl.
--- @param api_remote table The remote backend.
--- @param entry table The System 1-only entry.
--- @param busy boolean True while a mutation or a pause forbids actions.
--- @param label string The entry's automatic name.
--- @return table rows
local function system1_entry_rows(ctx, api_remote, entry, busy, label)
	local test_row = {
		label = string.format("%s (%s)", i18n.get("menu.llm.api_test_entry"), label),
		disabled = busy or nil,
		action = (not busy) and function()
			Logger.info(LOG, "API test dispatched for '%s' (model %s).", label, tostring(entry.model or ""))
			local call_ok, dispatched = xpcall(function()
				return api_remote.test_request(entry, nil,
					function(reply, ms) notify_probe_verdict(true, label, reply, ms, nil) end,
					function(_, detail) notify_probe_verdict(false, label, "", 0, detail) end)
			end, debug.traceback)
			if not call_ok or dispatched ~= true then
				Logger.error(LOG, "API test dispatch failed: %s", tostring(dispatched))
				return false
			end
			return true
		end or nil,
	}
	local remove_row = {
		label = string.format("🗑️ %s (%s)", i18n.get("menu.llm.api_remove_entry"), label),
		disabled = busy or nil,
		action = (not busy) and function()
			if _mutation_owner ~= nil then return false end
			local ok_c, choice = pcall(dialog.block_alert,
				string.format(i18n.get("menu.llm.api_remove_confirm_title"), label),
				i18n.get("menu.llm.api_remove_confirm_body"),
				i18n.get("button.delete"), i18n.get("button.cancel"), "critical")
			if not (ok_c and choice == i18n.get("button.delete")) then return end
			local previous_entries = api_remote.get_entries() or {}
			local kept = {}
			for _, x in ipairs(previous_entries) do
				if x.id ~= entry.id then table.insert(kept, x) end
			end
			if reset_prediction_identity(ctx.keymap, "delete System 1 API entry") ~= true then return false end
			local my_generation = begin_mutation()
			if not my_generation then return false end
			local active_id = api_remote.get_active_entry_id() or ""
			api_remote.set_entries(kept)
			persist_entries("persist_api_entries(delete system1)", function(ok, reason, durable)
				if not mutation_is_current(my_generation) then return end
				finish_mutation(my_generation)
				if durable ~= true then
					api_remote.set_entries(previous_entries)
					notify_persistence_failure("System 1 API entry deletion")
				elseif ok ~= true then
					Logger.error(LOG,
						"System 1 API entry deletion is durable but Keychain cleanup remains pending: %s",
						tostring(reason))
				end
				-- Setting the entries invalidated the prediction backend either way
				if active_id ~= "" then ctx.WarmupCtrl.warmup("api_delete_system1_entry") end
				pcall_log("update_menu(delete system1)", ctx.update_menu)
			end, { delete_entry_ids = { entry.id } })
			return true
		end or nil,
	}
	return { test_row, remove_row }
end

--- Builds the API entries submenu and returns the title string and menu table.
--- Only call when state.llm_backend == "api" — returns nil, nil otherwise.
--- @param ctx table Context with fields: state, paused, is_paused, keymap, update_menu, WarmupCtrl.
--- @return string|nil title   Title string for the parent row, or nil.
--- @return table|nil  menu    The entries submenu, rendered from row data.
function M.build(ctx)
	local state       = ctx.state
	local paused      = ctx.paused
	local update_menu = ctx.update_menu
	local WarmupCtrl  = ctx.WarmupCtrl
	local keymap      = ctx.keymap

	-- The model selector page collects the same actions on any backend: it
	-- switches to the API backend before it runs one of them.
	local collect = type(ctx.collect) == "table" and ctx.collect or nil
	if state.llm_backend ~= "api" and not collect then
		return nil, nil
	end
	if collect then
		collect.entries, collect.select, collect.add = {}, {}, {}
	end

	local api_remote = llm_mod.api_remote
	local entries    = (api_remote and api_remote.get_entries()) or {}
	local active_id  = (api_remote and api_remote.get_active_entry_id()) or ""
	local rows       = {}
	local mutation_busy = _mutation_owner ~= nil
	local names      = entry_names(api_remote, entries)

	-- Retained provider choices must read the actual native owner, including
	-- after each modal prompt. The menu-build pause snapshot is display data.
	local function native_unpaused()
		if type(ctx.is_paused) ~= "function" then return false end
		local ok, current_paused = pcall(ctx.is_paused)
		return ok and type(current_paused) == "boolean" and current_paused == false
	end
	-- A key test contacts the provider: it waits for resume, through the real
	-- pause the page hands over (EDD-1 keeps only configuration live).
	local function runtime_unpaused()
		if type(ctx.runtime_is_paused) ~= "function" then return false end
		local ok, current_paused = pcall(ctx.runtime_is_paused)
		return ok and current_paused == false
	end
	local function add_commands_ready()
		return native_unpaused() and state.llm_backend == "api" and _mutation_owner == nil
	end


	-- =====================================================
	-- ===== 1.1) Entry list =====
	-- =====================================================

	-- One row per configured entry, named <provider>/<model> — clicking
	-- sets it as active and triggers a warmup so the next prediction uses
	-- the new entry immediately.
	for _, e in ipairs(entries) do
		if not is_system1_only(api_remote, e) then
			local select_entry = (not paused and not mutation_busy) and function()
					if _mutation_owner ~= nil then return false end
					if reset_prediction_identity(keymap, "select remote API entry") ~= true then return false end
					local previous_active_id = api_remote.get_active_entry_id()
					local previous_model = state.llm_model
					local my_generation = begin_mutation()
					if not my_generation then return false end
					api_remote.set_active_entry_id(e.id)
					state.llm_model = tostring(e.model or "")
					persist_entries("persist_api_entries(set_active)", function(ok, reason, durable)
						if not mutation_is_current(my_generation) then return end
						finish_mutation(my_generation)
						if ok == true or durable == true then
							if ok ~= true then
								Logger.error(LOG, "Remote API selection committed with cleanup debt: %s",
									tostring(reason))
							end
							WarmupCtrl.warmup("api_set_active")
							pcall_log("update_menu(set_active)", update_menu)
							return
						end
						api_remote.set_active_entry_id(previous_active_id)
						state.llm_model = previous_model
						notify_persistence_failure("Remote API entry selection")
						pcall_log("update_menu(set_active rollback)", update_menu)
					end)
					return true
				end or nil
			table.insert(rows, {
				label    = names[e.id],
				checked  = (e.id == active_id),
				disabled = (paused or mutation_busy) or nil,
				action   = select_entry,
			})
			if collect then
				collect.select[e.id] = select_entry
				collect.entries[#collect.entries + 1] = {
					id = e.id, name = names[e.id], provider = e.provider, model = tostring(e.model or ""),
					active = e.id == active_id, key_missing = api_remote.entry_key_missing(e),
					key_absent = type(api_remote.entry_key_absent) == "function" and api_remote.entry_key_absent(e) or false,
				}
			end
		end
	end

	-- =====================================================
	-- ===== 1.2) Add entry =====
	-- =====================================================

	-- One "Add" entry per provider so the user picks the shape first
	-- (Bearer auth vs x-api-key vs Gemini's URL token, plus the right
	-- default model). Subsequent prompts collect the credentials.
	local add_rows = {}
	for _, pid in ipairs(api_remote.PROVIDER_ORDER) do
		local p = api_remote.PROVIDERS[pid]
		if p then
			table.insert(add_rows, {
				label    = string.format("➕ %s", p.label),
				disabled = (paused or mutation_busy) or nil,
				action       = (not paused and not mutation_busy) and function()
					if not add_commands_ready() then return false end
					local function trim(s) return TextUtils.trim(tostring(s or "")) end
					-- A secret is typed in a secure field and kept byte for byte, as Windows and Linux keep it
					local function prompt_field(title_key, default_val, hint, secret)
						if not add_commands_ready() then return false, nil end
						local ok_label = i18n.get("button.ok")
						local ok, ret_a, ret_b = pcall(dialog.text_prompt,
							title_key, hint, default_val or "",
							ok_label, i18n.get("button.cancel"), secret == true)
						if not ok then return false, nil end
						local picked_btn, picked_text
						if ret_a == ok_label or ret_a == i18n.get("button.cancel") then
							picked_btn, picked_text = ret_a, ret_b
						else
							picked_text, picked_btn = ret_a, ret_b
						end
						if picked_btn ~= ok_label then return false, nil end
						if not add_commands_ready() then return false, nil end
						if secret then return true, tostring(picked_text or "") end
						return true, trim(picked_text)
					end

					-- Use existing i18n keys for prompt hints so non-French users
					-- see localized text. Provider name mixed with field tag.
					local base_url
					local fields = UrlTemplate.fields(p.base_url)
					if #fields > 0 then
						-- A per-account address: one value per placeholder, filled into the entry's own URL
						local values = {}
						for _, name in ipairs(fields) do
							local field_label = i18n.get("menu.llm.api_prompt_field." .. name)
							local value_ok, value = prompt_field(
								string.format("API %s — %s", p.label, field_label), "", field_label)
							if not value_ok then return false end
							if not UrlTemplate.valid_value(value) then
								Logger.error(LOG, "API entry address refused: the '%s' value cannot fill it.", name)
								pcall_log("notify(api account field refusal)", notifications.notify,
									i18n.get("common.error_title"),
									i18n.get("menu.llm.api_prompt_field_invalid"),
									"error")
								return false
							end
							values[name] = value
						end
						base_url = assert(UrlTemplate.expand(p.base_url, values))
						Logger.info(LOG, "API entry address filled for provider '%s' (%d account field(s)).", pid, #fields)
					elseif p.optional_address then
						-- The catalogue's address works; one optional value replaces it
						local optional = p.optional_address
						local field_label = i18n.get("menu.llm.api_prompt_field." .. optional.field)
						local value_ok, value = prompt_field(
							string.format("API %s — %s", p.label, field_label), "", field_label)
						if not value_ok then return false end
						local filled = UrlTemplate.optional_url(optional, value)
						if not filled then
							Logger.error(LOG, "API entry address refused: the '%s' value cannot fill it.", optional.field)
							pcall_log("notify(api account field refusal)", notifications.notify,
								i18n.get("common.error_title"),
								i18n.get("menu.llm.api_prompt_field_invalid." .. optional.field),
								"error")
							return false
						end
						base_url = filled ~= "" and filled or p.base_url
					else
						local base_url_ok
						base_url_ok, base_url = prompt_field(
							string.format("API %s — URL", p.label),
							p.base_url,
							i18n.get("menu.llm.api_prompt_url"))
						if not base_url_ok then return false end
					end
					local token_ok, token = prompt_field(
						string.format("API %s — Token", p.label),
						"",
						i18n.get("menu.llm.api_prompt_token"),
						true)
					if not token_ok then return false end
					if not LocalAuth.entry_token_allowed(pid, token, base_url,
						require("ai.engine.local_servers.local_servers").SERVERS) then
						Logger.error(LOG, "API entry creation requires a key for this configured endpoint.")
						pcall_log("notify(api authentication refusal)", notifications.notify,
							i18n.get("common.error_title"), i18n.get("healthcheck.status.failed"), "error")
						return false
					end
					local model_ok, model = prompt_field(
						string.format("API %s — Model", p.label),
						p.default_model,
						i18n.get("menu.llm.api_prompt_model"))
					if not model_ok then return false end
					if model == "" and p.default_model == "" then
						-- No catalogue default (a per-account provider): the model is the user's deployment
						Logger.error(LOG, "API entry creation requires a model for provider '%s'.", pid)
						pcall_log("notify(api model refusal)", notifications.notify,
							i18n.get("common.error_title"), i18n.get("menu.llm.api_prompt_model"), "error")
						return false
					end

					local list = api_remote.get_entries() or {}
					local id
					id, _entry_seq = EntryIdentity.next(pid, os.time(), _entry_seq, list)
					local new_entry = {
						id       = id,
						provider = pid,
						base_url = (base_url ~= "" and base_url ~= p.base_url) and base_url or "",
						token    = token,
						model    = (model ~= "" and model) or p.default_model,
					}
					local previous_active_id = api_remote.get_active_entry_id and api_remote.get_active_entry_id() or ""
					local previous_model = state.llm_model
					local previous_entries = {}
					local clone = {}
					for _, x in ipairs(list) do
						table.insert(previous_entries, x)
						table.insert(clone, x)
					end
					table.insert(clone, new_entry)
					local new_name = entry_names(api_remote, clone)[id]
					if is_system1_only(api_remote, new_entry) then
						return add_system1_entry({
							api_remote = api_remote, keymap = keymap, update_menu = update_menu,
							WarmupCtrl = WarmupCtrl, new_entry = new_entry, entries = clone,
							previous_entries = previous_entries, previous_active_id = previous_active_id,
							admit = add_commands_ready,
						})
					end
					-- Stage in memory only — DO NOT persist yet. check_availability
					-- needs an active entry to probe credentials against, but we
					-- don't want to write a bad token into the Keychain. Persist only
					-- on success; on failure, roll the in-memory state back.
					if reset_prediction_identity(keymap, "stage remote API entry") ~= true then return false end
					if not add_commands_ready() then return false end
					local my_add_gen = begin_mutation()
					if not my_add_gen then return false end
					api_remote.set_entries(clone)
					api_remote.set_active_entry_id(id)
					state.llm_model = new_entry.model
					local function rollback_validation(kind, detail)
						if not mutation_is_current(my_add_gen) then return false end
						finish_mutation(my_add_gen)
						api_remote.set_entries(previous_entries)
						api_remote.set_active_entry_id(previous_active_id)
						state.llm_model = previous_model
						if kind == "unreachable" or kind == "key_refused" then
							-- A 401/403 is an answer: saying "did not respond" sent
							-- the user chasing the URL instead of the key.
							local prefix = kind == "key_refused" and "menu.llm.api_key_refused_"
								or "menu.llm.api_unreachable_"
							pcall_log("notify(api_" .. kind .. ")", notifications.notify,
								i18n.get(prefix .. "title"),
								string.format(i18n.get(prefix .. "body"), new_name),
								"warning")
						else
							Logger.error(LOG, "Remote API validation did not commit (%s): %s",
								tostring(kind), tostring(detail))
							notify_persistence_failure("Remote API validation")
						end
						pcall_log("update_menu(validation rollback)", update_menu)
						return true
					end

					local validation_call_ok, validation_result = xpcall(function()
						return api_remote.check_availability(new_entry.model,
						function()
							if not mutation_is_current(my_add_gen) then return end
							persist_entries("persist_api_entries(add_entry_ok)", function(ok, reason, durable)
								if not mutation_is_current(my_add_gen) then return end
								finish_mutation(my_add_gen)
								if ok == true or durable == true then
									WarmupCtrl.warmup("api_add_entry")
									pcall_log("update_menu(add committed)", update_menu)
									if ok == true then
										pcall_log("notify(api_validated)", notifications.notify,
											i18n.get("menu.llm.api_validated_title"),
											string.format(i18n.get("menu.llm.api_validated_body"), new_name),
											"success")
									else
										Logger.error(LOG, "Remote API entry committed with cleanup debt: %s",
											tostring(reason))
									end
									-- Offer the full end-to-end probe on the
									-- just-saved entry (now active), so a bad
									-- token or model surfaces here with its
									-- server message instead of mid-typing. A
									-- declined offer keeps the save.
									if probe_offer_accepted() then
										local spec = api_remote.get_test_request_spec and api_remote.get_test_request_spec() or nil
										if type(spec) ~= "table" then
											Logger.error(LOG, "API test refused: shared test-request spec unavailable.")
										else
											Logger.info(LOG, "API test dispatched for '%s' (model %s).",
												new_name, tostring(new_entry.model or ""))
											api_remote.test_request(new_entry, spec,
												function(reply, ms)
													notify_probe_verdict(true, new_name, reply, ms, nil)
												end,
												function(_, detail)
													notify_probe_verdict(false, new_name, "", 0, detail)
												end)
										end
									end
									return
								end
								api_remote.set_entries(previous_entries)
								api_remote.set_active_entry_id(previous_active_id)
								state.llm_model = previous_model
								notify_persistence_failure("Remote API entry creation")
								pcall_log("update_menu(add persistence rollback)", update_menu)
							end)
						end,
						function(_unreachable, status)
							if status == 401 or status == 403 then
								rollback_validation("key_refused", "HTTP " .. tostring(status))
							else
								rollback_validation("unreachable", "HTTP " .. tostring(status))
							end
						end,
						function(reason)
							rollback_validation("cancelled", reason)
						end)
					end, debug.traceback)
					if not validation_call_ok or validation_result ~= true then
						rollback_validation(validation_call_ok and "refused" or "raised",
							validation_result)
						return false
					end
					-- The backend switch commits only on a literal true receipt.
					return true
			end or nil,
			})
			if collect then collect.add[pid] = add_rows[#add_rows].action end
		end
	end

	if collect then
		collect.providers = {}
		for _, pid in ipairs(api_remote.PROVIDER_ORDER) do
			local p = api_remote.PROVIDERS[pid]
			if p then collect.providers[#collect.providers + 1] = { id = pid, label = p.label } end
		end
	end

	local add_controls = ManifestMenu.template_rows("llm_api_add_provider_group", {}, {
		llm_api_add_group_ready = function() return not paused and not mutation_busy end,
	}, { api_add_entry = add_rows })
	if not add_controls then return nil, nil end
	for _, row in ipairs(add_controls) do
		row.label = "➕ " .. row.label
		table.insert(rows, row)
	end

	-- Add sits before the separator so creating an entry is one glance
	-- away; the separator only appears with the management rows below,
	-- never dangling when no entry exists.
	if #entries > 0 then
		local separators = ManifestMenu.template_rows("llm_api_add_separator", {}, {}, {})
		if not separators then return nil, nil end
		for _, row in ipairs(separators) do table.insert(rows, row) end
	end


	-- The active entry is shared by the management rows below (Test,
	-- Remove): resolve it once so the two cannot disagree mid-build.
	local active_entry = api_remote and api_remote.get_active_entry() or nil
	local active_label = active_entry and (names[active_entry.id] or "") or ""
	local function active_commands_ready()
		return native_unpaused() and _mutation_owner == nil and active_entry ~= nil
			and api_remote.get_active_entry_id() == active_entry.id
	end



	-- =====================================================
	-- ===== 1.3) Test active entry =====
	-- =====================================================

	-- Sends the shared minimal probe to the active entry and surfaces the
	-- verdict. Unlike the add-time availability ping this proves the full
	-- path: credentials, model id and body format. No entry state is mutated,
	-- so no mutation lease is taken; a mid-flight entry change or delete
	-- discards the verdict instead of relabelling it.
	if active_entry then
		local boundary_rows = ManifestMenu.template_rows("llm_api_active_boundary", {}, {}, {})
		if not boundary_rows then return "", {} end
		for _, row in ipairs(boundary_rows) do rows[#rows + 1] = row end
	end
	local test_row = ManifestMenu.command_row("llm_api_active_commands", require("settings.engine.keys").COMMAND.API_TEST_ACTIVE, {
		api_test_active = function()
			if not runtime_unpaused() then return false end
			local probed_id = active_entry.id
			local probed_label = active_label
			local probed_entry = {
				id       = active_entry.id,
				provider = active_entry.provider,
				base_url = active_entry.base_url,
				token    = active_entry.token,
				model    = active_entry.model,
			}
			local spec = api_remote.get_test_request_spec and api_remote.get_test_request_spec() or nil
			if type(spec) ~= "table" then
				Logger.error(LOG, "API test refused: shared test-request spec unavailable.")
				pcall_log("notify(api_test_no_spec)", notifications.notify,
					i18n.get("menu.llm.api_test_entry"),
					i18n.get("menu.llm.api_providers_unavailable"), "error")
				return false
			end
			-- Logged before dispatch, not after: if the click reaches this
			-- action there is always exactly one line proving it, so a silent
			-- menu click can be told apart from a handler failure.
			Logger.info(LOG, "API test dispatched for '%s' (model %s).",
				probed_label, tostring(probed_entry.model or ""))
			local call_ok, dispatched = xpcall(function()
				return api_remote.test_request(probed_entry, spec,
					function(reply, ms)
						if api_remote.get_active_entry_id() ~= probed_id then return end
						local still_there = false
						for _, e in ipairs(api_remote.get_entries() or {}) do
							if e.id == probed_id then still_there = true; break end
						end
						if not still_there then return end
						notify_probe_verdict(true, probed_label, reply, ms, nil)
					end,
					function(_reason, detail)
						if api_remote.get_active_entry_id() ~= probed_id then return end
						notify_probe_verdict(false, probed_label, "", 0, detail)
					end)
			end, debug.traceback)
			if not call_ok or dispatched ~= true then
				Logger.error(LOG, "API test dispatch failed: %s", tostring(dispatched))
				return false
			end
			return true
		end,
	}, { llm_api_active_ready = active_commands_ready })


	-- =====================================================
	-- ===== 1.4) Remove active entry =====
	-- =====================================================

	-- Remove only the active entry — keeps the action unambiguous and mirrors
	-- the AHK tray's "remove active" semantics. Disabled when nothing is
	-- configured so the user does not chase a no-op click. Test sits above
	-- it: the destructive action stays last.
	local remove_row = ManifestMenu.command_row("llm_api_active_commands", require("settings.engine.keys").COMMAND.API_REMOVE_ACTIVE, {
		api_remove_active = function()
			if _mutation_owner ~= nil then return false end
			-- Confirm before destroying — the saved token is gone for good once
			-- we delete it. Worth one extra click in a small menu.
			local ok_c, choice = pcall(dialog.block_alert,
				string.format(i18n.get("menu.llm.api_remove_confirm_title"), active_label),
				i18n.get("menu.llm.api_remove_confirm_body"),
				i18n.get("button.delete"), i18n.get("button.cancel"), "critical")
			if not (ok_c and choice == i18n.get("button.delete")) then
				return
			end
			if not active_commands_ready() then return false end
			local previous_entries = api_remote.get_entries() or {}
			local previous_active_id = api_remote.get_active_entry_id()
			local previous_model = state.llm_model
			local kept = {}
			for _, x in ipairs(previous_entries) do
				if x.id ~= active_entry.id then table.insert(kept, x) end
			end
			if reset_prediction_identity(keymap, "delete remote API entry") ~= true then return false end
			local my_generation = begin_mutation()
			if not my_generation then return false end
			local next_active = kept[1]
			api_remote.set_entries(kept)
			api_remote.set_active_entry_id(next_active and next_active.id or "")
			state.llm_model = next_active and tostring(next_active.model or "") or ""
			persist_entries("persist_api_entries(delete)", function(ok, reason, durable)
				if not mutation_is_current(my_generation) then return end
				finish_mutation(my_generation)
				if durable == true then
					if next_active then WarmupCtrl.warmup("api_delete_entry") end
					if ok ~= true then
						Logger.error(LOG,
							"Remote API entry deletion is durable but Keychain cleanup remains pending: %s",
							tostring(reason))
					end
					pcall_log("update_menu(delete committed)", update_menu)
					return
				end
				api_remote.set_entries(previous_entries)
				api_remote.set_active_entry_id(previous_active_id)
				state.llm_model = previous_model
				notify_persistence_failure("Remote API entry deletion")
				pcall_log("update_menu(delete rollback)", update_menu)
			end, { delete_entry_ids = { active_entry.id } })
			return true
		end,
	}, { llm_api_active_ready = active_commands_ready })
	if remove_row then
		remove_row.label = "🗑️ " .. remove_row.label .. (active_entry and (" (" .. active_label .. ")") or "")
	end
	if collect then
		collect.test_active = test_row and not test_row.disabled and test_row.action or nil
		collect.remove_active = remove_row and not remove_row.disabled and remove_row.action or nil
	end
	local active_rows = { api_test_active = test_row, api_remove_active = remove_row }
	for _, declaration in ipairs(ManifestMenu.get_array("llm_api_active_commands")) do
		local row = active_rows[declaration.id]
		if row then
			-- Preserve the native disabled-row ABI; retained live actions still recheck readiness.
			if row.disabled then row.action = nil end
			table.insert(rows, row)
		end
	end


	-- =====================================================
	-- ===== 1.5) System 1-only entries =====
	-- =====================================================

	-- A decisions provider (Jev) serves the agent's System 1 only: its
	-- entries are in no picker, so each gets its own Test and Remove rows
	local system1_rows = {}
	for _, e in ipairs(entries) do
		if is_system1_only(api_remote, e) and e.id ~= (active_entry and active_entry.id) then
			for _, row in ipairs(system1_entry_rows(ctx, api_remote, e, paused or mutation_busy, names[e.id])) do
				system1_rows[#system1_rows + 1] = row
			end
		end
	end
	if #system1_rows > 0 then
		local framed_rows = ManifestMenu.template_rows("llm_api_system1_frame", {}, {}, {
			["llm_api_system1_rows"] = function() return system1_rows end,
		})
		if not framed_rows then return "", {} end
		for _, row in ipairs(framed_rows) do rows[#rows + 1] = row end
	end


	-- =====================================================
	-- ===== 1.6) Build parent row title =====
	-- =====================================================

	-- The name already starts with the provider: it is not repeated.
	local api_title = "API — " .. (active_entry and active_label or i18n.get("menu.llm.api_no_entry"))

	return api_title, ManifestMenu.render_rows(rows, "llm_backend")
end

--- Clears the active API entry: the API backend's "no model". The model
--- selector page's "no model" runs it on the API backend; the transaction is
--- the tray picker's former one (identity reset, lease, persist, rollback).
--- @param ctx table { state, keymap, update_menu, is_paused }.
--- @return boolean started
function M.clear_active_entry(ctx)
	local state, keymap, update_menu = ctx.state, ctx.keymap, ctx.update_menu
	if type(ctx.is_paused) ~= "function" then return false end
	local ok_pause, paused = pcall(ctx.is_paused)
	if not ok_pause or paused ~= false or _mutation_owner ~= nil then return false end
	local api_remote = llm_mod.api_remote
	if not api_remote or type(api_remote.set_active_entry_id) ~= "function" then return false end
	if reset_prediction_identity(keymap, "select No Model") ~= true then return false end
	local previous_active_id = api_remote.get_active_entry_id()
	local previous_model = state.llm_model
	local my_generation = begin_mutation()
	if not my_generation then return false end
	api_remote.set_active_entry_id("")
	state.llm_model = ""
	persist_entries("persist_api_entries(clear_active)", function(persisted, reason, durable)
		if not mutation_is_current(my_generation) then return end
		finish_mutation(my_generation)
		if persisted == true or durable == true then
			if persisted ~= true then
				Logger.error(LOG, "No Model selection committed with cleanup debt: %s", tostring(reason))
			end
			pcall_log("update_menu(clear_active)", update_menu)
			return
		end
		api_remote.set_active_entry_id(previous_active_id)
		state.llm_model = previous_model
		notify_persistence_failure("No Model selection")
		pcall_log("update_menu(clear_active rollback)", update_menu)
	end)
	return true
end

--- Makes one model of an entry's provider the active one: the entry keeps its
--- provider, address and key and takes the model, then becomes the active
--- entry. The model selector page offers each model the provider lists, or one
--- the user types; the transaction is the entry selection's (lease, persist,
--- rollback, warmup).
--- @param ctx table { state, keymap, update_menu, WarmupCtrl, is_paused }.
--- @param entry_id string Entry identifier.
--- @param model string Model id the provider serves.
--- @return boolean started
function M.set_entry_model(ctx, entry_id, model)
	local state, keymap, update_menu, WarmupCtrl = ctx.state, ctx.keymap, ctx.update_menu, ctx.WarmupCtrl
	model = TextUtils.trim(tostring(model or ""))
	if model == "" then
		Logger.warn(LOG, "API entry model change refused: the model id is empty.")
		return false
	end
	if type(ctx.is_paused) ~= "function" then return false end
	local ok_pause, paused = pcall(ctx.is_paused)
	if not ok_pause or paused ~= false or _mutation_owner ~= nil then return false end
	local api_remote = llm_mod.api_remote
	local previous_entries = api_remote.get_entries() or {}
	local changed, found = {}, false
	for _, e in ipairs(previous_entries) do
		if e.id == entry_id then
			local copy = {}
			for k, v in pairs(e) do copy[k] = v end
			copy.model = model
			changed[#changed + 1] = copy
			found = true
		else
			changed[#changed + 1] = e
		end
	end
	if not found then
		Logger.warn(LOG, "API entry model change refused: entry '%s' is gone.", tostring(entry_id))
		return false
	end
	if reset_prediction_identity(keymap, "change remote API entry model") ~= true then return false end
	local my_generation = begin_mutation()
	if not my_generation then return false end
	local previous_active_id = api_remote.get_active_entry_id()
	local previous_model = state.llm_model
	api_remote.set_entries(changed)
	api_remote.set_active_entry_id(entry_id)
	state.llm_model = model
	Logger.info(LOG, "API entry model change staged (entry=%s, model=%s).", tostring(entry_id), model)
	persist_entries("persist_api_entries(set_model)", function(persisted, reason, durable)
		if not mutation_is_current(my_generation) then return end
		finish_mutation(my_generation)
		if persisted == true or durable == true then
			if persisted ~= true then
				Logger.error(LOG, "Remote API model change committed with cleanup debt: %s", tostring(reason))
			end
			WarmupCtrl.warmup("api_set_model")
			pcall_log("update_menu(set_model)", update_menu)
			return
		end
		api_remote.set_entries(previous_entries)
		api_remote.set_active_entry_id(previous_active_id)
		state.llm_model = previous_model
		notify_persistence_failure("Remote API model change")
		pcall_log("update_menu(set_model rollback)", update_menu)
	end)
	return true
end

--- Gives an entry a new key: the entry restored from a backup without its
--- Keychain item asks for it (model selector page, « API key… »). The key
--- goes to the Keychain through persist_api_entries, never to settings.
--- @param ctx table Menu context.
--- @param entry_id string
--- @param token string The new key, non-empty.
--- @return boolean staged Whether the change was staged for persistence.
function M.set_entry_token(ctx, entry_id, token)
	local update_menu, WarmupCtrl = ctx.update_menu, ctx.WarmupCtrl
	if type(token) ~= "string" or token == "" then
		Logger.warn(LOG, "API entry key change refused: the key is empty.")
		return false
	end
	if type(ctx.is_paused) ~= "function" then return false end
	local ok_pause, paused = pcall(ctx.is_paused)
	if not ok_pause or paused ~= false or _mutation_owner ~= nil then return false end
	local api_remote = llm_mod.api_remote
	local previous_entries = api_remote.get_entries() or {}
	local changed, found = {}, false
	for _, e in ipairs(previous_entries) do
		if e.id == entry_id then
			local copy = {}
			for k, v in pairs(e) do copy[k] = v end
			copy.token = token
			changed[#changed + 1] = copy
			found = true
		else
			changed[#changed + 1] = e
		end
	end
	if not found then
		Logger.warn(LOG, "API entry key change refused: entry '%s' is gone.", tostring(entry_id))
		return false
	end
	local my_generation = begin_mutation()
	if not my_generation then return false end
	api_remote.set_entries(changed)
	Logger.info(LOG, "API entry key change staged (entry=%s).", tostring(entry_id))
	persist_entries("persist_api_entries(set_token)", function(persisted, reason, durable)
		if not mutation_is_current(my_generation) then return end
		finish_mutation(my_generation)
		if persisted == true or durable == true then
			if persisted ~= true then
				Logger.error(LOG, "Remote API key change committed with cleanup debt: %s", tostring(reason))
			end
			WarmupCtrl.warmup("api_set_token")
			pcall_log("update_menu(set_token)", update_menu)
			return
		end
		api_remote.set_entries(previous_entries)
		notify_persistence_failure("Remote API key change")
		pcall_log("update_menu(set_token rollback)", update_menu)
	end)
	return true
end

--- Stores what the user chose for a local server (local_servers.json): its
--- address, its key or its model, in the one API entry the server has. Before
--- a model is chosen there is no entry: the address and the key wait in
--- ai/engine/local_servers/local_servers.lua. Choosing a model creates or updates the
--- entry, makes it the active one and warms it up when the API backend is
--- selected; a refused persistence restores the previous entries.
--- @param ctx table { state, keymap, update_menu, WarmupCtrl }.
--- @param server_id string A local server id.
--- @param fields table { base_url = string|nil, token = string|nil, model = string|nil }.
--- @param on_done function|nil Receives (committed) once settled.
--- @return boolean started False when another entry change is in flight.
function M.apply_local_server(ctx, server_id, fields, on_done, admission)
	local api_remote = llm_mod.api_remote
	if not api_remote.is_local_server_view(server_id) or type(fields) ~= "table" then
		error("api_panel.apply_local_server: a local server id and fields are required")
	end
	local LocalServers = require("ai.engine.local_servers.local_servers")
	local function done(committed)
		if type(on_done) == "function" then pcall_log("apply_local_server(on_done)", on_done, committed) end
	end
	local function admitted()
		if type(ctx.is_paused) ~= "function" or ctx.paused == true then return false end
		local ok, paused = pcall(ctx.is_paused)
		if not ok or type(paused) ~= "boolean" or paused ~= false then return false end
		if admission ~= nil then
			if type(admission) ~= "function" then return false end
			local allowed, value = pcall(admission)
			if not allowed or value ~= true then return false end
		end
		return true
	end
	if _mutation_owner ~= nil or not admitted() then return false end
	local original_identity = api_remote.get_identity_generation()
	local provider = api_remote.local_server_descriptor(server_id)
	local existing = api_remote.local_server_entry(server_id)
	fields = { base_url = fields.base_url, token = fields.token, model = fields.model }
	-- The default address is stored as "", so a catalogue change reaches the entry
	if (not existing or existing.provider == server_id) and fields.base_url == provider.base_url then fields.base_url = "" end
	if not existing and fields.model == nil then
		LocalServers.set_pending(server_id, fields)
		done(true)
		return true
	end

	local pending = LocalServers.pending(server_id)
	local entry = {}
	-- Existing entries retain their producer's metadata and original row position.
	for key, value in pairs(existing or {}) do entry[key] = value end
	entry.id = existing and existing.id or ("local-" .. server_id)
	entry.provider = existing and existing.provider or server_id
	entry.base_url = existing and existing.base_url or pending.base_url or ""
	entry.token = existing and existing.token or pending.token or ""
	entry.model = existing and existing.model or ""
	for _, key in ipairs({ "base_url", "token", "model" }) do
		if fields[key] ~= nil then entry[key] = fields[key] end
	end
	local configured = server_id:match("^configured:") ~= nil
	if not (configured and LocalAuth.entry_token_allowed(entry.provider, "", entry.base_url, {})
		or not configured and LocalAuth.entry_matches(entry.provider, entry.base_url, server_id, LocalServers.SERVERS)) then
		Logger.warn(LOG, "Local server entry update refused: configured endpoint affinity changed.")
		done(false)
		return false
	end
	local previous_entries = {}
	local staged = {}
	for _, e in ipairs(api_remote.get_entries() or {}) do
		previous_entries[#previous_entries + 1] = e
		staged[#staged + 1] = e == existing and entry or e
	end
	if not existing then staged[#staged + 1] = entry end

	local state = ctx.state
	local previous_active_id = api_remote.get_active_entry_id()
	local previous_model = state.llm_model
	local becomes_active = fields.model ~= nil or (existing ~= nil and existing.id == previous_active_id)
	-- New entries retire the API backend's predictions and readiness: only a
	-- selected API backend has them to retire, a model slot to follow the
	-- entry and a warmup to redo; otherwise the backend switch owns all three
	local serving = state.llm_backend == "api"
	if serving and reset_prediction_identity(ctx.keymap, "apply local server entry") ~= true then
		return false
	end
	if not admitted() or api_remote.get_identity_generation() ~= original_identity then return false end
	local my_generation = begin_mutation()
	if not my_generation then return false end
	api_remote.set_entries(staged)
	if becomes_active then api_remote.set_active_entry_id(entry.id) end
	if serving and becomes_active then state.llm_model = entry.model end
	local staged_identity = api_remote.get_identity_generation()
	-- A key the user removed leaves no Keychain item behind
	local cleared_key = existing ~= nil and (existing.token or "") ~= "" and entry.token == ""
	persist_entries("persist_api_entries(local server)", function(ok, reason, durable)
		if not mutation_is_current(my_generation) then return end
		finish_mutation(my_generation)
		if api_remote.get_identity_generation() ~= staged_identity then
			Logger.warn(LOG, "Local server entry completion discarded after its native identity changed.")
			done(false)
			return
		end
		if ok == true or durable == true then
			if ok ~= true then
				Logger.error(LOG, "Local server entry committed with cleanup debt: %s", tostring(reason))
			end
			LocalServers.clear_pending(server_id)
			Logger.info(LOG, "Local server '%s' entry stored (model %s).", server_id, entry.model)
			if serving and ctx.WarmupCtrl then ctx.WarmupCtrl.warmup("local_server") end
			pcall_log("update_menu(local server)", ctx.update_menu)
			done(true)
			return
		end
		api_remote.set_entries(previous_entries)
		api_remote.set_active_entry_id(previous_active_id)
		state.llm_model = previous_model
		notify_persistence_failure("Local server entry")
		pcall_log("update_menu(local server rollback)", ctx.update_menu)
		done(false)
	end, cleared_key and { delete_entry_ids = { entry.id } } or nil)
	return true
end

return M
