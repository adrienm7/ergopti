--- tests/unit/core/network/engine/test_fd_sha256_ownership.lua

--- ==============================================================================
--- MODULE: Retained Descriptor Digest Ownership
--- DESCRIPTION:
--- Scripts every native port of the descriptor digest and changes one answer at a
--- time: a digest is published once, only for the exact bytes and only while its
--- source and deadline still hold, and no native debt is ever reported settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Digest = require("core.network.engine.fd_sha256")

local eq = helpers.assert_eq
local HEX = ("0123456789abcdef"):rep(4)
local LIMIT = 9007199254740991 -- The largest integer a Lua number counts exactly.
local CHUNK = 65536
local UNKNOWN = { stage = "file_read", backend = "native_fs", native_errno_domain = "posix", failure_provenance = "unknown" }


-- ==================================
-- ==================================
-- ======= 1/ Scripted Ports ========
-- ==================================
-- ==================================

--- One digest world. `ports` replaces native ports; each receives the world first.
--- @param change table|nil { ports, timer, length, fd, deadline }
--- @return table world
local function world_of(change)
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
		digest_final = function(_, context) assert(rawequal(context, world.context)); return HEX end,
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
--- @param receipt table|nil UNKNOWN by default.
local function failed(world, label, receipt)
	eq(#world.delivered, 1, label)
	eq(world.delivered[1].digest, nil, label)
	eq(world.delivered[1].receipt, receipt or UNKNOWN, label)
	eq(world.operation:is_settled(), true, label)
	eq(world.frees, world.context and 1 or 0, label)
end

--- Raises.
local function raise() error("native") end


-- ==================================
-- ==================================
-- ======= 2/ Admission =============
-- ==================================
-- ==================================

helpers.describe("descriptor digest admission", function()
	helpers.it("starts only from exact numbers, functions and a whole set of ports", function()
		eq(pcall(Digest.new, nil), false)
		local function never() error("a refused start calls nothing") end
		local world = world_of()
		local factory = Digest.new(world.ports)
		for _, case in ipairs({ { -1, 3, never, 9, never }, { 0.5, 3, never, 9, never }, { "7", 3, never, 9, never }, { 7, 0, never, 9, never },
			{ 7, -1, never, 9, never }, { 7, 1.5, never, 9, never }, { 7, LIMIT + 1, never, 9, never }, { 7, 3, true, 9, never },
			{ 7, 3, never, -1, never }, { 7, 3, never, 0 / 0, never }, { 7, 3, never, math.huge, never }, { 7, 3, never, "9", never },
			{ 7, 3, never, 9, true } }) do
			eq(factory.start(unpack(case)), nil, helpers.inspect(case))
		end
		for name in pairs(world.natural) do
			world = world_of()
			world.ports[name] = nil
			eq(world.start(), nil, name)
		end
		eq(#world.reads, 0)
	end)
	helpers.it("reads the first descriptor, the shortest and the longest countable file", function()
		for _, case in ipairs({ { 0, 1, 2 }, { 7, LIMIT, CHUNK }, { 7, CHUNK - 1, CHUNK }, { 7, CHUNK, CHUNK } }) do
			local world = world_of({ fd = case[1], length = case[2], deadline = LIMIT })
			assert(world.start())
			eq(world.reads[1].fd, case[1])
			eq(world.reads[1].offset, 0)
			eq(world.reads[1].capacity, case[3])
			eq(world.deadline, LIMIT)
		end
	end)
	helpers.it("acquires nothing for a source or a clock it cannot admit", function()
		for index, change in ipairs({ { live = false }, { live = 1 }, { current = raise }, { now = 100 }, { now = 101 }, { now = -1 }, { now = 0 / 0 },
			{ now = "1" }, { now = LIMIT + 1 } }) do
			local world = world_of()
			for name, value in pairs(change) do world[name] = value end
			world.start()
			failed(world, "case " .. index)
			eq(world.created, 0)
			eq(world.deadline, nil)
		end
		local world = world_of({ ports = { now_ms = function() error(1, 0) end } })
		world.start()
		failed(world, "clock")
		world = world_of()
		world.now = 99.5
		world.start()
		eq(#world.reads, 1, "any time before the deadline admits")
	end)
end)

helpers.describe("descriptor digest deadline and context", function()
	helpers.it("opens no context without an armed deadline", function()
		for label, timer in pairs({ unstarted = { started = false }, inexact = { started = 1 }, unsubscribed = { on_settled = function() return false end },
			raising = { on_settled = raise } }) do
			local world = world_of({ timer = timer })
			world.start()
			failed(world, label)
			eq(world.created, 0, label)
			eq(world.timer.cancels, 1, label)
		end
	end)
	helpers.it("keeps the debt of a deadline it cannot observe", function()
		local ports = { raising = raise, absent = function() return nil end, text = function() return "timer" end }
		for _, method in ipairs({ "cancel", "is_settled", "on_settled" }) do
			ports[method] = function(world) world.timer[method] = nil; return world.timer end
		end
		for label, deadline in pairs(ports) do
			local world = world_of({ ports = { deadline = deadline } })
			world.start()
			eq(world.operation:is_settled(), false, label)
			eq(#world.delivered, 0, label)
			eq(world.created, 0, label)
		end
	end)
	helpers.it("admits the source again after the deadline is armed", function()
		local world = world_of({ ports = { deadline = function(world, _, expire) world.expire = expire; world.live = false; return world.timer end } })
		world.start()
		failed(world, "withdrawn")
		eq(world.created, 0)
		world = world_of({ ports = { deadline = function(world, _, expire) expire(); eq(#world.delivered, 0); return world.timer end } })
		world.start()
		failed(world, "expired while arming")
		eq(world.created, 0)
	end)
	helpers.it("tells an absent context from an unknown allocation", function()
		local world = world_of({ ports = { digest_create = function() return nil end } })
		world.start()
		failed(world, "absent")
		eq(#world.reads, 0)
		world = world_of({ ports = { digest_create = raise } })
		world.start()
		eq(world.operation:is_settled(), false)
		eq(#world.delivered, 0)
		eq(world.frees, 0)
		eq(#world.reads, 0)
	end)
	helpers.it("frees a context whose creation cancelled the operation", function()
		local world = world_of({ ports = { digest_create = function(world) world.expire(); return world.natural.digest_create() end } })
		world.start()
		failed(world, "expired")
		eq(#world.reads, 0)
	end)
end)


-- ==================================
-- ==================================
-- ======= 3/ Reading ===============
-- ==================================
-- ==================================

helpers.describe("descriptor digest reading", function()
	helpers.it("hashes bounded chunks in order and publishes only after a separate end of file", function()
		local world = world_of({ length = CHUNK + 2 })
		world.start()
		world.answer(("a"):rep(CHUNK))
		world.answer("b")
		world.answer("c")
		eq(#world.delivered, 0, "the last byte is not the end of the file")
		eq(world.operation:is_settled(), false)
		world.answer("")
		local asked = {}
		for _, read in ipairs(world.reads) do asked[#asked + 1] = { read.offset, read.capacity } end
		eq(asked, { { 0, CHUNK }, { CHUNK, 3 }, { CHUNK + 1, 2 }, { CHUNK + 2, 1 } })
		eq(world.chunks, { ("a"):rep(CHUNK), "b", "c" })
		eq(#world.delivered, 1)
		eq(world.delivered[1].digest, HEX)
		eq(world.delivered[1].receipt, nil)
		eq(world.frees, 1)
		eq(world.timer.cancels, 1)
		eq(world.operation:is_settled(), true)
		world.answer("")
		world.operation:cancel()
		world.expire()
		eq(#world.delivered, 1)
		eq(world.frees, 1)
	end)
	helpers.it("completes over a port that answers inside the call, with or without a request", function()
		for _, request in ipairs({ {}, false }) do
			local parts = { "ab", "c", "" }
			local world = world_of({ ports = { read = function(_, _, _, _, callback) callback(nil, table.remove(parts, 1)); return request or nil end } })
			world.start()
			eq(world.delivered[1].digest, HEX)
			eq(world.chunks, { "ab", "c" })
			eq(#world.delivered, 1)
		end
		local world
		world = world_of({ ports = { read = function(_, ...)
			world.natural.read(world, ...)
			if #world.reads > 1 then return {} end
			world.answer("abc")
			return nil
		end } })
		world.start()
		eq(#world.delivered, 0, "an answered call is no refusal of the read that followed it")
		world.answer("")
		eq(world.delivered[1].digest, HEX)
	end)
	helpers.it("refuses a file that is shorter or longer than its committed length", function()
		for _, parts in ipairs({ { "" }, { "ab", "" }, { "abcd" }, { "ab", "cd" }, { "abc", "d" }, { "abcde" } }) do
			local world = world_of()
			world.start()
			for _, part in ipairs(parts) do world.answer(part) end
			failed(world, table.concat(parts, ","))
			assert(#table.concat(world.chunks) <= 3, "no byte beyond the committed length is hashed")
		end
	end)
	helpers.it("keeps a typed native error and invents none", function()
		for _, case in ipairs({ { { errno = "EIO" }, "EIO" }, { { errno = 5 } }, { "EIO" }, { {} } }) do
			local world = world_of()
			world.start()
			world.answer(nil, case[1])
			failed(world, helpers.inspect(case[1]), { stage = "file_read", backend = "native_fs", native_errno_domain = "posix",
				native_errno = case[2], failure_provenance = case[2] and "verified" or "unknown" })
		end
		for _, chunk in ipairs({ 7, false }) do
			local world = world_of()
			world.start()
			world.answer(chunk)
			failed(world, tostring(chunk))
		end
		local world = world_of()
		world.start()
		world.answer("abc", { errno = "EIO" })
		failed(world, "an error wins over useful bytes", { stage = "file_read", backend = "native_fs", native_errno_domain = "posix",
			native_errno = "EIO", failure_provenance = "verified" })
	end)
end)

helpers.describe("descriptor digest native steps", function()
	helpers.it("retires a refused read at once and an unknown one only at its answer", function()
		local world = world_of({ ports = { read = function() return nil end } })
		world.start()
		failed(world, "refused")
		world = world_of({ ports = { read = function(world, ...) world.natural.read(world, ...); error("submitted") end } })
		world.start()
		eq(world.operation:is_settled(), false)
		eq(#world.delivered, 0)
		eq(world.frees, 0)
		world.answer("abc")
		failed(world, "unknown")
		eq(world.chunks, {})
	end)
	helpers.it("admits the source and the deadline again around each native step", function()
		for _, revoke in ipairs({ function(world) world.live = false end, function(world) world.now = 100 end }) do
			local world = world_of()
			world.start()
			revoke(world)
			world.answer("abc")
			failed(world, "before the chunk")
			eq(world.chunks, {})
			world = world_of({ ports = { digest_update = function(world) revoke(world); return true end } })
			world.start()
			world.answer("abc")
			failed(world, "during the update")
			eq(#world.reads, 1)
			local finals = 0
			world = world_of({ ports = { digest_final = function() finals = finals + 1; return HEX end } })
			world.start()
			world.answer("abc")
			revoke(world)
			world.answer("")
			failed(world, "before the final")
			eq(finals, 0)
			world = world_of({ ports = { digest_final = function(world) revoke(world); return HEX end } })
			world.start()
			world.answer("abc")
			world.answer("")
			failed(world, "during the final")
		end
	end)
	helpers.it("refuses an update or a final digest it cannot trust", function()
		for _, update in ipairs({ raise, function() return false end, function() return 1 end }) do
			local world = world_of({ ports = { digest_update = update } })
			world.start()
			world.answer("abc")
			failed(world, "update")
			eq(#world.reads, 1)
		end
		for _, final in ipairs({ function() error(HEX, 0) end, function() return nil end, function() return HEX:sub(2) end, function() return HEX .. "0" end,
			function() return HEX:upper() end, function() return "g" .. HEX:sub(2) end, function() return HEX:sub(2) .. "\n" end }) do
			local world = world_of({ ports = { digest_final = final } })
			world.start()
			world.answer("abc")
			world.answer("")
			failed(world, "final")
		end
	end)
end)


-- ==================================
-- ==================================
-- ======= 4/ Retirement ============
-- ==================================
-- ==================================

helpers.describe("descriptor digest retirement", function()
	helpers.it("revokes at once and settles at the pending read's own answer", function()
		for _, stop in ipairs({ "cancel", "expire" }) do
			local world = world_of()
			world.start()
			if stop == "cancel" then eq(world.operation:cancel(), true) else world.expire() end
			eq(world.operation:is_settled(), false)
			eq(#world.delivered, 0)
			eq(world.frees, 0, "a context is not freed under a read")
			world.answer("abc")
			failed(world, stop)
			eq(world.chunks, {})
			eq(#world.reads, 1)
		end
	end)
	helpers.it("frees after the native call that cancelled it, never inside", function()
		for _, name in ipairs({ "digest_update", "digest_final" }) do
			local during
			local world = world_of({ ports = { [name] = function(world) world.operation:cancel(); during = world.frees; return name == "digest_final" and HEX or true end } })
			world.start()
			world.answer("abc")
			if name == "digest_final" then world.answer("") end
			eq(during, 0, name)
			failed(world, name)
		end
	end)
	helpers.it("frees exactly once, even when the free itself cancels or is refused", function()
		local world = world_of({ ports = { digest_free = function(world) world.frees = world.frees + 1; world.operation:cancel(); return true end } })
		world.start()
		world.answer("abc")
		world.answer("")
		eq(world.frees, 1)
		eq(#world.delivered, 1)
		for _, free in ipairs({ raise, function() return false end, function() return 1 end }) do
			local calls = 0
			world = world_of({ ports = { digest_free = function(...) calls = calls + 1; return free(...) end } })
			world.start()
			world.answer("abc")
			world.answer("")
			eq(world.operation:is_settled(), false)
			world.operation:cancel()
			world.close_timer()
			eq(calls, 1, "an unknown free is never retried")
			eq(#world.delivered, 0)
			eq(world.operation:is_settled(), false)
		end
	end)
end)

helpers.describe("descriptor digest delivery", function()
	helpers.it("waits for the timer's physical close and admits the digest once more there", function()
		for _, case in ipairs({ { function() end, HEX }, { function(world) world.live = false end }, { function(world) world.live = 1 end },
			{ function(world) world.current = raise end }, { function(world) world.now = 100 end }, { function(world) world.now = 0 / 0 end },
			{ function(world) world.current = function() world.operation:cancel(); return true end end },
			{ function(world) world.operation:cancel() end }, { function(world) world.expire() end } }) do
			local world = world_of()
			world.hold_timer = true
			world.start()
			world.answer("abc")
			world.answer("")
			eq(world.operation:is_settled(), false)
			eq(#world.delivered, 0)
			eq(world.frees, 1)
			case[1](world)
			eq(#world.delivered, 0)
			world.close_timer()
			eq(#world.delivered, 1)
			eq(world.delivered[1].digest, case[2])
			eq(world.delivered[1].receipt, not case[2] and UNKNOWN or nil)
			eq(world.operation:is_settled(), true)
		end
		local world = world_of({ ports = { now_ms = function(world) if world.broken then error(1, 0) end; return world.now end } })
		world.hold_timer = true
		world.start()
		world.answer("abc")
		world.answer("")
		world.broken = true
		world.close_timer()
		failed(world, "clock")
	end)
	helpers.it("never takes an unclear timer answer for a close", function()
		for _, settled in ipairs({ function() return 1 end, raise }) do
			local world = world_of({ timer = { is_settled = settled } })
			world.start()
			world.answer("abc")
			world.answer("")
			eq(world.operation:is_settled(), false)
			eq(#world.delivered, 0)
		end
		local world = world_of({ timer = { cancel = raise } })
		world.start()
		world.answer("abc")
		world.answer("")
		eq(#world.delivered, 0)
		world.close_timer()
		eq(world.delivered[1].digest, HEX, "a refused cancellation still settles at the native close")
	end)
end)

helpers.describe("descriptor digest listeners and owner", function()
	helpers.it("tells each listener once after the delivery, whatever the others raise", function()
		local world = world_of()
		world.start()
		local heard = {}
		eq(world.operation:on_settled("listener"), false)
		eq(world.operation:on_settled(function() heard[#heard + 1] = "first"; error("listener") end), true)
		eq(world.operation:on_settled(function() heard[#heard + 1] = "second" end), true)
		world.on_delivery = function() heard[#heard + 1] = "delivery"; error("callback") end
		world.answer("abc")
		eq(heard, {})
		world.answer("")
		eq(heard, { "delivery", "first", "second" })
		eq(world.operation:on_settled(function() heard[#heard + 1] = "late"; error("listener") end), true)
		eq(heard, { "delivery", "first", "second", "late" })
		world.close_timer()
		eq(#heard, 4)
	end)
	helpers.it("owns an operation until it settled, and no longer", function()
		local alive = setmetatable({}, { __mode = "k" })
		-- This port keeps nothing, so only the module itself can hold the operation.
		local world = world_of({ ports = { read = function() return {} end, deadline = function(world) return world.timer end } })
		world.timer.on_settled = function() return true end
		alive[world.start()] = true
		world.operation = nil
		collectgarbage(); collectgarbage()
		assert(next(alive), "native debt keeps its owner")
		next(alive):cancel()
		world = world_of()
		alive = setmetatable({}, { __mode = "k" })
		alive[world.start()] = true
		world.answer("abc")
		world.answer("")
		eq(world.delivered[1].digest, HEX)
		world = nil
		collectgarbage(); collectgarbage()
		eq(next(alive), nil)
	end)
end)
