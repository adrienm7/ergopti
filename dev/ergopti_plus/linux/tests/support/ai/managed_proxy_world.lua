--- tests/support/ai/managed_proxy_world.lua

--- ==============================================================================
--- MODULE: Managed Ollama Proxy Test World
--- DESCRIPTION:
--- Builds the proxy port over scripted lookup, TCP and sign-in children and
--- records each call, result and log line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")
local Logger = require("core.logger.engine.shim")

local Proxy = helpers.load_module("ai.engine.ollama.managed_ollama_proxy")

local REGISTRY = require("ai.engine.ollama.registry").URL
local BLOB, THIRD = "https://blob.example", "https://third.example"
local RELAY, SOCKS = "http://relay.example:3128", "socks5://gate.example:1080"
local DIRECT = { ok = true, proxies = { "direct://" } }

--- Reads one shared contract.
local function contract(path)
	local file = assert(io.open(assert(Paths.shared(path)), "rb"))
	local bytes = file:read("*a")
	assert(file:close())
	return require("core.text.engine.json").decode(bytes)
end
local POLICY = assert(require("core.network.engine.proxy_policy_core").new(contract("core/network/data/proxy_policy.json")))
local RELAY_POLICY = assert(require("core.network.engine.proxy_auth_relay_core").new(contract("core/network/data/proxy_auth_relay.json")))

--- The shared policy under a fixed user override.
local function override(choice)
	return setmetatable({ route = function(url, environment) return POLICY.route(url, environment, choice) end }, { __index = POLICY })
end

--- A receipt naming the given PAC entries.
local function pac(...) return { ok = true, proxies = { ... } } end

--- Valid constructor dependencies over a recording world.
--- @param w table World.
--- @return table deps
local function dependencies(w)
	--- Starts one fake child; an answer present in `scripted` is given inline.
	local function start(kind, call, callback, scripted)
		call.kind, call.callback = kind, callback
		w.calls[#w.calls + 1] = call
		if w.refuse == kind then return nil, "refused" end
		local child = { settled = false, subscribed = 0, cancelled = 0, listeners = {} }
		call.child = child
		function child.is_settled() return child.settled end
		function child.on_settled(listener)
			child.subscribed = child.subscribed + 1
			child.listeners[#child.listeners + 1] = listener
			return true
		end
		function child.cancel() child.cancelled = child.cancelled + 1; return w.cancel_answer end
		function child.settle()
			child.settled = true
			for _, listener in ipairs(child.listeners) do listener() end
		end
		if scripted then callback(unpack(scripted, 1, 2)) end
		return child
	end
	return {
		policy = w.policy or POLICY, environment = function() return w.rows end, timeout_ms = 3000, owner = "owner",
		origins = w.origins or { REGISTRY, BLOB }, probe_timeout_ms = 1000,
		relay_address = w.relay_address or require("core.network.adapters.tcp_probe").relay_address,
		lookup = function(url, options, callback)
			local receipt = w.receipts[url]
			return start("lookup", { url = url, options = options }, callback, receipt and { receipt })
		end,
		probe = function(host, port, timeout_ms, callback)
			return start("tcp", { host = host, port = port, timeout_ms = timeout_ms }, callback, w.reach)
		end,
		relay = { policy = RELAY_POLICY, timeout_ms = 4000, probe = function(upstream, authority, options, callback)
			return start("relay", { upstream = upstream, authority = authority, options = options }, callback, w.sign_in)
		end },
	}
end

--- Runs one operation and records its calls, results and log lines.
--- @param options table World overrides: receipts, reach, sign_in, rows, policy,
---   origins, refuse, remaining (value or function), authorized (function), done.
--- @param body function|nil Called as body(w) while the log is recorded.
--- @return table w
local function run(options, body)
	local w = { rows = {}, receipts = {}, calls = {}, results = {}, logs = {}, readings = 0, remaining = 5000, cancel_answer = true }
	for key, value in pairs(options) do w[key] = value end
	local saved = {}
	for _, level in ipairs({ "info", "warn", "error" }) do
		saved[level] = Logger[level]
		Logger[level] = function(component, message, ...)
			helpers.assert_eq(component, "ai.engine.ollama.managed_ollama_proxy")
			w.logs[#w.logs + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	local ok, failure = pcall(function()
		w.operation = Proxy.new(dependencies(w))({ remaining_ms = function()
			w.readings = w.readings + 1
			if type(w.remaining) == "function" then return w.remaining(w.readings, w) end
			return w.remaining
		end }, function()
			if w.authorized then return w.authorized(w) end
			return true
		end, w.done or function(result) w.results[#w.results + 1] = result end)
		if body then body(w) end
	end)
	for level, original in pairs(saved) do Logger[level] = original end
	assert(ok, failure)
	return w
end

--- Asserts the one published refusal.
local function refused(w, reason, label)
	helpers.assert_eq(w.results, { { ok = false, error = reason } }, label)
end

--- The kinds of the children started, in order.
local function kinds(w)
	local names = {}
	for _, call in ipairs(w.calls) do names[#names + 1] = call.kind end
	return table.concat(names, " ")
end

--- A counter usable as a settlement listener.
local function counter()
	local seen = { count = 0 }
	return seen, function() seen.count = seen.count + 1 end
end

return {
	Proxy = Proxy,
	REGISTRY = REGISTRY,
	BLOB = BLOB,
	THIRD = THIRD,
	RELAY = RELAY,
	SOCKS = SOCKS,
	DIRECT = DIRECT,
	override = override,
	pac = pac,
	dependencies = dependencies,
	run = run,
	refused = refused,
	kinds = kinds,
	counter = counter,
}
