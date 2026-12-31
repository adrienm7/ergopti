--- tests/support/ai/llm_core_fixture.lua

--- ==============================================================================
--- MODULE: LLM core world fixture
--- DESCRIPTION:
--- Loads the real ai.engine core over recorded ports: the three backends, the
--- Keychain, the settings store, the timer scheduler, the HTTP client and the
--- logger. Every port keeps the names and the return arity of its real module,
--- which Fixture.port_contract() lets a test verify against the real files.
---
--- FEATURES & RATIONALE:
--- 1. Whole-cache isolation: package.loaded is restored entry by entry, so a
---    module first required under these ports never reaches another test file.
--- 2. Serialised settings: the store copies on write and on read, as the
---    native defaults domain does; a fault hook refuses, raises or corrupts one
---    exact operation.
--- 3. Held timers: nothing fires by itself. timer.fire() follows the real
---    scheduler's order, settlement observers first, then the callback.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = {}

Fixture.STATE_KEY = "llm_api_state_v1"
Fixture.JOURNAL_KEY = "llm_api_keychain_cleanup_v1"
Fixture.ENTRIES_KEY = "llm_api_entries"
Fixture.ACTIVE_KEY = "llm_api_entry_id"

local KEYCHAIN_PREFIX = "keychain:"

-- Reloaded for each world: the ports, and every module that captures one.
local RELOADED = {
	"ai.engine", "ai.engine.settings.profiles", "ai.engine.settings.profile_selector",
	"ai.engine.api.ollama", "ai.engine.api.mlx", "ai.engine.api.remote",
	"ai.engine.api.token_crypto", "ai.engine.ollama.binary",
	"ai.engine.local_servers.warmup_controller", "core.logger.engine.logger",
	"core.events.timer_scheduler", "core.fs.adapters.storage",
	"shortcuts.engine.script_control",
}

-- Read-only data and its readers: most of a world's load time, and no port of
-- the core. One instance serves every world without entering another cache.
local SHARED_DATA = {
	"core.text._generated.unicode_case_data", "core.text.engine.utils_core",
	"settings._generated.manifest_data", "settings._generated.keys",
	"menu.engine.manifest_reader", "core.text.engine.json",
	"ai.engine.local_servers.local_servers", "ai.engine.api.common",
}
local shared_data = {}





-- =================================
-- =================================
-- ======= 1/ Recorded Ports =======
-- =================================
-- =================================

--- Deep copy of plain data.
--- @param value any
--- @return any copy
local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, child in pairs(value) do result[key] = copy(child) end
	return result
end
Fixture.copy = copy

