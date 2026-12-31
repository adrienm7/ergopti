--- tests/support/diagnostics/native_pool_world.lua

--- ==============================================================================
--- MODULE: Native Pool Probe World
--- DESCRIPTION:
--- Controlled ports for the three WebView pool probes: a virtual clock, one
--- pooled controller, closed-file userdata standing for windows, and a product
--- host, scheduler and observer the probe treats as the frozen production ones.
--- A test runs a whole probe and breaks one answer at a time. Nothing here is
--- native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.diagnostics.controlled_ports")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text._generated.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local FOLDER = repo .. "/" .. ids.tools .. "/diagnostics/macos/windows/"

local M = {}

M.ROOT = "/pure-controls/driver"

M.KINDS = {
	layout = { script = "macos_layout_manager_pool", host = "layouts.ui.layout_manager",
		source = "/macos/layouts/ui/layout_manager/init.lua", method = "open" },
	permission = { script = "macos_permission_dialog_pool", host = "onboarding.ui.permission_dialog",
		source = "/macos/onboarding/ui/permission_dialog/init.lua", method = "show" },
	picker = { script = "macos_action_picker_pool", host = "shortcuts.ui.action_picker",
		source = "/macos/shortcuts/ui/action_picker/init.lua", method = "open" },
}

--- Loads a wrapper whose source is a chosen production file name.
local function owned(source, implementation)
	return assert(load("local f = ... return function(...) return (f(...)) end", "@" .. source))(implementation)
end

--- Full collections that settle a world: a finalizer may release a value the next one frees.
local SETTLING_COLLECTIONS = 4

--- Ports a probe asks at each poll of its deadline; asking them releases nothing.
local QUIET_PORTS = { timer = true, swallow = true, time = true, count = true, is_open = true }

--- Marks that something may have become free since the last collection.
local function stir(world) world.collections_left = SETTLING_COLLECTIONS end

--- The collection a probe asks for twice at each poll, 700 times until its deadline.
--- Once the world is settled another one frees nothing, and costs the whole heap of
--- the suite: these files took 17 of its 40 minutes.
local function collector(world)
	return function(option)
		assert(option == "collect", "foreign collection option " .. tostring(option))
		if world.collections_left == 0 then return 0 end
		world.collections_left = world.collections_left - 1
		return collectgarbage("collect")
	end
end

--- Queues what the native side or the product does later.
local function schedule(world, delay, callback)
	return Ports.timer(world, delay, function() stir(world); callback() end)
end

M.drain = Ports.drain

