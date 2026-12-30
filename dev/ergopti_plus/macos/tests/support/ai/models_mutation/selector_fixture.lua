--- tests/support/ai/models_mutation/selector_fixture.lua

--- ==============================================================================
--- MODULE: Model Selector Page Behaviour Fixture
--- DESCRIPTION:
--- Loads the real selector page owner (and the real shared catalogue projection)
--- against recording doubles of every module it reaches: panels, runtime owners,
--- dialogs, the deferred scheduler, the page window and the download window.
---
--- FEATURES & RATIONALE:
--- 1. Every double appends to one call log, so a suite asserts order and
---    arguments together.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"ai.ui.menu.models.selector_page", "core.i18n.engine.i18n", "core.logger.engine.logger",
	"core.timing.engine.deferred_work", "core.timing.engine.timings", "core.ui.engine.dialog_util",
	"ai.ui.menu.backend_labels", "ai.ui.menu.models.custom_models", "ai.engine.api.model_listing",
	"ai.ui.menu.panels.backend_panel", "ai.ui.menu.panels.api_panel", "ai.ui.menu.panels.local_server_panel",
	"ai.ui.menu.runtime_install_offer", "ai.engine.api.network_env", "ai.adapters.python_interpreter",
	"ai.engine.runtimes.mtplx", "ai.engine.local_servers.mlx_deps_checker", "ai.engine.ollama.deps_checker",
	"ai.engine.api.mlx", "ai.engine", "ai.ui.model_browser", "updater.ui.download_window",
	"ai.ui.menu.models.mlx_repair_offer",
}

local ARITY = {
	["menu.llm.server_port_label"] = "PORT %s %s",
	["menu.llm.hf_token_label"] = "HF %s",
	["menu.llm.reset_label"] = "  RESET %s  ",
	["menu.llm.delete_model_body"] = "DELETE? %s",
}

--- A catalogue with one model under every local runtime, one without MTPLX and
--- one Ollama only.
M.MTP_REPO = "org/A-MTPLX"
local CATALOGUE = { { label = "Prov", families = { { label = "Fam", models = {
	{ name = "A", urls = { ollama = "https://ollama.com/library/a:4b", mlx = "https://huggingface.co/mlx/A",
		mtplx = "https://huggingface.co/org/A-MTPLX" } },
	{ name = "B", urls = { ollama = "https://ollama.com/library/b:8b", mlx = "https://huggingface.co/mlx/B" } },
} } } } }

local function runtime_double(f, name)
	local d = f.deps_state[name]
	return {
		runtime_installed = function() return d.installed end,
		runtime_available = function() return d.available end,
		has_failed = function() return d.failed end,
		is_runtime_broken = function() return d.broken end,
		is_task_running = function() return d.running end,
		runtime_pending = function() return d.pending end,
	}
end

--- The runtime probes, answering from the fixture's state.
local function new_probes(f)
	return {
		is_apple_silicon = function() return f.apple end,
		mlx_deps = function() return runtime_double(f, "mlx") end,
		ollama_deps = function() return runtime_double(f, "ollama") end,
		mtplx = function() return f.mtplx_module end,
		install_runtime = function(backend, on_complete)
			f.log("install_runtime", backend)
			f.installs[#f.installs + 1] = { backend = backend, done = on_complete }
			if f.install_hook then return f.install_hook(backend, on_complete) end
			return f.install_answer
		end,
	}
end

--- Installs the translations, the logger, the scheduler and the dialogs.
local function install_ui(f)
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return ARITY[key] or key end }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done" }) do
		logger[level] = function(log, fmt, ...)
			f.logs[#f.logs + 1] = { level, log, string.format(fmt, ...) }
		end
	end
	logger.callback = function(log, label, fn, ...)
		assert(log == "model_selector_page", "callback logged under " .. tostring(log))
		f.log("callback", label)
		return xpcall(fn, debug.traceback, ...)
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		f.deferred[#f.deferred + 1] = { delay = delay, fn = fn, label = label }
		if f.defer_hook then return f.defer_hook(fn) end
		return f.defer_answer
	end }
	package.loaded["core.timing.engine.timings"] = { sec = function(group, key)
		return group .. "/" .. key
	end }
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			f.log("alert", ...)
			if f.alert_hook then return f.alert_hook(...) end
			return f.alert_answer
		end,
		text_prompt = function(...)
			f.log("prompt", ...)
			if f.prompt_hook then return f.prompt_hook(...) end
			return table.unpack(f.prompt_answer or {})
		end,
	}
