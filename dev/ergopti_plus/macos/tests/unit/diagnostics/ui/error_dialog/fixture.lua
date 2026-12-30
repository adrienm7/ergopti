--- tests/unit/diagnostics/ui/error_dialog/fixture.lua

--- ==============================================================================
--- MODULE: Error Window Behaviour Fixture (macOS)
--- DESCRIPTION:
--- Loads diagnostics/ui/error_dialog.lua over recording natives and
--- collaborators for the behaviour tests of this folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local MODULES = { "diagnostics.ui.error_dialog", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"core.i18n.engine.locale", "core.ui.ui.builder", "core.ui.ui.reading_views", "core.ui.ui.webview_close_owner",
	"core.timing.engine.deferred_work", "core.events.timer_scheduler", "core.fs.adapters.storage",
	"menu.engine.manifest_reader", "core.lifecycle.engine.shutdown.termination_coordinator",
	"settings.engine.scope.script_scope", "diagnostics.ui.healthcheck.core", "diagnostics.ui.healthcheck.report",
	"keyboard.adapters.karabiner.lease_controller", "diagnostics.engine.healthcheck.share" }

local TEMPLATE = "Karabiner lease %s failed; fencing before publishing failure: %s"

--- A webview double with the fluent native surface the window uses.
local function fake_view(world)
	local view = setmetatable({}, {})
	local setup = world.setup
	for _, name in ipairs({ "windowStyle", "allowGestures", "allowTextEntry", "windowTitle" }) do
		view[name] = function(self, value) world.calls[name] = value; return self end
	end
	function view:allowNewWindows(value)
		if value == nil then
			if setup.children_stay then return true end
			return self.children ~= false
		end
		self.children = value
		if setup.policy_other then return {} end
		return self
	end
	function view:deleteOnClose(value)
		if value == nil then return self.automatic_close == true end
		self.automatic_close = value
		return self
	end
	function view:html(text)
		world.calls.html = text
		if setup.html_raises then error("load refused", 0) end
		if setup.html_nothing then return nil end
		if setup.html ~= nil then return setup.html or false end
		return self
	end
	function view:show()
		if setup.show_raises then error("show refused", 0) end
		if setup.show_nothing then return nil end
		if setup.show ~= nil then return setup.show or false end
		world.calls.shown = true
		return self
	end
	function view:windowCallback(callback)
		if setup.no_close_owner then error("close owner refused", 0) end
		world.window_callback = callback
		return self
	end
	function view:navigationCallback(callback) world.navigation = callback; return self end
	function view:evaluateJavaScript(script, callback)
		world.scripts[#world.scripts + 1] = script
		world.completion = callback
		if setup.evaluate then return setup.evaluate(self, callback) end
		return self
	end
	function view:delete()
		world.deleted = world.deleted + 1
		if setup.delete_answer ~= nil then return setup.delete_answer end
		setmetatable(self, nil)
	end
	return view
end

--- Records the logger and the translation, coordinator and timer ports.
local function install_host_ports(world, setup)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error", "start", "success" }) do
		logger[level] = function(_, message, ...)
			world.logs[#world.logs + 1] = level .. "|" .. string.format(message, ...)
		end
	end
	logger.today_errors_path = function() if setup.no_errors_path then return nil end return "/logs/errors.log" end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "[" .. key .. "]" end,
		get_locale = function() return "en" end,
		format = function(key, ...) return table.concat({ key, ... }, "|") end }
	package.loaded["core.i18n.engine.locale"] = { catalogue = function()
		if setup.no_strings then error("no catalogue", 0) end
		return { hello = "world" }
	end }
	package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
		terminal_in_progress = function() return world.terminal == true end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, fn)
			if delay == 0 then return { timer = {} }, true end
			local handle = { timer = {} }
			world.timers[#world.timers + 1] = { delay = delay, fn = fn, handle = handle }
			return handle, not (setup.uncommitted and setup.uncommitted[delay])
		end,
		now_ns = function() return world.now * 1e9 end,
		cancel = function(handle)
			world.cancelled_timer = handle
			world.cancelled[#world.cancelled + 1] = handle
			return true
		end,
	}
end

--- Records the settings, the page builder and the diagnostics owners.
local function install_stores(world, setup)
	package.loaded["core.fs.adapters.storage"] = {
		get = function() return setup.stored end,
		set = function(key, value)
			if setup.save_refused then return false end
			world.stored[key] = value
			return true
		end,
	}
	package.loaded["settings.engine.scope.script_scope"] = { rewrite_configured = function(path, value)
		world.rewritten = { path, value }
		return not setup.rewrite_refused
	end }
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function() return true end,
		find_entry_by_path = function() return { type = "boolean", default = false } end,
	}
end

--- Records the page builder and the diagnostics owners.
local function install_page_ports(world, setup)
	package.loaded["core.ui.ui.reading_views"] = { track = function(view) world.tracked = view end }
	package.loaded["core.ui.ui.builder"] = {
		build_injected_html = function(dir)
			world.html_dir = dir
			if setup.html_error then error("no page", 0) end
			return setup.html_type or "<page>"
		end,
		window_chrome_steps = function(view, options)
			world.chrome = { view, options }
			if setup.chrome_fails then
				return { { name = "shadow", apply = function() error("nope", 0) end },
					{ name = "level", apply = function() world.second_step = true end } }
			end
			return {}
		end,
		window_title = function(title) return "App " .. title end,
		get_app_geometry = function(id)
			if setup.no_geometry then return nil end
			world.geometry_id = id
			return { width = 401, height = 301 }
		end,
		force_focus = function(view, flag, options) world.focus = { view, flag, options.is_current } end,
	}
