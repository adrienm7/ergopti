--- tests/support/ai/ui/menu/backend_panel_world.lua

--- ==============================================================================
--- MODULE: Backend Panel World
--- DESCRIPTION:
--- Loads the real backend panel over recording ports: the core engine, the
--- runtime offers, the menu context callbacks and the logger. Every observable
--- effect lands in one ordered journal, so a test asserts what happened and in
--- which order.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.ROW = { mlx = 1, ollama = 2, api = 3 }

local OWNED_MODULES = {
	"ai.engine", "ai.engine.api.ollama", "core.i18n.engine.i18n", "core.logger.engine.logger",
	"menu.engine.manifest_menu", "ai.ui.menu.runtime_install_offer",
	"ai.ui.menu.models.mlx_repair_offer", "ai.ui.menu.backend_labels",
	"ai.ui.menu.panels.backend_panel",
}

--- Builds the fake ports of one world.
--- @param opts table See M.run.
--- @return table world
local function new_world(opts)
	local world = {
		journal = {}, logs = {}, results = {}, hooks = {}, selections = {},
		runtime = opts.runtime or opts.backend,
		installed = { mlx = opts.mlx_installed ~= false, ollama = opts.ollama_installed ~= false },
		alternatives = {}, renders = {}, presence_questions = {},
	}
	world.state = {
		llm_backend = opts.backend,
		llm_enabled = opts.enabled,
		llm_model_mlx = "mlx-model",
		llm_model_ollama = "ollama-model",
	}
	if opts.enabled == nil then world.state.llm_enabled = true end
	world.persisted = opts.backend

	--- Records one port call, runs its scenario hook, then answers. A queued
	--- result is consumed per call; "nil" and "throw" model those refusals.
	function world.call(name, detail, default)
		world.journal[#world.journal + 1] = detail == nil and name or (name .. ":" .. tostring(detail))
		if world.hooks[name] then world.hooks[name](detail) end
		local queue = world.results[name]
		if queue == nil or #queue == 0 then
			if default == nil then return true end
			return default
		end
		local value = table.remove(queue, 1)
		if value == "throw" then error("injected " .. name, 0) end
		if value == "nil" then return nil end
		if value == "ok" then
			if default == nil then return true end
			return default
		end
		return value
	end

	--- Returns the logged messages of one level.
	function world.logged(level)
		local out = {}
		for _, entry in ipairs(world.logs) do
			if entry.level == level then out[#out + 1] = entry.message end
		end
		return out
	end

	--- Returns whether one level logged a message containing the text.
	function world.has_log(level, text)
		for _, message in ipairs(world.logged(level)) do
			if message:find(text, 1, true) then return true end
		end
		return false
	end

	--- Empties the journal and the logs between two phases of a scenario.
	function world.forget()
		world.journal = {}
		world.logs = {}
	end

	return world
end

--- Installs the module doubles of one world.
--- @param world table
local function install_modules(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(module_name, format, ...)
			world.logs[#world.logs + 1] = {
				level = level, module = module_name, message = string.format(format, ...),
			}
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["menu.engine.manifest_menu"] = {
		render_rows = function(rows, menu_id)
			local rendered = { rows = rows, menu_id = menu_id }
			world.renders[#world.renders + 1] = rendered
			return rendered
		end,
	}
	world.engine = {
		DEFAULT_STATE = { llm_model_mlx = "mlx-default", llm_model_ollama = "ollama-default" },
		get_backend = function()
			return world.call("get_backend", nil, world.runtime)
		end,
		set_backend = function(value)
			-- A refusing setter still moves the identity, like a partial native write.
			world.runtime = value
			return world.call("set_backend", value)
		end,
		load_api_entries = function() return world.call("load_api_entries") end,
	}
	package.loaded["ai.engine"] = world.engine
	package.loaded["ai.engine.api.ollama"] = {
		stop_owned_server = function() return world.call("stop_owned_server") end,
	}
	local offer = {
		is_installed = function(backend, files_only)
			world.presence_questions[#world.presence_questions + 1] = { backend = backend, files_only = files_only }
			return world.installed[backend]
		end,
	}
	for _, backend in ipairs({ "mlx", "ollama" }) do
		offer["select_" .. backend] = function(...)
			local on_complete, options = ...
			world.selections[#world.selections + 1] = {
				backend = backend, argc = select("#", ...), on_complete = on_complete, options = options,
			}
			return world.call("select_" .. backend)
		end
	end
	package.loaded["ai.ui.menu.runtime_install_offer"] = offer
	package.loaded["ai.ui.menu.models.mlx_repair_offer"] = {
		set_alternative = function(action)
			world.alternatives[#world.alternatives + 1] = { action = action }
		end,
	}
end

--- Builds the menu context of one world.
--- @param world table
--- @param opts table
--- @return table ctx
local function new_context(world, opts)
	local ctx = {
		state = world.state,
		paused = opts.paused == true,
		keymap = {
			set_llm_backend_name = function(label)
				world.label = label
				return world.call("set_label", label)
			end,
		},
		models_mgr = {
			stop_mlx_server_if_needed = function(callback, options)
				world.terminal = callback
				world.stop_options = options
				return world.call("stop_mlx")
			end,
		},
		get_display_model_name = function(name)
			return world.call("resolve", name, name)
		end,
		switch_model = function(name) return world.call("switch_model", name) end,
		disable_model = function() return world.call("disable_model") end,
		save_prefs = function()
			local detail = world.state.llm_backend
			local result = world.call("save", detail)
			if result == true then world.persisted = detail end
			return result
		end,
		update_menu = function() return world.call("update_menu", world.state.llm_backend) end,
		WarmupCtrl = { warmup = function(reason) return world.call("warmup", reason) end },
		reset_llm_health_status = function() return world.call("reset_health") end,
	}
	return ctx
end

--- Runs one scenario over the real panel.
--- @param opts table { backend, runtime, enabled, paused, mlx_installed,
---   ollama_installed, arch, uname, local_rows, collect, context }
--- @param scenario function Receives (world, panel).
function M.run(opts, scenario)
	helpers.with_fresh_modules(OWNED_MODULES, function()
		local world = new_world(opts)
		install_modules(world)
		local previous_info, previous_execute = hs.processInfo, hs.execute
		local arch = opts.arch or "arm64"
		if opts.process_info ~= nil then
			hs.processInfo = opts.process_info
		else
			hs.processInfo = { arch = arch }
		end
		world.shell = {}
		hs.execute = function(command)
			world.shell[#world.shell + 1] = command
			if opts.uname == "throw" then error("injected uname", 0) end
			return opts.uname
		end
		local ok, err = xpcall(function()
			local panel = require("ai.ui.menu.panels.backend_panel")
			world.ctx = new_context(world, opts)
			if opts.context then opts.context(world.ctx, world) end
			function world.build()
				world.title, world.menu = panel.build(world.ctx)
				world.rows = world.menu.rows
				return world.rows
			end
			--- Clicks one of the three backend rows.
			function world.click(name)
				return world.rows[M.ROW[name]].action()
			end
			scenario(world, panel)
		end, debug.traceback)
		hs.processInfo, hs.execute = previous_info, previous_execute
		if not ok then error(err, 0) end
	end)
end

return M
