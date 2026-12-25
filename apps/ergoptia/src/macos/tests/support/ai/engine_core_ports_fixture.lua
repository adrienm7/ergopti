--- tests/support/ai/engine_core_ports_fixture.lua

--- ==============================================================================
--- MODULE: LLM core ports fixture
--- DESCRIPTION:
--- Loads the real modules.llm core (ai/engine/init.lua) over controllable ports:
--- the settings store, the Keychain, the timer scheduler, the three backends and
--- the logger. Every port keeps the names and the return arity of the module it
--- stands for, records what reached it, and refuses only when a case asks for it.
---
--- FEATURES & RATIONALE:
--- 1. The whole package cache is restored afterwards: the core pulls real
---    modules that would otherwise keep these ports for the next test file.
--- 2. Timers fire only when a case fires them, with the scheduler's own order:
---    the native timer settles, its observers run, then the callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.ai.agt_log_fixture")

local M = {}

M.STATE_KEY = "llm_api_state_v1"
M.JOURNAL_KEY = "llm_api_keychain_cleanup_v1"
M.LEGACY_ENTRIES_KEY = "llm_api_entries"
M.LEGACY_ACTIVE_KEY = "llm_api_entry_id"

--- Copies plain data, as hs.settings does at its boundary.
--- @param value any
--- @return any copy
local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, child in pairs(value) do result[key] = copy(child) end
	return result
end

--- A remote API entry with the identity fields every durable state requires.
--- @param id string
--- @param token string
--- @param model string|nil
--- @return table entry
function M.entry(id, token, model)
	return { id = id, provider = "openai", token = token, model = model or "gpt" }
end

--- A combined durable state.
--- @param entries table
--- @param active_id string
--- @param pending table|nil Keychain accounts still to delete.
--- @return table state
function M.state(entries, active_id, pending)
	return { version = 1, entries = entries, active_id = active_id, pending_keychain_deletes = pending or {} }
end