end

--- Records the snapshot, share and report owners.
local function install_report_ports(world, setup)
	package.loaded["diagnostics.ui.healthcheck.core"] = {
		DRIVER = "macos",
		config = function()
			return { schema = { share_policy = { notice_key = "notice" } }, redaction = {
				home_placeholder = "~", account_placeholder = "<user>", secret_placeholder = "<secret>",
				email_placeholder = "<email>", foreign_home_markers = {}, shared_profile_names = {},
				path_name_max_words = 3, config_placeholder = "<config>", config_name_placeholder = "<name>",
				config_known_names = {}, min_account_name_length = 3, token_prefixes = {}, bearer_min_length = 8,
				secret_keys = {}, secret_value_min_length = 6,
			} }
		end,
		run = function()
			if setup.report_error then error("no snapshot", 0) end
			return { generated_at = "g", export_revision = 1, sections = { paths = { errors_today = "/logs/errors.log" } } }
		end,
	}
	package.loaded["diagnostics.engine.healthcheck.share"] = { document = function(snapshot, schema, notice)
		world.shared_from = { snapshot, schema, notice }
		return { text = "SHARED", fields = { f = 1 } }
	end }
	package.loaded["diagnostics.ui.healthcheck.report"] = {
		redaction_context = function() return { context = true } end,
		log_path_for_alert = function() return "/alert/path" end,
		alert_window_unavailable = function(id, text, extra)
			if setup.alert_error then error("alert broke", 0) end
			world.alerts[#world.alerts + 1] = { id, text, extra }
		end,
		perform = function(action, paths, documents, context, effects, snapshot, owner)
			world.performed[#world.performed + 1] = { action = action, paths = paths, documents = documents,
				context = context, effects = effects, snapshot = snapshot, owner = owner }
			if setup.perform_error then error("perform broke", 0) end
			if setup.inline then owner.complete(setup.inline) end
			return { cancel = function()
				world.cancels = world.cancels + 1
				if world.on_cancel then world.on_cancel() end
			end }
		end,
	}
end

--- Replaces the native webview, message handler and screen.
local function install_natives(world, setup, hs_stub)
	hs_stub.webview.new = function(frame, options, controller)
		if setup.no_webview then return nil end
		world.windows = world.windows + 1
		world.frame, world.options, world.controller_given = frame, options, controller
		world.view = fake_view(world)
		return world.view
	end
	hs_stub.webview.usercontent.new = function(name)
		if setup.no_controller then return nil end
		world.handler_name = name
		world.controller = { setCallback = function(self, callback)
			if callback == nil then
				world.released = world.released + 1
				if setup.release_error then error("release refused", 0) end
			elseif setup.callback_error then
				error("callback refused", 0)
			end
			world.page = callback
			return self
		end }
		return world.controller
	end
	hs_stub.webview.windowMasks = setup.masks or { titled = 16, closable = 32, resizable = 64 }
	hs_stub.screen.mainScreen = function()
		if setup.bare_screen then return {} end
		return { frame = function() return { x = 100, y = 50, w = 1000, h = 800 } end }
	end
end

--- Loads the real window over recording collaborators.
--- @param setup table Scripted refusals.
--- @param body function(Dialog, world)
function M.with_dialog(setup, body)
	helpers.with_fresh_modules(MODULES, function()
		local world = { setup = setup, logs = {}, timers = {}, scripts = {}, calls = {}, deleted = 0, released = 0,
			alerts = {}, performed = {}, stored = {}, windows = 0, cancels = 0, now = 0, cancelled = {} }
		package.loaded["tests.stubs.hs"] = nil
		local saved_hs = _G.hs
		local hs_stub = require("tests.stubs.hs")
		hs_stub.__reset()
		_G.hs = hs_stub
		install_host_ports(world, setup)
		install_stores(world, setup)
		install_page_ports(world, setup)
		install_report_ports(world, setup)
		install_natives(world, setup, hs_stub)
		local Dialog = require("diagnostics.ui.error_dialog")
		local ok, err = xpcall(body, debug.traceback, Dialog, world)
		_G.hs = saved_hs
		if not ok then error(err, 0) end
	end)
end

function M.fire(world)
	local timers = world.timers
	world.timers = {}
	for _, timer in ipairs(timers) do timer.fn() end
end

function M.logged(world, line)
	for _, entry in ipairs(world.logs) do
		if entry == line then return true end
	end
	return false
end

function M.logged_prefix(world, prefix)
	for _, entry in ipairs(world.logs) do
		if entry:find(prefix, 1, true) == 1 then return true end
	end
	return false
end

function M.messages(world)
	local list = {}
	for _, script in ipairs(world.scripts) do
		local body = script:match("^if%(window%.receiveErrorDialog%)window%.receiveErrorDialog%((.*)%)$")
		if body then list[#list + 1] = Json.decode(body) end
	end
	return list
end

--- Initialises, logs one error and opens its window.
function M.open(Dialog, world, module_name)
	Dialog.init()
	helpers.assert_eq(Dialog.on_error(module_name or "m", "t %s", "t x"), true)
	M.fire(world)
end

return M
