--- tests/support/metrics/menu_world.lua

--- ==============================================================================
--- MODULE: Statistics Submenu World
--- DESCRIPTION:
--- Renders the tray's statistics submenu through the shared renderer, over
--- recording stand-ins of everything its rows drive.
--- ==============================================================================

local M = {}

local World = require("tests.support.metrics.module_world")

--- A WPM readout or widget that records what the menu asks of it.
local function surface(calls, name, state, answers)
	local function call(what, value)
		calls[#calls + 1] = { name .. "." .. what, value }
		local answer = answers[name .. "." .. what]
		if answer == nil then return true end
		return answer
	end
	return {
		is_running = function() return state.running end,
		uses_source_colors = function() return state.colors end,
		uses_graph = function() return state.graph end,
		is_editing = function() return state.editing end,
		start = function() return call("start") end,
		stop = function() return call("stop") end,
		set_use_source_colors = function(value) return call("colors", value) end,
		set_graph = function(value) return call("graph", value) end,
		set_editing = function(value) return call("editing", value) end,
		reset_position = function() return call("reset") end,
	}
end

local function statistics(calls, spec)
	local function record(name) return function(value) calls[#calls + 1] = { name, value }; return true end end
	local keystats = {
		is_enabled = function() return spec.enabled ~= false end,
		set_enabled = function(value)
			calls[#calls + 1] = { "set_enabled", value }
			return spec.save ~= false
		end,
		get_privacy_state = function() return spec.privacy or {} end,
		set_private_filter_enabled = record("private"),
		set_secure_filter_enabled = record("secure"),
		set_system_auth_filter_enabled = record("sysauth"),
		get_disabled_apps = function()
			local out = {}
			for index, app in ipairs(spec.apps or {}) do out[index] = app end
			return out
		end,
		set_disabled_apps = function(list)
			calls[#calls + 1] = { "apps", list }
			return spec.save ~= false
		end,
		last_app = function() return spec.last_app end,
		get_migration_progress = function() return { running = false } end,
		cancel_migration = function() calls[#calls + 1] = { "cancel" } end,
	}
	for name, value in pairs(spec.keystats or {}) do keystats[name] = value or nil end
	return keystats
end

--- Runs body over a rendered statistics submenu.
--- @param spec table State of the stand-ins: enabled, privacy, widget, readout, answers,
---   keystats (method overrides, false removes), absent (module names that fail to load).
--- @param body function body(menu)
function M.with(spec, body)
	local calls, menu = {}, { calls = {} }
	menu.calls = calls
	local answers = spec.answers or {}
	local transfer = {
		set_on_changed = function(fn) menu.vault_changed = fn end,
		service = function()
			local commands = {}
			for _, name in ipairs({ "show_code", "transfer", "import", "backup" }) do
				commands[name] = function() calls[#calls + 1] = { "vault." .. name } end
			end
			return { commands = commands }
		end,
		notice_rows = function(render)
			menu.notice_render = render
			return spec.notice or {}
		end,
	}
	local doubles = {
		["metrics.ui.wpm.widget"] = surface(calls, "widget", spec.widget or {}, answers),
		["metrics.ui.wpm.tray_readout"] = surface(calls, "readout", spec.readout or {}, answers),
		["metrics.engine.scope"] = { apply = function(mode)
			calls[#calls + 1] = { "scope", mode }
			return answers.scope ~= false
		end },
		["metrics.engine.transfer.host"] = transfer,
		["menu.ui.builder.dialogs"] = { plain_markup = function(text) return "plain:" .. text end,
			show_error = function(text, title) calls[#calls + 1] = { "error", text, title } end },
		["core.ui.ui.text_prompt"] = { ask_async = function(title, text, initial, hidden, choices, on_answer)
			menu.prompt = { title = title, text = text, initial = initial, hidden = hidden, choices = choices }
			on_answer(spec.typed)
			return true
		end },
	}
	local absent = {}
	for _, name in ipairs(spec.absent or {}) do
		absent[#absent + 1] = { name = name, preload = package.preload[name], loaded = package.loaded[name] }
		doubles[name] = nil
	end
	local saved_safe = rawget(_G, "i18n_safe")
	local I18n = require("core.i18n.engine.i18n")
	rawset(_G, "i18n_safe", I18n.get)
	local fresh = { "metrics.ui.menu.metrics" }
	for _, name in ipairs(spec.absent or {}) do fresh[#fresh + 1] = name end
	local ok, failure = pcall(World.with, doubles, fresh, function(lines)
		for _, entry in ipairs(absent) do
			package.preload[entry.name] = function() error("not installed") end
		end
		menu.lines = lines
		local module = require("metrics.ui.menu.metrics")
		local changes = 0
		menu.changes = function() return changes end
		local context = { keystats = spec.keystats ~= false and statistics(calls, spec) or nil, webview = { show = function(app)
			calls[#calls + 1] = { "show", app }
		end }, on_menu_changed = function() changes = changes + 1 end }
		for name, value in pairs(spec.context or {}) do context[name] = value or nil end
		menu.on_menu_changed = context.on_menu_changed
		menu.build = function() return module.build(context) end
		--- The first row whose label holds `text`, at any depth.
		menu.row = function(text)
			local function search(rows)
				for _, row in ipairs(rows or {}) do
					if row.title and row.title:find(text, 1, true) then return row end
					local found = search(row.submenu or row.menu or row.items)
					if found then return found end
				end
			end
			return search(menu.build().submenu)
		end
		body(menu)
	end)
	for _, entry in ipairs(absent) do package.preload[entry.name] = entry.preload end
	rawset(_G, "i18n_safe", saved_safe)
	if not ok then error(failure, 0) end
end

return M