end

--- Installs the labels, the custom-model owner and the API listing plan.
local function install_models(f)
	package.loaded["ai.ui.menu.backend_labels"] = {
		emoji = function(id) return "E:" .. id end,
		name = function(id) return "N:" .. id end,
		selector_caption = function(id, text) return tostring(id) .. "|" .. tostring(text) end,
	}
	package.loaded["ai.ui.menu.models.custom_models"] = { new = function(spec)
		f.custom_spec = spec
		return f.custom
	end }
	f.custom_rows = {}
	f.custom = {
		list_for_backend = function(backend) return f.custom_rows[backend] or {} end,
		add = function(backend, name) f.log("custom.add", backend, name); return f.add_answer end,
		remove = function(backend, name) f.log("custom.remove", backend, name); return f.remove_answer end,
	}
	package.loaded["ai.engine.api.model_listing"] = {
		name_parts = function(name, model)
			local prefix, suffix = name:match("^([^/]+)/[^ ]*(.*)$")
			f.log("name_parts", name, model)
			return prefix or name, suffix or ""
		end,
		plan = function(view, listing)
			f.log("plan", view, listing)
			return f.plans[view.model] or { models = { { model = view.model } } }
		end,
	}
	f.plans = {}
	f.build_hooks = {}
end

--- Installs the three panels and the runtime install offer.
local function install_panels(f)
	package.loaded["ai.ui.menu.panels.backend_panel"] = {
		is_apple_silicon = function() f.log("backend_panel.is_apple_silicon"); return f.apple_panel end,
		build = function(panel)
			f.backend_ctx = panel
			if f.backend_build then f.backend_build(panel) end
		end,
	}
	package.loaded["ai.ui.menu.panels.api_panel"] = {
		build = function(panel)
			f.api_ctx = panel
			if f.api_build then f.api_build(panel) end
		end,
		set_entry_model = function(ctx, id, model)
			f.log("set_entry_model", ctx, id, model); return f.set_model_answer
		end,
		set_entry_token = function(ctx, id, token)
			f.log("set_entry_token", ctx, id, token); return f.set_token_answer
		end,
		clear_active_entry = function(ctx) f.log("clear_active_entry", ctx); return f.clear_answer end,
	}
	package.loaded["ai.ui.menu.panels.local_server_panel"] = {
		rows = function(local_ctx) f.log("rows", local_ctx); return "ROWS" end,
		select_model = function(local_ctx, id, model, on_selected)
			f.log("select_model", local_ctx, id, model)
			f.on_selected = on_selected
			return f.select_answer
		end,
		rescan = function(local_ctx, done)
			f.log("rescan", local_ctx)
			f.rescan_done = done
			return f.rescan_answer
		end,
		prompt_key = function(local_ctx, id) f.log("prompt_key", local_ctx, id); return f.key_answer end,
	}
	package.loaded["ai.ui.menu.runtime_install_offer"] = {
		install_ollama = function(done) f.log("install_ollama"); f.offer_done = done; return f.install_answer end,
		select_mlx = function(done) f.log("select_mlx"); f.offer_done = done; return f.install_answer end,
	}
end

