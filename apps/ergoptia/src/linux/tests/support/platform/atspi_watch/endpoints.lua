--- tests/support/platform/atspi_watch/endpoints.lua

--- ==============================================================================
--- MODULE: Native Focus Endpoints With Injected Refusals
--- DESCRIPTION:
--- The focus watch's real private pipes, made by the kernel, with any single C
--- or libuv call replaced by the test. Whatever a test leaves behind is closed
--- and removed.
--- ==============================================================================

local M = {}
local uv = require("luv")
local Watch = require("platform.focus.atspi_focus_watch")
local Scope = require("tests.support.platform.atspi_watch.scope")

--- The constructor of the native transport: a module of its own where the driver
--- has one, else the watcher's private function.
local function constructor()
	local found, transport = pcall(require, "platform.focus.atspi.watch_transport")
	if found then return transport.open end
	for index = 1, 60 do
		local name, value = debug.getupvalue(Watch.new, index)
		if name == "native_transport" then return value end
	end
	error("the watcher has no native transport")
end

--- Real modules whose listed members are replaced. A symbol answers only when
--- this constructor declared it, whatever another module declared before.
local function doubles(c_calls, uv_calls)
	local ffi = require("ffi")
	local declared = {}
	local native = setmetatable({}, { __index = function(_, name)
		assert(declared[name], "missing declaration for symbol " .. name)
		return c_calls[name] or ffi.C[name]
	end })
	local api = setmetatable({ C = native, cdef = function(text)
		for name in text:gmatch("([%a_][%w_]*)%(") do declared[name] = true end
		return ffi.cdef(text)
	end, errno = function() return c_calls.errno or ffi.errno() end }, { __index = ffi })
	return { ffi = api, luv = setmetatable(uv_calls, { __index = uv }) }
end

--- Creates real endpoints and hands them to a body.
--- @param body function fn(transport)
--- @param c_calls table|nil Replaced C functions, by name; errno a number.
--- @param uv_calls table|nil Replaced libuv functions, by name.
function M.with(body, c_calls, uv_calls)
	local create = constructor()
	Scope.run({ modules = doubles(c_calls or {}, uv_calls or {}) }, function()
		local transport = create()
		local ok, reason = pcall(body, transport)
		transport.close()
		transport.cleanup()
		if not ok then error(reason, 0) end
	end)
end

--- What the kernel says of the descriptor this process holds on a path.
--- @param path string A private pipe's path.
--- @return table|nil flags { access, nonblock, cloexec }, nil when none is open.
function M.descriptor(path)
	for name in uv.fs_scandir_next, assert(uv.fs_scandir("/proc/self/fd")) do
		if uv.fs_readlink("/proc/self/fd/" .. name) == path then
			local info = assert(io.open("/proc/self/fdinfo/" .. name, "r"))
			local flags = assert(tonumber(assert(info:read("*a"):match("flags:%s*(%d+)")), 8))
			info:close()
			return { access = flags % 4, nonblock = math.floor(flags / 2048) % 2 == 1, cloexec = math.floor(flags / 524288) % 2 == 1 }
		end
	end
	return nil
end

return M