--- A logger that keeps every formatted line with its level.
--- @param world table
--- @return table logger
local function make_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			world.logs[#world.logs + 1] = {
				level = level, tag = tag, text = string.format(message, ...),
			}
		end
	end
	local callback = logger.callback
	logger.callback = function(tag, label, fn, ...)
		world.logs[#world.logs + 1] = { level = "callback", tag = tag, text = label }
		return callback(tag, label, fn, ...)
	end
	return logger
end

--- A backend whose calls are recorded and answered by world.answers.
--- @param world table
--- @param backend string Name used in the call journal.
--- @param names string[] Methods of the real module the core calls.
--- @return table api
local function make_backend(world, backend, names)
	local api = {}
	for _, name in ipairs(names) do
		api[name] = function(...)
			local call = table.pack(...)
			call.name = backend .. "." .. name
			world.calls[#world.calls + 1] = call
			local answer = world.answers[call.name]
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end
	return api
end

local COMMON_METHODS = {
	"warmup", "is_ready", "cancel_streaming", "set_inference_client",
	"check_availability", "fetch_batch", "fetch_parallel", "fetch_sequential", "request_raw",
}

--- @param extra string[] Methods beyond the common ones.
--- @return string[] names
local function methods(extra)
	local names = copy(COMMON_METHODS)
	for _, name in ipairs(extra) do names[#names + 1] = name end
	return names
end

local OLLAMA_METHODS = methods({ "is_thinking_model", "get_base_url", "reset_ready", "ensure_running" })
local MLX_METHODS = methods({ "get_base_url", "is_load_failed" })
local REMOTE_METHODS = methods({
	"is_thinking_model", "set_entries", "get_entries", "set_active_entry_id", "get_active_entry_id",
	"get_active_entry", "get_identity_generation", "prewarm_active_entry_decrypt",
})

--- The remote backend with a real in-memory entry list behind its accessors.
--- @param world table
--- @return table api
local function make_remote(world)
	local api = make_backend(world, "remote", REMOTE_METHODS)
	world.answers["remote.set_entries"] = function(value) world.entries = value end
	world.answers["remote.get_entries"] = function() return world.entries end
	world.answers["remote.set_active_entry_id"] = function(value) world.active_id = value end
	world.answers["remote.get_active_entry_id"] = function() return world.active_id end
	world.answers["remote.get_identity_generation"] = function() return world.identity_generation end
	world.answers["remote.get_active_entry"] = function()
		for _, entry in ipairs(world.entries) do
			if entry.id == world.active_id then return entry end
		end
		return nil
	end
	return api
end

--- Held Keychain operations: the test completes each one.
--- @param world table
--- @return table crypto
local function make_crypto(world)
	local crypto = {}
	function crypto.is_encrypted(stored)
		return type(stored) == "string" and #stored > #KEYCHAIN_PREFIX
			and stored:sub(1, #KEYCHAIN_PREFIX) == KEYCHAIN_PREFIX
	end
	function crypto.encrypt_async(account, cleartext, callback)
		local job = { account = account, cleartext = cleartext, cancels = 0 }
		function job.succeed() callback(true, KEYCHAIN_PREFIX .. account, nil) end
		function job.answer(...) callback(...) end
		world.encrypts[#world.encrypts + 1] = job
		job.operation = { cancel = function()
			job.cancels = job.cancels + 1
			return world.cancel_encrypt(job)
		end }
		if world.on_encrypt then world.on_encrypt(job) end
		return job.operation
	end
	function crypto.delete_async(account, callback)
		local job = { account = account, answer = callback }
		world.deletes[#world.deletes + 1] = job
		if world.on_delete then world.on_delete(job) end
		return { cancel = function() return true end }
	end
	return crypto
end

--- Settings store over world.store. world.fault(op, key, value) may answer
--- "refuse" (the port's false), "raise", or { read = value } for a corrupt read.
--- @param world table
--- @return table storage
local function make_storage(world)
	local storage = {}
	local function fault(op, key, value)
		world.settings_log[#world.settings_log + 1] = op .. " " .. key
		local verdict = world.fault and world.fault(op, key, value) or nil
		if verdict == "raise" then error("settings port raised") end
		return verdict
	end
	function storage.set(key, value)
		if fault("set", key, value) == "refuse" then return false end
		world.store[key] = copy(value)
		return true
	end
	function storage.get(key, default)
		local value = world.store[key]
		if value == nil then return default end
		return copy(value)
	end
	function storage.read_exact(key)
		local verdict = fault("read", key)
		if verdict == "refuse" then return false, nil end
		if type(verdict) == "table" then return true, copy(verdict.read) end
		return true, copy(world.store[key])
	end
	function storage.delete_exact(key)
		if fault("delete", key) == "refuse" then return false end
		world.store[key] = nil
		return true
	end
	return storage
end

--- Timer scheduler whose timers are held in world.timers. world.after_mode
--- answers one acquisition: "raise", "settled" or "debt" refuse it.
--- @param world table
--- @return table scheduler
local function make_scheduler(world)
	local scheduler = {}
	local function settle(handle)
		local observers = handle.settlement_observers
		handle.settlement_observers = {}
		handle.committed, handle.fired, handle.timer = false, true, nil
		for _, observer in ipairs(observers) do observer() end
	end
	function scheduler.after(delay, callback)
		local handle = { timer = {}, committed = false, fired = false, settlement_observers = {} }
		local timer = { delay = delay, handle = handle, callback = callback }
		world.timers[#world.timers + 1] = timer
		function timer.settle() settle(handle) end
		function timer.fire()
			if handle.committed ~= true then return false end
			settle(handle)
			callback()
			return true
		end
		local during = world.during_after
		world.during_after = nil
		if during then during(timer) end
		local mode = world.after_mode
		world.after_mode = nil
		if mode == "raise" then error("timer acquisition raised") end
		if mode == "settled" then settle(handle); return handle, false end
		if mode == "debt" then return handle, false end
		handle.committed = true
		return handle, true
	end
	function scheduler.cancel(handle)
		world.cancels[#world.cancels + 1] = handle
		if type(handle) ~= "table" or not handle.timer then return true end
		handle.committed = false
		local during = world.during_cancel
		world.during_cancel = nil
		if during then during(handle) end
		if world.cancel_mode == "raise" then error("timer cancellation raised") end
		if world.cancel_mode == "refuse" then return false end
		settle(handle)
		return true
	end
	function scheduler.onSettled(handle, observer)
		if world.observe_mode == "raise" then error("settlement observation raised") end
		if world.observe_mode == "refuse" then return false end
		if handle.timer == nil then observer(); return true end
		handle.settlement_observers[#handle.settlement_observers + 1] = observer
		return true
	end
	return scheduler
end





-- =========================
-- =========================
-- ======= 2/ Worlds =======
-- =========================
-- =========================

--- Runs body, then restores the module cache and the hs global exactly.
--- @param body function
--- @param replaced boolean|nil True when body replaces modules, whose stand-ins no
---   later world may inherit.
local function with_restored_cache(body, replaced)
	local snapshot = {}
	for name, value in pairs(package.loaded) do snapshot[name] = value end
	local previous_hs = rawget(_G, "hs")
	local ok, err = xpcall(function()
		for _, name in ipairs(RELOADED) do package.loaded[name] = nil end
		for name, value in pairs(shared_data) do package.loaded[name] = value end
		body()
		if replaced then return end
		for _, name in ipairs(SHARED_DATA) do shared_data[name] = package.loaded[name] end
	end, debug.traceback)
	local present = {}
	for name in pairs(package.loaded) do present[#present + 1] = name end
	for _, name in ipairs(present) do package.loaded[name] = snapshot[name] end
	for name, value in pairs(snapshot) do package.loaded[name] = value end
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- Loads one module over chosen ports and a recording logger.
--- @param name string Module to load fresh.
--- @param ports table Module name -> port published before the load.
--- @param body function(module, world) world.logs holds every logged line.
function Fixture.with_module(name, ports, body)
	local world = { logs = {} }
	with_restored_cache(function()
		package.loaded["core.logger.engine.logger"] = make_logger(world)
		for port_name, port in pairs(ports) do package.loaded[port_name] = port end
		body(helpers.load_with_stubs(name), world)
	end, true)
end

--- Runs body with a fresh core and restores the module cache afterwards.
--- @param options table|nil { store, entries, active_id, prepare(world, loaded) }
--- @param body function(core, world)
function Fixture.with_core(options, body)
	options = options or {}
	local world = {
		logs = {}, calls = {}, encrypts = {}, deletes = {}, timers = {}, cancels = {},
		http = {}, settings_log = {}, replays = {},
		store = options.store or {}, entries = options.entries or {},
		active_id = options.active_id or "", identity_generation = 1, now = 1000,
		cancel_encrypt = function() return true, "settled" end,
		answers = {
			["ollama.get_base_url"] = "http://ollama.test", ["mlx.get_base_url"] = "http://mlx.test",
			["ollama.ensure_running"] = true,
			["ollama.warmup"] = true, ["mlx.warmup"] = true, ["remote.warmup"] = true,
		},
		binary = { path = nil, kind = nil },
	}
	with_restored_cache(function()
		local loaded = package.loaded
		loaded["core.logger.engine.logger"] = make_logger(world)
		loaded["ai.engine.api.ollama"] = make_backend(world, "ollama", OLLAMA_METHODS)
		loaded["ai.engine.api.mlx"] = make_backend(world, "mlx", MLX_METHODS)
		loaded["ai.engine.api.remote"] = make_remote(world)
		loaded["ai.engine.api.token_crypto"] = make_crypto(world)
		loaded["core.fs.adapters.storage"] = make_storage(world)
		loaded["core.events.timer_scheduler"] = make_scheduler(world)
		loaded["ai.engine.local_servers.warmup_controller"] = {
			retry_deferred_warmup = function(source)
				world.replays[#world.replays + 1] = source
				return world.replay_answer ~= false
			end,
		}
		local binary = require("ai.engine.ollama.binary")
		binary.resolve = function() return world.binary.path, nil, world.binary.kind end
		world.SOURCE_NATIVE_MANAGED = binary.SOURCE_NATIVE_MANAGED
		world.SOURCE_APP = binary.SOURCE_APP
		if options.prepare then options.prepare(world, loaded) end

		local core = helpers.load_with_stubs("ai.engine", {
			http = { asyncGet = function(url, headers, callback)
				local request = { url = url, headers = headers, answer = callback }
				world.http[#world.http + 1] = request
				if world.on_get then world.on_get(request) end
			end },
		})
		loaded["hs"].timer.secondsSinceEpoch = function() return world.now end
		body(core, world)
	end, options.prepare ~= nil)
end

--- Names each stubbed method absent from its real module: a port the stub
--- offers and production lacks would certify a call that cannot work.
--- @return string[] missing
function Fixture.port_contract()
	local missing = {}
	local world = { answers = {}, calls = {}, logs = {} }
	local ports = {
		["ai.engine.api.ollama"] = make_backend(world, "ollama", OLLAMA_METHODS),
		["ai.engine.api.mlx"] = make_backend(world, "mlx", MLX_METHODS),
		["ai.engine.api.remote"] = make_remote(world),
		["ai.engine.api.token_crypto"] = make_crypto(world),
		["core.fs.adapters.storage"] = make_storage(world),
		["core.events.timer_scheduler"] = make_scheduler(world),
		["ai.engine.local_servers.warmup_controller"] = { retry_deferred_warmup = true },
	}
	with_restored_cache(function()
		for name, port in pairs(ports) do
			local real = helpers.load_with_stubs(name)
			for method in pairs(port) do
				if real[method] == nil then missing[#missing + 1] = name .. "." .. method end
			end
		end
	end)
	table.sort(missing)
	return missing
end





-- ==========================
-- ==========================
-- ======= 3/ Readers =======
-- ==========================
-- ==========================

--- Lines logged at one level, newline separated.
--- @param world table
--- @param level string
--- @return string text
function Fixture.logged(world, level)
	local lines = {}
	for _, entry in ipairs(world.logs) do
		if entry.level == level then lines[#lines + 1] = entry.text end
	end
	return table.concat(lines, "\n")
end

--- Calls received by one backend method.
--- @param world table
--- @param name string For example "ollama.warmup".
--- @return table calls
function Fixture.calls(world, name)
	local found = {}
	for _, call in ipairs(world.calls) do
		if call.name == name then found[#found + 1] = call end
	end
	return found
end

--- Admits the native Ollama daemon start: an owned executable is installed.
--- @param world table
function Fixture.install_ollama(world)
	world.binary = { path = "/fixture/ollama", kind = world.SOURCE_NATIVE_MANAGED }
end

return Fixture
