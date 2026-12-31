--- tests/support/diagnostics/metrics_apps_page_world.lua

--- ==============================================================================
--- MODULE: Metrics Apps Page Probe World
--- DESCRIPTION:
--- Controlled ports for the native MetricsApps page probe: a virtual clock, one
--- page window, its script controller and a product scheduler. A test runs the
--- whole probe and breaks one answer at a time. No page is rendered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.diagnostics.controlled_ports")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text._generated.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local SCRIPT = repo .. "/" .. ids.tools .. "/diagnostics/macos/windows/macos_metrics_apps_page.lua"

local M = {}

M.ROOT = "/pure-controls/driver"
M.drain = Ports.drain

local schedule = Ports.timer

--- Keeps one value behind an opaque text, as a native JSON codec would.
local function seal(world, value)
	-- Serialization is a copy: a later change of the table does not reach the page.
	local function copy(item)
		if type(item) ~= "table" then return item end
		local out = {}
		for key, entry in pairs(item) do out[key] = copy(entry) end
		return out
	end
	world.sealed[#world.sealed + 1] = copy(value)
	return "json-" .. #world.sealed
end

--- Names the step one evaluated script belongs to.
local function step_of(world, code)
	if code:find(world.config.readiness_query, 1, true) and code:find("dependencies", 1, true) then
		return "readiness"
	end
	if code:find("installed:true", 1, true) then return "observer" end
	if code:find("clicked:true", 1, true) then return "click" end
	world.operations = world.operations + 1
	return "operation"
end

local function default_reply(step)
	if step == "readiness" then return { data = "function", categories = "function" } end
	if step == "observer" then return { installed = true } end
	if step == "click" then return { clicked = true } end
	return { applied = true, snapshot = {} }
end

--- Builds the page window and its controller.
local function page(world)
	local methods = {}
	function methods.evaluateJavaScript(self, code, completed)
		local step = step_of(world, code)
		world.scripts[#world.scripts + 1] = code
		local reply = world.fault("evaluation", step, world.operations) or {}
		if reply.silent then return reply.ack or self end
		local value = reply.value
		if value == nil then value = seal(world, reply.decoded or default_reply(step)) end
		local failure = reply.failure or { code = 0 }
		local function complete()
			completed(value, failure)
			if step == "click" then
				schedule(world, world.fault("delay", "message") or 0.01, function() M.message(world) end)
			end
		end
		world.completions[#world.completions + 1] = complete
		schedule(world, world.fault("delay", step) or 0.01, complete)
		return reply.ack or self
	end
	function methods.hide(self)
		world.hides = (world.hides or 0) + 1
		local answer = world.fault("hide")
		if answer ~= nil then return answer end
		world.visible = false
		return self
	end
	function methods.isVisible() return world.visible end
	function methods.delete()
		if world.fault("delete") then return end
		-- A closing window reports it to the factory, as the product does.
		world.options.on_close()
		debug.setmetatable(world.view, nil)
	end
	function methods.deleteOnClose() return world.fault("delete_on_close") or false end
	function methods.allowNewWindows() return world.fault("new_windows") or false end
	function methods.windowCallback() end
	world.view_methods = methods
	return methods
end

--- Delivers the category edit the page posts after the click.
function M.message(world)
	local message = { name = "metrics_apps_bridge", webView = world.view, frameInfo = { mainFrame = true },
		body = { action = "edit", app = "Editor", cat = "constructor", score = 0 } }
	local sent = world.fault("message", message)
	if sent == false then return end
	world.callback(sent or message)
end

--- Builds the Hammerspoon namespace.
local function hammerspoon(world)
	local controllers = {}
	function controllers.setCallback(self, callback)
		if not callback then world.detaches = (world.detaches or 0) + 1 end
		local answer = world.fault("set_callback", callback)
		if answer ~= nil then return answer end
		world.callback_bound = callback ~= nil
		if callback then world.callback = callback end
		return self
	end
	world.controller_methods = controllers
	local views = page(world)
	local hs = { processInfo = { version = "1.2.3", processID = 55, arch = "arm64" } }
	hs.screen = { mainScreen = function()
		if world.fault("screen") then return nil end
		return { frame = function() return world.fault("frame") or { x = 10, y = 20, w = 1600, h = 1000 } end }
	end }
	hs.webview = {
		new = Ports.native(function() return Ports.userdata(views) end),
		usercontent = { new = Ports.native(function(name)
			assert(name == "metrics_apps_bridge", "foreign controller name")
			world.controller = Ports.userdata(controllers)
			return world.controller
		end) },
	}
	hs.getObjectMetatable = function(name)
		assert(name == "hs.webview" or name == "hs.webview.usercontent", "foreign metatable " .. name)
		return name == "hs.webview" and views or controllers
	end
	hs.inspect = function(value) return "inspected " .. type(value) end
	hs.timer = {
		doAfter = function(delay, callback)
			if world.fault("timer", delay) then return nil end
			return schedule(world, delay, callback)
		end,
		absoluteTime = function() return world.fault("time") or (world.clock + 10) * 1e9 end,
	}
	hs.json = {
		encode = function(value)
			local answer = world.fault("encode", value)
			if answer ~= nil then return answer or nil end
			return seal(world, value)
		end,
		decode = function(text) return world.sealed[tonumber(text:match("^json%-(%d+)$"))] end,
	}
	return hs
end

--- Loads a wrapper whose source is a chosen production file name.
local function owned(source, implementation)
	return assert(load("local f = ... return function(...) return (f(...)) end", "@" .. source))(implementation)
end

--- Builds the factory double.
local function show_webview(world, options)
	world.options = options
	local view = world.env.hs.webview.new()
	world.view, world.visible = view, true
	assert(options.on_webview_created(view) == true, "factory publication refused")
	schedule(world, world.fault("delay", "navigation") or 0.01, function()
		for _, action in ipairs(world.fault("navigation") or { "didFinishNavigation" }) do
			assert(options.on_navigation(action, view) == true, "navigation refused")
		end
	end)
	world.fault("shown", options)
	return world.fault("created") or view
end

--- Loads the actual probe and starts it.
--- @param faults table|nil Named hooks changing one answer.
--- @return table world Receipt and ports; `drain` runs its clock.
function M.start(faults)
	local world = { faults = faults or {}, clock = 0, queue = {}, sealed = {}, scripts = {}, operations = 0,
		completions = {}, privacy = {}, locales = {} }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
	end
	world.config = { production_root = M.ROOT, expected_version = "1.2.3", nonce = "nonce-1",
		source_revision = "rev-1", source_manifest_digest = "digest-1",
		readiness_query = "typeof window.publishMetricsAppsData" }
	local env = setmetatable({}, { __index = _G })
	world.env, env._G = env, env
	env.hs = hammerspoon(world)
	env.package = { path = "kept" }
	env.io = Ports.policy_io(world)
	local modules = {
		["core.logger.engine.logger"] = { initialize_privacy = function(raw) world.privacy[#world.privacy + 1] = raw end },
		["core.ui.ui.builder"] = { show_webview = owned(world.fault("source") or M.ROOT .. "/macos/core/ui/ui/builder.lua",
			function(options) return show_webview(world, options) end) },
		["core.events.timer_scheduler"] = { activeCount = function() return world.fault("count") or 0 end },
		["core.ui.adapters.webview_result"] = { is_error = function(failure) return failure.code ~= 0 end },
		["core.i18n.engine.i18n"] = { init = function() world.translated = true end,
			set_locale_no_reload = function(locale) world.locales[#world.locales + 1] = locale end },
	}
	env.require = function(name)
		if name == "hs.json" then return env.hs.json end
		if name == "hs.webview" then return world.fault("webview_module") or env.hs.webview end
		return assert(modules[name], "unexpected module " .. name)
	end
	world.fault("prepare", env)
	local probe = assert(loadfile(SCRIPT, "t", env))()
	world.state = probe.run(world.fault("config", world.config) or world.config,
		world.fault("done") or function(receipt, evaluations, raw_message)
			assert(world.receipt == nil, "a second receipt was published")
			world.receipt, world.evaluations, world.raw_message = receipt, evaluations, raw_message
		end)
	return world
end

return M
