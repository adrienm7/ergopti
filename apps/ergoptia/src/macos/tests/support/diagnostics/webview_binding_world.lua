--- tests/support/diagnostics/webview_binding_world.lua

--- ==============================================================================
--- MODULE: WebView Binding Probe World
--- DESCRIPTION:
--- Controlled ports for the WebKit binding probe: a virtual clock, closed-file
--- userdata standing for windows, and an in-memory output folder. It lets a test
--- run the whole supervised script and inject one native fault at a time. It is
--- never native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text.engine.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local SCRIPT = repo .. "/" .. ids.tools .. "/diagnostics/macos_webview_binding.lua"

local M = {}

M.DIRECTORY = SCRIPT:match("^(.+)/[^/]+$")
M.ROOT = "/pure-controls/driver"

--- Loads a wrapper whose source is a chosen production file name.
local function owned(source, implementation)
	return assert(load("local f = ... return function(...) local r = f(...) return r end", source))(implementation)
end

--- Gives one closed-file userdata the methods of a native object.
local function native(methods)
	local value = assert(io.tmpfile()); assert(value:close())
	debug.setmetatable(value, { __index = methods })
	return value
end

--- Returns the delay a test chose for one native signal, or its usual one.
local function late(world, signal, usual) return world.fault("delay", signal) or usual end

