--- tests/support/shortcuts/action_picker_window_fixture.lua

--- ==============================================================================
--- MODULE: Action Picker Window Fixture
--- DESCRIPTION:
--- Runs the real action picker over a window factory, a script-message bridge
--- and discovery adapters that record what the page and the user receive.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"shortcuts.ui.action_picker", "core.ui.ui.webview_controller_pool", "core.ui.ui.builder",
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.fs.engine.paths", "core.timing.engine.timings",
	"core.text.engine.json", "apps.engine.program_provider_picker", "core.process.adapters.program_providers",
	"shortcuts.adapters.apple_shortcuts_native", "shortcuts.engine.actions.picker_sections",
	"shortcuts.engine.workflows", "menu.engine.manifest_menu", "menu.ui.init", "menu.engine.item_ref",
	"shortcuts.ui.menu.utils", "shortcuts.ui.menu.user_workflows",
}

--- Builds the native-shaped bridge constructor.
local function install_bridge(h)
	return function(name)
		if h.controller_fails then return nil end
		local controller = { name = name }
		function controller:setCallback(callback)
			if callback == nil and h.release_refused then return false end
			if callback ~= nil and h.bind_refused then return false end
			h.receiver = callback
			return self
		end
		h.controllers[#h.controllers + 1] = controller
		return controller
	end
end

--- Builds one window that records its scripts and obeys the close controls.
local function new_view(h, options)
	local view = { options = options, evaluations = {}, completions = {}, deleted = false }
	function view:evaluateJavaScript(script, completion)
		self.evaluations[#self.evaluations + 1] = script
		self.completions[#self.completions + 1] = completion
		if h.on_evaluate then h.on_evaluate(script) end
		if h.eval_mode == "throw" then error("native evaluation raised") end
		if h.eval_mode == "refuse" then return nil end
		return self
	end
	function view:delete()
		if h.delete_mode == "throw" then error("native delete raised") end
		if h.delete_mode == "refuse" then return false end
		self.deletes = (self.deletes or 0) + 1
		self.deleted = true
		if options.on_close then options.on_close() end
		if h.delete_mode == "close_then_throw" then error("native delete raised after closing") end
	end
	return view
end

--- Builds the window factory with its presentation owners.
local function builder(h)
	return {
		get_app_geometry = function(app)
			h.geometry_app = app
			if h.no_geometry then return nil end
			return { width = 640, height = 480 }
		end,
		get_centered_frame = function(width, height) return { x = 1, y = 2, w = width, h = height } end,
		show_webview = function(options)
			if h.factory_refuses then return nil end
			local view = new_view(h, options)
			h.views[#h.views + 1] = view
			if h.on_show then h.on_show(view) end
			return view
		end,
		prepare_app_presentation = function(app, id)
			h.prepared[#h.prepared + 1] = { app = app, id = id }
			if h.on_prepare then h.on_prepare() end
			if h.receipt == false then return nil end
			return h.receipt
		end,
		prepare_app_contextual_title = function(app, id, suffix)
			h.prepared[#h.prepared + 1] = { app = app, id = id, suffix = suffix }
			return h.receipt or nil
		end,
		presentation_fields = function(receipt)
			assert(receipt == h.receipt, "foreign receipt")
			if h.on_fields then h.on_fields() end
			return h.fields[1], h.fields[2]
		end,
		presentation_current = function()
			h.current_checks = h.current_checks + 1
			if h.current_hook then h.current_hook(h.current_checks) end
			return h.current
		end,
	}
end

--- Builds the observations and the controls of one case.
local function new_host()
	return {
		views = {}, controllers = {}, logs = {}, prepared = {}, workflows = {}, providers = {},
		receipt = { "receipt" }, fields = { "Declared title", "Declared label" }, current = true,
		current_checks = 0, invalidations = 0, discoveries = 0, workflow_reads = 0,
	}
end

--- Installs every stand-in the picker requires.
local function install(h)
	local Json = require("core.text.engine.json")
	package.loaded["core.logger.engine.logger"] = setmetatable({
		callback = function(module, _, callback, ...)
			h.callback_module = module
			return pcall(callback, ...)
		end,
	}, { __index = function(_, level)
		return function(module, message, ...)
			h.logs[#h.logs + 1] = { level = level, module = module, text = string.format(message, ...) }
		end
	end })
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		if not h.no_shared then return "/shared/" .. relative end
	end }
	helpers.provide_timings()
	package.loaded["core.process.adapters.program_providers"] = { create = function()
		return {
			discover = function()
				h.discoveries = h.discoveries + 1
				if h.on_discover then h.on_discover() end
				return h.inventory or { choices = {} }
			end,
			resolve = function(key, arguments)
				h.resolved = { key = key, arguments = arguments }
				if h.on_resolve then h.on_resolve() end
				return h.resolution
			end,
			invalidate = function() h.invalidations = h.invalidations + 1; return true end,
		}
	end }
	package.loaded["shortcuts.adapters.apple_shortcuts_native"] = { create = function()
		return {
			discover = function(deliver) h.deliver_automation = deliver; return true end,
			invalidate = function() return true end,
		}
	end }
	package.loaded["shortcuts.engine.workflows"] = { choices = function()
		h.workflow_reads = h.workflow_reads + 1
		return h.workflows
	end }
	package.loaded["menu.ui.init"] = { published_tree = function() return h.tree end }
	package.loaded["menu.engine.manifest_menu"] = { row_ref = "row_ref", resolve_menu_ref = "resolve_ref" }
	package.loaded["menu.engine.item_ref"] = { picker_tree = function(tree, ref, resolve)
		h.tree_request = { tree = tree, ref = ref, resolve = resolve }
		return h.menu_nodes or {}
	end }
	package.loaded["shortcuts.ui.menu.utils"] = { program_assignment_reason = function(value)
		h.checked_program = value
		if h.on_reason then return h.on_reason(value) end
		return h.program_reason
	end }
	package.loaded["shortcuts.ui.menu.user_workflows"] = { open = function(options) h.editor = options end }
	package.loaded["core.ui.ui.builder"] = builder(h)
	_G.hs = { webview = { usercontent = { new = install_bridge(h) } }, json = { encode = function(value)
		if h.encode_mode == "throw" then error("native encoder refused") end
		if h.encode_mode == "number" then return 3 end
		if h.on_encode then h.on_encode() end
		h.encoded[#h.encoded + 1] = value
		return Json.encode(value)
	end } }
end

--- Runs one case over a fresh picker and restores every module and global.
--- @param body function body(picker, h)
--- @param setup function|nil setup(h), run before the picker is loaded.
return function(body, setup)
	local h = new_host()
	if setup then setup(h) end
	h.encoded = {}
	return helpers.with_stub_scope(OWNED, function()
		local previous_hs = _G.hs
		install(h)
		local picker = require("shortcuts.ui.action_picker")
		function h.open(opts, callback)
			return picker.open(opts or { title = "Pick", items = {} }, callback or function(...)
				h.confirmed = h.confirmed or {}
				h.confirmed[#h.confirmed + 1] = { ... }
				return true
			end)
		end
		--- Posts one page message, through the bridge the newest window uses.
		function h.post(body_value, view)
			view = view or h.views[#h.views]
			local receiver = h.receiver
			if receiver then receiver({ name = "action_picker_bridge", webView = view, body = body_value }) end
		end
		--- The payload the newest page was initialized with.
		function h.init()
			h.post({ action = "ready" })
			return h.encoded[#h.encoded]
		end
		function h.logged(level, text)
			for _, record in ipairs(h.logs) do
				if record.level == level and record.module == "action_picker" and record.text:find(text, 1, true) then
					return true
				end
			end
			return false
		end
		local ok, failure = xpcall(function() body(picker, h) end, debug.traceback)
		_G.hs = previous_hs
		if not ok then error(failure, 0) end
	end)
end
