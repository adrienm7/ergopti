--- tests/support/ai/ui/local_server_world.lua

--- ==============================================================================
--- MODULE: Recording world for the local server panel tests
--- DESCRIPTION:
--- Loads the real local_server_panel over recording doubles of its ports: the
--- remote backend, the published verdicts, the API entry transaction, the
--- deferred work, the dialogs, the notices and the logger. The shared rows
--- policy (ai/engine/local_servers/menu.lua) is the real one.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"ai.engine", "core.i18n.engine.i18n", "core.logger.engine.logger", "core.ui.engine.dialog_util",
	"core.ui.engine.notifications", "core.timing.engine.deferred_work", "ai.engine.local_servers.local_servers",
	"ai.ui.menu.panels.api_panel", "ai.ui.menu.panels.local_server_panel",
}

M.BASE = "http://127.0.0.1:1234/v1"

--- A published verdict.
function M.verdict(status, models, base_url)
	return { status = status or "up", models = models or { "m1", "m2" }, base_url = base_url or M.BASE }
end

--- Installs the logger, locale, notice and dialog doubles.
local function install_ui_ports(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(_, fmt, ...)
			world.logs[#world.logs + 1] = { level = level,
				text = select("#", ...) > 0 and string.format(fmt, ...) or fmt }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local i18n = {
		get = function(key) return key end,
		format = function(key, ...)
			local parts = { key }
			for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
			return table.concat(parts, "|")
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = i18n
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, kind, on_click)
			if world.notify_raises then error("notify exploded") end
			world.notices[#world.notices + 1] = { title = title, body = body, kind = kind, on_click = on_click }
			return true
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		-- answers: a string (OK), false (cancel), { raise = true }, { value = any }
		text_prompt = function(message, informative, default, ok_label, cancel_label, secure)
			world.dialogs[#world.dialogs + 1] = { message = message, informative = informative, default = default,
				ok = ok_label, cancel = cancel_label, secure = secure }
			if world.on_prompt then world.on_prompt() end
			local answer = world.answers[#world.dialogs]
			if answer == nil or answer == false then return cancel_label, "ignored" end
			if type(answer) == "table" then
				if answer.raise then error("dialog exploded") end
				return ok_label, answer.value
			end
			return ok_label, answer
		end,
	}
end

--- Installs the deferred work, verdict, remote and entry doubles.
local function install_engine_ports(world)
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(delay, callback, label)
			world.deferred[#world.deferred + 1] = { delay = delay, callback = callback, label = label }
			return world.schedule_result
		end,
	}
	local servers = {
		STATUS_UP = "up", STATUS_NEEDS_KEY = "needs_key", STATUS_DOWN = "down", STATUS_UNAVAILABLE = "unavailable",
		FAILURE_NOT_RUNNING = "not_running", FAILURE_NEEDS_KEY = "needs_key", FAILURE_MODEL_MISSING = "model_missing",
		result = function(id) return world.verdicts[id] end,
		view_order = function() return { "lm" } end,
		view_servers = function() return world.descriptors end,
		detected = function() return world.detected end,
		is_stale = function() return world.stale end,
		is_sweeping = function() return world.sweeping end,
		is_held = function() return world.held end,
		set_failure_handler = function(handler) world.handler = handler end,
	}
	package.loaded["ai.engine.local_servers.local_servers"] = servers
	package.loaded["ai.engine"] = { api_remote = {
		local_server_target = function(id)
			local t = world.targets[id]
			if not t then return nil end
			local copy = {}
			for k, v in pairs(t) do copy[k] = v end
			return copy
		end,
		local_server_descriptor = function(id) return world.descriptors[id] end,
		local_server_entry = function(id) return world.entries[id] end,
		get_active_entry = function() return world.active end,
		get_identity_generation = function() return world.generation end,
		refresh_local_server_views = function() world.refreshes = world.refreshes + 1 end,
		normalize_base_url = function(url) if url:match("^http") then return url end return nil end,
		detect_local_servers = function(on_done)
			world.scans[#world.scans + 1] = on_done
			return true
		end,
	} }
	package.loaded["ai.ui.menu.panels.api_panel"] = {
		apply_local_server = function(ctx, id, fields, on_done, admission)
			world.applies[#world.applies + 1] = { ctx = ctx, id = id, fields = fields, done = on_done,
				admission = admission }
			return true
		end,
	}
end

--- The engine menu context the panel reads.
local function context_for(world)
	return {
		state = { llm_backend = "ollama", llm_model = "", llm_enabled = true },
		is_paused = function() return world.paused end,
		keymap = {},
		update_menu = function() world.updates = world.updates + 1 end,
		WarmupCtrl = {},
		activate_api = function()
			world.activations = world.activations + 1
			if world.activate_result == "raise" then error("activation exploded") end
			world.ctx.state.llm_backend = "api"
			return world.activate_result
		end,
	}
end

--- Adds the row and agent context readers of the scenarios.
local function add_readers(world)
	--- The rows of the engine menu.
	function world.rows() return world.panel.rows(world.ctx) end
	--- The server's own row.
	function world.server_row()
		for _, row in ipairs(world.rows()) do if row.items and row.label:find("LM", 1, true) then return row end end
		return nil
	end
	--- One item of the server's submenu by label prefix.
	function world.item(prefix)
		for _, item in ipairs(world.server_row().items) do
			if type(item.label) == "string" and item.label:sub(1, #prefix) == prefix then return item end
		end
		return nil
	end
	--- The agent's context, with a recording settings manager.
	function world.agent_ctx(state)
		return { state = state, settings_mgr = { apply_setting_transaction = function(o)
			world.settings[#world.settings + 1] = o
			return true
		end } }
	end
end

--- Runs one scenario over a fresh panel with one catalogue server, "lm".
--- @param scenario function Receives the world.
function M.run(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = {
			logs = {}, notices = {}, dialogs = {}, answers = {}, applies = {}, scans = {}, deferred = {},
			updates = 0, activations = 0, paused = false, generation = 1, handler = nil, refreshes = 0,
			stale = false, held = false, sweeping = false, schedule_result = true, activate_result = true,
			descriptors = { lm = { id = "lm", label = "LM", base_url = M.BASE } },
			targets = { lm = { id = "lm", entry_id = "e1", provider = "lm", base_url = M.BASE, token = "tk" } },
			verdicts = { lm = M.verdict() }, entries = {}, active = nil, detected = { "lm" }, settings = {},
		}

		install_ui_ports(world)
		install_engine_ports(world)
		world.panel = require("ai.ui.menu.panels.local_server_panel")
		world.ctx = context_for(world)
		add_readers(world)
		scenario(world)
	end)
end

--- The log lines of one level.
function M.logged(world, level)
	local lines = {}
	for _, line in ipairs(world.logs) do
		if line.level == level then lines[#lines + 1] = line.text end
	end
	return table.concat(lines, "\n")
end

return M
