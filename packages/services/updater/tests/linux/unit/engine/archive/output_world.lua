--- tests/unit/updater/engine/archive/output_world.lua

--- ==============================================================================
--- MODULE: Archive Output World
--- DESCRIPTION:
--- A modeled native world for one retained archive output lease: every port,
--- the stdout producer, its reader and the hash owner answer what a test sets,
--- and record what the lease asked of them.
--- ==============================================================================

local Output = require("updater.engine.archive_output")

local M = {}

M.DIGEST = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
M.DIRECTORY = "/owned"
M.FD = 7
M.DEADLINE = 100
M.HASH_DEADLINE = 80

local function fire(listeners)
	for _, listener in ipairs(listeners) do listener() end
end

--- A physical stdout producer. `probe` runs on every settlement question.
function M.producer()
	local producer = { settled = false, listeners = {}, probes = 0 }
	function producer:is_settled()
		self.probes = self.probes + 1
		if self.probe then self.probe(self) end
		return self.settled
	end
	function producer:on_settled(listener)
		self.listeners[#self.listeners + 1] = listener
		if self.subscribe then return self.subscribe(self) end
		return true
	end
	function producer:ack()
		self.settled = true
		fire(self.listeners)
	end
	return producer
end

--- The native reader of one producer.
function M.input()
	local input = { closed = false, probes = 0, aborts = 0, listeners = {} }
	function input:reader_closed(ticket, producer)
		self.probes = self.probes + 1
		self.asked = { ticket, producer }
		if self.probe then return self.probe(self) end
		return self.closed
	end
	function input:on_reader_closed(_, _, listener)
		self.listeners[#self.listeners + 1] = listener
		if self.subscribe then return self.subscribe(self, listener) end
		return true
	end
	function input:abort(ticket, producer)
		self.aborts = self.aborts + 1
		self.aborted = { ticket, producer }
		if self.on_abort then self.on_abort(self) end
		return true
	end
	function input:ack()
		self.closed = true
		fire(self.listeners)
	end
	function input:notify() fire(self.listeners) end
	return input
end

local function timer(world)
	local owner = { started = true, settled = false, listeners = {} }
	function owner:is_settled() return self.settled end
	function owner:cancel()
		world.timer_cancels = world.timer_cancels + 1
		if world.on_timer_cancel then world.on_timer_cancel(world) end
		return true
	end
	function owner:on_settled(listener)
		self.listeners[#self.listeners + 1] = listener
		return true
	end
	function owner:ack()
		self.settled = true
		fire(self.listeners)
	end
	return owner
end

local function hash_operation(world)
	local operation = { settled = false, listeners = {}, cancels = 0 }
	function operation.is_settled() return operation.settled end
	function operation.cancel()
		operation.cancels = operation.cancels + 1
		if world.on_hash_cancel then world.on_hash_cancel(world) end
		return true
	end
	function operation.on_settled(_, listener)
		operation.listeners[#operation.listeners + 1] = listener
		return true
	end
	function operation.fire() fire(operation.listeners) end
	return operation
end

local function ports_of(world)
	return {
		now_ms = function()
			world.clock_calls = world.clock_calls + 1
			if world.on_clock then return world.on_clock(world) end
			return world.now
		end,
		deadline = function(deadline, expire)
			world.armed, world.expire = deadline, expire
			if world.arm then return world.arm(world) end
			return world.timer
		end,
		open = function(directory)
			world.opens = world.opens + 1
			world.opened = directory
			if world.open then return world.open(world) end
			return M.FD
		end,
		truncate = function(fd, length)
			world.truncated[#world.truncated + 1] = { fd = fd, length = length }
			if world.truncate then return world.truncate(world) end
			return true
		end,
		write = function(fd, chunk, offset, callback)
			world.writes[#world.writes + 1] = { fd = fd, chunk = chunk, offset = offset, ack = callback }
			if world.submit then return world.submit(world, callback) end
			return {}
		end,
		close = function(fd)
			world.closes = world.closes + 1
			world.closed_fd = fd
			if world.close then return world.close(world) end
			return true
		end,
		hash = function(fd, length, current, deadline, callback)
			local request = { fd = fd, length = length, current = current, deadline = deadline,
				done = callback, operation = hash_operation(world) }
			world.hashes[#world.hashes + 1] = request
			if world.hash then return world.hash(world, request) end
			return request.operation
		end,
	}
end

local function state()
	local world = { now = 0, current = true, owner = {}, opens = 0, closes = 0, clock_calls = 0,
		current_calls = 0, timer_cancels = 0, truncated = {}, writes = {}, hashes = {}, results = {},
		delivered = {} }
	world.timer = timer(world)
	world.current_fn = function(owner)
		world.current_calls = world.current_calls + 1
		assert(owner == world.owner, "the captured owner is the one asked about")
		if world.on_current then
			local answer = world.on_current(world)
			if answer ~= nil then return answer end
		end
		return world.current
	end
	return world
end

--- Adds the actions a test performs on a reserved lease.
local function actions(world)
	function world:begin(input)
		self.ticket = assert(self.lease:begin())
		self.producer = M.producer()
		self.input = input
		if input then
			assert(self.lease:bind_input(self.ticket, self.producer, input))
		else
			assert(self.lease:bind(self.ticket, self.producer))
		end
		return self.ticket
	end
	function world:callback()
		return function(ok, receipt)
			self.results[#self.results + 1] = { ok = ok, receipt = receipt }
		end
	end
	function world:write(chunk) return self.lease:write(self.ticket, chunk, self:callback()) end
	function world:ack(index, err, count) self.writes[index].ack(err, count) end
	--- The stream ends: stdout EOF, then the child's physical exit.
	function world:finish_stream()
		assert(self.lease:eof(self.ticket))
		self.producer:ack()
	end
	--- A complete attempt holding `chunk`.
	function world:fill(chunk)
		self:begin()
		assert(self:write(chunk))
		self:ack(#self.writes, nil, #chunk)
		self:finish_stream()
	end
	function world:seal(digest, deadline)
		return self.lease:seal_sha256(self.ticket, digest or M.DIGEST, deadline or M.HASH_DEADLINE,
			function(value, receipt, token, reason)
				self.delivered[#self.delivered + 1] = { digest = value, receipt = receipt, token = token,
					reason = reason }
				if self.on_delivered then self.on_delivered(self) end
			end)
	end
	function world:hashed(digest, err)
		local request = self.hashes[#self.hashes]
		request.operation.settled = true
		request.done(digest, err)
		request.operation.fire()
	end
end

--- Reserves one lease. `configure` sets the world's answers before the reserve.
--- @param configure function|nil
--- @param observe boolean|nil Attach an owner observer capturing the lease.
--- @return table world
function M.new(configure, observe)
	local world = state()
	if configure then configure(world) end
	world.ports = ports_of(world)
	if observe or world.retain then
		world.ports.retain_owner = function(lease)
			world.observed = lease
			if world.retain then return world.retain(world, lease) end
			return true
		end
	end
	world.factory = Output.new(world.ports)
	actions(world)
	world.lease, world.refusal = world.factory.reserve(world.directory or M.DIRECTORY, world.owner,
		world.current_fn, M.DEADLINE)
	return world
end

return M
