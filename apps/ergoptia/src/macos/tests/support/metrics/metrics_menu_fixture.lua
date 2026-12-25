--- tests/support/metrics/metrics_menu_fixture.lua

--- ==============================================================================
--- MODULE: Metrics Menu Fixture
--- DESCRIPTION:
--- Builds the real Metrics submenu over recording engine, readouts, picker,
--- dialog and vault, and hands back its rows as the menu bar shows them.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "metrics.ui.menu.metrics", "menu.engine.manifest_menu", "core.i18n.engine.i18n",
	"metrics.engine", "apps.engine.picker", "core.ui.engine.dialog_util", "core.logger.engine.logger",
	"metrics.ui.wpm.menubar", "metrics.ui.wpm.widget", "metrics.ui.metrics_apps", "metrics.adapters.transfer_host",
	"hs.fs" }

local function default_state()
	return { keystats_enabled = true, keystats_disabled_apps = {}, keystats_menubar_wpm = false,
		keystats_menubar_colors = false, keystats_float_wpm = false, keystats_float_graph = false,
		keystats_float_colors = false, keystats_private_filter_enabled = false,
		keystats_secure_filter_enabled = false, keystats_system_auth_filter_enabled = false,
		keystats_never_clear = false }
end

--- A readout module that records every call in order.
local function readout(name, world)
	local module = {}
	for _, method in ipairs({ "start", "stop", "set_use_source_colors", "reset_position", "set_editing" }) do
		module[method] = function(value)
			world.calls[#world.calls + 1] = { name .. "." .. method, value }
			local answer = world.answers[name .. "." .. method]
			if answer == nil then return true end
			return answer
		end
	end
	module.is_editing = function() return world.editing end
	return module
end

--- Installs the recording engine, picker and dialog.
local function install_ports(world)
	local engine = { DEFAULT_STATE = default_state() }
	for _, method in ipairs({ "start", "stop", "set_options", "set_disabled_apps", "show_metrics",
		"set_private_filter_enabled", "set_secure_field_filter_enabled", "set_system_auth_filter_enabled" }) do
		engine[method] = function(value)
			world.calls[#world.calls + 1] = { "engine." .. method, value }
			local answer = world.answers["engine." .. method]
			if answer == nil then return true end
			return answer
		end
	end
	world.engine = engine
	package.loaded["metrics.engine"] = engine
	package.loaded["apps.engine.picker"] = { build_menu = function(apps, on_change, title)
		world.picker = { apps = apps, change = on_change, title = title }
		return { { label = "picker row" } }
	end }
	package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
		world.alert = { ... }
		return world.alert_answer or "button.cancel"
	end }
end

--- @param options table state overrides, paused, and ctx overrides.
--- @param callback function Receives the world.
return function(options, callback)
	helpers.with_fresh_modules(MODULES, function()
		local world = { calls = {}, answers = {}, saves = 0, updates = 0, editing = false, paused = options.paused,
			saved = true }
		install_ports(world)
		package.loaded["metrics.ui.wpm.menubar"] = readout("menubar", world)
		package.loaded["metrics.ui.wpm.widget"] = readout("widget", world)
		package.loaded["metrics.ui.metrics_apps"] = { show = function() world.apps_shown = true end }
		local commands = {}
		for _, name in ipairs({ "show_code", "transfer", "import", "backup" }) do
			commands[name] = function() world.vault = name end
		end
		package.loaded["metrics.adapters.transfer_host"] = {
			set_on_changed = function(fn) world.on_vault_change = fn end,
			service = function() return { commands = commands } end,
			notice_rows = function() return {} end,
		}
		local menu = helpers.load_with_stubs("metrics.ui.menu.metrics")
		local i18n = require("core.i18n.engine.i18n")
		local get = i18n.get
		i18n.get = function(key, ...)
			if key == "menu.metrics.disabled_in_label" then return "off in %d app%s" end
			return get(key, ...)
		end
		local renderer = require("menu.engine.manifest_menu")
		local build = renderer.build
		renderer.build = function(key, label, handlers, extra, ctx, ...)
			if key == "metrics_menu" then world.commands, world.getters = ctx.commands, ctx.state_getters end
			return build(key, label, handlers, extra, ctx, ...)
		end
		world.module = menu
		world.state = default_state()
		for key, value in pairs(options.state or {}) do world.state[key] = value end
		local ctx = { state = world.state,
			save_prefs = function() world.saves = world.saves + 1; return world.saved end,
			updateMenu = function() world.updates = world.updates + 1 end,
			script_control = { is_paused = function() return world.paused == true end } }
		for key, value in pairs(options.ctx or {}) do ctx[key] = value end
		world.rebuild = function()
			world.item = menu.build(ctx)
			return world.item
		end
		world.rebuild()
		--- The nth row carrying a title.
		world.row = function(title, nth)
			local seen = 0
			for _, row in ipairs(world.item.submenu) do
				if row.title == title then
					seen = seen + 1
					if seen == (nth or 1) then return row end
				end
			end
			error("no row titled " .. title)
		end
		--- The calls made since the last reset, as "name value" lines.
		world.made = function()
			local lines = {}
			for _, call in ipairs(world.calls) do lines[#lines + 1] = call[1] .. " " .. tostring(call[2]) end
			return lines
		end
		callback(world)
	end)
end
