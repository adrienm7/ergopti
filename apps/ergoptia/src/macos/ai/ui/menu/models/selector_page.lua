--- ai/ui/menu/models/selector_page.lua

--- ==============================================================================
--- MODULE: Model Selector Page Owner
--- DESCRIPTION:
--- The tray's one AI model button and the page it opens. The button reads the
--- backend's emoji and the model it runs; the page (ai/ui/model_browser) is where
--- the user picks the backend and the model in one place, downloads, deletes,
--- adds and removes models, and adds and configures API providers.
---
--- FEATURES & RATIONALE:
--- 1. The menu builds no list: on 2026-10-27 the maintainer moved the backend
---    chooser, the model list, the API options and the custom-model option to
---    this page (the model submenu cost ~354 ms per rebuild). The button costs
---    one caption; the payload is built only while the page is open.
--- 2. Same code paths as the tray: the page runs the exact actions the Backend
---    and API panels build (collected, never copied), the model switcher, the
---    models manager's pulls and deletes, custom_models.lua and the settings
---    owner's MLX port transaction.
--- 3. Only what works now is selectable: a backend whose runtime is missing,
---    failed or unsupported, and an API entry without its key, are sent
---    unavailable with their reason, read from the existing runtime owners.
--- 4. Each local group carries "Install <backend>" (install_state): greyed
---    once the runtime runs or where it cannot (MLX on Intel); its click runs
---    the tray's owned-runtime install (runtime_install_offer), whose
---    progress the download window reports into the group header, and the
---    refresh that settles it unlocks the group's rows.
--- 5. MTPLX (macOS 14+, Apple silicon) lists the catalogue models that name an
---    MTP pack (urls.mtplx), so one model reads under every runtime that can
---    run it and the user picks the runtime by its row. Its install needs the
---    MLX runtime first (it reuses MLX's pinned uv); its download pulls the
---    pack; selecting a row starts Ergopti's own MTPLX server
---    (ai/engine/runtimes/mtplx.lua) and makes it the local OpenAI server the
---    API backend serves, stopping the MTPLX server it replaces.
--- ==============================================================================

local M = {}

local i18n           = require("core.i18n.engine.i18n")
local Logger         = require("core.logger.engine.logger")
local DeferredWork   = require("core.timing.engine.deferred_work")
local Timings        = require("core.timing.engine.timings")
local dialog         = require("core.ui.engine.dialog_util")
local BackendLabels  = require("ai.ui.menu.backend_labels")
local CustomModels   = require("ai.ui.menu.models.custom_models")
local ModelCatalogue = require("ai.engine.local_servers.model_catalogue")
local ModelIdentifier = require("ai.engine.local_servers.model_identifier")
local ApiModelListing = require("ai.engine.api.model_listing")
local TextUtils      = require("core.text.engine.utils_core")

local LOG = "model_selector_page"

-- The local backends the page lists on macOS, then the remote API.
local LOCAL_BACKENDS = { "ollama", "mlx", "mtplx" }

-- The MTPLX server the page started for the selected row:
-- { repo, session } or nil while none runs.
local _mtplx_active = nil
-- The MTPLX row whose server is starting: its repo, or nil.
local _mtplx_starting = nil

-- The context of the last menu build; the page acts through it.
local _ctx = nil

-- Downloads the page started, by "<backend>\0<name>", until they settle.
local _pending = {}

-- Runtime installs the page started, by backend, until they settle:
-- { percent = integer|nil }.
local _installing = {}

-- Why the last install click of a backend did not start, as a locale key the
-- group shows next to its button until the next click.
local _install_refused = {}

-- Whether a refresh is scheduled for a runtime probe still in flight.
local _recheck_armed = nil





-- =======================================
-- =======================================
-- ======= 1/ Backend Availability =======
-- =======================================
-- =======================================

--- Whether a local backend can run a model now, read from its runtime owner.
--- @param backend string "ollama" or "mlx".
--- @param probes table { is_apple_silicon, mlx_deps, ollama_deps } (injected for tests).
--- @return boolean available
--- @return string|nil reason_key Locale key of why it cannot.
function M.backend_availability(backend, probes)
	if backend == "mlx" then
		if probes.is_apple_silicon() ~= true then return false, "model_browser.reason_mlx_intel" end
		local deps = probes.mlx_deps()
		if deps.runtime_installed() ~= true or deps.has_failed() == true or deps.is_runtime_broken() == true then
			return false, "model_browser.reason_mlx_missing"
		end
		return true, nil
	end
	if backend == "ollama" then
		local deps = probes.ollama_deps()
		if deps.runtime_available() ~= true or deps.has_failed() == true then
			return false, "model_browser.reason_ollama_missing"
		end
		return true, nil
	end
	if backend == "mtplx" then
		local runtime = probes.mtplx()
		local supported, reason = runtime.support()
		if not supported then return false, reason end
		if runtime.runtime_installed() ~= true then return false, "model_browser.reason_mtplx_missing" end
		return true, nil
	end
	error("model_selector_page.backend_availability: unknown local backend " .. tostring(backend))
end

--- Where a local backend's "Install <backend>" button stands: unsupported on
--- this Mac (MLX on Intel) or while config.toml refuses writes, running while
--- its install runs, checking while the metadata of an owned Ollama is still
--- being read (Ollama reads as absent then, and an installed one must not be
--- offered), installed once its runtime can run, unsupported while paused, else
--- available, with the reason its last click did not start.
--- @param backend string "ollama" or "mlx".
--- @param available boolean What backend_availability answered.
--- @param probes table The runtime probes.
--- @param blocked string|nil The config.toml refusal reason.
--- @param paused boolean|nil Whether the driver is paused.
--- @return table install { state, reason_key?, percent?, failed_key? }
function M.install_state(backend, available, probes, blocked, paused)
	if blocked ~= nil then return { state = "unsupported", reason_key = blocked } end
	if backend == "mlx" and probes.is_apple_silicon() ~= true then
		return { state = "unsupported", reason_key = "model_browser.reason_mlx_intel" }
	end
	if backend == "mtplx" then
		local runtime = probes.mtplx()
		local supported, reason = runtime.support()
		if not supported then return { state = "unsupported", reason_key = reason } end
		if _installing.mtplx ~= nil or runtime.is_installing() == true then return { state = "running" } end
		if available then return { state = "installed" } end
		if paused == true then return { state = "unsupported", reason_key = "model_browser.install_paused" } end
		-- MTPLX reuses the uv the MLX install provides.
		local mlx_installed = probes.mlx_deps().runtime_installed()
		if mlx_installed ~= true then
			return { state = "unsupported", reason_key = "model_browser.reason_mtplx_needs_mlx" }
		end
		return { state = "available", failed_key = _install_refused.mtplx }
	end
	local held = _installing[backend]
	local deps = backend == "mlx" and probes.mlx_deps() or probes.ollama_deps()
	if held ~= nil or deps.is_task_running() == true then
		return { state = "running", percent = held and held.percent or nil }
	end
	if available then return { state = "installed" } end
	if backend == "ollama" and deps.runtime_pending() == true then return { state = "checking" } end
	if paused == true then return { state = "unsupported", reason_key = "model_browser.install_paused" } end
	return { state = "available", failed_key = _install_refused[backend] }
end

local DEFAULT_PROBES = {
	is_apple_silicon = function() return require("ai.ui.menu.panels.backend_panel").is_apple_silicon() end,
	mlx_deps = function() return require("ai.engine.local_servers.mlx_deps_checker") end,
	ollama_deps = function() return require("ai.engine.ollama.deps_checker") end,
	mtplx = function() return require("ai.engine.runtimes.mtplx") end,
	-- The owned-runtime installs the tray's own entries run: the install
	-- button press is the user's consent, and each settles with on_complete.
	install_runtime = function(backend, on_complete)
		if backend == "mtplx" then
			local NetworkEnv = require("ai.engine.api.network_env")
			local PythonInterpreter = require("ai.adapters.python_interpreter")
			local prelude = NetworkEnv.opaque_prelude("MTPLX-DEPS", { pac_probe_client = "uv" })
			if not prelude then return false end
			return require("ai.engine.runtimes.mtplx").install(function(ok) on_complete(ok) end, {
				prelude = prelude, native_pythons = table.concat(PythonInterpreter.native_candidates(), ":"),
			})
		end
		local Offer = require("ai.ui.menu.runtime_install_offer")
		if backend == "ollama" then return Offer.install_ollama(on_complete) end
		return Offer.select_mlx(on_complete)
	end,
}





-- =================================
-- =================================
-- ======= 2/ Button Caption =======
-- =================================
-- =================================

--- The tray button: "🦙 qwen3:4b", "🚀 <mlx model>", "🌐 OpenAI/gpt-4o-mini".
--- @param state table Preference state (llm_backend, llm_model).
--- @param display_model string|nil Display name of the local model.
--- @param api_entry_name string|nil The active API entry's "<provider>/<model>".
--- @return string caption
function M.caption(state, display_model, api_entry_name)
	local backend = state.llm_backend
	local text
	if backend == "api" then
		text = api_entry_name
	elseif type(state.llm_model) == "string" and state.llm_model ~= "" then
		text = display_model or state.llm_model
	end
	if type(text) ~= "string" or text == "" then text = i18n.get("menu.llm.no_model_none") end
	return BackendLabels.selector_caption(backend, text)
end





-- ==========================================
-- ==========================================
-- ======= 3/ Collected Panel Actions =======
-- ==========================================
-- ==========================================

--- Runs the Backend and API panel builders in collection mode, so the page
--- holds the very closures their rows would hold, built against live state.
--- @param ctx table The bound context.
--- @return table collected { select, local_rows, entries, api_select, add, providers, test_active, remove_active }
local function collect(ctx)
	local BackendPanel = require("ai.ui.menu.panels.backend_panel")
	local ApiPanel = require("ai.ui.menu.panels.api_panel")
	local LocalServerPanel = require("ai.ui.menu.panels.local_server_panel")
	local backend_collect, api_collect = {}, {}
	-- A pause stops typing, not configuration (EDD-1): the backend and API
	-- panels only collect choices, so they read a pause that admits them.
	-- An unreadable pause still refuses. The local server rows keep the real
	-- pause: they commit while paused and hold only their sweep.
	local function configuration_blocked()
		local ok, current = pcall(ctx.is_paused)
		return not ok or type(current) ~= "boolean"
	end
	local function panel_ctx(extra)
		local out = {
			state = ctx.state, keymap = ctx.keymap, paused = configuration_blocked(), is_paused = configuration_blocked,
			runtime_is_paused = ctx.is_paused,
			models_mgr = ctx.models_mgr, get_display_model_name = ctx.get_display_model_name,
			switch_model = ctx.switch_model, disable_model = ctx.disable_model, save_prefs = ctx.save_prefs,
			update_menu = ctx.update_menu, WarmupCtrl = ctx.WarmupCtrl,
			reset_llm_health_status = ctx.reset_llm_health_status,
		}
		for k, v in pairs(extra) do out[k] = v end
		return out
	end
	BackendPanel.build(panel_ctx({
		collect = backend_collect,
		local_server_rows = function(activate_api)
			backend_collect.local_ctx = {
				state = ctx.state, keymap = ctx.keymap, update_menu = ctx.update_menu,
				is_paused = ctx.native_is_paused, WarmupCtrl = ctx.WarmupCtrl, activate_api = activate_api,
			}
			return LocalServerPanel.rows(backend_collect.local_ctx)
		end,
	}))
	ApiPanel.build(panel_ctx({ collect = api_collect }))
	return {
		select = backend_collect.select or {}, local_ctx = backend_collect.local_ctx,
		entries = api_collect.entries or {}, api_select = api_collect.select or {}, add = api_collect.add or {},
		providers = api_collect.providers or {}, test_active = api_collect.test_active,
		remove_active = api_collect.remove_active,
	}
end





-- ===============================
-- ===============================
-- ======= 4/ Page Payload =======
-- ===============================
-- ===============================

local function pending_key(backend, name) return backend .. "\0" .. name end

--- The group tools of one local backend after its install button: its settings.
local function local_actions(ctx, backend)
	local actions = {}
	if backend == "mlx" then
		local token_caption = ctx.hf_token_set() and i18n.get("menu.llm.hf_token_set") or i18n.get("menu.llm.hf_token_unset")
		actions[#actions + 1] = { id = "hf_token", text = string.format(i18n.get("menu.llm.hf_token_label"), token_caption) }
		local ok_api, ApiMlx = pcall(require, "ai.engine.api.mlx")
		if ok_api and type(ApiMlx.get_port) == "function" then
			actions[#actions + 1] = { id = "mlx_port",
				text = string.format(i18n.get("menu.llm.server_port_label"), "MLX", tostring(ApiMlx.get_port())) }
			if ApiMlx.get_port() ~= ApiMlx.get_default_port() then
				-- The menu label's leading tree indent has no place on a button.
				actions[#actions + 1] = { id = "mlx_port_reset", text = TextUtils.trim(string.format(
					i18n.get("menu.llm.reset_label"), tostring(ApiMlx.get_default_port()))) }
			end
		end
	end
	return actions
