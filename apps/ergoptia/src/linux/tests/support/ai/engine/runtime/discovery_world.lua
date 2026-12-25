--- tests/support/ai/engine/runtime/discovery_world.lua

--- ==============================================================================
--- MODULE: Local Server Discovery World
--- DESCRIPTION:
--- Loads the discovery owner over a two-server catalogue, a hand-settled port scan,
--- a hand-pumped event loop, scripted HTTP operations and an in-memory entry store.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Recording = require("tests.support.ai.engine.runtime.recording_logger")
local SUBJECT = "ai.engine.local_servers.local_servers"

local M = { ALPHA = "http://127.0.0.1:9001/v1", BETA = "http://127.0.0.1:9002/v1" }
--- The answer of a server that asks for a key.
M.NEEDS_KEY = { ok = false, status = 401, body = "" }

--- A consent that holds.
function M.yes() return true end

--- One models answer.
function M.models(...)
	local data = {}
	for _, id in ipairs({ ... }) do data[#data + 1] = { id = id } end
	return { ok = true, status = 200, body = Json.encode({ data = Json.array(data) }) }
end

--- One stored entry.
function M.entry(fields)
	local built = { id = "e1", provider = "alpha", base_url = M.ALPHA, token = "", model = "m", label = "E" }
	for key, value in pairs(fields or {}) do built[key] = value end
	return built
end

local function catalogue_double(catalogue)
	return { load = function()
		return catalogue.order or { "alpha", "beta" }, catalogue.servers or {
			alpha = { id = "alpha", label = "Alpha", base_url = M.ALPHA, auth = "optional" },
			beta = { id = "beta", label = "Beta", base_url = M.BETA, auth = "optional" },
		}, true, catalogue.discovery or { alpha = { name = "alpha" }, beta = { name = "beta" } }, {}, {},
			catalogue.identities or {}
	end }
end

--- A native operation that settles only when a case says so.
local function operation_double()
	local operation = { settled = false, cancels = 0 }
	function operation:is_settled() return self.settled end
	function operation:cancel() self.cancels = self.cancels + 1; return self.settled end
	return operation
end

local function scanner_double(world)
	return { scan_owned = function(entries, on_done, admission)
		local scan = { entries = entries, on_done = on_done, admission = admission, operation = operation_double() }
		world.scans[#world.scans + 1] = scan
		if world.during_scan then return world.during_scan(scan) end
		return scan.operation
	end }
end

local function entries_double(world)
	return {
		capture_source = function()
			if world.during_capture then world.during_capture() end
			return world.source
		end,
		source_is_current = function(receipt) return receipt ~= nil and receipt == world.source end,
		list = function() return world.entries end,
		get = function(id)
			for _, stored in ipairs(world.entries) do if stored.id == id then return stored end end
			return nil
		end,
		active = function() return world.active end,
		upsert_local = function(...)
			world.upserts[#world.upserts + 1] = { n = select("#", ...), ... }
			if world.upsert then return world.upsert(...) end
			return { id = "saved" }
		end,
	}
end

local function remote_double(world)
	return {
		provider = function(id) return { id = id, label = "OpenAI-like" } end,
		normalize_base_url = function(...)
			if world.normalize then return world.normalize(...) end
			return require("ai.engine.api.base_url").normalize(...)
		end,
		redact_url = function() return "<redacted>" end,
	}
end

local function http_double(world)
	return { get_owned = function(url, headers, options, callback)
		local operation = operation_double()
		operation.started = true
		function operation:on_settled(fn) self.observer = fn; return true end
		local call = { url = url, headers = headers, options = options, callback = callback, operation = operation }
		world.calls[#world.calls + 1] = call
		--- Delivers one response, then the physical close.
		function call.finish(response)
			callback(response)
			operation.settled = true
			if operation.observer then operation.observer() end
		end
		if world.during_get then return world.during_get(call) end
		return operation
	end }
end

--- Gives the world the steps of one sweep.
local function equip(world)
	--- Settles the latest port scan with each server's state.
	--- @param states table|nil Id -> fields merged over a running server at its default address.
	function world.scanned(states)
		local scan, results = world.scans[#world.scans], {}
		for _, described in ipairs(scan.entries) do
			local result = { id = described.id, running = true, pids = { 5 }, base_url = described.base_url,
				source = "default", port = 1, detail = "fake" }
			for key, value in pairs(states and states[described.id] or {}) do result[key] = value end
			-- As the shared policy answers: a stopped server has no port source.
			if not result.running then result.source = nil end
			results[described.id] = result
		end
		scan.on_done(results)
		scan.operation.settled = true
	end
	--- Runs the deferred work of one loop turn.
	function world.pump()
		local batch = world.deferred
		world.deferred = {}
		for _, fn in ipairs(batch) do fn() end
	end
	--- Runs one whole sweep; answers maps the port of each URL to its response.
	function world.sweep(Servers, answers, states, on_done)
		local from = #world.calls
		assert(Servers.rescan(M.yes, on_done) == true, "the rescan was refused")
		world.scanned(states)
		world.pump()
		for index = from + 1, #world.calls do
			local call = world.calls[index]
			call.finish(answers[call.url:match(":(%d+)/")] or { ok = false, status = 0, body = "" })
		end
	end
end

--- Loads the module over its doubles and runs one scenario.
--- @param scenario function Receives (Servers, world).
--- @param catalogue table|nil { order, servers, discovery, identities }.
function M.run(scenario, catalogue)
	local world = { entries = {}, source = {}, now = 0, calls = {}, scans = {}, deferred = {}, upserts = {} }
	equip(world)
	world.ports = scanner_double(world)
	local Doubles = require("tests.support.ai.engine.module_doubles").new(SUBJECT)
	Doubles.replace("core.logger.engine.shim", Recording.attach(world))
	Doubles.replace("ai.engine.local_servers.catalogue", catalogue_double(catalogue or {}))
	Doubles.replace("ai.engine.local_servers.ports", world.ports)
	Doubles.replace("ai.engine.settings.api_entries", entries_double(world))
	Doubles.replace("ai.engine.api.api_remote", remote_double(world))
	Doubles.replace("core.network.adapters.http_client", http_double(world))
	Doubles.replace("core.events.loop", { defer = function(fn)
		if world.defer then return world.defer(fn) end
		world.deferred[#world.deferred + 1] = fn
		return true
	end })
	Doubles.replace("core.logger.engine.monotonic", { now_ms = function()
		if world.clock_raises then error("clock lost") end
		return world.now
	end })
	package.loaded[SUBJECT] = nil
	local ok, err = xpcall(function() scenario(require(SUBJECT), world) end, debug.traceback)
	Doubles.restore()
	if not ok then error(err, 0) end
end

--- Starts one sweep of the first server only.
--- @return table|nil call Its latest probe.
function M.probe(Servers, world, admit, on_done)
	helpers.assert_eq(Servers.rescan(admit or M.yes, on_done), true)
	world.scanned({ beta = { running = false } })
	world.pump()
	return world.calls[#world.calls]
end

return M
