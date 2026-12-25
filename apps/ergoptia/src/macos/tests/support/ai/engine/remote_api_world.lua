--- tests/support/ai/engine/remote_api_world.lua

--- ==============================================================================
--- MODULE: Remote API World
--- DESCRIPTION:
--- Loads the real remote backend (ai/engine/api/remote.lua) over fakes of its
--- native ports only: the Keychain reader, the HTTP clients, the timers, the
--- script pause state and the logger. Every request, timer and Keychain read is
--- recorded, answered by the test, and can be made to refuse, throw or answer
--- before it returns.
---
--- FEATURES & RATIONALE:
--- 1. Real policies: the catalogue, URL, thinking, format and token-exchange
---    modules are production code; only what leaves the process is faked.
--- 2. Real arity: TimerScheduler.after returns (handle, committed) with a
---    handle whose timer clears once stopped, and HttpClient answers a boolean,
---    as their adapters do.
--- 3. Exact scope: every cached module and the hs global are restored on exit,
---    even when an assertion raises.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The shared logger keeps one process identity, as in the canonical runner.
require("core.logger.engine")

local M = {}

local Isolation = require("tests.lua.core_lifecycle.module_isolation")

-- Production modules a world keeps: the logger core has one process identity,
-- and the timings are read once from their data file
local KEPT = { ["core.logger.engine"] = true, ["core.timing.engine.timings"] = true }


-- The HTTP clients the module creates at load, in creation order
local CLIENT_NAMES = { "infer", "check", "listing", "warmup", "vision", "probe", "access" }




-- ===================================
-- ===================================
-- ======= 1/ Port Fakes =============
-- ===================================
-- ===================================

--- Answers one configured outcome: "throw" raises, any other value is returned.
--- @param outcome any
--- @param what string Raised message.
--- @return any
local function answer(outcome, what)
	if outcome == "throw" then error(what .. " exploded") end
	return outcome
end

--- Records every log line by level.
--- @param world table
--- @return table logger
local function logger_fake(world)
	local logger = { pcall = function(_, fn, ...) return pcall(fn, ...) end }
	-- The real logger names the callback that raised
	logger.callback = function(tag, label, fn, ...)
		local results = table.pack(pcall(fn, ...))
		if not results[1] then logger.error(tag, "Callback '%s' raised: %s.", label, tostring(results[2])) end
		return table.unpack(results, 1, results.n)
	end
	for _, level in ipairs({ "debug", "info", "warn", "error", "trace", "done", "start", "success", "evidence" }) do
		logger[level] = function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	return logger
end

