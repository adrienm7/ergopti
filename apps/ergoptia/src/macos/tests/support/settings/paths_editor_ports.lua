--- tests/support/settings/paths_editor_ports.lua

--- ==============================================================================
--- MODULE: Paths Editor Recording Ports
--- DESCRIPTION:
--- Runs settings/ui/menu/paths.lua over ports that record every call, and the
--- shared steps of its scenarios.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.SCOPE = "menu_paths"

local MODULES = { "settings.ui.menu.paths", "core.logger.engine.logger", "core.ui.adapters.webview_result",
	"core.timing.engine.deferred_work", "core.i18n.engine.i18n", "core.fs.engine.paths", "settings.engine.paths",
	"core.ui.ui.builder", "core.ui.engine.dialog_util", "core.text.engine.utils" }

--- The recorded state of one scenario.
local function new_world()
	local world = { lines = {}, deferred = {}, scripts = {}, shown = {}, views = {}, bridges = {},
		focuses = {}, alerts = {}, saves = {}, pickers = {}, stats = {}, home = "/Users/tester",
		current = "/cfg/", logs = "/logs/", default_config = "/def/cfg/", default_logs = "/def/logs/",
		attributes = { mode = "directory" }, picker = { true, "/picked/dir/\n" },
		geometry = { width = 620, height = 480 }, screen = { w = 1920, h = 1080 }, reloads = 0,
		initialized = true, inits = {}, set_result = { true }, delete_result = nil }
	return world
end

--- Records the logger, webview result, scheduler, translations and shared tree.
local function install_core_ports(world, setup)
	local logger = {}
	for _, level in ipairs({ "error", "warn", "info", "start", "success", "debug" }) do
		logger[level] = function(scope, text, ...)
			world.lines[#world.lines + 1] = { level, scope, string.format(text, ...) }
			if world.on_log then world.on_log(level, string.format(text, ...)) end
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.ui.adapters.webview_result"] = { is_error = function(v) return v == "script-failed" end }
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		if world.defer_raises then error("timer broke") end
		world.deferred[#world.deferred + 1] = { delay = delay, fn = fn, label = label }
		if world.defer_result ~= nil then return world.defer_result end
		return true
	end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key)
		if world.i18n_get then return world.i18n_get(key) end
		return "t:" .. key
	end }
	package.loaded["core.fs.engine.paths"] = { shared = function(rel)
		if setup.shared_missing then return nil end
		return "/shared/" .. rel
	end }
end

--- Records the configuration path resolver.
local function install_resolver_port(world)
	package.loaded["settings.engine.paths"] = {
		is_initialized = function() return world.initialized end,
		init = function(base)
			world.inits[#world.inits + 1] = base
			if world.init_effect then return world.init_effect() end
			world.initialized = true
		end,
		get = function(key) return "/get/" .. key end,
		get_config_dir = function()
			if world.config_raises then error("resolver broke") end
			return world.current
		end,
		get_default_config_dir = function() return world.default_config end,
		get_logs_dir = function() return world.logs end,
		get_default_logs_dir = function() return world.default_logs end,
		set_config_dir = function(dir)
			world.saves[#world.saves + 1] = { "config", dir }
			if world.set_raises then error("write exploded") end
			return world.set_result[1], world.set_result[2]
		end,
		set_paths = function(dir, logs)
			world.saves[#world.saves + 1] = { "paths", dir, logs }
			return world.set_result[1], world.set_result[2]
		end,
	}
end

--- Records the webview factory, the UI builder and the alert.
local function install_ui_ports(world)
	world.new_view = function()
		local view = { id = #world.views + 1, deletes = 0 }
		function view:delete()
			self.deletes = self.deletes + 1
			if world.on_delete then world.on_delete() end
			if world.delete_raises then error("delete broke") end
			return world.delete_result
		end
		function view:evaluateJavaScript(code, done)
			world.scripts[#world.scripts + 1] = { view = self, code = code, done = done }
			if world.evaluate then return world.evaluate(self) end
			return self
		end
		world.views[#world.views + 1] = view
		return view
	end
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function(id) world.geometry_id = id; return world.geometry end,
		get_centered_frame = function(w, h) return { x = 1, y = 2, w = w, h = h } end,
		force_focus = function(view, flag, options)
			world.focuses[#world.focuses + 1] = { view = view, flag = flag, options = options }
		end,
		show_webview = function(options)
			world.shown[#world.shown + 1] = options
			if world.show then return world.show(options) end
			local view = world.new_view()
			if options.on_webview_created(view) ~= true then return nil end
			return view
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
		world.alerts[#world.alerts + 1] = table.pack(...)
	end }
end

--- Records the native bridge factory.
local function new_bridge_factory(world)
	return function(name)
		world.bridge_name = name
		if world.bridge_raises then error("bridge broke") end
		if world.no_bridge then return nil end
		local bridge = { released = 0 }
			function bridge:setCallback(callback)
				if callback == nil then
					self.released = self.released + 1
					if world.release_raises then error("release broke") end
					if world.release_result ~= nil then return world.release_result end
				else
					world.bridge = callback
				end
				return self
			end
		world.bridges[#world.bridges + 1] = bridge
		return bridge
	end
end

--- Records the native surface.
local function install_native(world)
	_G.hs = {
		fs = { attributes = function(path)
			world.stats[#world.stats + 1] = path
			if world.attributes == "raise" then error("stat broke") end
			return world.attributes
		end },
		osascript = { applescript = function(script)
			world.pickers[#world.pickers + 1] = script
			if world.on_pick then world.on_pick() end
			return world.picker[1], world.picker[2], world.picker[3]
		end },
		json = { encode = function(payload)
			world.payload = payload
			if world.encode then return world.encode() end
			return "<json>"
		end },
		screen = { mainScreen = function()
			if world.screen == false then return nil end
			if world.screen == "frameless" then return {} end
			return { frame = function() return world.screen end }
		end },
		webview = {
			windowMasks = world.masks or { titled = 16, closable = 32, resizable = 64 },
			usercontent = { new = new_bridge_factory(world) },
		},
	}
end

--- Runs a scenario against a fresh editor over recording ports.
--- @param setup table|nil shared_missing, preload adjustments.
--- @param scenario function fn(editor, world)
function M.with_editor(setup, scenario)
	setup = setup or {}
	helpers.with_fresh_modules(MODULES, function()
		local original_hs, original_getenv = rawget(_G, "hs"), os.getenv
		local world = new_world()
		install_core_ports(world, setup)
		install_resolver_port(world)
		install_ui_ports(world)
		os.getenv = function(key)
			if key == "HOME" then return world.home end
			return original_getenv(key)
		end
		install_native(world)
		local ok, failure = xpcall(function()
			local editor = require("settings.ui.menu.paths")
			world.reload = function() world.reloads = world.reloads + 1; return world.reload_result end
			scenario(editor, world)
		end, debug.traceback)
		_G.hs, os.getenv = original_hs, original_getenv
		if not ok then error(failure, 0) end
	end)
end

--- Messages of one level.
function M.messages(world, level)
	local out = {}
	for _, line in ipairs(world.lines) do
		if line[1] == level then out[#out + 1] = line[3] end
	end
	return out
end

--- Initializes and opens the editor, then clears the logs.
function M.opened(editor, world)
	helpers.assert_eq(editor.init("/base/", world.reload), true)
	helpers.assert_eq(editor.open_editor(), true)
	world.lines = {}
end

--- Sends one bridge message.
function M.send(world, body) world.bridge({ body = body }) end

--- Runs and removes the oldest deferred task.
function M.step(world) table.remove(world.deferred, 1).fn() end

return M
