--- tests/unit/updater/ui/update_check/update_check_fixture.lua

--- ==============================================================================
--- MODULE: Update Check Window Fixture (macOS)
--- DESCRIPTION:
--- A fresh update-check window host over a recording window builder, message
--- controller and session factory. A case drives the native answers through the
--- world table; no WebView is opened and nothing is checked or installed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local M = {}

local MODULES = { "updater.ui.update_check", "updater.engine.check_session", "updater.engine",
	"updater.adapters.update_launcher", "core.ui.ui.builder", "core.ui.ui", "core.timing.engine.deferred_work",
	"core.i18n.engine.i18n", "updater.ui.changelog", "diagnostics.ui.error_dialog", "diagnostics.ui.log_openers",
	"core.process.adapters.shell_runner" }

--- A native window double; deleting it removes its metatable as userdata_gc does.
function M.window(world)
	local view = setmetatable({ scripts = {}, deletes = 0 }, {})
	function view.evaluateJavaScript(self, code, done)
		self.scripts[#self.scripts + 1] = { code = code, done = done }
		if world.evaluate then return world.evaluate(self, done) end
		return self
	end
	function view.delete(self)
		self.deletes = self.deletes + 1
		if world.delete then return world.delete(self) end
	end
	return view
end

--- The window builder double: creates one window per call through the host's hooks.
local function builder(world)
	return {
		get_app_geometry = function(id)
			world.geometry_asked = id
			if world.geometry == false then return nil end
			return { width = 520, height = 610 }
		end,
		get_centered_frame = function(width, height) return { w = width, h = height } end,
		force_focus = function(view, activate, options)
			world.focused[#world.focused + 1] = { view = view, activate = activate, options = options }
			if world.on_focus then world.on_focus(view) end
		end,
		show_webview = function(options)
			world.options = options
			if world.factory then return world.factory(options) end
			local view = M.window(world)
			world.views[#world.views + 1] = view
			assert(options.on_webview_created(view) == true)
			return view
		end,
		open_http_url = function(url)
			world.urls[#world.urls + 1] = url
			return world.url_answer
		end,
	}
end

--- Installs every port the host loads or requires.
local function install(world)
	local loaded = package.loaded
	loaded["updater.engine.check_session"] = { new = function(ports)
		local session = { ports = ports, started = 0, retired = 0, messages = {} }
		function session.start()
			session.started = session.started + 1
		end
		function session.retire()
			session.retired = session.retired + 1
			if world.on_retire then world.on_retire(session) end
		end
		function session.on_message(body) session.messages[#session.messages + 1] = { body } end
		world.sessions[#world.sessions + 1] = session
		return session
	end }
	loaded["updater.engine"] = { GH_OWNER = "acme", GH_REPO = "tool", current_version = function() return "1.0.0" end }
	loaded["updater.adapters.update_launcher"] = { request_install = function(channel, tag)
		world.installs[#world.installs + 1] = { channel, tag }
		return true
	end }
	loaded["core.ui.ui.builder"] = builder(world)
	loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		world.deferred[#world.deferred + 1] = { delay, fn, label }
		return "timer"
	end }
	loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
end

--- The native message controller the host creates.
local function usercontent(world)
	return { new = function(name)
		world.bridge = name
		if world.controller == "raise" then error("no controller") end
		if world.controller == "nil" then return nil end
		local controller = { bindings = {} }
		function controller.setCallback(self, fn)
			self.bindings[#self.bindings + 1] = fn or false
			if world.bind then return world.bind(self, fn) end
			self.fn = fn
			return self
		end
		world.controllers[#world.controllers + 1] = controller
		return controller
	end }
end

--- Runs a case against a fresh host.
--- @param case function fn(Host, world, lines).
function M.with_host(case)
	Log.with_recorded_log(MODULES, function(lines)
		local world = { views = {}, controllers = {}, sessions = {}, focused = {}, deferred = {}, urls = {},
			installs = {}, changes = 0, url_answer = true }
		install(world)
		local Host = helpers.load_with_stubs("updater.ui.update_check",
			{ webview = { usercontent = usercontent(world), windowMasks = { titled = 16, closable = 32 } } })
		world.ctx = {
			channel_owner = { get = function() return "dev" end, set = function(id)
				world.channel_set = id
				return world.set_answer ~= false
			end },
			checks = { check_now = function(channel, on_result)
				world.checked, world.answer = channel, on_result
				return "dispatched"
			end },
			on_change = function() world.changes = world.changes + 1 end,
		}
		case(Host, world, lines)
	end)
end

--- Asserts that exactly these lines were written at one severity.
function M.logged(lines, level, expected)
	helpers.assert_eq(Log.texts(lines, level), expected)
end

return M