--- Builds the recording logger with wrappers that report what they contain.
local function recording_logger(world)
	local logger, lines = RecordingLogger.new()
	world.logs = lines
	-- The real wrappers report the failure they contain and hand back the tuple.
	logger.pcall = function(tag, fn, ...)
		local results = table.pack(pcall(fn, ...))
		if not results[1] then logger.error(tag, "Exception: %s", tostring(results[2])) end
		return table.unpack(results, 1, results.n)
	end
	logger.callback = function(tag, label, fn, ...)
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then logger.error(tag, "Callback '%s' raised: %s.", label, tostring(results[2])) end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- Builds the scheduler port. world.after_mode shapes the next arming only:
--- "settled" (refused, nothing live), "debt" (refused, timer still live),
--- "early" (delivered before the arming returned), "raise", "nothing".
local function scheduler_port(world)
	local function settle(handle)
		handle.committed = false
		handle.fired = true
		handle.timer = nil
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	local port = { now = function() return 0 end }
	port.after = function(delay, fn)
		local mode = world.after_mode
		world.after_mode = nil
		if mode == "raise" then error("native arming exploded") end
		if mode == "nothing" then return nil, false end
		local handle = { timer = {}, committed = false, fired = false, observers = {} }
		local call = { delay = delay, fn = fn, handle = handle }
		--- Delivers the timer as the real scheduler does; a refused stop leaves it live.
		call.fire = function(stop_refused)
			if handle.committed ~= true or handle.fired then return false end
			handle.fired = true
			handle.committed = false
			if not stop_refused then settle(handle) end
			fn()
			return true
		end
		call.settle = function() settle(handle) end
		world.timers[#world.timers + 1] = call
		local during = world.during_after
		world.during_after = nil
		if during then during(call) end
		if mode == "settled" then handle.timer = nil; return handle, false end
		if mode == "debt" then return handle, false end
		if mode == "early" then fn() end
		handle.committed = true
		return handle, true
	end
	port.cancel = function(handle)
		if type(handle) ~= "table" or not handle.timer then return true end
		world.cancels[#world.cancels + 1] = handle
		handle.committed = false
		if world.cancel_refusals > 0 then
			world.cancel_refusals = world.cancel_refusals - 1
			return false
		end
		local during = world.during_cancel
		world.during_cancel = nil
		if during then during(handle) end
		settle(handle)
		return true
	end
	port.onSettled = function(handle, observer)
		local mode = world.observe_mode
		world.observe_mode = nil
		if mode == "raise" then error("observer registration exploded") end
		if mode == "false" then return false end
		if handle.timer == nil then observer() else handle.observers[#handle.observers + 1] = observer end
		return true
	end
	return port
end

--- Builds the settings port over world.store. world.refuse(op, key, value) may refuse one operation.
local function storage_port(world)
	local function refused(op, key, value)
		return world.refuse ~= nil and world.refuse(op, key, value) == true
	end
	return {
		get = function(key, default)
			if world.store[key] == nil then return default end
			return copy(world.store[key])
		end,
		set = function(key, value)
			if refused("set", key, value) then return false end
			world.store[key] = copy(value)
			return true
		end,
		read_exact = function(key)
			if refused("read", key) then return false, nil end
			return true, copy(world.store[key])
		end,
		delete_exact = function(key)
			if refused("delete", key) then return false end
			world.store[key] = nil
			return true
		end,
	}
end

--- Builds the Keychain port. Writes and deletes stay in flight until a case settles them,
--- unless world.auto_encrypt / world.auto_delete completes them at launch.
local function keychain_port(world)
	return {
		is_encrypted = function(value)
			return type(value) == "string" and value:sub(1, 9) == "keychain:"
		end,
		encrypt_async = function(account, cleartext, callback)
			if world.encrypt_raises == "before" then error("keychain launch exploded") end
			local job = { account = account, cleartext = cleartext, cancels = 0 }
			job.succeed = function() callback(true, "keychain:" .. account, nil) end
			job.fail = function(reason) callback(false, nil, reason) end
			job.answer = callback
			world.encrypts[#world.encrypts + 1] = job
			if world.auto_encrypt then job.succeed() end
			if world.encrypt_raises == "after" then error("keychain launch exploded late") end
			return { cancel = function()
				job.cancels = job.cancels + 1
				return world.cancel_encrypt(job)
			end }
		end,
		delete_async = function(account, callback)
			local job = { account = account }
			job.succeed = function() callback(true, nil) end
			job.fail = function(reason) callback(false, reason) end
			world.deletes[#world.deletes + 1] = job
			if world.auto_delete then job.succeed() end
			return { cancel = function() return true end }
		end,
	}
end

--- Builds one inference backend: every call is recorded with its exact arguments.
local function backend_port(world, name, base_url)
	local port = {}
	for _, method in ipairs({ "fetch_batch", "fetch_parallel", "fetch_sequential", "request_raw",
		"set_inference_client", "check_availability" }) do
		port[method] = function(...)
			world.calls[#world.calls + 1] = { backend = name, method = method, args = table.pack(...) }
		end
	end
	port.warmup = function(...)
		world.warmups[#world.warmups + 1] = { backend = name, args = table.pack(...) }
		return true
	end
	port.is_ready = function() return false end
	port.cancel_streaming = function() return true end
	port.is_thinking_model = function(model) return name .. " judged " .. tostring(model) end
	if base_url then port.get_base_url = function() return base_url end end
	return port
end

--- Builds the remote backend, the owner of the API entries and of their identity.
local function remote_port(world)
	local entries, active_id, identity = {}, "", 0
	local port = backend_port(world, "api")
	port.set_entries = function(value)
		entries, identity = value, identity + 1
		world.published[#world.published + 1] = copy(value)
	end
	port.get_entries = function() return entries end
	port.set_active_entry_id = function(value)
		if value ~= active_id then active_id, identity = value, identity + 1 end
	end
	port.get_active_entry_id = function() return active_id end
	port.get_identity_generation = function() return identity end
	port.get_active_entry = function()
		for _, entry in ipairs(entries) do if entry.id == active_id then return entry end end
		return nil
	end
	port.prewarm_active_entry_decrypt = function() world.prewarms = world.prewarms + 1 end
	return port
end

--- Replaces the core's collaborators in the package cache with this world's ports.
local function install_ports(world)
	for name in pairs(package.loaded) do
		if type(name) == "string" and helpers.in_module_family(name, "ai.engine") then
			package.loaded[name] = nil
		end
	end
	package.loaded["shortcuts.engine.script_control"] = nil

	world.remote = remote_port(world)
	world.ollama = backend_port(world, "ollama", "http://ollama.fixture")
	world.ollama.reset_ready = function() world.resets = world.resets + 1 end
	world.ollama.ensure_running = function() world.starts = world.starts + 1; return true end
	world.mlx = backend_port(world, "mlx", "http://mlx.fixture")
	world.mlx.is_load_failed = function() return false end
	world.controller = {
		retry_deferred_warmup = function(source)
			world.replays[#world.replays + 1] = source
			return true
		end,
	}
	package.loaded["ai.engine.api.ollama"] = world.ollama
	package.loaded["ai.engine.api.mlx"] = world.mlx
	package.loaded["ai.engine.api.remote"] = world.remote
	package.loaded["ai.engine.api.token_crypto"] = keychain_port(world)
	package.loaded["ai.engine.local_servers.warmup_controller"] = world.controller
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["core.events.timer_scheduler"] = scheduler_port(world)
	package.loaded["core.fs.adapters.storage"] = storage_port(world)
end

--- Adds what a case does to the world around the core: identity, saves, installs.
local function add_actions(world, core)
	--- Installs the pause owner the core reads through package.loaded.
	function world.pause_owner(control) package.loaded["shortcuts.engine.script_control"] = control end

	--- Makes a native-managed Ollama resolvable, the only one the core may start.
	function world.install_ollama()
		world.binary.resolve = function()
			return "/fixture/native/ollama", nil, world.binary.SOURCE_NATIVE_MANAGED
		end
	end

	--- Publishes a runtime identity, as the menu does before saving it.
	function world.set_remote(list, active)
		world.remote.set_entries(copy(list))
		world.remote.set_active_entry_id(active)
	end

	--- Saves the runtime identity and returns the list its results land in.
	function world.persist(save_options)
		local results = {}
		core.persist_api_entries(function(...)
			results[#results + 1] = table.pack(...)
		end, save_options)
		return results
	end
end

--- Adds what a case reads or settles afterwards: log lines and Keychain deletes.
local function add_readers(world)
	--- Counts the core's lines of one level that hold a fragment.
	function world.logged(level, fragment)
		local count = 0
		for _, line in ipairs(world.logs) do
			if line.level == level and line.tag == "llm.core" and line.text:find(fragment, 1, true) then
				count = count + 1
			end
		end
		return count
	end

	--- The accounts of the Keychain deletes launched so far, in order.
	function world.deleted()
		local accounts = {}
		for index, job in ipairs(world.deletes) do accounts[index] = job.account end
		return accounts
	end

	--- Settles every scheduled Keychain delete, including those a completion launches.
	function world.finish_deletes()
		local index = 1
		while world.deletes[index] do
			if not world.deletes[index].done then
				world.deletes[index].done = true
				world.deletes[index].succeed()
			end
			index = index + 1
		end
	end
end

--- Loads the core over fresh ports and runs the case.
local function run_case(world, options, body)
	install_ports(world)
	local core = helpers.load_with_stubs("ai.engine")
	world.hs = _G.hs
	world.load_timer = world.timers[1]
	world.binary = package.loaded["ai.engine.ollama.binary"]
	world.binary.resolve = function() return nil, "no executable Ollama binary was found", nil end
	world.paths = package.loaded["core.fs.engine.paths"]
	add_actions(world, core)
	add_readers(world)
	-- The restore of the persisted entries is deferred past the require path;
	-- a case that studies it asks to deliver that timer itself.
	if options.defer_load ~= true then helpers.assert_true(world.load_timer.fire()) end
	body(core, world)
end

--- Runs a case against a freshly loaded core, then restores the package cache.
--- @param options table { store, auto_encrypt, auto_delete, after_mode, cancel_refusals, refuse, defer_load }.
--- @param body function Receives (core, world).
function M.with_core(options, body)
	local saved, saved_hs = {}, rawget(_G, "hs")
	for name, module in pairs(package.loaded) do saved[name] = module end
	local world = {
		store = options.store or {}, refuse = options.refuse,
		timers = {}, cancels = {}, encrypts = {}, deletes = {}, calls = {}, warmups = {},
		auto_encrypt = options.auto_encrypt == true, auto_delete = options.auto_delete == true,
		after_mode = options.after_mode, cancel_refusals = options.cancel_refusals or 0,
		starts = 0, resets = 0, prewarms = 0, replays = {}, published = {},
		cancel_encrypt = function() return false, "pending" end,
	}
	local ok, err = xpcall(run_case, debug.traceback, world, options, body)
	for name in pairs(package.loaded) do
		if saved[name] == nil then package.loaded[name] = nil end
	end
	for name, module in pairs(saved) do package.loaded[name] = module end
	_G.hs = saved_hs
	if not ok then error(err, 0) end
end

--- Asserts one persistence result: (ok, reason, durable), delivered exactly once.
--- @param results table List from world.persist.
--- @param ok boolean
--- @param reason string|nil
--- @param durable boolean
function M.assert_result(results, ok, reason, durable)
	helpers.assert_eq(#results, 1, "a save reports exactly once")
	helpers.assert_eq(results[1][1], ok)
	helpers.assert_eq(results[1][2], reason)
	helpers.assert_eq(results[1][3], durable)
end

return M