end

--- The provider fields api_model_listing.plan reads for one entry.
local function entry_view(api_remote, e)
	local provider = type(api_remote.PROVIDERS) == "table" and api_remote.PROVIDERS[e.provider] or nil
	local extras = {}
	for id in pairs(type(provider) == "table" and type(provider.model_extras) == "table" and provider.model_extras or {}) do
		extras[#extras + 1] = id
	end
	return { model = e.model, default_model = type(provider) == "table" and provider.default_model or "", extras = extras,
		format = type(provider) == "table" and provider.format or nil }
end

--- The rows of the remote API group: one per model each entry's provider
--- lists, or its known models and a typed-id row while that listing is
--- pending, refused or unavailable (llm.api_model_listing), then the local
--- servers. An entry without its key keeps its configured model, greyed.
local function api_rows(ctx, collected)
	local rows, named, later = {}, {}, {}
	-- Two entries of one provider and host can share a model name: each
	-- entry's own model wins, then the first entry keeps a shared known model
	-- or typed-id row (find_row finds one row per name).
	local function push(row)
		if named[row.name] then return end
		named[row.name] = true
		rows[#rows + 1] = row
	end
	local api_remote = require("ai.engine").api_remote
	for _, e in ipairs(collected.entries) do
		local plan = e.key_missing and { models = { { model = e.model } } }
			or ApiModelListing.plan(entry_view(api_remote, e), api_remote.listing_state(e.id))
		local prefix, suffix = ApiModelListing.name_parts(e.name, e.model)
		for _, item in ipairs(plan.models) do
			local model = item.model
			local actions = { { id = "other_model", text = i18n.get("model_browser.api_other_model") } }
			if e.key_absent then
				-- Restored without its Keychain key: the one way back is a new key.
				actions = { { id = "set_key", text = i18n.get("menu.llm.local_servers.api_key") } }
			end
			if e.active and model == e.model then
				actions[#actions + 1] = { id = "test", text = i18n.get("menu.llm.api_test_entry") }
				actions[#actions + 1] = { id = "remove", text = i18n.get("menu.llm.api_remove_entry") }
			end
			local row = {
				name = prefix .. "/" .. model .. suffix, runtime_name = model, provider = prefix, installed = true,
				entry_id = e.id, model = model, available = not e.key_missing, actions = actions,
				key_absent = e.key_absent or nil,
				hint_key = e.key_absent and "model_browser.hint_api_key_reenter"
					or e.key_missing and "model_browser.hint_api_no_key" or nil,
			}
			if model == e.model then push(row) else later[#later + 1] = row end
		end
		if plan.typed then
			-- Not a model: the place to type one the provider serves, with
			-- the reason its list is missing. Named by the provider (and the
			-- entry's host), it cannot collide with a "<provider>/<model>" row.
			later[#later + 1] = {
				name = prefix .. suffix, provider = prefix, installed = true, entry_id = e.id,
				model = e.model, typed = true, available = false, hint_key = plan.typed.hint_key,
				actions = { { id = "other_model", text = i18n.get("model_browser.api_other_model") } },
			}
		end
	end
	for _, row in ipairs(later) do push(row) end
	-- Discovered local servers (oMLX, LM Studio…) are API providers: one row
	-- per model a server that answers lists, the server alone when it wants
	-- its key (api_remote.local_server_views, the AI menu's own source).
	for _, view in ipairs(api_remote.local_server_views()) do
		if view.status == "up" then
			for _, model in ipairs(view.models or {}) do
				rows[#rows + 1] = { name = view.display_name .. "/" .. model, runtime_name = model,
					provider = view.display_name, installed = true, local_server = view.id, model = model }
			end
		elseif view.status == "needs_key" then
			rows[#rows + 1] = { name = view.display_name, provider = view.display_name, installed = true,
				local_server = view.id, available = false, hint_key = "model_browser.hint_api_no_key",
				actions = { { id = "set_key", text = i18n.get("menu.llm.local_servers.api_key") } } }
		end
	end
	return rows
end

--- Builds the page payload: Ollama and MLX on this Mac, then the API.
--- @param ctx table The bound context.
--- @param probes table|nil Runtime probes; the live owners by default.
--- @param collected table|nil Collected panel actions (built when nil).
--- @return table payload
function M.build_payload(ctx, probes, collected)
	probes = probes or DEFAULT_PROBES
	collected = collected or collect(ctx)
	local state, models_mgr = ctx.state, ctx.models_mgr
	local backends = {}
	for _, backend in ipairs(LOCAL_BACKENDS) do
		local available, reason = M.backend_availability(backend, probes)
		local extra = {}
		for _, entry in ipairs(ctx.custom.list_for_backend(backend)) do
			local ok, installed = pcall(models_mgr.backend_model_installed, backend, entry.name)
			extra[#extra + 1] = { name = entry.name, runtime_name = entry.name, custom = true,
				installed = ok and installed == true, deletable = false }
		end
		local is_installed = function(display_name)
			return models_mgr.backend_model_installed(backend, display_name) == true
		end
		local default_model = backend == "mlx" and ctx.DEFAULT_STATE.llm_model_mlx or ctx.DEFAULT_STATE.llm_model_ollama
		if backend == "mtplx" then
			-- A pack is installed once pulled into Ergopti's own folder; MTPLX has
			-- no custom models and no default.
			extra, default_model = {}, nil
			is_installed = function(_, runtime_name) return probes.mtplx().model_installed(runtime_name) == true end
		end
		backends[#backends + 1] = {
			id = backend, kind = "local", emoji = BackendLabels.emoji(backend),
			brand = BackendLabels.name(backend),
			available = available, reason_key = reason,
			is_installed = is_installed,
			default_model = default_model,
			extra_rows = extra,
			add_model = (available and backend ~= "mtplx") or nil,
			actions = local_actions(ctx, backend),
		}
	end
	backends[#backends + 1] = {
		id = "api", kind = "remote", emoji = BackendLabels.emoji("api"),
		brand = BackendLabels.name("api"), available = true,
		extra_rows = api_rows(ctx, collected),
		providers = collected.providers,
		actions = { { id = "rescan", text = i18n.get("menu.llm.local_servers.rescan") } },
	}
	local active_model = state.llm_model
	if state.llm_backend == "api" then
		for _, row in ipairs(backends[#backends].extra_rows) do
			if row.entry_id ~= nil then
				for _, e in ipairs(collected.entries) do
					if e.active and e.id == row.entry_id and e.model == row.model then active_model = row.name end
				end
			end
		end
	end
	-- A config.toml that refuses writes greys every backend with that cause.
	local blocked = ctx.config_reason()
	if blocked ~= nil then
		for _, b in ipairs(backends) do b.available, b.reason_key = false, blocked end
	end
	local install = {}
	local paused = ctx.is_paused() ~= false
	for index, backend in ipairs(LOCAL_BACKENDS) do
		install[backend] = M.install_state(backend, backends[index].available == true and blocked == nil, probes, blocked, paused)
		if install[backend].state == "checking" then
			-- Nothing is known to be missing yet, and nothing announces the
			-- probe's end: the page asks again until it has settled.
			backends[index].reason_key = nil
			if not _recheck_armed then
				local owner = {}
				_recheck_armed = owner
				local ok, accepted = pcall(DeferredWork.after, Timings.sec("ui", "webview_ready_safety_flush_ms"), function()
					if _recheck_armed ~= owner then return end
					_recheck_armed = nil
					M.refresh()
				end, "model_selector_page.runtime_probe")
				if not ok or accepted ~= true then
					if _recheck_armed == owner then _recheck_armed = nil end
					Logger.error(LOG, "Runtime probe refresh could not be scheduled.")
				end
			end
		end
	end
	local payload = ModelCatalogue.build_selector(models_mgr.get_all_presets(), {
		active_backend = state.llm_backend,
		active_model = active_model,
		backends = backends,
		capabilities = { disable = true },
	})
	-- The page draws the group tools and provider list; it never sees closures.
	for index, backend in ipairs(payload.backends) do
		backend.actions = backends[index].actions
		backend.install = install[backend.id]
		backend.add_model = backends[index].add_model
		backend.providers = backends[index].providers
	end
	for _, row in ipairs(payload.models) do
		local held = _pending[pending_key(row.backend, row.name)]
		if held then
			row.pending = "download"
			row.progress = held.percent
		end
		if row.backend == "mtplx" then
			-- Packs live in Ergopti's folder; the page deletes none.
			row.deletable = false
			if _mtplx_starting == row.runtime_name then row.hint_key = "model_browser.hint_mtplx_starting" end
		end
	end
	-- The MTPLX server serving the API backend is that group's active row.
	if _mtplx_active and state.llm_backend == "api" then
		for _, row in ipairs(payload.models) do
			if row.backend == "mtplx" and row.runtime_name == _mtplx_active.repo then
				payload.backend, payload.active = "mtplx", row.name
			end
		end
	end
	return payload
end

--- Finds one row of the current payload by backend, name, and optional custom provenance.
local function find_row(payload, backend, name, custom)
	for _, row in ipairs(payload.models) do
		if row.name == name and (backend == nil or row.backend == backend)
			and (custom == nil or (row.custom == true) == custom) then return row end
	end
	return nil
end

local function backend_entry(payload, id)
	for _, b in ipairs(payload.backends) do if b.id == id then return b end end
	return nil
end





-- ===============================
-- ===============================
-- ======= 5/ Page Actions =======
-- ===============================
-- ===============================

--- Starts one download and keeps its row pending until it settles.
local function start_download(ctx, backend, name, custom, probes, repo)
	local key = pending_key(backend, name)
	if _pending[key] then return false end
	local owner = { backend = backend, name = name }
	local function settled()
		if _pending[key] ~= owner then return end
		_pending[key] = nil
		M.refresh()
	end
	_pending[key] = owner
	Logger.info(LOG, "Model download requested via the selector page: %s/%s.", backend, name)
	local ok, accepted
	if backend == "mtplx" then
		local NetworkEnv = require("ai.engine.api.network_env")
		local prelude = NetworkEnv.opaque_prelude("MTPLX-PULL")
		ok, accepted = Logger.callback(LOG, "MTPLX pack download", (probes or DEFAULT_PROBES).mtplx().pull, repo,
			function(percent)
				owner.percent = percent
				local browser = package.loaded["ai.ui.model_browser"]
				if type(browser) == "table" and type(browser.inject_progress) == "function" then
					browser.inject_progress({ backend = backend, name = name, percent = percent })
				end
			end, function() settled() end, { prelude = prelude })
	elseif backend == "mlx" then
		if custom then
			ok, accepted = Logger.callback(LOG, "MLX repository download", ctx.models_mgr.pull_mlx_repo, name, settled, settled)
		else
			ok, accepted = Logger.callback(LOG, "MLX model download", ctx.models_mgr.pull_mlx_model, name, settled, settled)
		end
	else
		local tag = custom and name or ctx.models_mgr.backend_actual_model_name("ollama", name)
		ok, accepted = Logger.callback(LOG, "Ollama model download", ctx.models_mgr.pull_ollama_model, tag, settled, settled)
	end
	if not ok or accepted ~= true then
		if _pending[key] == owner then _pending[key] = nil end
		Logger.error(LOG, "Model download of %s/%s was refused.", backend, name)
		return false
	end
	return true
end

-- The download window kind of each local backend's model downloads.
local DOWNLOAD_KINDS = { ollama_model = "ollama", mlx_model = "mlx" }
local INSTALL_KINDS = { ollama_install = "ollama", mlx_install = "mlx" }

--- Shows a download window percentage on the page's row of that download:
--- the window holds one download at a time, so the one pending row of its
--- backend is the one it reports.
--- @param kind string Download window kind.
--- @param percent integer Whole percentage.
function M.on_download_percent(kind, percent)
	local installing = INSTALL_KINDS[kind]
	if installing and type(percent) == "number" then
		local held = _installing[installing]
		if not held then return false end
		held.percent = percent
		local browser = package.loaded["ai.ui.model_browser"]
		if type(browser) ~= "table" or type(browser.inject_install_progress) ~= "function" then return false end
		return browser.inject_install_progress({ backend = installing, percent = percent }) == true
	end
	local backend = DOWNLOAD_KINDS[kind]
	if not backend or type(percent) ~= "number" then return false end
	local held, count = nil, 0
	for _, entry in pairs(_pending) do
		if entry.backend == backend then held, count = entry, count + 1 end
	end
	if count ~= 1 then return false end
	held.percent = percent
	local browser = package.loaded["ai.ui.model_browser"]
	if type(browser) ~= "table" or type(browser.inject_progress) ~= "function" then return false end
	return browser.inject_progress({ backend = backend, name = held.name, percent = percent }) == true
end

--- Makes a local model active, switching the backend first when needed. The
--- backend's own selection resolves its model slot through the switcher.
local function select_local(ctx, collected, row)
	local state = ctx.state
	local name = row.custom and row.runtime_name or row.name
	if row.backend == state.llm_backend then
		Logger.info(LOG, "Model selected via the selector page: %s/%s.", row.backend, name)
		return ctx.switch_model(name) ~= false
	end
	local select = collected.select[row.backend]
	if type(select) ~= "function" then
		Logger.warn(LOG, "Backend %s cannot be selected now.", row.backend)
		return false
	end
	local slot = "llm_model_" .. row.backend
	local previous = state[slot]
	state[slot] = name
	Logger.info(LOG, "Backend and model selected via the selector page: %s/%s.", row.backend, name)
	local ok, accepted = Logger.callback(LOG, "Backend selection", select)
	if not ok or accepted == false then
		if state[slot] == name then state[slot] = previous end
		return false
	end
	return true
end

--- Makes an API row active: its local server, or its entry with that model.
local function select_api(ctx, collected, row)
	local function run()
		if row.local_server then
			return require("ai.ui.menu.panels.local_server_panel").select_model(
				collected.local_ctx, row.local_server, row.model) == true
		end
		for _, e in ipairs(collected.entries) do
			if e.id == row.entry_id then
				if e.model == row.model then
					local select = collected.api_select[e.id]
					return type(select) == "function" and select() == true
				end
				return require("ai.ui.menu.panels.api_panel").set_entry_model(ctx, e.id, row.model) == true
			end
		end
		return false
	end
	-- A local server's selection switches the backend itself.
	if ctx.state.llm_backend == "api" or row.local_server then return run() end
	local activate = collected.select.api
	if type(activate) ~= "function" then return false end
	Logger.info(LOG, "API backend selected via the selector page for %s.", row.name)
	local ok, accepted = Logger.callback(LOG, "API backend selection", activate, run)
	return ok and accepted ~= false
end

--- Stops the MTPLX server the page started, when one runs.
--- @param probes table Runtime probes.
--- @param reason string Log reason.
local function retire_mtplx(probes, reason)
	local active = _mtplx_active
	if not active then return end
	_mtplx_active = nil
	Logger.info(LOG, "Stopping the MTPLX server of %s: %s.", active.repo, reason)
	probes.mtplx().stop(active.session)
end

--- Starts Ergopti's MTPLX server for a pulled pack, then makes it the local
--- OpenAI server the API backend serves. The server it replaces stops once
--- the new one answers, so a failed start keeps the previous model running.
--- @param ctx table The bound context.
--- @param collected table Collected panel actions.
--- @param row table The MTPLX row.
--- @param probes table Runtime probes.
--- @return boolean started
local function select_mtplx(ctx, collected, row, probes)
	local repo = row.runtime_name
	if _mtplx_starting ~= nil then
		Logger.warn(LOG, "MTPLX selection of %s refused: %s is still starting.", repo, _mtplx_starting)
		return false
	end
	if _mtplx_active and _mtplx_active.repo == repo and _mtplx_active.session.model_id then
		return require("ai.ui.menu.panels.local_server_panel").select_model(
			collected.local_ctx, "mtplx", _mtplx_active.session.model_id) == true
	end
	_mtplx_starting = repo
	Logger.start(LOG, "Model selected via the selector page: mtplx/%s.", repo)
	local NetworkEnv = require("ai.engine.api.network_env")
	local started = probes.mtplx().start(repo, function(ok, reason, session)
		_mtplx_starting = nil
		if not ok then
			Logger.error(LOG, "The MTPLX server of %s did not answer: %s.", repo, tostring(reason))
			M.refresh()
			return
		end
		retire_mtplx(probes, "replaced by " .. repo)
		_mtplx_active = { repo = repo, session = session }
		local Panel = require("ai.ui.menu.panels.local_server_panel")
		-- The sweep finds the new server by its command line and port.
		Panel.rescan(collected.local_ctx, function()
			Panel.select_model(collected.local_ctx, "mtplx", session.model_id, function(selected)
				if selected then
					Logger.success(LOG, "MTPLX serves %s as the API backend.", repo)
				else
					Logger.error(LOG, "MTPLX answers for %s but the API backend did not take it.", repo)
				end
				M.refresh()
			end)
		end)
	end, { prelude = NetworkEnv.prelude("MTPLX-SERVE") })
	if started ~= true then _mtplx_starting = nil end
	M.refresh()
	return started == true
end

--- Asks for a model id the provider serves but does not list.
local function prompt_api_model(ctx, row)
	local ok_label = i18n.get("button.ok")
	local ok, a, b = pcall(dialog.text_prompt, row.provider, i18n.get("menu.llm.api_prompt_model"),
		row.model or "", ok_label, i18n.get("button.cancel"))
	if not ok then return false end
	local button, text = a, b
	if a ~= ok_label and a ~= i18n.get("button.cancel") then button, text = b, a end
	if button ~= ok_label then return false end
	return require("ai.ui.menu.panels.api_panel").set_entry_model(ctx, row.entry_id, text) == true
end

--- Asks for the key of an entry restored without its Keychain item.
--- @param ctx table Menu context.
--- @param row table The entry's page row.
--- @return boolean staged
local function prompt_api_key(ctx, row)
	local ok_label = i18n.get("button.ok")
	local ok, a, b = pcall(dialog.text_prompt, row.provider, i18n.get("menu.llm.api_prompt_token"),
		"", ok_label, i18n.get("button.cancel"), true)
	if not ok then return false end
	local button, text = a, b
	if a ~= ok_label and a ~= i18n.get("button.cancel") then button, text = b, a end
	if button ~= ok_label or type(text) ~= "string" or text == "" then return false end
	return require("ai.ui.menu.panels.api_panel").set_entry_token(ctx, row.entry_id, text) == true
end

--- Runs a local backend's owned-runtime install for its "Install" button;
--- the page shows it running, then the outcome on the refresh that settles it.
local function install_runtime(ctx, backend, probes)
	if backend ~= "ollama" and backend ~= "mlx" and backend ~= "mtplx" then return false end
	local available = M.backend_availability(backend, probes)
	if M.install_state(backend, available, probes, ctx.config_reason(), ctx.is_paused() ~= false).state ~= "available" then
		Logger.warn(LOG, "Refused installing the %s runtime from the page: it is not offered now.", backend)
		return false
	end
	local held = {}
	_installing[backend] = held
	_install_refused[backend] = nil
	Logger.start(LOG, "Installing the %s runtime from the model selector page…", backend)
	local function settle(ok)
		if _installing[backend] ~= held then return end
		_installing[backend] = nil
		if ok == true then
			Logger.success(LOG, "The %s runtime installed from the model selector page.", backend)
		else
			Logger.error(LOG, "The %s runtime install from the model selector page failed.", backend)
		end
		M.refresh()
	end
	local called, result = Logger.callback(LOG, "Runtime install", probes.install_runtime, backend, settle)
	local accepted = called and result == true
	if not accepted and _installing[backend] == held then
		_installing[backend] = nil
		_install_refused[backend] = "model_browser.install_not_started"
		Logger.error(LOG, "The %s runtime install from the model selector page was not started.", backend)
		M.refresh()
	end
	return accepted
end

--- Runs one group tool through the owner that answered it in the tray.
local function group_action(ctx, collected, backend, id, probes)
	if id == "install" then return install_runtime(ctx, backend, probes or DEFAULT_PROBES) end
	if id == "hf_token" then
		local save_prefs = ctx.save_prefs
		return ctx.models_mgr.prompt_hf_login(function()
			if save_prefs() ~= true then return false end
			ctx.update_menu()
			M.refresh()
		end) ~= false
	end
	if id == "mlx_port" then return ctx.settings_mgr.set_mlx_port(ctx.restart_mlx_for_current_port) ~= false end
	if id == "mlx_port_reset" then return ctx.settings_mgr.reset_mlx_port(ctx.restart_mlx_for_current_port) ~= false end
	if id == "rescan" then
		return require("ai.ui.menu.panels.local_server_panel").rescan(collected.local_ctx, function() M.refresh() end) == true
	end
	Logger.warn(LOG, "Unknown model selector group action '%s'.", tostring(id))
	return false
end

--- Runs one page action through the tray's own code path.
--- @param ctx table The bound context.
--- @param body table The page message (action, backend, name, id, provider).
--- @param probes table|nil Runtime probes (tests).
--- @param collected table|nil Collected panel actions (tests).
--- @return boolean accepted True when the action was dispatched.
function M.handle_action(ctx, body, probes, collected)
	local action = body.action
	-- A pause stops typing, not configuration (EDD-1): choices, downloads and
	-- installs run while paused. What starts or contacts a runtime (a key
	-- test, an MLX port change that restarts MLX) waits; a server rescan
	-- waits in the local server panel, which tells it with the paused notice.
	local paused = ctx.is_paused()
	if type(paused) ~= "boolean" then
		Logger.warn(LOG, "Model selector action '%s' refused: the pause state is unreadable.", tostring(action))
		return false
	end
	local runtime_action = (action == "row_action" and body.id == "test")
		or (action == "group_action" and (body.id == "mlx_port" or body.id == "mlx_port_reset"))
	if paused and runtime_action then
		Logger.warn(LOG, "Model selector action '%s' waits for resume.", tostring(action))
		return false
	end
	local blocked = ctx.config_reason()
	if blocked ~= nil then
		Logger.warn(LOG, "Model selector action '%s' refused: config.toml refuses writes (%s).", tostring(action), blocked)
		return false
	end
	if action == "disable_model" then
		-- The API backend's "no model" clears its active entry; a local one runs the switcher's.
		if ctx.state.llm_backend == "api" then
			return require("ai.ui.menu.panels.api_panel").clear_active_entry(ctx) == true
		end
		return ctx.disable_model() == true
	end
	collected = collected or collect(ctx)
	if action == "add_provider" then
		local add = collected.add[body.provider]
		if type(add) ~= "function" then
			Logger.warn(LOG, "API provider '%s' cannot be added now.", tostring(body.provider))
			return false
		end
		if ctx.state.llm_backend == "api" then return add() ~= false end
		local activate = collected.select.api
		if type(activate) ~= "function" then return false end
		local ok, accepted = Logger.callback(LOG, "API backend selection", activate, add)
		return ok and accepted ~= false
	end
	local payload = M.build_payload(ctx, probes, collected)
	local b = backend_entry(payload, body.backend)
	if action == "group_action" then
		if not b then return false end
		return group_action(ctx, collected, b.id, body.id, probes)
	end
	if action == "add_model" then
		if not b or b.kind ~= "local" or not b.available then return false end
		if not ModelIdentifier.valid(b.id, body.name) then
			Logger.warn(LOG, "Refused adding '%s': not a valid %s identifier.", tostring(body.name), b.id)
			return false
		end
		if ctx.custom.add(b.id, body.name) ~= true then return false end
		if ctx.models_mgr.backend_model_installed(b.id, body.name) then return true end
		return start_download(ctx, b.id, body.name, true)
	end
	-- The remove button exists only on custom rows. A catalogue row may have
	-- the same visible name but must not shadow that custom deletion target.
	local custom = action == "remove_custom_model" and true or nil
	local row = type(body.name) == "string" and find_row(payload, body.backend, body.name, custom) or nil
	if not row then
		Logger.warn(LOG, "Refused model selector action '%s' for an unknown row '%s'.", tostring(action), tostring(body.name))
		return false
	end
	local row_backend = backend_entry(payload, row.backend)
	local ready = row_backend ~= nil and row_backend.available == true and row.available ~= false and row.pending == nil
	if action == "select_model" then
		if not ready or row.installed ~= true then
			Logger.warn(LOG, "Refused selecting '%s': it cannot run now or it is not installed.", row.name)
			return false
		end
		probes = probes or DEFAULT_PROBES
		if row.backend == "mtplx" then return select_mtplx(ctx, collected, row, probes) end
		-- Any other model retires the MTPLX server the page started.
		retire_mtplx(probes, "another model was selected")
		if row_backend.kind == "remote" then return select_api(ctx, collected, row) end
		return select_local(ctx, collected, row)
	end
	if action == "download_model" then
		if not ready or row.installed == true or row_backend.kind ~= "local" then return false end
		return start_download(ctx, row.backend, row.custom and row.runtime_name or row.name, row.custom == true,
			probes, row.runtime_name)
	end
	if action == "delete_model" then
		-- The page hides the button of such a row; a stale message must not pass
		if row.deletable == false then return false end
		if not ready or row.installed ~= true or row.custom or row_backend.kind ~= "local" then return false end
		local ok, choice = pcall(dialog.block_alert,
			i18n.get("menu.llm.delete_model_title"),
			string.format(i18n.get("menu.llm.delete_model_body"), row.name),
			i18n.get("button.delete"), i18n.get("button.cancel"), "warning")
		if not ok or choice ~= i18n.get("button.delete") then return false end
		local deleted
		if row.backend == "mlx" then
			deleted = ctx.models_mgr.delete_mlx_model(row.name)
		else
			deleted = ctx.models_mgr.delete_ollama_model(ctx.models_mgr.backend_actual_model_name("ollama", row.name))
		end
		M.refresh()
		return deleted == true
	end
	if action == "remove_custom_model" then
		if not row.custom then return false end
		return ctx.custom.remove(row.backend, row.runtime_name) == true
	end
	if action == "row_action" then
		if row_backend == nil or row_backend.available ~= true then return false end
		if body.id == "set_key" and row.local_server then
			return require("ai.ui.menu.panels.local_server_panel").prompt_key(collected.local_ctx, row.local_server) == true
		end
		if body.id == "set_key" and row.entry_id and row.key_absent then
			return prompt_api_key(ctx, row)
		end
		if not row.entry_id or (row.available == false and not row.typed) then return false end
		if body.id == "other_model" then return prompt_api_model(ctx, row) end
		if row.typed then return false end
		if body.id == "test" and type(collected.test_active) == "function" then return collected.test_active() ~= false end
		if body.id == "remove" and type(collected.remove_active) == "function" then return collected.remove_active() ~= false end
		return false
	end
	Logger.warn(LOG, "Unknown model selector action '%s'.", tostring(action))
	return false
end





-- =============================
-- =============================
-- ======= 6/ Public API =======
-- =============================
-- =============================

local REQUIRED = {
	"switch_model", "disable_model", "save_prefs", "update_menu", "is_paused",
	"get_display_model_name", "hf_token_set", "restart_mlx_for_current_port", "config_reason",
}

--- Records the context of the current menu build; refreshes an open page.
--- @param ctx table { state, keymap, models_mgr, settings_mgr, WarmupCtrl, DEFAULT_STATE,
---   switch_model, disable_model, save_prefs, update_menu, is_paused, get_display_model_name,
---   reset_llm_health_status, hf_token_set, restart_mlx_for_current_port }.
function M.bind(ctx)
	for _, name in ipairs(REQUIRED) do
		if type(ctx[name]) ~= "function" then error("model_selector_page.bind requires ctx." .. name) end
	end
	for _, name in ipairs({ "state", "models_mgr", "settings_mgr", "DEFAULT_STATE" }) do
		if type(ctx[name]) ~= "table" then error("model_selector_page.bind requires ctx." .. name) end
	end
	ctx.custom = ctx.custom or CustomModels.new({
		state = ctx.state, disable_model = ctx.disable_model,
		save_prefs = ctx.save_prefs, update_menu = ctx.update_menu,
		on_changed = function() M.refresh() end,
	})
	_ctx = ctx
	require("updater.ui.download_window").set_percent_listener(M.on_download_percent)
	-- The MLX repair offer proposes Ollama on a Mac that cannot run MLX: the
	-- Ollama selection the page runs, collected when the offer is accepted.
	require("ai.ui.menu.models.mlx_repair_offer").set_alternative(function()
		local select = collect(ctx).select.ollama
		return type(select) == "function" and select() or false
	end)
end

--- Makes a local server's model the backend from outside the page (the
--- unreachable-backend error offers it), through the same selection.
--- @param id string Server id.
--- @param model string Model id.
--- @param on_selected function|nil Receives whether the API backend serves it.
--- @return boolean started
function M.use_local_server(id, model, on_selected)
	if not _ctx then
		Logger.error(LOG, "Local server '%s' cannot be selected: the AI menu was never built.", tostring(id))
		return false
	end
	local collected = collect(_ctx)
	return require("ai.ui.menu.panels.local_server_panel").select_model(
		collected.local_ctx, id, model, on_selected) == true
end

--- Whether an AI menu build has bound the page to this session.
--- @return boolean bound
function M.is_bound() return _ctx ~= nil end

--- The Backend and API panel actions the page runs, collected against the
--- bound context's live state (nil before the menu bound one).
--- @return table|nil collected
function M.collected()
	if not _ctx then return nil end
	return collect(_ctx)
end

--- Runs one group tool (install, hf_token, mlx_port, mlx_port_reset, rescan)
--- with the page's pause and configuration checks.
--- @param backend string Backend whose group offers the tool.
--- @param id string Tool id.
--- @return boolean accepted
function M.group_action(backend, id)
	if not _ctx or _ctx.config_reason() ~= nil then return false end
	local paused = _ctx.is_paused()
	if type(paused) ~= "boolean" then return false end
	-- A paused rescan reaches the local server panel, which says it waits.
	if paused and (id == "mlx_port" or id == "mlx_port_reset") then return false end
	return group_action(_ctx, collect(_ctx), backend, id, DEFAULT_PROBES)
end

--- Re-sends the payload to an open page, after a runtime or model change.
--- @return boolean refreshed
function M.refresh()
	local browser = package.loaded["ai.ui.model_browser"]
	if not _ctx or type(browser) ~= "table" or type(browser.refresh) ~= "function" then return false end
	return browser.refresh() == true
end

--- Asks the active API entry's provider for its models, then refreshes.
local function list_api_models()
	local llm = require("ai.engine")
	local api_remote = llm.api_remote
	if type(api_remote) ~= "table" or type(api_remote.list_active_models) ~= "function" then return end
	if type(api_remote.get_active_entry) ~= "function" or api_remote.get_active_entry() == nil then return end
	api_remote.list_active_models(function() M.refresh() end)
end

--- Opens the page on the next runloop tick, once the menu has closed.
--- @return boolean scheduled
function M.open()
	local ctx = _ctx
	if not ctx then
		Logger.error(LOG, "Model selector page opened before the menu bound its context.")
		return false
	end
	Logger.info(LOG, "Model selector page requested (backend=%s).", tostring(ctx.state.llm_backend))
	-- A window shown from inside the still-open menu callback can silently fail
	-- to appear, so the page opens on the next tick.
	local scheduled = DeferredWork.after(0, function()
		if _ctx ~= ctx then return false end
		local ModelBrowser = require("ai.ui.model_browser")
		local opened = ModelBrowser.open({
			build_payload = function() return M.build_payload(ctx) end,
			on_action = function(body) return M.handle_action(ctx, body) end,
		})
		if opened ~= true then
			Logger.error(LOG, "Model selector page could not open.")
			return false
		end
		list_api_models()
		return true
	end, "model_selector_page.open")
	if scheduled ~= true then
		Logger.error(LOG, "Model selector page could not be scheduled.")
		return false
	end
	return true
end

return M