--- Schedules a callback on the virtual clock.
local function schedule(world, delay, callback)
	world.sequence = world.sequence + 1
	local entry = { at = world.clock + delay, order = world.sequence, callback = callback, delay = delay }
	entry.handle = { stop = function() entry.stopped = true end }
	world.queue[#world.queue + 1] = entry
	return entry.handle
end

--- Runs the queued callbacks in time order until none is left.
function M.run(world, steps)
	for _ = 1, steps or 5000 do
		local best
		for index, entry in ipairs(world.queue) do
			local other = best and world.queue[best]
			if not other or entry.at < other.at or (entry.at == other.at and entry.order < other.order) then
				best = index
			end
		end
		if not best then return end
		local entry = table.remove(world.queue, best)
		world.clock = entry.at
		if not entry.stopped then entry.callback() end
	end
end

--- Builds a controller that retains its callback as the native registry does.
local function controller(world, name)
	local state = { name = name, binds = 0 }
	local object = {}
	function object:setCallback(callback)
		state.binds = state.binds + 1
		local answer = world.fault("set_callback", self, callback, state)
		if answer ~= nil then return answer end
		state.callback = callback
		return self
	end
	world.controllers[#world.controllers + 1] = { object = object, state = state }
	return object, state
end

--- Delivers one posted message to whatever callback the shared controller holds.
local function deliver(world, view, script, completed)
	local token = script:match("^window%.webkit%.messageHandlers%.ergopti_binding%.postMessage%((.-)%); true$")
	assert(token, "unexpected frontend script: " .. script)
	local body = assert(world.encoded[token])
	world.posts[#world.posts + 1] = body.kind
	local message = { name = "ergopti_binding", webView = view, body = { nonce = body.nonce, kind = body.kind } }
	message = world.fault("message", message, body.kind) or message
	local value, failure = true, { code = 0 }
	local altered = world.fault("evaluation", body.kind)
	if altered then value, failure = altered.value, altered.failure end
	-- A document that has not finished loading cannot run the frontend post.
	if not world.loaded[view] then value, failure = nil, { code = 4 } end
	local function arrive()
		for _, entry in ipairs(world.controllers) do
			if entry.state.callback and not world.fault("drop", body.kind) then entry.state.callback(message) end
		end
		world.fault("delivered", body.kind)
	end
	local function complete() completed(value, failure) end
	if world.fault("synchronous") then arrive(); complete(); return end
	schedule(world, late(world, "message " .. body.kind, 0.01), arrive)
	schedule(world, late(world, "completion " .. body.kind, 0.02), complete)
end

--- Creates one product window and publishes it through the factory callbacks.
local function show(world, options)
	local record = { options = options, visible = true, title = options.title }
	local methods = {}
	local view
	function methods.deleteOnClose() return world.fault("delete_on_close", record) or false end
	function methods.hide(self)
		local answer = world.fault("hide", record)
		if answer ~= nil then return answer end
		record.visible = false
		return self
	end
	function methods.isVisible() return record.visible end
	function methods.delete()
		if world.fault("delete", record) then return end
		record.visible = false
		options.on_close()
		debug.setmetatable(view, nil)
		world.fault("deleted", record)
	end
	function methods.hswindow()
		local window = {}
		function window.id() return world.fault("window_id", record) or record.id end
		function window.application()
			return { pid = function() return world.fault("window_pid", record) or world.pid end }
		end
		function window.close()
			local answer = world.fault("close", record)
			if answer ~= nil then return answer end
			schedule(world, 0.05, function() view:delete() end)
			return true
		end
		return window
	end
	function methods.evaluateJavaScript(self, script, completed) deliver(world, self, script, completed) end
	view = native(methods)
	record.view, record.id = view, #world.records + 101
	world.records[#world.records + 1] = record
	world.by_title[record.title] = record
	local candidate = world.fault("candidate", record) or view
	assert(options.on_webview_created(candidate) == true, "factory publication refused")
	if options.on_navigation then
		schedule(world, 0.01, function() assert(options.on_navigation("didStartProvisionalNavigation") == true) end)
		schedule(world, late(world, "navigation " .. record.title, 0.03), function()
			world.loaded[view] = true
			assert(options.on_navigation("didFinishNavigation") == true)
		end)
	end
	return world.fault("created", record) or view
end

--- Builds the environment the probe script runs in.
local function environment(world)
	local hs = {}
	hs.json = {
		read = function(path)
			assert(path == M.DIRECTORY .. "/webview-config.json", "foreign configuration: " .. path)
			return world.config
		end,
		write = function(value, path, pretty, replace)
			assert(pretty == true and replace == true)
			local answer = world.fault("json_write", path)
			if answer ~= nil then return answer end
			world.written[path] = value
			return true
		end,
		encode = function(value)
			local answer = world.fault("encode", value)
			if answer ~= nil then return answer end
			local token = "token-" .. tostring(value.kind)
			if not value.nonce then token = "details" else world.encoded[token] = value end
			return token
		end,
	}
	hs.console = { getConsole = function()
		local answer = world.fault("console")
		if answer ~= nil then return answer end
		return world.console
	end }
	hs.webview = { usercontent = { new = function(name)
		assert(name == "ergopti_binding", "foreign controller name")
		if world.fault("usercontent") then return nil end
		return (controller(world, name))
	end } }
	hs.timer = { doAfter = function(delay, callback)
		if world.fault("timer", delay) then return nil end
		return schedule(world, delay, callback)
	end }
	hs.processInfo = { processID = world.pid, version = "1.2.3" }
	hs.screen = { mainScreen = function() return not world.fault("screen") and {} or nil end }
	return hs
end

--- Builds the in-memory file system the script writes its evidence into.
local function files(world)
	local io_port = setmetatable({}, { __index = io })
	function io_port.open(path, mode)
		assert(mode == "rb" or mode == "wb", "invalid native file mode")
		if world.fault("open", path, mode) then return nil, "refused" end
		if mode == "wb" then world.text[path] = "" end
		local handle = {}
		function handle.write(_, data)
			if world.fault("write", path) then return nil, "refused" end
			world.text[path] = (world.text[path] or "") .. data
			return handle
		end
		function handle.read(_, format)
			assert(format == "*a" or format == "a", "invalid native read format")
			if world.fault("read", path) then return nil, "refused" end
			return "redaction policy"
		end
		function handle.close() return not world.fault("close_file", path) or nil end
		return handle
	end
	local os_port = setmetatable({}, { __index = os })
	function os_port.rename(from, to)
		if world.fault("rename", from, to) then return nil, "refused" end
		world.written[to], world.written[from] = world.written[from], nil
		return true
	end
	return io_port, os_port
end

--- Starts the actual probe script against a controlled world.
--- @param faults table|nil Named hooks returning a replacement answer, or nil.
--- @return table world State the test reads afterwards; `run` drains its clock.
function M.start(faults)
	local world = { clock = 0, sequence = 0, queue = {}, controllers = {}, records = {}, by_title = {},
		encoded = {}, posts = {}, loaded = {}, written = {}, text = {}, console = "clean console\n", pid = 4242,
		privacy = {}, faults = faults or {} }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
	end
	world.config = { output_dir = "/out", nonce = "nonce-1", source_revision = "rev-1",
		production_root = M.ROOT, expected_version = "1.2.3" }
	world.fault("config", world.config)
	local env = setmetatable({}, { __index = _G })
	env._G, env.hs = env, environment(world)
	env.io, env.os = files(world)
	env.package = { path = "kept" }
	local builder = owned(world.fault("builder_source") or "@" .. M.ROOT .. "/macos/core/ui/ui/builder.lua",
		function(options) return show(world, options) end)
	local owner = owned(world.fault("owner_source") or "@" .. M.ROOT .. "/macos/core/ui/ui/webview_close_owner.lua",
		function() end)
	local modules = {
		["core.logger.engine.logger"] = { initialize_privacy = function(raw) world.privacy[#world.privacy + 1] = raw end },
		["core.ui.adapters.webview_result"] = { is_error = function(failure) return failure.code ~= 0 end },
		["core.ui.ui.builder"] = { show_webview = builder },
		["core.ui.ui.webview_close_owner"] = { new = owner },
	}
	env.require = function(name)
		if name == "hs.json" then return env.hs.json end
		return assert(modules[name], "unexpected module " .. name)
	end
	world.env = env
	assert(loadfile(SCRIPT, "t", env))()
	return world
end

--- Returns the published receipt, if any.
function M.receipt(world) return world.written["/out/result.json"] end

return M