--- Timers that run only when the test fires them.
--- @param world table
--- @return table scheduler
local function scheduler_fake(world)
	local scheduler = { now = function() return world.now end }

	--- Drops a handle's timer and tells its observers once.
	local function settle(handle)
		handle.timer = nil
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end

	function scheduler.after(delay, fn)
		local mode = table.remove(world.after_modes, 1)
		if mode == "throw" then error("timer acquisition exploded") end
		if mode == "refuse" then return { committed = false, observers = {} }, false end
		-- No adapter answers this: an armed timer always comes with its native handle
		if mode == "hollow" then return { committed = true, observers = {} }, true end
		local handle = { timer = {}, committed = mode ~= "partial", observers = {} }
		local timer = { delay = delay, handle = handle }
		-- The adapter stops the native timer, then runs the work; "stuck" models
		-- a stop the native side refused at delivery
		timer.fire = function(stuck)
			handle.committed = false
			if not stuck then settle(handle) end
			fn()
		end
		timer.settle = function() settle(handle) end
		world.timers[#world.timers + 1] = timer
		return handle, handle.committed
	end

	function scheduler.cancel(handle)
		if type(handle) ~= "table" or not handle.timer then return true end
		world.timer_cancels = world.timer_cancels + 1
		handle.committed = false
		local settled = answer(world.timer_cancel, "timer cancellation")
		if settled == true then settle(handle) end
		return settled
	end

	function scheduler.onSettled(handle, observer)
		if world.timer_observe ~= true then return answer(world.timer_observe, "timer observation") end
		if handle.timer == nil then observer(); return true end
		handle.observers[#handle.observers + 1] = observer
		return true
	end

	return scheduler
end

--- HTTP clients that record requests and answer when the test replies.
--- @param world table
--- @return table adapter
local function http_fake(world)
	local adapter = {
		encodeForQuery = function(value) return "q(" .. tostring(value) .. ")" end,
		encodePathSegment = function(value) return "s(" .. tostring(value) .. ")" end,
	}
	function adapter.new(options)
		world.client_count = world.client_count + 1
		local name = CLIENT_NAMES[world.client_count] or ("client" .. world.client_count)
		local client = { name = name, options = options, cancels = 0, cancel_result = true, dispatch = true }
		world.clients[name] = client
		local function send(method, url, headers, body, done)
			local request = { client = name, method = method, url = url, headers = headers, body = body, done = done }
			world.requests[#world.requests + 1] = request
			if client.immediate then done(client.immediate) end
			return answer(client.dispatch, name .. " dispatch")
		end
		client.get = function(url, headers, done) return send("GET", url, headers, nil, done) end
		client.post = function(url, headers, body, done) return send("POST", url, headers, body, done) end
		client.cancel = function()
			client.cancels = client.cancels + 1
			return answer(client.cancel_result, name .. " cancellation")
		end
		client.isActive = function() return client.active == true end
		client.onSettled = function(observer)
			if client.unsettled then
				client.observer = observer
				return answer(client.observe_result == nil and true or client.observe_result, name .. " observation")
			end
			observer()
			return true
		end
		return client
	end
	return adapter
end

--- A Keychain whose reads wait for the test.
--- @param world table
--- @return table crypto
local function keychain_fake(world)
	return {
		is_encrypted = function(value) return value:sub(1, 9) == "keychain:" end,
		decrypt_async = function(stored, done)
			local read = { stored = stored, done = done, cancels = 0 }
			world.reads[#world.reads + 1] = read
			if world.read_launch == "throw" then error("Keychain launch exploded") end
			if world.read_immediate then done(table.unpack(world.read_immediate, 1, 3)) end
			if world.read_operation ~= nil then return world.read_operation end
			return { cancel = function()
				read.cancels = read.cancels + 1
				if read.on_cancel then read.on_cancel() end
				return answer(world.read_cancel, "Keychain cancellation")
			end }
		end,
	}
end




-- ===================================
-- ===================================
-- ======= 2/ World ==================
-- ===================================
-- ===================================

--- Adds the reading helpers of a world.
--- @param world table
local function add_queries(world)
	--- Counts the log lines of a level holding a text.
	function world.logged(level, needle)
		local count = 0
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(needle, 1, true) then count = count + 1 end
		end
		return count
	end

	--- The last request sent.
	function world.last() return world.requests[#world.requests] end

	--- Answers a request with a JSON body (a table) or raw text.
	function world.reply(request, status, body)
		if type(body) == "table" then body = world.encode(body) end
		request.done({ ok = status >= 200 and status < 300, status = status, body = body, headers = {} })
	end

	--- Decodes the body of a sent request.
	function world.body(request) return require("core.text.engine.json").decode(request.body) end

	--- Encodes a value as JSON.
	function world.encode(value) return require("core.text.engine.json").encode(value) end

	--- Fires every timer due now; those it schedules wait for the next tick.
	function world.tick()
		local due = world.timers
		world.timers = {}
		for _, timer in ipairs(due) do timer.fire() end
	end

	--- Configures one active entry and drops the timers and logs this caused.
	function world.select(entry)
		world.remote.set_entries({ entry })
		world.remote.set_active_entry_id(entry.id)
		world.timers = {}
		world.logs = {}
		for _, client in pairs(world.clients) do client.cancels = 0 end
	end
end

--- Runs a callback with no production module loaded yet, then restores every
--- cached module, even when it raises.
--- @param callback function
local function isolated(callback)
	local driver_root = helpers.driver_root():gsub("/$", "")
	-- The shared tree is the driver's sibling: a ".." left in its path would match no module
	local shared_root = helpers.shared():gsub("/[^/]+/%.%./", "/")
	local restore = Isolation.capture(driver_root, shared_root)
	for _, name in ipairs(Isolation.production_modules(driver_root, shared_root)) do
		if not KEPT[name] then package.loaded[name] = nil end
	end
	local outcome = table.pack(xpcall(helpers.with_stub_scope, debug.traceback, {}, callback))
	restore()
	if not outcome[1] then error(outcome[2], 0) end
end

--- Writes a catalogue to a private file and points the path port at it.
--- @param world table
--- @param catalogue string|boolean JSON text, false (no such file) or "no_path".
local function mount_catalogue(world, catalogue)
	local file = os.tmpname()
	world.catalogue_file = file
	if type(catalogue) == "string" and catalogue ~= "no_path" then
		local handle = assert(io.open(file, "wb"))
		assert(handle:write(catalogue))
		assert(handle:close())
	else
		os.remove(file)
	end
	local paths = require("core.fs.engine.paths")
	local shared_path = paths.shared_llm_path
	paths.shared_llm_path = function(name)
		if name ~= "api_providers.json" then return shared_path(name) end
		if catalogue == "no_path" then return nil end
		return file
	end
end

--- Installs the port fakes the module captures at load.
--- @param world table
--- @param options table
local function install_ports(world, options)
	-- Establishes the hs global and the path port; the module itself loads later
	helpers.load_with_stubs("ai.engine.api.base_url")
	package.loaded["core.logger.engine.logger"] = logger_fake(world)
	package.loaded["metrics.engine"] = {}
	package.loaded["core.events.timer_scheduler"] = scheduler_fake(world)
	package.loaded["core.network.adapters.http_client"] = http_fake(world)
	package.loaded["ai.engine.api.token_crypto"] = keychain_fake(world)
	world.control = {
		is_paused = function() return answer(world.paused, "pause state") end,
		get_pause_epoch = function() return answer(world.epoch, "pause epoch") end,
	}
	package.loaded["shortcuts.engine.script_control"] = world.control
	if options.storage then package.loaded["core.fs.adapters.storage"] = options.storage end
	if options.catalogue ~= nil then mount_catalogue(world, options.catalogue) end
	if options.prepare then options.prepare(world) end
end

--- Runs a callback over a freshly loaded remote backend.
--- @param options table|nil { catalogue = JSON text, false (no such file) or
---   "no_path"; storage = fake storage module; prepare = function(world) run
---   before the module loads }.
--- @param callback function Receives the world.
function M.with(options, callback)
	isolated(function()
		local world = {
			logs = {}, timers = {}, requests = {}, reads = {}, clients = {}, client_count = 0,
			now = 1000, after_modes = {}, timer_cancel = true, timer_cancels = 0, timer_observe = true,
			read_cancel = true, paused = false, epoch = 0,
		}
		add_queries(world)
		local ran, failure = xpcall(function()
			install_ports(world, options or {})
			world.remote = require("ai.engine.api.remote")
			callback(world)
		end, debug.traceback)
		if world.catalogue_file then os.remove(world.catalogue_file) end
		if not ran then error(failure, 0) end
	end)
end

--- Adds a provider that exchanges its key for an access token.
--- @param world table
--- @return string token_url
function M.add_exchange_provider(world)
	local token_url = "https://iam.fixture.example/token"
	world.remote.PROVIDERS.exchange = {
		label = "Exchange", base_url = "https://exchange.example/v1", default_model = "m", format = "openai",
		model_extras = {}, thinking_dialect = {},
		auth = assert(require("ai.engine.api.token_exchange").parse({
			kind = "token_exchange", token_url = token_url, body = { apikey = "{key}" },
			token_field = "access_token", expires_field = "expires_in",
			default_expires_seconds = 3600, refresh_margin_seconds = 300,
		})),
	}
	return token_url
end

return M
