--- tests/unit/updater/engine/archive/artifact_world.lua

--- ==============================================================================
--- MODULE: Native Artifact World
--- DESCRIPTION:
--- A modeled Linux backend for the native artifact registry: FFI, the publication
--- library, libuv, the clock, the deadline timer, the hash owner, the output
--- target, the install budget and the tar feeder are recording doubles. A test
--- overrides one answer through `world.on[name]`.
--- ==============================================================================

local M = {}

M.DIGEST = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
M.BASENAME = "ergopti-linux.tar.gz"
M.DEADLINE = 100
M.HASH_DEADLINE = 80
M.DISPLAY = "/tmp/private/ergopti-linux.tar.gz"
M.PREFIX = "ergopti_archive_publication_"

local MODULE = "updater.engine.archive_output"
local STUBBED = { "ffi", "luv", "core.fs.engine.paths", "core.logger.engine.monotonic",
	"core.network.engine.managed_http_deadline", "core.network.engine.fd_sha256",
	"core.network.engine.http_output_target", "updater.engine.install_budget",
	"updater.engine.archive_tar_feeder", MODULE }

local function fire(listeners)
	for _, listener in ipairs(listeners) do listener() end
end

--- One physical owner: its settlement is what the test says, its listeners kept.
local function owner(extra)
	local item = extra or {}
	item.settled, item.listeners, item.cancels, item.started = false, {}, 0, true
	function item.is_settled() return item.settled end
	function item.cancel() item.cancels = item.cancels + 1; return true end
	function item.on_settled(_, listener)
		item.listeners[#item.listeners + 1] = listener
		return true
	end
	function item.ack()
		item.settled = true
		fire(item.listeners)
	end
	return item
end
M.owner = owner

--- Counts a modeled call and lets the test answer it.
local function answer(world, name, default, ...)
	world.calls[name] = (world.calls[name] or 0) + 1
	world.args[name] = { ... }
	world.order[#world.order + 1] = name
	if world.on[name] then return world.on[name](world, ...) end
	return default(world, ...)
end

local SYMBOLS = {
	abi_version = function() return 1 end,
	clock_ms = function(world) return world.now end,
	create_directory = function(world, _, _, out)
		world.pointer = { "native transaction" }
		out[0] = world.pointer
		return 0
	end,
	allocate_output = function(_, _, _, out) out[0] = 97; return 0 end,
	allocate_reader = function(_, _, _, out) out[0] = 98; return 0 end,
	stage = function() return 0 end,
	commit = function() return 0 end,
	copy_display_path = function(_, _, buffer) buffer.text = M.DISPLAY; return 0 end,
	cleanup = function(world) world.native_closed = true; return 0 end,
	cleanup_with_disposition = function(world, _, out)
		world.native_closed = true
		out[0] = 0
		return 0
	end,
	descriptors_closed = function(world) return world.native_closed and 1 or 0 end,
	named_remaining = function(world) return world.native_closed and 0 or 1 end,
	dispose_unpublished = function() return 0 end,
}

local function library(world)
	return setmetatable({}, { __index = function(_, symbol)
		local name = symbol:sub(#M.PREFIX + 1)
		assert(symbol:sub(1, #M.PREFIX) == M.PREFIX and SYMBOLS[name], "unknown symbol " .. symbol)
		-- The real FFI resolves only what a cdef declared.
		assert(table.concat(world.cdefs):find(symbol .. "(", 1, true), "undeclared symbol " .. symbol)
		if world.missing[name] then
			if world.missing[name] == "nil" then return nil end
			error("undefined symbol: " .. symbol)
		end
		return function(...) return answer(world, name, SYMBOLS[name], ...) end
	end })
end

local function ffi_double(world)
	local ffi = { os = "Linux", C = {} }
	function ffi.cdef(source) world.cdefs[#world.cdefs + 1] = source end
	function ffi.cast(kind, value)
		if kind == "void *" then return value == 0 and world.NULL or { value } end
		if kind == "int64_t" then return { int64 = value } end
		return value
	end
	function ffi.new(kind, initial)
		if kind == "int[1]" then return { [0] = initial } end
		if kind == "char[4352]" then return { text = "" } end
		return { [0] = world.NULL }
	end
	function ffi.string(buffer, length)
		return (buffer.text .. string.rep("\0", length)):sub(1, length)
	end
	function ffi.load(path) return answer(world, "load", function() return library(world) end, path) end
	function ffi.errno() return world.errno end
	function ffi.C.open(...) return answer(world, "open", function() return 7 end, ...) end
	function ffi.C.close(...) return answer(world, "close", function() return 0 end, ...) end
	function ffi.C.ftruncate(...) return answer(world, "ftruncate", function() return 0 end, ...) end
	return ffi
end

local function doubles(world)
	local uv = {
		hrtime = function() return answer(world, "hrtime", function() return world.now * 1e6 end) end,
		fs_write = function(fd, chunk, offset, callback)
			world.writes[#world.writes + 1] = { fd = fd, chunk = chunk, offset = offset, ack = callback }
			return answer(world, "fs_write", function() return {} end, fd, chunk, offset, callback)
		end,
	}
	local monotonic = {
		now_ms = function() return world.now end,
		has_hires = function() return answer(world, "has_hires", function() return true end) end,
		backend = function() return answer(world, "backend", function() return "luv.hrtime" end) end,
	}
	local deadline = { start = function(limit, expire)
		world.expire, world.armed = expire, limit
		return answer(world, "deadline", function() return world.timer end, limit, expire)
	end }
	local sha = { native = function()
		return { start = function(fd, length, current, limit, callback)
			world.hash_request = { fd = fd, length = length, current = current, deadline = limit,
				done = callback }
			return answer(world, "hash", function() return world.hash end, fd, length)
		end }
	end }
	return uv, monotonic, deadline, sha
end

local function target_double(world)
	return {
		create = function(lease, ticket)
			world.lease, world.ticket = lease, ticket
			return answer(world, "create_target", function() return { "target" } end, lease, ticket)
		end,
		seal_owned = function(completion, expected, limit, lease, callback)
			world.seal_callback = callback
			return answer(world, "seal_owned", function()
				return lease:seal_sha256(completion, expected, limit, callback)
			end, completion, expected, limit, lease, callback)
		end,
	}
end

local function budget_double(world)
	local function call(name, default)
		return function(...) return answer(world, name, default, ...) end
	end
	return {
		capture = call("capture", function() return world.budget end),
		admit = call("admit", function() return true end),
		deadline = call("budget_deadline", function() return world.install_deadline end),
		retire = call("retire", function() return true end),
		capture_listing = call("capture_listing", function() return 4096 end),
	}
end

local function feeder_double(world)
	return { new = function(backend, cap, zstd)
		world.backend = backend
		return answer(world, "feeder_new", function()
			return function(...)
				return answer(world, "feed", function()
					world.child = owner()
					return world.child
				end, ...)
			end
		end, backend, cap, zstd)
	end }
end

local function state()
	local world = { now = 0.25, calls = {}, args = {}, on = {}, order = {}, cdefs = {}, writes = {},
		missing = {}, errno = 0, NULL = { "NULL" }, source = true, phase = true, delivered = {},
		budget = { "install budget" }, install_deadline = 900, env = {} }
	world.timer, world.hash = owner(), owner()
	return world
end

--- Installs the doubles, loads a fresh module and runs `body`, then restores.
--- @param configure function|nil Sets world answers before the module loads.
--- @param body function
function M.run(configure, body)
	local world, saved, getenv = state(), {}, os.getenv
	for _, name in ipairs(STUBBED) do saved[name] = package.loaded[name] end
	if configure then configure(world) end
	local uv, monotonic, deadline, sha = doubles(world)
	world.ffi, world.uv, world.monotonic = ffi_double(world), uv, monotonic
	package.loaded["ffi"], package.loaded["luv"] = world.ffi, uv
	package.loaded["core.fs.engine.paths"] = { driver_root = function() return "/driver" end }
	package.loaded["core.logger.engine.monotonic"] = monotonic
	package.loaded["core.network.engine.managed_http_deadline"] = deadline
	package.loaded["core.network.engine.fd_sha256"] = sha
	package.loaded["core.network.engine.http_output_target"] = target_double(world)
	package.loaded["updater.engine.install_budget"] = budget_double(world)
	package.loaded["updater.engine.archive_tar_feeder"] = feeder_double(world)
	package.loaded[MODULE] = nil
	-- luacheck: ignore
	os.getenv = function(name)
		if name == "TMPDIR" then return world.env.TMPDIR end
		return getenv(name)
	end
	local ok, err = xpcall(function()
		world.Output = require(MODULE)
		body(world)
	end, debug.traceback)
	os.getenv = getenv
	for _, name in ipairs(STUBBED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

return M