--- Answers one evaluation later, unless a fault changes or swallows it.
local function answer(world, step, value, completed, effect)
	local altered = world.fault("evaluation", step)
	local failure = { code = 0 }
	if altered then
		if altered.silent then return end
		value, failure = altered.value, altered.failure or failure
	end
	world.completions[#world.completions + 1] = function() completed(value, failure) end
	if effect and not altered then schedule(world, world.fault("delay", "effect") or 0.01, effect) end
	schedule(world, world.fault("delay", step) or 0.01, function() completed(value, failure) end)
end

--- Releases everything one window owned, as the product does on close.
local function retire(world, session)
	if world.fault("retire", session) then return end
	session.open = false
	if world.current == session then world.current = nil end
	if session.on_closed then session.on_closed() end
	local view = session.view
	session.receiver, session.domain, session.callback, session.on_closed, session.view = nil, nil, nil, nil, nil
	debug.setmetatable(view, nil)
	world.fault("retired", session)
end

--- Builds the methods every controlled window shares.
local function window_methods(world)
	local methods = {}
	function methods.hswindow(self)
		local session = world.sessions_by_view[self]
		local window = {}
		function window.id() return world.fault("window_id", session) or session.number end
		function window.application()
			return { pid = function() return world.fault("window_pid", session) or world.pid end }
		end
		function window.close()
			local reply = world.fault("close", session)
			if reply ~= nil then return reply end
			schedule(world, 0.02, function() retire(world, session) end)
			return true
		end
		return window
	end
	function methods.deleteOnClose(self)
		return world.fault("delete_on_close", world.sessions_by_view[self]) or false
	end
	function methods.allowNewWindows(self)
		return world.fault("new_windows", world.sessions_by_view[self]) or false
	end
	function methods.isVisible(self) return world.fault("hidden", world.sessions_by_view[self]) == nil end
	function methods.windowCallback() end
	function methods.delete() error("a probe must never delete a product window") end
	function methods.evaluateJavaScript(self, script, completed)
		local session = world.sessions_by_view[self]
		world.scripts[#world.scripts + 1] = script
		if script:find("isConfirmable(", 1, true) or script:sub(1, 8) == "Boolean(" then
			answer(world, "ready", true, completed)
		elseif script:find("button.click()", 1, true) then
			answer(world, "click", true, completed, function()
				if world.kind == "layout" then session.receiver("refresh") else session.receiver("settings") end
			end)
		else
			error("unexpected page script: " .. script)
		end
	end
	return methods
end

--- Creates one window and the session the product keeps for it.
local function open_session(world, spec)
	local view = world.fault("view", #world.sessions + 1) or world.env.hs.webview.new()
	local session = { view = view, number = #world.sessions + 101, open = true,
		phase = #world.sessions == 0 and "a" or "b" }
	session.controller = world.fault("controller", session) or world.controller
	world.sessions[#world.sessions + 1] = session
	world.sessions_by_view[view] = session
	world.current = session
	world.product_timers = world.product_timers + 1
	-- The product's own opening timer retires while the window stays open.
	schedule(world, 0.01, function() world.product_timers = world.product_timers - 1 end)
	for key, value in pairs(spec) do session[key] = value end
	return session
end

--- Builds the product module each probe drives.
local function product_host(world)
	local host = {}
	local port = "layouts.engine.registry.registry"
	local function refresh()
		local registry = world.env.package.loaded[port]
		if registry then registry.refresh(function() world.callbacks = world.callbacks + 1 end) end
	end
	local implementations = {
		layout = function()
			local session = open_session(world, { domain = { ready = true } })
			session.receiver = function()
				world.fault("before_message", session)
				refresh()
				world.fault("after_message", session)
			end
			world.ports = world.env.package.loaded[port]
			world.fault("opened", session)
			schedule(world, 0.01, function() refresh() end)
			return true
		end,
		permission = function(options)
			world.kinds_shown[#world.kinds_shown + 1] = options.kind
			local session = open_session(world, { callback = options.open_settings, on_closed = options.on_closed })
			session.receiver = function()
				world.fault("before_message", session)
				world.settings_result = session.callback()
				world.fault("after_message", session)
			end
			world.fault("opened", session)
			return true
		end,
		picker = function(options, callback)
			local session = open_session(world, { callback = callback })
			session.options = options
			world.fault("opened", session)
			return true
		end,
	}
	host[M.KINDS[world.kind].method] = owned(world.fault("source", "host")
		or M.ROOT .. M.KINDS[world.kind].source, function(...)
			local reply = world.fault("open", #world.sessions + 1)
			if reply ~= nil then
				implementations[world.kind](...)
				return reply
			end
			return implementations[world.kind](...)
		end)
	host.close = function()
		local reply = world.fault("host_close")
		if reply ~= nil then return reply end
		if world.current then retire(world, world.current) end
		return true
	end
	host.is_open = function() return world.fault("is_open") or world.current ~= nil end
	return host
end

--- Builds the read-only observer the probe loads beside itself.
local function observer(world)
	local double = {}
	function double.snapshot(host, argument)
		world.snapshots[#world.snapshots + 1] = argument
		local session = world.current
		local seen = { view = session.view, controller = session.controller }
		if world.kind == "picker" then return seen end
		seen.ready = world.fault("domain_ready", session) == nil
		seen.weak = setmetatable({ receiver = session.receiver,
			domain = session.domain, callback = session.callback }, { __mode = "v" })
		world.fault("snapshot", session, seen)
		return seen
	end
	function double.native_message()
		return world.fault("message") or { name = "bridge-of-" .. world.current.phase, webview_exact = true }
	end
	function double.post_registered_action(entry, id, completed)
		local session = world.sessions_by_view[entry.view]
		world.scripts[#world.scripts + 1] = "post " .. id
		local reply = world.fault("post", session) or { accepted = true }
		if reply.silent then return end
		schedule(world, world.fault("delay", "post") or 0.01, function()
			if reply.accepted then world.settings_result = session.callback(id, world.fault("parameter")) end
			completed(reply.accepted, reply.detail, { result = reply.accepted })
		end)
	end
	return double
end

--- Builds the Hammerspoon namespace.
local function hammerspoon(world)
	local views, controllers = window_methods(world), { setCallback = function() end }
	world.view_methods, world.controller_methods = views, controllers
	local hs = {}
	hs.processInfo = { version = "1.2.3", processID = world.pid, arch = "arm64" }
	hs.screen = { mainScreen = function() return not world.fault("screen") and {} or nil end }
	hs.webview = { new = Ports.native(function() return Ports.userdata(views) end),
		usercontent = { new = Ports.native(function() return Ports.userdata(controllers) end) } }
	hs.getObjectMetatable = function(name)
		assert(name == "hs.webview" or name == "hs.webview.usercontent", "foreign metatable " .. name)
		if world.fault("metatable", name) then return nil end
		return name == "hs.webview" and views or controllers
	end
	hs.timer = {
		doAfter = function(delay, callback)
			if world.fault("timer", delay) then return nil end
			world.delays[delay] = true
			return Ports.timer(world, delay, callback)
		end,
		absoluteTime = function() return world.fault("time") or (world.clock + 10) * 1e9 end,
	}
	world.controller = hs.webview.usercontent.new()
	return hs
end

--- Builds the module table the probe requires.
local function modules(world)
	local function production(name, suffix)
		return owned(world.fault("source", name) or M.ROOT .. suffix, function()
			return world.fault("count") or world.product_timers
		end)
	end
	return {
		["core.logger.engine.logger"] = { initialize_privacy = function(raw) world.privacy[#world.privacy + 1] = raw end },
		["core.ui.ui.builder"] = { show_webview = production("builder", "/macos/core/ui/ui/builder.lua") },
		["core.ui.ui.webview_controller_pool"] = { new = production("pool", "/macos/core/ui/ui/webview_controller_pool.lua") },
		["core.events.timer_scheduler"] = { activeCount = production("scheduler", "/macos/core/events/timer_scheduler.lua") },
		["core.ui.adapters.webview_result"] = { is_error = function(failure) return failure.code ~= 0 end },
		["core.i18n.engine.i18n"] = { init = function() world.translated = true end },
		["core.text.engine.json"] = { quote = function(text) return "\"" .. text .. "\"" end },
	}
end

--- Loads one actual probe against a controlled world and starts it.
--- @param kind string "layout", "permission" or "picker".
--- @param faults table|nil Named hooks changing one answer.
--- @return table world Receipt and ports; `drain` runs its clock.
function M.start(kind, faults)
	local world = { kind = kind, faults = faults or {}, clock = 0, sequence = 0, queue = {}, sessions = {},
		sessions_by_view = {}, scripts = {}, snapshots = {}, delays = {}, privacy = {}, kinds_shown = {},
		product_timers = 0, callbacks = 0, pid = 4242, completions = {},
		collections_left = SETTLING_COLLECTIONS }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook or not QUIET_PORTS[name] then stir(world) end
		if hook then return hook(world, ...) end
	end
	world.config = { production_root = M.ROOT, expected_version = "1.2.3", nonce = "nonce-1",
		source_revision = "rev-1", source_manifest_digest = "digest-1" }
	local env = setmetatable({}, { __index = _G })
	world.env, env._G = env, env
	env.collectgarbage = collector(world)
	env.hs = hammerspoon(world)
	env.io = Ports.policy_io(world)
	env.package = { path = "kept", loaded = { ["core.process.adapters.program_providers"] = "saved providers" } }
	world.saved = env.package.loaded
	env.dofile = function(path)
		assert(path == FOLDER .. M.KINDS[kind].script .. "_observer.lua", "foreign observer: " .. path)
		return observer(world)
	end
	local host, available = product_host(world), modules(world)
	env.require = function(name)
		if name == "hs.webview" then return world.fault("webview_module") or env.hs.webview end
		if name == M.KINDS[kind].host then
			world.fault("required", env.package.loaded)
			return host
		end
		return assert(available[name], "unexpected module " .. name)
	end
	world.host = host
	world.fault("prepare", world)
	local probe = assert(loadfile(FOLDER .. M.KINDS[kind].script .. ".lua", "t", env))()
	world.state = probe.run(world.fault("config", world.config) or world.config,
		world.fault("done") or function(receipt, evaluations)
			assert(world.receipt == nil, "a second receipt was published")
			world.receipt, world.evaluations = receipt, evaluations
		end)
	return world
end

return M
