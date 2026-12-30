--- tests/support/hotstrings/personal_info_fixture.lua

--- ==============================================================================
--- MODULE: Personal Information Editor Test Fixture
--- DESCRIPTION:
--- The real editor over recorded native boundaries, restored after each call.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "core.i18n.engine.i18n", "core.fs.engine.paths",
	"core.timing.engine.deferred_work", "core.ui.ui.builder", "core.ui.engine.dialog_util",
	"hotstrings.ui.personal_info_editor" }

local function doubles(world)
	local function record(list)
		return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
	end
	package.loaded["core.logger.engine.logger"] = { debug = record(world.debugged), info = record(world.infos),
		warn = function() end, error = record(world.errors) }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/virtual/" .. path end }
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		world.deferred[#world.deferred + 1] = { delay = delay, fn = fn, label = label }
		return world.schedule_refused ~= true
	end }
	package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
		if world.alert_fails then error("no screen") end
		world.alerts[#world.alerts + 1] = { ... }
	end }
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function(id) world.asked = id; return world.geometry end,
		get_centered_frame = function(w, h) return { w = w, h = h } end,
		force_focus = function(view, raise, options)
			world.focused[#world.focused + 1] = view
			world.raised = raise
			world.focus_current = options.is_current
		end,
		show_webview = function(options)
			if world.show == "raise" then error("factory") end
			if world.show == "nil" then return nil end
			world.options[#world.options + 1] = options
			local view = { deletes = 0, scripts = {} }
			function view.delete(self)
				self.deletes = self.deletes + 1
				if world.refuse_delete then error("refused") end
			end
			function view.evaluateJavaScript(self, script, done)
				self.scripts[#self.scripts + 1] = script
				world.completion = done
				if world.evaluate == "raise" then error("private value") end
				if world.evaluate == "refuse" then return nil end
				return self
			end
			world.views[#world.views + 1] = view
			options.on_webview_created(view)
			if world.close_during_show then options.on_close() end
			return view
		end,
	}
end

local function with_editor(run)
	helpers.with_fresh_modules(MODULES, function()
		local world = { errors = {}, deferred = {}, alerts = {}, focused = {}, views = {}, options = {},
			callbacks = {}, saved = {}, releases = 0, debugged = {}, infos = {}, geometry = { width = 600, height = 500 },
			screen = { w = 2000, h = 1000 } }
		doubles(world)
		local saved_hs = _G.hs
		_G.hs = { json = { encode = function(value)
				world.payload = value
				if world.on_encode then world.on_encode() end
				if world.encode == "raise" then error("private") end
				if world.encode == "nil" then return nil end
				return "PAYLOAD"
			end },
			webview = { windowMasks = {}, usercontent = { new = function(name)
				world.bridge = name
				return { setCallback = function(_, callback)
					if callback then world.callbacks[#world.callbacks + 1] = callback
					else
						world.releases = world.releases + 1
						if world.on_release then world.on_release() end
						if world.refuse_release then error("refused") end
					end
				end }
			end } },
			screen = { mainScreen = function()
				if not world.screen then return nil end
				return { frame = function() return world.screen end }
			end } }
		local ok, err = xpcall(function()
			world.editor = require("hotstrings.ui.personal_info_editor")
			function world.open(info)
				return world.editor.open(info, function(values)
					world.saved[#world.saved + 1] = values
					if world.on_save then return world.on_save() end
					return true
				end)
			end
			function world.send(body, index) world.callbacks[index or #world.callbacks]({ body = body }) end
			run(world)
		end, debug.traceback)
		_G.hs = saved_hs
		if not ok then error(err, 0) end
	end)
end

return { with_editor = with_editor }
