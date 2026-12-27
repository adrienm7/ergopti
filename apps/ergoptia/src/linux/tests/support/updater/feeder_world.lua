--- tests/support/updater/feeder_world.lua

--- ==============================================================================
--- MODULE: Archive Tar Feeder World
--- DESCRIPTION:
--- The retained tar feeder over modeled libuv I/O, deadline timer and owned
--- process. Every read, write, close and exit waits until the test answers it,
--- and each port can be made to misbehave.
--- ==============================================================================

local M = {}

local STUBBED = { "luv", "core.network.engine.managed_http_deadline", "core.process.adapters.owned_process",
	"settings.engine.preferences.owned_programs", "updater.engine.archive_tar_feeder" }

M.DEADLINE_MS = 5000
M.WORK = "/fixture/stage"
M.CAP = 4096

--- A timer or process owner that settles when told to.
local function owner(h, name)
	local actor = { started = true, cancels = 0, physical = false, listeners = {} }
	function actor:cancel()
		actor.cancels = actor.cancels + 1
		if h.on_cancel[name] then h.on_cancel[name](h) end
		return true
	end
	function actor:is_settled()
		if h.probes[name] then h.probes[name](h) end
		return actor.physical
	end
	function actor:on_settled(listener) actor.listeners[#actor.listeners + 1] = listener; return true end
	function actor.settle()
		actor.physical = true
		for _, listener in ipairs(actor.listeners) do listener() end
	end
	if h.shape[name] then return h.shape[name](actor) end
	return actor
end

--- A submitted libuv request: kept until the test answers it.
local function request(h, kind, fields)
	if h.submit[kind] then return h.submit[kind](h, fields) end
	h.pending[kind] = fields
	h.counts[kind] = (h.counts[kind] or 0) + 1
	return {}
end

local function stubs(h)
	local uv = {
		hrtime = function()
			if h.clock_fails then error("no clock") end
			return h.now_ms * 1e6
		end,
		new_pipe = function()
			if h.pipe_port then return h.pipe_port(h) end
			h.pipe = newproxy()
			return h.pipe
		end,
		fs_read = function(reader, capacity, offset, callback)
			return request(h, "read", { reader = reader, capacity = capacity, offset = offset, done = callback })
		end,
		fs_close = function(reader, callback) return request(h, "close", { reader = reader, done = callback }) end,
		write = function(handle, chunk, callback)
			return request(h, "write", { handle = handle, chunk = chunk, done = callback })
		end,
		shutdown = function(handle, callback) return request(h, "shutdown", { handle = handle, done = callback }) end,
	}
	return {
		luv = uv,
		["core.network.engine.managed_http_deadline"] = { start = function(deadline, expire)
			h.timer_deadline, h.expire = deadline, expire
			h.timer = owner(h, "timer")
			return h.timer
		end },
		["core.process.adapters.owned_process"] = { start = function(program, args, options, done)
			h.process = { program = program, args = args, options = options, done = done }
			h.supervisor = owner(h, "supervisor")
			return h.supervisor
		end },
		["settings.engine.preferences.owned_programs"] = { zstd_tar_option = function() return h.zstd end },
	}
end

--- Runs a call while the modeled modules stand in for the real ones.
function M.swapped(h, fn)
	local held = {}
	for _, name in ipairs(STUBBED) do held[name] = package.loaded[name]; package.loaded[name] = nil end
	for name, stub in pairs(h.stubs) do package.loaded[name] = stub end
	local results = { pcall(fn) }
	for _, name in ipairs(STUBBED) do package.loaded[name] = held[name] end
	assert(results[1], results[2])
	return unpack(results, 2, table.maxn(results))
end

--- @param setup table|nil { zstd, ollama, cap, allocate, shape, submit, pipe_port }
--- @return table h
function M.new(setup)
	setup = setup or {}
	local h = { now_ms = 100, active = true, pending = {}, counts = {}, results = {}, probes = {}, on_cancel = {},
		shape = setup.shape or {}, submit = setup.submit or {}, pipe_port = setup.pipe_port, allocations = 0,
		zstd = "--use-compress-program=zstd" }
	if setup.zstd ~= nil then h.zstd = setup.zstd or nil end
	h.stubs = stubs(h)
	h.backend = { ffi = { new = function(kind, initial) assert(kind == "int[1]"); return { [0] = initial } end },
		symbols = { allocate_reader = function(pointer, deadline, output)
			h.allocations = h.allocations + 1
			h.allocated = { pointer = pointer, deadline = deadline }
			if setup.allocate then return setup.allocate(h, output) end
			output[0] = 7
			return 0
		end } }
	h.ollama = setup.ollama
	h.feeder = M.swapped(h, function()
		local cap = setup.cap
		if cap == nil and not setup.ollama then cap = M.CAP end
		return require("updater.engine.archive_tar_feeder").new(h.backend, cap, setup.ollama)
	end)
	return h
end

--- Starts one feed. given replaces any of mode, work_dir, length, record,
--- current, deadline and callback; false stands for nil.
function M.feed(h, given)
	given = given or {}
	local function pick(name, default)
		local value = given[name]
		if value == nil then return default end
		return value or nil
	end
	h.record = pick("record", { pointer = {}, committed = true })
	local current = pick("current", function()
		if h.current_hook then return h.current_hook(h) end
		return h.active
	end)
	local callback = pick("callback", function(result) h.results[#h.results + 1] = result end)
	h.operation = M.swapped(h, function()
		return h.feeder(h.record, pick("mode", "names"), pick("work_dir", M.WORK), pick("length", 6), current,
			pick("deadline", M.DEADLINE_MS), callback)
	end)
	return h
end

--- Answers the pending request of one kind.
function M.answer(h, kind, ...)
	local pending = assert(h.pending[kind], "no pending " .. kind)
	h.pending[kind] = nil
	pending.done(...)
	return pending
end

--- Feeds the whole archive, given in chunks, down to the reader close request.
function M.stream(h, chunks)
	for _, chunk in ipairs(chunks or { "abcdef" }) do
		M.answer(h, "read", nil, chunk)
		M.answer(h, "write")
	end
	M.answer(h, "read", nil, "")
	M.answer(h, "shutdown")
	return h
end

--- The process reports, the reader closes and the owners settle.
function M.finish(h, result)
	h.process.done(result or { ok = true, stdout = "linux/\n", exit_code = 0 })
	if h.pending.close then M.answer(h, "close") end
	h.timer.settle()
	h.supervisor.settle()
	return h
end

--- One complete successful feed.
function M.complete(setup, given, result)
	local h = M.feed(M.new(setup), given)
	M.stream(h)
	return M.finish(h, result)
end

return M
