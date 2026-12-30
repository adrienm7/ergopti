--- tests/support/ai/engine/runtime/inventory_ports_world.lua

--- ==============================================================================
--- MODULE: Model Inventory Ports World
--- DESCRIPTION:
--- Controlled timer, HTTP, clock and engine owners around the real model
--- inventory. Each native operation is settled, refused or altered by the case,
--- and every check of the engine's source is counted, so one can be falsified.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.ai.engine.runtime.recording_logger")
local with_modules = require("tests.support.ai.engine.runtime.composition_ports_world").with_modules

local M = {}

M.ENGINE = "ai.engine.prediction.engine"
M.HTTP = "core.network.adapters.http_client"
M.DEFERRED = "core.network.engine.managed_http_deadline"
M.ORIGIN = "http://127.0.0.1:11434"

--- A native operation the case settles by hand.
--- @param done function Its logical callback.
--- @return table operation
local function operation(done)
	local op = { started = true, closed = false, cancels = 0, asked = 0, listeners = {} }
	function op.is_settled(self) self.asked = self.asked + 1; return self.closed end
	function op.settled_result(self) return self.result end
	function op.on_settled(self, listener) self.listeners[#self.listeners + 1] = listener; return true end
	function op.cancel(self)
		self.cancels = self.cancels + 1
		if self.on_cancel then return self:on_cancel() end
		if not self.closed then self:close() end
		return true
	end
	--- Reports the physical end to every listener.
	function op.close(self)
		self.closed = true
		for _, listener in ipairs(self.listeners) do listener() end
	end
	op.fire = done
	--- Runs the logical callback, then the physical end.
	function op.finish(self) done(); self:close() end
	return op
end

--- Hands one operation out, altered by the case before the inventory sees it.
local function give(world, kind, done, call)
	local op = operation(done)
	op.call = call
	world[kind][#world[kind] + 1] = op
	local alter = world["alter_" .. kind]
	if alter then return alter(op) end
	return op
end

local function engine_owner(world)
	local engine = {}
	function engine.capture_runtime_response()
		world.captures = world.captures + 1
		if world.on_capture then world.on_capture(world.captures) end
		return { number = world.captures }
	end
	function engine.runtime_response_current(receipt, origin)
		world.asked = { receipt = receipt, origin = origin }
		world.checks = world.checks + 1
		if world.on_check then world.on_check(world.checks) end
		if world.checks == world.lost_at or receipt == nil or receipt.number == world.expired then return false end
		return world.source_answer
	end
	return engine
end

--- One model list answer.
--- @param models table Decoded rows.
--- @return table result
function M.answer(models)
	local Json = require("core.text.engine.json")
	return { ok = true, status = 200, body = #models == 0 and '{"models":[]}' or Json.encode({ models = models }) }
end

--- Runs a body over a fresh inventory whose native owners are all controlled.
--- @param body function Receives the world.
--- @param change function|nil Adjusts the world and its context before creation.
function M.run(body, change)
	local world = { deferred = {}, http = {}, captures = 0, checks = 0, changes = 0, source_answer = true, retained = true }
	local recorder = RecordingLogger.attach(world)
	world.log = setmetatable({}, { __index = function(_, level)
		return function(...)
			recorder[level](...)
			if world.on_log then world.on_log(level) end
		end
	end })
	world.engine = engine_owner(world)
	world.clock = function() return 1234 end
	world.monotonic = { now_ms = function() return world.clock() end }
	world.client = { get_owned = function(url, headers, options, done)
		return give(world, "http", done, { url = url, headers = headers, options = options })
	end }
	world.deadline = { start = function(instant, done) return give(world, "deferred", done, { instant = instant }) end }
	world.context = { engine = world.engine, capture = world.engine.capture_runtime_response,
		current = world.engine.runtime_response_current, origin = M.ORIGIN,
		retained = function() return world.retained end,
		changed = function()
			world.changes = world.changes + 1
			if world.on_change then world.on_change() end
		end }
	if change then change(world) end
	--- Fires the newest timer, then answers its request with these rows.
	function world.acquire(models)
		world.deferred[#world.deferred]:finish()
		local request = assert(world.http[#world.http], "the timer dispatched no request")
		request.result = M.answer(models)
		request:finish()
	end
	with_modules({ [M.ENGINE] = world.engine, [M.HTTP] = world.client, [M.DEFERRED] = world.deadline,
		["core.logger.engine.monotonic"] = world.monotonic, ["core.logger.engine.shim"] = world.log }, function()
		world.inventory = helpers.fresh_module("ai.engine.local_servers.model_inventory").new(world.context)
		body(world)
	end)
end

return M
