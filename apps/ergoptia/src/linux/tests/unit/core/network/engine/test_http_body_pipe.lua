--- tests/unit/core/network/engine/test_http_body_pipe.lua

--- ==============================================================================
--- MODULE: HTTP Body Pipe Allocation
--- DESCRIPTION:
--- Allocates a real pipe without luv.pipe and reads its flags back from the
--- kernel, then refuses each native step of that fallback in turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local eq = helpers.assert_eq
local MODULE = "core.network.engine.http_body_pipe"
-- Linux open flags as fdinfo prints them, in octal.
local O_WRONLY, O_NONBLOCK, O_CLOEXEC = 1, 2048, 524288

--- Status flags of one open descriptor, from the kernel.
--- @param fd number
--- @return number
local function flags_of(fd)
	local file = assert(io.open("/proc/self/fdinfo/" .. fd, "r"))
	local text = file:read("*a")
	assert(file:close())
	return tonumber(assert(text:match("flags:%s*(%d+)")), 8)
end

--- Allocates once over a replaced FFI, through a private module.
--- @param double table|false FFI double, or false for a runtime without FFI.
--- @return table|nil pair
--- @return string|nil reason
local function allocate_over(double)
	local restore = helpers.keep_loaded({ "ffi" })
	local preload = package.preload.ffi
	package.loaded.ffi = double or nil
	if not double then package.preload.ffi = function() error("no FFI") end end
	local ok, pair, reason = pcall(function() return helpers.fresh_module(MODULE).allocate({}) end)
	package.preload.ffi = preload
	restore()
	if not ok then error(pair, 0) end
	return pair, reason
end

--- An FFI whose pipe2 answers `status` after filling both descriptors.
--- @param status number
--- @param change table|nil Replaced FFI fields.
--- @return table
local function native(status, change)
	local double = { os = "Linux", cdef = function() end, new = function() return {} end, C = { pipe2 = function(descriptors)
		descriptors[0], descriptors[1] = 40, 41
		return status
	end } }
	for name, value in pairs(change or {}) do double[name] = value end
	return double
end

helpers.describe("HTTP body pipe", function()
	helpers.it("asks luv for two nonblocking ends and answers its receipt unchanged", function()
		local allocator, asked = helpers.fresh_module(MODULE), nil
		local pair = {}
		assert(rawequal(allocator.allocate({ pipe = function(...) asked = { ... }; return pair end }), pair))
		eq(asked, { { nonblock = true }, { nonblock = true } })
		local value, reason = allocator.allocate({ pipe = function() return nil, "EMFILE" end })
		eq(value, nil)
		eq(reason, "EMFILE", "a refused pipe is not retried another way")
	end)
	helpers.it("without luv.pipe allocates a working nonblocking close-on-exec pipe, every time", function()
		local allocator = helpers.fresh_module(MODULE)
		for _, backend in ipairs({ {}, { pipe = "not callable" } }) do
			local pair, reason = allocator.allocate(backend)
			assert(pair, reason)
			local ok, err = pcall(function()
				eq(flags_of(pair.read) % 4, 0, "the first descriptor reads")
				eq(flags_of(pair.write) % 4, O_WRONLY, "the second descriptor writes")
				for _, fd in ipairs({ pair.read, pair.write }) do
					local flags = flags_of(fd)
					eq(math.floor(flags / O_NONBLOCK) % 2, 1, "nonblocking")
					eq(math.floor(flags / O_CLOEXEC) % 2, 1, "closed in every child")
				end
				eq(uv.fs_write(pair.write, "body\0", -1), 5)
				eq(uv.fs_read(pair.read, 16, -1), "body\0")
			end)
			uv.fs_close(pair.read); uv.fs_close(pair.write)
			if not ok then error(err, 0) end
		end
	end)
	helpers.it("binds the native call once", function()
		local declared = 0
		local restore = helpers.keep_loaded({ "ffi" })
		package.loaded.ffi = native(0, { cdef = function() declared = declared + 1 end })
		local ok, err = pcall(function()
			local allocator = helpers.fresh_module(MODULE)
			for _ = 1, 3 do eq(allocator.allocate({}), { read = 40, write = 41 }) end
		end)
		restore()
		if not ok then error(err, 0) end
		eq(declared, 1)
	end)
	helpers.it("answers no descriptor when the native call is absent or refused", function()
		for _, case in ipairs({
			{ false, "native body pipe unavailable" },
			{ native(0, { os = "BSD" }), "native body pipe unavailable" },
			{ native(0, { cdef = function() error("declaration") end }), "native body pipe declaration refused" },
			{ native(0, { C = setmetatable({}, { __index = function() error("missing symbol") end }) }), "native body pipe unavailable" },
			{ native(-1), "native body pipe allocation refused" },
			{ native(1), "native body pipe allocation refused" },
		}) do
			local pair, reason = allocate_over(case[1])
			eq(pair, nil)
			eq(reason, case[2])
		end
	end)
end)
