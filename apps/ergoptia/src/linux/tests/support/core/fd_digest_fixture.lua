--- tests/support/core/fd_digest_fixture.lua

--- ==============================================================================
--- MODULE: Scripted Descriptor Digest World
--- DESCRIPTION:
--- Every native port of core/network/engine/fd_sha256.lua as a recorded double,
--- with the timer, the source and the clock a case changes.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Digest = require("core.network.engine.fd_sha256")

local eq = helpers.assert_eq

-- The digest the scripted final call answers.
M.HEX = ("0123456789abcdef"):rep(4)
-- The receipt of a failure no native error explains.
M.UNKNOWN = { stage = "file_read", backend = "native_fs", native_errno_domain = "posix", failure_provenance = "unknown" }

--- One digest world. `ports` replaces native ports; each receives the world first.
--- @param change table|nil { ports, timer, length, fd, deadline }
--- @return table world
function M.world_of(change)
	change = change or {}
	local world = { now = 1, live = true, reads = {}, chunks = {}, frees = 0, delivered = {}, waiting = {}, created = 0 }
	local timer = { started = true, closed = false, cancels = 0 }
	function timer:cancel() self.cancels = self.cancels + 1; if not world.hold_timer then self.closed = true end; return true end
	function timer:is_settled() return self.closed end
	function timer:on_settled(listener) world.waiting[#world.waiting + 1] = listener; return true end
	for name, value in pairs(change.timer or {}) do timer[name] = value end
	world.timer = timer
	local natural = {
		now_ms = function() return world.now end,
		deadline = function(_, at, expire) world.deadline, world.expire = at, expire; return timer end,
		read = function(_, fd, capacity, offset, callback)
			world.reads[#world.reads + 1] = { fd = fd, capacity = capacity, offset = offset, answer = callback }
			return {}
		end,
		digest_create = function() world.created = world.created + 1; world.context = {}; return world.context end,
		digest_update = function(_, context, chunk)
			assert(rawequal(context, world.context))
			world.chunks[#world.chunks + 1] = chunk
			return true
		end,
		digest_final = function(_, context) assert(rawequal(context, world.context)); return M.HEX end,
		digest_free = function(_, context) assert(rawequal(context, world.context)); world.frees = world.frees + 1; return true end,
	}
	local ports = {}
	for name, port in pairs(natural) do
		local used = change.ports and change.ports[name] or port
		ports[name] = function(...) return used(world, ...) end
	end
	world.ports, world.natural = ports, natural
	function world.current() return world.live end
	--- Starts the digest of `length` bytes.
	function world.start()
		world.operation = Digest.new(ports).start(change.fd or 7, change.length or 3, function(...) return world.current(...) end,
			change.deadline or 100, function(...)
				world.delivered[#world.delivered + 1] = { count = select("#", ...), digest = (...), receipt = select(2, ...) }
				if world.on_delivery then world.on_delivery() end
			end)
		return world.operation
	end
	--- Answers the latest read.
	function world.answer(chunk, err) world.reads[#world.reads].answer(err, chunk) end
	--- Closes the timer as its native close callback does.
	function world.close_timer()
		timer.closed = true
		for _, listener in ipairs(world.waiting) do listener() end
	end
	return world
end

--- Asserts one delivered failure and a retired operation.
--- @param world table
--- @param label string
--- @param receipt table|nil M.UNKNOWN by default.
function M.failed(world, label, receipt)
	eq(#world.delivered, 1, label)
	eq(world.delivered[1].digest, nil, label)
	eq(world.delivered[1].receipt, receipt or M.UNKNOWN, label)
	eq(world.operation:is_settled(), true, label)
	eq(world.frees, world.context and 1 or 0, label)
end

return M
