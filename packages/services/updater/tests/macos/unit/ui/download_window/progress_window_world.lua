--- tests/unit/updater/ui/download_window/progress_window_world.lua

--- ==============================================================================
--- MODULE: Progress Window World (macOS)
--- DESCRIPTION:
--- A fresh download / install window over a recording window builder, native
--- view, clock, deferred work and terminal launcher. A case reads every script
--- sent to the page and drives every native callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local M = {}

local MODULES = { "updater.ui.download_window", "updater.ui.download_window.javascript",
	"updater.ui.download_window.pending_queue", "core.ui.ui.builder", "core.ui.adapters.own_window",
	"core.ui.adapters.page_loaded", "core.timing.engine.deferred_work", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner" }

--- A native view double recording what it is told.
local function view(world)
	local self = { scripts = {}, deletes = 0, shows = 0, geometry = { x = 100, y = 500, w = 520, h = 300 } }
	function self:evaluateJavaScript(code)
		self.scripts[#self.scripts + 1] = code
		return self
	end
	function self:delete()
		self.deletes = self.deletes + 1
		if world.delete then world.delete(self) end
	end
	function self:show()
		self.shows = self.shows + 1
		if world.on_show then world.on_show(self) end
	end
	function self:hswindow() return {} end
	function self:frame(value)
		if value then
			self.moved = value
			return self
		end
		return self.geometry
	end
	return self
end

local function install(world)
	local loaded = package.loaded
	loaded["core.ui.ui.builder"] = {
		get_app_geometry = function(id)
			world.geometry_asked = id
			if world.no_geometry then return nil end
			return { width = 520, height = 300 }
		end,
		show_webview = function(options)
			world.options = options
			if world.factory then return world.factory(options) end
			local created = view(world)
			world.views[#world.views + 1] = created
			assert(options.on_webview_created(created) == true)
			return created
		end,
	}
	loaded["core.ui.adapters.own_window"] = { for_webview = function(target)
		world.own_asked = target
		if world.on_own then world.on_own() end
		return { focus = function() world.focused = world.focused + 1 end }
	end }
	loaded["core.ui.adapters.page_loaded"] = { follow = function(target, options)
		world.follow = { view = target, options = options }
	end }
	loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		world.deferred[#world.deferred + 1] = { delay = delay, fn = fn, label = label }
	end }
	loaded["core.events.timer_scheduler"] = { awake_time = function() return world.now end }
	loaded["core.process.adapters.shell_runner"] = { applescript = function(source, done)
		world.terminal[#world.terminal + 1] = { source = source, done = done }
		return world.terminal_start ~= false
	end }
end

--- The native controller, screen and masks.
local function native(world)
	return {
		webview = { usercontent = { new = function(name)
			world.bridge = name
			local controller = {}
			function controller.setCallback(self, fn)
				if world.release then world.release(fn) end
				self.fn = fn
				return self
			end
			world.controllers[#world.controllers + 1] = controller
			return controller
		end } },
		screen = { mainScreen = function() return world.screen end },
	}
end

--- Runs one case over a fresh window.
--- @param case function fn(Window, world, lines).
function M.with_window(case)
	Log.with_recorded_log(MODULES, function(lines)
		local world = { views = {}, controllers = {}, deferred = {}, terminal = {}, focused = 0, now = 100,
			screen = { frame = function() return { x = 0, y = 0, w = 1600, h = 1000 } end } }
		install(world)
		local Window = helpers.load_with_stubs("updater.ui.download_window", native(world))
		--- The newest view.
		function world.view() return world.views[#world.views] end
		--- Every script of the newest view since the last call.
		function world.sent()
			local scripts = world.view().scripts
			local out = {}
			for index = (world.read or 0) + 1, #scripts do out[#out + 1] = scripts[index] end
			world.read = #scripts
			return out
		end
		--- Opens a window of a kind with its page loaded.
		function world.open(kind, fields)
			local opts = { kind = kind or "ollama_model" }
			for key, value in pairs(fields or {}) do opts[key] = value end
			assert(Window.show(opts) == true)
			world.options.on_navigation("didFinishNavigation")
			return world.sent()
		end
		--- Delivers one page message for the current session.
		function world.message(action, session)
			world.controllers[#world.controllers].fn({ body = { action = action,
				session = session or Window.session_id() } })
		end
		case(Window, world, lines)
	end)
end

--- A translated key as the window reads it.
function M.text(key) return require("core.i18n.engine.i18n").get(key) end

--- Opens a download and runs one case `seconds` later.
function M.download(seconds, case)
	M.with_window(function(Window, world, lines)
		world.open("ollama_model", { model = "m" })
		world.now = world.now + seconds
		case(Window, world, lines)
	end)
end

--- The update(...) script of one call.
function M.reading(Window, world, ...)
	world.sent()
	Window.update(...)
	for _, code in ipairs(world.sent()) do
		if code:sub(1, 7) == "update(" then return code end
	end
end

M.texts = Log.texts

return M
