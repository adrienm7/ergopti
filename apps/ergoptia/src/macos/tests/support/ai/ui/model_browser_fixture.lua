--- tests/support/ai/ui/model_browser_fixture.lua

--- ==============================================================================
--- MODULE: Model Browser Window Fixture
--- DESCRIPTION:
--- Loads the real model browser over recording ports: the WebView factory, the
--- deferred scheduler, the central logger, the native usercontent controller
--- and the JSON encoder. The real catalogue projection and timing registry stay
--- in place. Every module and global the fixture replaces is restored.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"ai.ui.model_browser", "core.ui.ui.builder", "core.logger.engine.logger",
	"core.timing.engine.deferred_work", "core.i18n.engine.i18n", "core.fs.engine.paths",
	"ai.engine.local_servers.model_catalogue", "core.ui.adapters.webview_result",
	"ai.adapters.python_interpreter", "hs", "tests.stubs.hs",
}

--- Builds one recording window.
--- @param h table Scenario observations.
--- @return table view
local function new_view(h)
	local view = { scripts = {}, completions = {}, deletes = 0 }
	function view:evaluateJavaScript(code, completion)
		self.scripts[#self.scripts + 1] = code
		self.completions[#self.completions + 1] = completion
		if h.on_script then return h.on_script(self, code) end
		return self
	end
	function view:delete()
		self.deletes = self.deletes + 1
		if h.on_delete then h.on_delete(self) end
	end
	h.views[#h.views + 1] = view
	return view
end

--- Records every log call as "level|module|formatted text".
--- @param h table Scenario observations.
--- @return table logger
local function new_logger(h)
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(module_name, message, ...)
			local line = level .. "|" .. module_name .. "|" .. string.format(message, ...)
			h.logs[#h.logs + 1] = line
			if h.on_log then h.on_log(level, line) end
		end
	end
	logger.callback = function(module_name, label, fn, ...)
		local result = table.pack(pcall(fn, ...))
		if not result[1] then h.logs[#h.logs + 1] = "callback|" .. module_name .. "|" .. label end
		return table.unpack(result, 1, result.n)
	end
	return logger
end

--- Replaces the scheduler and the WebView factory with recorders.
--- @param h table Scenario observations.
local function install_ports(h)
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(delay, callback, label)
			h.deferred[#h.deferred + 1] = { delay = delay, run = callback, label = label }
			return true
		end,
	}
	package.loaded["core.ui.ui.builder"] = {
		build_injected_html = function(dir) h.html_dirs[#h.html_dirs + 1] = dir; return "<html>" end,
		get_app_geometry = function(id) h.geometry_ids[#h.geometry_ids + 1] = id; return h.geometry end,
		get_centered_frame = function(width, height)
			local frame = { w = width, h = height }
			h.frames[#h.frames + 1] = frame
			return frame
		end,
		force_focus = function(view, is_new, lifecycle)
			h.focus[#h.focus + 1] = { view = view, is_new = is_new, lifecycle = lifecycle }
			if h.on_focus then h.on_focus() end
		end,
		open_http_url = function(url) h.urls[#h.urls + 1] = url; return h.url_accepts end,
		show_webview = function(options)
			h.options[#h.options + 1] = options
			if h.show then return h.show(options, new_view) end
			local view = new_view(h)
			assert(options.on_webview_created(view) == true)
			return view
		end,
	}
end

--- Builds the recording usercontent controller and JSON encoder.
--- @param h table Scenario observations.
--- @return table hs_overrides
local function native_ports(h)
	return {
		webview = { usercontent = { new = function(name)
			if h.new_controller then return h.new_controller(name) end
			local controller = { name = name, unbinds = 0 }
			function controller:setCallback(callback)
				if callback == nil then
					self.unbinds = self.unbinds + 1
					if h.on_unbind then return h.on_unbind(self) end
				else
					self.receive = callback
					if h.on_bind then return h.on_bind(self) end
				end
				return self
			end
			h.controllers[#h.controllers + 1] = controller
			return controller
		end } },
		json = { encode = function(value)
			if h.encode then return h.encode(value) end
			h.encoded[#h.encoded + 1] = value
			return "J" .. #h.encoded
		end },
	}
end

--- Adds the message delivery and log probes a scenario reads.
--- @param h table Scenario observations.
local function attach_probes(h)
	--- Delivers one page message through the latest controller.
	function h.post(body) return h.controllers[#h.controllers].receive({ body = body }) end
	--- A context whose payload names itself and counts its builds.
	function h.context(name, extra)
		local context = { active_backend = "mlx", builds = 0 }
		context.build_payload = function()
			context.builds = context.builds + 1
			return { backend = name, models = {} }
		end
		for key, value in pairs(extra or {}) do context[key] = value end
		return context
	end
	--- Returns the last deferred job carrying a label.
	function h.job(label)
		for index = #h.deferred, 1, -1 do
			if h.deferred[index].label == label then return h.deferred[index] end
		end
	end
	--- Counts the log lines equal to one expected line.
	function h.logged(line)
		local count = 0
		for _, got in ipairs(h.logs) do if got == line then count = count + 1 end end
		return count
	end
end

--- Runs one scenario against a freshly loaded browser.
--- @param scenario function Receives (browser, h).
return function(scenario)
	helpers.with_stub_scope(OWNED, function()
		local h = {
			logs = {}, views = {}, options = {}, deferred = {}, encoded = {}, controllers = {},
			focus = {}, urls = {}, html_dirs = {}, geometry_ids = {}, frames = {},
			geometry = { width = 880, height = 560 }, url_accepts = true,
		}
		package.loaded["core.logger.engine.logger"] = new_logger(h)
		install_ports(h)
		local browser = helpers.load_with_stubs("ai.ui.model_browser", native_ports(h))
		attach_probes(h)
		scenario(browser, h)
	end)
end
