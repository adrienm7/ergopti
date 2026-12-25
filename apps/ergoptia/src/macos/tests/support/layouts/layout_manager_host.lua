--- tests/support/layouts/layout_manager_host.lua

--- ==============================================================================
--- MODULE: Layout Manager Host Fixture
--- DESCRIPTION:
--- Loads layouts/ui/layout_manager over recorded owners: the message channel
--- pool, the WebView factory, the shared bridge (which only keeps the
--- collaborators it is handed) and the deferred work. Each owner can be told to
--- refuse, so a suite drives every outcome of the host without a window.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAMES = {
	"layouts.ui.layout_manager",
	"layouts.engine.manager_bridge",
	"core.logger.engine.logger",
	"core.fs.engine.paths",
	"core.fs.adapters.file_system",
	"core.i18n.engine.i18n",
	"core.ui.ui.builder",
	"core.ui.ui.webview_controller_pool",
	"core.ui.engine.dialog_util",
	"core.timing.engine.deferred_work",
	"core.timing.engine.timings",
	"layouts.engine.registry.registry",
	"layouts.engine.composer.source_store",
	"metrics.engine.view.studio_ngrams",
	"metrics.engine.journal.log_manager",
	"metrics.engine.reader.sqlite_reader",
	"metrics.engine.reader.export",
	"metrics.engine.studio_snapshot",
	"hotstrings.engine.catalogue.studio_ports",
	"keyboard.engine.layers.nav_layer_save",
}

--- A recorded WebView. It refuses its scripts or its deletion on demand.
local function new_view(world)
	local view = { scripts = {}, deletions = 0 }
	view.evaluateJavaScript = function(self, script)
		if world.refuse.script then error("page gone") end
		self.scripts[#self.scripts + 1] = script
	end
	view.delete = function(self)
		self.deletions = self.deletions + 1
		if world.on_delete then world.on_delete() end
		-- A native window loses its methods' table once the system consumed it.
		if world.consume then setmetatable(self, nil) end
		if world.refuse.delete == "throw" then error("native delete refused") end
		if world.refuse.delete then return false end
	end
	world.views[#world.views + 1] = view
	if world.native_like then setmetatable(view, {}) end
	return view
end

--- The message channel pool, recording each lease it hands out.
local function pool(world)
	return { new = function(native_new)
		world.native_new = native_new
		return {
			reserve = function(role)
				if world.refuse.reserve then return nil, "no controller" end
				local lease = { role = role, released = 0 }
				world.leases[#world.leases + 1] = lease
				return lease, { lease = lease }
			end,
			bind = function(lease, receiver)
				if world.refuse.bind then return false, "not bound" end
				lease.receiver = receiver
				return true
			end,
			attach = function(lease, view)
				if world.refuse.attach then return false end
				lease.view = view
				return true
			end,
			commit = function(lease)
				if world.refuse.commit then return false end
				lease.committed = true
				return true
			end,
			release = function(lease)
				if world.refuse.release then return false, "still active" end
				lease.released = lease.released + 1
				return true
			end,
		}
	end }
end

local function builder(world)
	return {
		get_app_geometry = function(id)
			world.geometry = id
			if world.refuse.geometry then return nil end
			return { id = id }
		end,
		get_app_frame = function(geometry) return { geometry = geometry } end,
		force_focus = function(view, minimized, lifecycle)
			world.focused, world.focus_minimized, world.focus_owner = view, minimized, lifecycle.is_current
			return world.focus_result
		end,
		open_http_url = function(url) world.urls[#world.urls + 1] = url end,
		show_webview = function(options)
			world.options = options
			if world.during_show then world.during_show(options) end
			if world.refuse.show == "throw" then error("native factory raised") end
			if world.refuse.show == "nothing" then return nil end
			local view = new_view(world)
			if options.on_webview_created(view) ~= true then return nil end
			if world.refuse.show == "after" then return nil end
			if world.refuse.show == "another" then return new_view(world) end
			return view
		end,
	}
end

--- The shared bridge: keeps the collaborators, answers as `world.answer` says.
local function bridge(world)
	return {
		page_strings = function(path, read, translate)
			world.strings_path = path
			return { read = read(path), title = translate("page.key") }
		end,
		new = function(deps)
			local controller = { messages = {}, shown_tab = 0, shown_nav = 0, deps = deps }
			controller.on_message = function(payload)
				controller.messages[#controller.messages + 1] = payload
				if world.raise then error("bridge failed") end
				return world.answer
			end
			controller.show_tab = function() controller.shown_tab = controller.shown_tab + 1 end
			controller.show_nav = function() controller.shown_nav = controller.shown_nav + 1 end
			world.controllers[#world.controllers + 1] = controller
			return controller
		end,
	}
end

local function install(world)
	local logger = helpers.make_logger_stub()
	logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
	logger.debug = function(_, message) world.debugs[#world.debugs + 1] = message end
	for _, level in ipairs({ "start", "success", "info", "warn" }) do
		logger[level] = function() world.told[level] = (world.told[level] or 0) + 1 end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end }
	package.loaded["core.fs.adapters.file_system"] = {
		read = function(path) return world.files[path] end,
		path_status = function(path) return world.files[path] and "present" or "absent" end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "t:" .. key end }
	package.loaded["core.ui.ui.builder"] = builder(world)
	package.loaded["core.ui.ui.webview_controller_pool"] = pool(world)
	package.loaded["layouts.engine.manager_bridge"] = bridge(world)
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, run, name)
		world.deferred[#world.deferred + 1] = { delay = delay, run = run, name = name }
		return true
	end }
	package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
		return section == "ui" and key == "ui_handoff_ms" and 7 or 0
	end }
end

--- Runs `run` with a freshly loaded host.
--- @param run function run(host, world)
function M.with_host(run)
	helpers.with_stub_scope(NAMES, function()
		local world = { views = {}, leases = {}, controllers = {}, deferred = {}, errors = {}, debugs = {}, told = {},
			urls = {}, files = {}, refuse = {}, focus_result = true, answer = "answered" }
		install(world)
		local previous = _G.hs
		_G.hs = setmetatable({ webview = {
			windowMasks = { titled = 16, closable = 32, resizable = 64 },
			usercontent = { new = function(name) return { name = name } end },
		} }, { __index = previous })
		local ok, detail = xpcall(function() run(require("layouts.ui.layout_manager"), world) end, debug.traceback)
		_G.hs = previous
		if not ok then error(detail, 0) end
	end)
end

return M
