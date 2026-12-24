--- tests/support/ai/engine/remote_late_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for the test_remote_late_* suites
--- DESCRIPTION:
--- Loads a fresh production api_remote whose outer ports only are replaced: the
--- HTTP client factory, the timer scheduler, the Keychain, the settings store,
--- the metrics ledger, the script pause state and the logger. Every rule under
--- test (warmup, availability, listing, requests, strategies, local servers)
--- stays the production code, and each port records what it was handed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json    = require("core.text.engine.json")

local M = {}

-- Prefix of a stored key the fake Keychain resolves on demand
M.KEYCHAIN_PREFIX = "keychain:"

-- A profile whose answer holds several predictions, and one that asks for one
M.BATCH_PROFILE = { id = "b", batch = true, system_single = "Base.", system_multi_template = "Give {n} blocks." }
M.SINGLE_PROFILE = { id = "s", batch = false, system_single = "Base." }

-- api_remote creates its long-lived HTTP clients in this order at load
local CLIENT_ORDER = { "infer", "check", "listing", "warmup", "vision", "probe", "access" }





-- =====================================
-- =====================================
-- ======= 1/ Port Doubles =============
-- =====================================
-- =====================================

--- Builds one HTTP client with the real method set and return arity.
--- @param world table The fixture world.
--- @param label string Which owner holds the client.
--- @param options table|nil The options production passed to new().
--- @return table client
local function new_client(world, label, options)
	local client = { label = label, options = options, sent = {}, cancels = 0,
		accept = true, settled = true, cancel_result = true, observers = {} }

	--- Records a request, then answers it at once when `reply` is set.
	local function send(method, url, headers, body, callback)
		if client.raise then error(client.raise, 0) end
		local request = { method = method, url = url, headers = headers, body = body, answer = callback, client = label }
		client.sent[#client.sent + 1] = request
		world.sent[#world.sent + 1] = request
		if client.on_send then client.on_send(request) end
		if client.reply ~= nil then callback(client.reply) end
		return client.accept
	end
	function client.post(url, headers, body, callback) return send("post", url, headers, body, callback) end
	function client.get(url, headers, callback) return send("get", url, headers, nil, callback) end
	function client.cancel()
		client.cancels = client.cancels + 1
		if client.cancel_raise then error(client.cancel_raise, 0) end
		if client.on_cancel then client.on_cancel() end
		return client.cancel_result, client.cancel_detail
	end
	function client.onSettled(observer)
		if client.settled then observer() else client.observers[#client.observers + 1] = observer end
		return true
	end
	function client.isSettled() return client.settled end
	function client.isActive() return client.active == true end
	return client
end

--- Builds the timer scheduler double: a clock the test moves, timers it fires.
--- @param world table The fixture world.
--- @return table scheduler
local function new_scheduler(world)
	local scheduler = {}
	function scheduler.now() return world.clock end
	function scheduler.after(delay, fn)
		local handle = { timer = {}, delay = delay, fn = fn }
		if world.refuse_timers then
			handle.timer = nil
			return handle, false
		end
		handle.committed = true
		world.timers[#world.timers + 1] = handle
		return handle, true
	end
	function scheduler.cancel(handle)
		if world.refuse_timer_cancel then return false end
		if type(handle) == "table" then handle.timer = nil end
		return true
	end
	function scheduler.onSettled(handle, observer)
		if handle.timer == nil then observer() else handle.observer = observer end
		return true
	end
	return scheduler
end

--- Builds the Keychain double: a cleartext key resolves at once, as the real
--- adapter does, and a stored reference waits for the test.
--- @param world table The fixture world.
--- @return table crypto
local function new_keychain(world)
	local crypto = {}
	function crypto.is_encrypted(stored)
		return type(stored) == "string" and stored:sub(1, #M.KEYCHAIN_PREFIX) == M.KEYCHAIN_PREFIX
	end
	function crypto.decrypt_async(stored, callback)
		if not crypto.is_encrypted(stored) then
			callback(true, stored, nil)
			return { cancel = function() return true end }
		end
		local read = { stored = stored, finish = callback, cancels = 0, cancel_result = true }
		world.reads[#world.reads + 1] = read
		return { cancel = function()
			read.cancels = read.cancels + 1
			return read.cancel_result
		end }
	end
	return crypto
end

--- Builds a logger that keeps every line with its level.
--- @param world table The fixture world.
--- @return table logger
local function new_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
		logger[level] = function(_, format, ...)
			world.logs[#world.logs + 1] = { level = level, text = string.format(format, ...) }
		end
	end
	logger.pcall = function(_, fn, ...)
		local results = table.pack(pcall(fn, ...))
		if not results[1] then
			world.logs[#world.logs + 1] = { level = "error", text = "Exception: " .. tostring(results[2]) }
		end
		return table.unpack(results, 1, results.n)
	end
	logger.callback = function(_, label, fn, ...)
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			world.logs[#world.logs + 1] = { level = "error",
				text = "Callback '" .. tostring(label) .. "' raised: " .. tostring(results[2]) }
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end





-- =====================================
-- =====================================
-- ======= 2/ World ====================
-- =====================================
-- =====================================

--- Replaces every port but HTTP by its double.
--- @param world table
local function install_ports(world)
	package.loaded["core.logger.engine.logger"] = new_logger(world)
	package.loaded["core.events.timer_scheduler"] = new_scheduler(world)
	package.loaded["ai.engine.api.token_crypto"] = new_keychain(world)
	package.loaded["core.fs.adapters.storage"] = {
		read_exact = function(key)
			if world.storage_unreadable then return false, nil end
			return true, world.stored[key]
		end,
		get = function(key, default)
			if world.stored[key] == nil then return default end
			return world.stored[key]
		end,
		set = function(key, value)
			world.stored[key] = value
			return true
		end,
	}
	package.loaded["metrics.engine"] = {
		log_llm = function(input, results, app, meta)
			world.metrics.ok[#world.metrics.ok + 1] = { input = input, results = results, app = app, meta = meta }
		end,
		log_llm_failed = function(input, app, meta)
			world.metrics.failed[#world.metrics.failed + 1] = { input = input, app = app, meta = meta }
		end,
	}
	package.loaded["shortcuts.engine.script_control"] = {
		get_pause_epoch = function() return world.epoch end,
		is_paused = function() return world.paused end,
	}
end

--- Builds the HTTP module double, its two encoders the real ones.
--- @param world table
--- @param real_http table
--- @return table module
local function new_http(world, real_http)
	return {
		new = function(options)
			if world.refuse_clients then error(world.refuse_clients, 0) end
			if world.broken_client ~= nil then return world.broken_client end
			local index = #world.created + 1
			local label = CLIENT_ORDER[index] or ("late" .. index)
			local client = new_client(world, label, options)
			world.created[index] = client
			world.clients[label] = client
			return client
		end,
		encodeForQuery = real_http.encodeForQuery,
		encodePathSegment = real_http.encodePathSegment,
	}
end

--- Gives a world the actions and assertions the suites use.
--- @param world table
local function add_methods(world)
	--- Configures one entry and makes it active.
	--- @param entry table API entry.
	--- @return table entry
	function world.use(entry)
		world.api.set_entries({ entry })
		world.api.set_active_entry_id(entry.id)
		return entry
	end

	--- Loads the engine whose settings the prompts and the parser read, without
	--- its deferred reload of the stored entries: the test sets its own.
	function world.load_engine()
		require("ai.engine")
		world.timers = {}
	end

	--- Runs every timer armed so far, once.
	--- @return integer fired
	function world.fire_timers()
		local due = world.timers
		world.timers = {}
		local fired = 0
		for _, handle in ipairs(due) do
			if handle.timer ~= nil then
				handle.timer = nil
				fired = fired + 1
				handle.fn()
			end
		end
		return fired
	end

	--- Counts the log lines of a level that hold a plain text.
	--- @param level string
	--- @param text string
	--- @return integer count
	function world.logged(level, text)
		local count = 0
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(text, 1, true) then count = count + 1 end
		end
		return count
	end

	--- Asserts that exactly one line of a level holds a text.
	function world.assert_logged(level, text)
		local count = world.logged(level, text)
		if count ~= 1 then
			local lines = {}
			for _, line in ipairs(world.logs) do lines[#lines + 1] = line.level .. ": " .. line.text end
			error(("expected one %s line holding %q, got %d in:\n%s"):format(level, text, count,
				table.concat(lines, "\n")), 2)
		end
	end
end

--- Loads a fresh backend over fresh ports.
--- @return table world { api, clients, sent, timers, reads, logs, metrics, … }
function M.new()
	local world = { clients = {}, sent = {}, timers = {}, reads = {}, logs = {}, created = {},
		metrics = { ok = {}, failed = {} }, stored = {}, clock = 1000, paused = false, epoch = 1 }
	for name in pairs(package.loaded) do
		if type(name) == "string" and name:match("^ai%.engine") then package.loaded[name] = nil end
	end
	-- The immutable registry is read once, not once per world
	helpers.provide_timings()
	-- Bound to the native double of the world that loads it
	package.loaded["core.fs.adapters.json_codec"] = nil
	local real_http = require("core.network.adapters.http_client")
	install_ports(world)
	package.loaded["core.network.adapters.http_client"] = new_http(world, real_http)
	world.api = helpers.load_with_stubs("ai.engine.api.remote")
	-- The next world reads the real module again for its two encoders
	package.loaded["core.network.adapters.http_client"] = real_http
	world.servers = require("ai.engine.local_servers.local_servers")
	assert(#world.created == #CLIENT_ORDER, "api_remote creates another set of clients than this fixture names")
	add_methods(world)
	return world
end





-- ======================================
-- ======================================
-- ======= 3/ Entries And Answers =======
-- ======================================
-- ======================================

--- An OpenAI entry with a cleartext key.
--- @param fields table|nil Fields that replace the defaults.
--- @return table entry
function M.entry(fields)
	local entry = { id = "e1", provider = "openai", token = "sk-one", model = "plain-model", base_url = "" }
	for key, value in pairs(fields or {}) do entry[key] = value end
	return entry
end

--- A successful HTTP answer holding a JSON body.
--- @param body table
--- @return table response
function M.json_answer(body) return { ok = true, status = 200, body = Json.encode(body), headers = {} } end

--- A models list answer.
--- @param ... string Model ids.
--- @return table response
function M.models_answer(...)
	local data = {}
	for index, id in ipairs({ ... }) do data[index] = { id = id, object = "model" } end
	return M.json_answer({ object = "list", data = data })
end

--- A chat completion answer.
--- @param content string
--- @param usage table|nil
--- @return table response
function M.chat_answer(content, usage)
	return M.json_answer({ choices = { { index = 0, message = { role = "assistant", content = content } } }, usage = usage })
end

--- Asserts that a pause followed by a resume asks for no warmup: nothing the
--- backend did so far is still work of its own.
--- @param world table
function M.assert_nothing_to_resume(world)
	local warmup, asked = world.api.warmup, 0
	world.api.warmup = function() asked = asked + 1; return true end
	helpers.assert_eq(world.api.pause_warmup(), true)
	helpers.assert_eq(world.api.resume_warmup(), true)
	world.fire_timers()
	world.api.warmup = warmup
	helpers.assert_eq(asked, 0, "no warmup is left for a resume")
end

--- Records the calls of a callback.
--- @return table calls Array of packed arguments.
--- @return function record
function M.recorder()
	local calls = {}
	return calls, function(...) calls[#calls + 1] = table.pack(...) end
end

--- Asserts that a call raises an error holding a plain text.
--- @param call function
--- @param text string
function M.assert_raises(call, text)
	local raised = tostring(helpers.assert_throws(call, "expected an error holding: " .. text))
	helpers.assert_true(raised:find(text, 1, true) ~= nil, "expected an error holding " .. text .. ", got " .. raised)
end

--- Asserts that a scenario leaves no new global: a lost local would share one
--- request's state with every other request.
--- @param scenario function
function M.assert_no_new_global(scenario)
	-- A global an earlier case already leaked would hide this one: every name
	-- that is no library of Lua or Hammerspoon is set aside for the scenario
	local aside = {}
	for name, value in pairs(_G) do
		local private = type(name) == "string" and name:match("^_%l") ~= nil
		if private or (type(value) ~= "function" and type(value) ~= "table") then aside[name] = value end
	end
	aside._VERSION = nil
	for name in pairs(aside) do _G[name] = nil end
	local before = {}
	for name in pairs(_G) do before[name] = true end
	local ok, err = xpcall(scenario, debug.traceback)
	local created
	for name in pairs(_G) do if not before[name] then created = name end end
	if created ~= nil then _G[created] = nil end
	for name, value in pairs(aside) do _G[name] = value end
	if not ok then error(err, 0) end
	if created ~= nil then error("the scenario created the global " .. tostring(created), 2) end
end

--- Returns a callback that raises: its caller must contain and name it.
--- @return function
function M.raiser() return function() error("callback broke") end end

--- Decodes the body of a recorded request.
--- @param request table
--- @return table body
function M.body(request) return assert(Json.decode(request.body)) end

--- Loads a backend whose active entry is given, else the OpenAI one.
--- @param entry table|nil
--- @return table world
function M.active(entry)
	local world = M.new()
	world.use(entry or M.entry())
	return world
end

--- Sends one raw request.
--- @param w table World.
--- @param spec table|nil { model, system, full, tail, options }.
--- @return table answers, table failures Recorded callback calls.
function M.ask(w, spec)
	spec = spec or {}
	local answers, on_raw = M.recorder()
	local failures, on_fail = M.recorder()
	w.api.request_raw(spec.model, spec.system or "Be brief.", spec.full or "Hello", spec.tail or "lo", 0.3, 50,
		on_raw, on_fail, spec.options)
	return answers, failures
end

--- Asserts a single failure call and its arguments.
function M.assert_failure(failures, arguments, first)
	helpers.assert_eq(#failures, 1)
	helpers.assert_eq(failures[1].n, arguments)
	if first ~= nil then helpers.assert_eq(failures[1][1], first) end
end

--- Records on_success with the texts it carried at that moment, since the
--- strategies hand over a table they keep filling.
function M.success_recorder()
	local calls = {}
	return calls, function(results, ms, final, partial)
		local texts = {}
		for index, prediction in ipairs(results) do texts[index] = prediction.to_type end
		calls[#calls + 1] = { texts = table.concat(texts, "|"), ms = ms, final = final, partial = partial }
	end
end

--- The sampling of a sent request.
function M.sampling(request)
	local body = M.body(request)
	return body.temperature, body.max_tokens
end

--- Asserts two numbers equal but for the last bits.
function M.near(actual, expected)
	helpers.assert_true(math.abs(actual - expected) < 1e-9, "expected " .. expected .. ", got " .. tostring(actual))
end

--- Loads a backend with an active entry and the engine settings its prompts read.
--- @return table world
function M.with_engine()
	local world = M.new()
	world.load_engine()
	world.use(M.entry())
	return world
end

--- Asserts the only failure of a request.
function M.assert_failed(outcome, reason)
	helpers.assert_eq(#outcome.failures, 1)
	helpers.assert_eq(outcome.failures[1][1], reason)
	helpers.assert_eq(#(outcome.texts or {}), 0)
end

--- Loads a backend holding the given entries, none active.
function M.configured(...)
	local w = M.new()
	w.api.set_entries({ ... })
	return w
end

--- An LM Studio entry at an address the user typed.
function M.lmstudio(fields)
	local entry = { id = "l1", provider = "lmstudio", token = "", model = "", base_url = "http://127.0.0.1:9999/v1" }
	for key, value in pairs(fields or {}) do entry[key] = value end
	return entry
end

--- A generic entry on a loopback port no catalogue server claims.
--- @param fields table|nil Fields that replace the defaults.
--- @return table entry
function M.compat(fields)
	local entry = { id = "g1", provider = "openai_compat", token = "", model = "m", base_url = "http://127.0.0.1:5555/v1" }
	for key, value in pairs(fields or {}) do entry[key] = value end
	return entry
end

return M
