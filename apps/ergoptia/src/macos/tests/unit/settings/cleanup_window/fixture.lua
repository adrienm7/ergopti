--- tests/unit/settings/cleanup_window/fixture.lua

--- ==============================================================================
--- MODULE: Configuration Cleanup Window Fixture
--- DESCRIPTION:
--- A fresh cleanup host over recording native ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "settings.ui.cleanup", "core.logger.engine.logger", "core.ui.ui.builder",
	"settings.engine.migration.cleanup_session", "core.ui.adapters.webview_result",
	"core.ui.adapters.webview_channel", "core.fs.engine.paths" }

local SCOPE = "config_cleanup"
local OPEN_FAILED = "^Configuration cleanup window could not open: "

--- Fakes the window builder and the views it hands out.
local function install_builder(world)
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function(id) world.geometry_id = id; return world.geometry end,
		force_focus = function(view, flag, options)
			world.focuses[#world.focuses + 1] = { view = view, flag = flag, options = options }
			return world.focus_result
		end,
		show_webview = function(options)
			world.shown[#world.shown + 1] = options
			if world.show then return world.show(options) end
			local view = world.new_view()
			if options.on_webview_created(view) ~= true then return nil end
			return view
		end,
	}
	world.new_view = function()
		local view = { id = #world.views + 1 }
		function view:evaluateJavaScript(code, done)
			world.scripts[#world.scripts + 1] = { view = self, code = code, done = done }
			if world.evaluate then return world.evaluate(self, code, done) end
			return self
		end
		world.views[#world.views + 1] = view
		return view
	end
end

--- Fakes the hs global the cleanup host reads.
local function install_hs(world)
	_G.hs = {
		json = { encode = function(state)
			world.encodes[#world.encodes + 1] = state
			if world.encode then return world.encode(state) end
			return world.encoded or '{"ok":true}'
		end },
		screen = { mainScreen = function()
			if world.screen == false then return nil end
			return { frame = function() return world.screen end }
		end },
		webview = {
			windowMasks = { titled = 1, closable = 2, resizable = 8 },
			usercontent = { new = function(name)
				world.bridge_name = name
				if world.no_bridge then return nil end
				local bridge = {}
				function bridge:setCallback(callback)
					world.bridge = callback
					return world.set_callback_result
				end
				world.bridges[#world.bridges + 1] = bridge
				return bridge
			end },
		},
	}
end

--- Runs a scenario against a fresh host over recording native ports.
--- @param scenario function fn(host, world)
local function with_host(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local original_hs = rawget(_G, "hs")
		local world = { lines = {}, views = {}, scripts = {}, releases = {}, sessions = {}, focuses = {},
			bridges = {}, shown = {}, release_result = true, screen = { x = 100, y = 50, w = 1000, h = 700 },
			geometry = { width = 600, height = 400 }, encodes = {} }
		local logger = {}
		for _, level in ipairs({ "error", "info", "start", "success" }) do
			logger[level] = function(scope, text, ...)
				world.lines[#world.lines + 1] = { level, scope, string.format(text, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		install_builder(world)
		package.loaded["settings.engine.migration.cleanup_session"] = { new = function(options)
			local session = { options = options, requests = {}, closed = 0 }
			function session:handle(payload)
				self.requests[#self.requests + 1] = { payload = payload }
				if world.handle then return world.handle(payload) end
				return nil
			end
			function session:close() self.closed = self.closed + 1 end
			world.sessions[#world.sessions + 1] = session
			return session
		end }
		package.loaded["core.ui.adapters.webview_result"] = { is_error = function(value) return value == "script-failed" end }
		package.loaded["core.ui.adapters.webview_channel"] = { release = function(owner)
			world.releases[#world.releases + 1] = owner or "nothing"
			return world.release_result
		end }
		package.loaded["core.fs.engine.paths"] = { shared = function(rel) return "/shared/" .. rel end }
		install_hs(world)
		local ok, failure = xpcall(function() scenario(require("settings.ui.cleanup"), world) end, debug.traceback)
		_G.hs = original_hs
		if not ok then error(failure, 0) end
	end)
end

--- Messages of one level.
local function messages(world, level)
	local out = {}
	for _, line in ipairs(world.lines) do
		if line[1] == level then out[#out + 1] = line[3] end
	end
	return out
end

--- Sends one bridge request answered with a given session state.
local function request(world, payload, state)
	world.handle = function() return state end
	world.bridge({ body = payload })
end

return {
	SCOPE = SCOPE,
	OPEN_FAILED = OPEN_FAILED,
	with_host = with_host,
	messages = messages,
	request = request,
}
