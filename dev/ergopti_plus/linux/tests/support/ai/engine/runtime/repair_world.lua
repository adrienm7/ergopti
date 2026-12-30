--- tests/support/ai/engine/runtime/repair_world.lua

--- ==============================================================================
--- MODULE: Runtime Repair Controlled World
--- DESCRIPTION:
--- A runtime repair controller over manual ports, shared by the boundary suites.
--- Every native operation stays open until the case closes it, unless
--- `w.hold[kind]` is unset and it is cancelled.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "ai.engine.local_servers.runtime_repair"
local previous = package.loaded[NAME]
local Repair = helpers.load_module(NAME)
package.loaded[NAME] = previous

local M = {}

M.Repair = Repair
M.ORIGIN = "http://127.0.0.1:11434"
M.BINARY = "/opt/ollama/bin/ollama"
M.TIMEOUT, M.POLL = 1000, 100

--- @return table receipt A readiness answer of a serving runtime.
local function ready_receipt()
	return { ok = true, status = 200, body = '{"version":"0.24.0"}' }
end

--- Registers one controlled native operation of `kind`.
--- @param w table The world.
--- @param kind string
--- @param done function|nil The completion the port was handed.
--- @return table operation
local function operation(w, kind, done)
	local result = { started = true, closed = false, listeners = {}, cancels = 0, done = done, kind = kind }
	function result:is_settled() return self.closed end
	function result:is_current()
		if w.on_is_current then w.on_is_current(self) end
		return not self.closed and self.current_answer ~= false
	end
	function result:is_running()
		if w.on_is_running then w.on_is_running(self) end
		return not self.closed and not self.exited
	end
	function result:on_settled(fn) self.listeners[#self.listeners + 1] = fn return true end
	function result:close()
		self.closed = true
		local listeners = self.listeners
		self.listeners = {}
		for _, fn in ipairs(listeners) do fn() end
	end
	function result:cancel()
		self.cancels = self.cancels + 1
		if not w.hold[kind] then self:close() end
		return self.closed
	end
	function result:answer(value)
		self.done(value)
		self:close()
	end
	if w.shape and w.shape[kind] then result = w.shape[kind](result) end
	w.ops[kind] = w.ops[kind] or {}
	table.insert(w.ops[kind], result)
	return result
end

--- The ports of the source, the clock and every acquisition stage.
--- @param w table The world.
--- @return table ports
local function stage_ports(w)
	local ports = {}
	function ports.current(snapshot)
		if w.on_current then w.on_current(snapshot) end
		if w.current_answer ~= nil then return w.current_answer end
		return w.source
	end
	function ports.now_ms() return w.now end
	function ports.after(ms, done)
		local kind = w.ops.master and "retry" or "master"
		local timer = operation(w, kind, done)
		timer.ms = ms
		return timer
	end
	function ports.resolve(snapshot)
		w.seen.resolve = snapshot
		if w.on_resolve then w.on_resolve() end
		if w.answer ~= nil then return w.answer end
		return w.installed and { status = "installed", runtime = w.runtime } or { status = "missing" }
	end
	function ports.install(snapshot, budget, current, done)
		w.seen.install = { snapshot, budget, current }
		return operation(w, "install", done)
	end
	function ports.verify(runtime, budget, current, fresh, done)
		w.seen.verify = { runtime, budget, current, fresh }
		local verified = operation(w, "verify", done)
		if not w.async_verify then verified:answer({ ok = true }) end
		return verified
	end
	function ports.start_service(binary, args, service_options, done)
		w.seen.service = { binary, args, service_options }
		return operation(w, "service", done)
	end
	function ports.probe(url, budget, current, done)
		w.seen.probe = { url, budget, current }
		return operation(w, "probe", done)
	end
	if w.with_network then
		function ports.network(budget, authorized, done)
			w.seen.network = { budget, authorized }
			return operation(w, "network", done)
		end
	end
	return ports
end

--- Adds the writer, application witness and compensation ports.
--- @param w table The world.
--- @param ports table
local function add_application_ports(w, ports)
	function ports.publish(snapshot, accept)
		w.seen.publish = snapshot
		w.accept = accept
		if w.publish then return w.publish(accept) end
		w.source = false
		return accept(w.proof)
	end
	function ports.app_capture(proof, snapshot, runtime, origin)
		w.seen.capture = { proof, snapshot, runtime, origin }
		if w.on_capture then w.on_capture() end
		if w.capture_answer ~= nil then return w.capture_answer end
		return proof
	end
	function ports.app_current(source, runtime, origin)
		w.seen.app_current = { source, runtime, origin }
		if w.on_app_current then w.on_app_current() end
		return w.app_source
	end
	function ports.compensate(snapshot)
		w.seen.compensate = snapshot
		w.compensations = (w.compensations or 0) + 1
		return w.restored
	end
end

--- Adds the case helpers that drive and read the world.
--- @param w table The world.
local function add_drivers(w)
	function w:start(action, consent)
		if action == nil then action = "start" end
		if consent == nil then consent = true end
		self.request = self.controller:start(self.snapshot, action, consent, function(result)
			self.completed, self.result = self.completed + 1, result
		end)
		return self.request
	end
	function w:last(kind) return self.ops[kind] and self.ops[kind][#self.ops[kind]] end
	function w:count(kind) return self.ops[kind] and #self.ops[kind] or 0 end
	function w:ready() self:last("probe"):answer(ready_receipt()) end
	--- A repair driven all the way to an acknowledged running application.
	function w:running()
		self:start()
		self:ready()
		helpers.assert_eq(self.request.result.ok, true)
		return self.request
	end
end

--- A controller over manual ports.
--- @param options table|nil Initial world fields.
--- @return table w
function M.world(options)
	local w = { now = 0, source = true, app_source = true, runtime_source = true, installed = true,
		hold = {}, ops = {}, seen = {}, completed = 0 }
	for key, value in pairs(options or {}) do w[key] = value end
	w.snapshot = { origin = M.ORIGIN }
	w.proof = {}
	w.runtime = {
		current = function() return w.runtime_source end,
		executable = function() return w.binary_path or M.BINARY end,
	}
	w.op = function(kind, done) return operation(w, kind, done) end
	local ports = stage_ports(w)
	add_application_ports(w, ports)
	w.ports = ports
	w.controller = Repair.new(ports, { bootstrap_timeout_ms = M.TIMEOUT, poll_ms = M.POLL })
	add_drivers(w)
	return w
end

--- Asserts that the latest request was refused for `reason`.
--- @param w table The world.
--- @param reason string
function M.refused(w, reason)
	helpers.assert_eq(w.request.result.ok, false)
	helpers.assert_eq(w.request.result.error, reason)
end

return M