--- Installs the network preludes and the runtime owners.
local function install_runtimes(f)
	f.prelude = "PRELUDE"
	package.loaded["ai.engine.api.network_env"] = {
		opaque_prelude = function(...) f.log("opaque_prelude", ...); return f.prelude end,
		prelude = function(...) f.log("prelude", ...); return "SERVE-PRELUDE" end,
	}
	package.loaded["ai.adapters.python_interpreter"] = {
		native_candidates = function() return { "/py/a", "/py/b" } end,
	}
	f.mtplx_module = {
		support = function() return f.mtp.supported, f.mtp.reason end,
		runtime_installed = function() return f.mtp.installed end,
		is_installing = function() return f.mtp.installing end,
		model_installed = function(repo) f.log("model_installed", repo); return f.mtp.packs[repo] end,
		install = function(done, options)
			f.log("mtplx.install", options); f.mtp.install_done = done; return f.install_answer
		end,
		pull = function(repo, progress, done, options)
			f.mtp.pulls[#f.mtp.pulls + 1] = { repo = repo, progress = progress, done = done, options = options }
			f.log("pull", repo)
			return f.mtp.pull_answer
		end,
		start = function(repo, on_ready, options)
			f.mtp.starts[#f.mtp.starts + 1] = { repo = repo, on_ready = on_ready, options = options }
			f.log("start", repo)
			return f.mtp.start_answer
		end,
		stop = function(session) f.mtp.stops[#f.mtp.stops + 1] = session; f.log("stop", session) end,
	}
	package.loaded["ai.engine.runtimes.mtplx"] = f.mtplx_module
	package.loaded["ai.engine.local_servers.mlx_deps_checker"] = runtime_double(f, "mlx")
	package.loaded["ai.engine.ollama.deps_checker"] = runtime_double(f, "ollama")
end

--- Installs the MLX server, the API owner, the page window and the listeners.
local function install_services(f)
	f.api_mlx = { get_port = function() return f.port end, get_default_port = function() return f.default_port end }
	package.loaded["ai.engine.api.mlx"] = f.api_mlx
	f.api_remote = {
		PROVIDERS = {},
		listing_state = function(id) return (f.listing or {})[id] end,
		local_server_views = function() return f.views end,
	}
	package.loaded["ai.engine"] = { api_remote = f.api_remote }
	f.browser = {
		open = function(spec) f.log("open"); f.open_spec = spec; return f.open_answer end,
		refresh = function() f.log("refresh"); return f.refresh_answer end,
		inject_progress = function(update) f.log("progress", update); return true end,
		inject_install_progress = function(update) f.log("install_progress", update); return true end,
	}
	package.loaded["ai.ui.model_browser"] = f.browser
	package.loaded["updater.ui.download_window"] = {
		set_percent_listener = function(fn) f.listener = fn end,
	}
	package.loaded["ai.ui.menu.models.mlx_repair_offer"] = {
		set_alternative = function(fn) f.alternative = fn end,
	}
end

--- Builds the models manager double.
local function new_models_mgr(f)
	f.models_mgr = {
		get_all_presets = function() return f.catalogue or CATALOGUE end,
		backend_model_installed = function(backend, name)
			local value = (f.installed[backend] or {})[name]
			if value == "raise" then error("cache unreadable") end
			return value
		end,
		backend_actual_model_name = function(backend, name) return backend .. ":" .. name end,
	}
	for _, name in ipairs({ "pull_ollama_model", "pull_mlx_repo", "pull_mlx_model" }) do
		f.models_mgr[name] = function(model, done, cancelled)
			f.log(name, model)
			f.pull = { done = done, cancelled = cancelled }
			if f.pull_hook then return f.pull_hook(done) end
			return true
		end
	end
	for _, name in ipairs({ "delete_mlx_model", "delete_ollama_model" }) do
		f.models_mgr[name] = function(model) f.log(name, model); return f.delete_answer end
	end
	f.models_mgr.prompt_hf_login = function(done) f.log("hf_login"); f.hf_done = done; return f.hf_answer end
end

--- Builds the menu context the page binds.
local function new_context(f)
	f.ctx = {
		state = f.state, keymap = { "keymap" }, models_mgr = f.models_mgr, WarmupCtrl = { "warmup" },
		settings_mgr = {
			set_mlx_port = function(restart) f.log("set_mlx_port", restart); return f.port_answer end,
			reset_mlx_port = function(restart) f.log("reset_mlx_port", restart); return f.port_answer end,
		},
		DEFAULT_STATE = { llm_model_ollama = "A", llm_model_mlx = "B" },
		switch_model = function(name) f.log("switch_model", name); return f.switch_answer end,
		disable_model = function() f.log("disable_model"); return f.disable_answer end,
		save_prefs = function() f.log("save_prefs"); return f.save_answer end,
		update_menu = function() f.log("update_menu") end,
		is_paused = function() return f.paused end,
		get_display_model_name = function(name) return name end,
		hf_token_set = function() return f.hf end,
		restart_mlx_for_current_port = function() end,
		config_reason = function() return f.read_only end,
		native_is_paused = function() return false end,
		reset_llm_health_status = function() end,
	}
end

--- A fixture's initial state.
local function new_state()
	local f = {
		calls = {}, logs = {}, apple = true, installs = {}, install_answer = true,
		deps_state = {
			mlx = { installed = true, failed = false, broken = false, running = false },
			ollama = { available = true, failed = false, running = false, pending = false },
		},
		mtp = { supported = true, installed = true, installing = false, packs = {}, start_answer = true,
			pull_answer = true, starts = {}, pulls = {}, stops = {} },
		paused = false, apple_panel = true, views = {}, entries = {}, installed = {}, deferred = {},
		defer_answer = true, open_answer = true, refresh_answer = true, port = 3460, default_port = 3460,
		hf = false,
	}
	function f.log(...) f.calls[#f.calls + 1] = { ... } end
	return f
end

--- Runs one case with a fresh page owner.
--- @param opts table|nil { bind = false, ctx = function(f, ctx) }.
--- @param body function Receives the fixture.
function M.with(opts, body)
	opts = opts or {}
	helpers.with_fresh_modules(MODULES, function()
		local f = new_state()
		install_ui(f)
		install_models(f)
		install_panels(f)
		install_runtimes(f)
		install_services(f)
		f.Page = require("ai.ui.menu.models.selector_page")
		f.state = { llm_backend = "ollama", llm_model = "A" }
		new_models_mgr(f)
		new_context(f)
		f.probes = new_probes(f)
		f.collected = { select = {}, entries = f.entries, api_select = {}, add = {}, providers = { "providers" },
			local_ctx = { "local_ctx" } }
		if opts.ctx then opts.ctx(f, f.ctx) end
		if opts.bind ~= false then f.Page.bind(f.ctx) end
		body(f)
	end)
end

--- The log calls of one name, each as its argument list.
function M.calls(f, name)
	local out = {}
	for _, call in ipairs(f.calls) do
		if call[1] == name then out[#out + 1] = { table.unpack(call, 2) } end
	end
	return out
end

function M.count(f, name) return #M.calls(f, name) end

--- The logged lines of one level.
function M.lines(f, level)
	local out = {}
	for _, entry in ipairs(f.logs) do
		if entry[1] == level then
			assert(entry[2] == "model_selector_page", "logged under " .. tostring(entry[2]))
			out[#out + 1] = entry[3]
		end
	end
	return out
end

function M.backend(payload, id)
	for _, b in ipairs(payload.backends) do if b.id == id then return b end end
end

function M.row(payload, backend, name)
	for _, r in ipairs(payload.models) do if r.backend == backend and r.name == name then return r end end
end

--- Builds the payload with the fixture's probes and collected actions.
function M.build(f) return f.Page.build_payload(f.ctx, f.probes, f.collected) end

--- Runs one page action with the fixture's probes and collected actions.
function M.act(f, body) return f.Page.handle_action(f.ctx, body, f.probes, f.collected) end

return M
