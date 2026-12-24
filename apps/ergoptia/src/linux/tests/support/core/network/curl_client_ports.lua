--- tests/support/core/network/curl_client_ports.lua

--- ==============================================================================
--- MODULE: Extra Native Ports for the Curl Client Tests
--- DESCRIPTION:
--- Adds what the shared curl fixture leaves out: regular files read through owned
--- descriptors, a refusal of any chosen native call, and a count of log levels.
--- ==============================================================================

local Fixture = require("tests.support.core.network.http_client_curl_fixture")
local M = {}

local LOGGER = "core.logger.engine.shim"
local FIRST_FILE_DESCRIPTOR = 500

--- The four shapes libuv and a failing binding answer a refused call with.
M.REFUSALS = {
	throw = function() error("refused by the port") end,
	["false"] = function() return false end,
	["nil"] = function() return nil end,
	error = function() return 0, "EIO: refused by the port", "EIO" end,
}

--- Gives one fake libuv regular files, as fs_open / fs_fstat / fs_read answer.
--- @param fake table
--- @param state table Receives files, file_opens and open_files.
--- @param files table Path to content; the test may change it at any time.
local function add_files(fake, state, files)
	local fstat, close = fake.fs_fstat, fake.fs_close
	local open = {}
	state.files, state.file_opens, state.open_files = files, {}, open
	fake.constants = { O_RDONLY = 0, O_NONBLOCK = 2048 }
	function fake.fs_open(path)
		local content = files[path]
		local described = tonumber(path:match("^/proc/self/fdinfo/(%d+)$"))
		if described then content = "pos:\t0\nino:\t" .. described .. "\n" else state.file_opens[#state.file_opens + 1] = path end
		if content == nil then return nil, "ENOENT: no such file", "ENOENT" end
		if content == false then return nil, "EACCES: permission denied", "EACCES" end
		local descriptor = FIRST_FILE_DESCRIPTOR
		while open[descriptor] do descriptor = descriptor + 1 end
		open[descriptor] = content
		return descriptor
	end
	function fake.fs_fstat(descriptor)
		if not open[descriptor] then return fstat(descriptor) end
		return { type = "file", dev = 1, ino = descriptor, size = #open[descriptor],
			mtime = { sec = 1, nsec = 2 }, ctime = { sec = 3, nsec = 4 } }
	end
	function fake.fs_read(descriptor, size, offset) return open[descriptor]:sub(offset + 1, offset + size) end
	function fake.fs_close(descriptor)
		if not open[descriptor] then return close(descriptor) end
		open[descriptor] = nil
		return true
	end
end

--- Loads one client over the shared fixture.
--- @param config table|nil The fixture's own options, plus files (path to content)
--- and hook(fake, state) to replace native calls before the client sees them.
--- @return table client
--- @return table state The fixture's state, plus levels { error, warn, info } and
--- calls, every native call in order as { name, first argument, second argument }.
function M.client(config)
	local options = config or {}
	local levels, calls = { error = 0, warn = 0, info = 0 }, {}
	local logger = setmetatable({}, { __index = function(_, level)
		return function() if levels[level] then levels[level] = levels[level] + 1 end end
	end })
	local previous = package.loaded[LOGGER]
	package.loaded[LOGGER] = logger
	local ok, client, state = pcall(Fixture.authorizer_client, options, function(fake, state)
		state.fake = fake
		if options.files then add_files(fake, state, options.files) end
		if options.hook then options.hook(fake, state) end
		for name, port in pairs(fake) do
			if type(port) == "function" then
				fake[name] = function(first, second, ...)
					calls[#calls + 1] = { name, first, second }
					return port(first, second, ...)
				end
			end
		end
	end)
	package.loaded[LOGGER] = previous
	if not ok then error(client) end
	state.levels, state.calls = levels, calls
	return client, state
end

--- Counts the calls of one native port, for one first argument when given.
--- @param state table
--- @param name string
--- @param first any
--- @return number
function M.count(state, name, first)
	local total = 0
	for _, call in ipairs(state.calls) do
		if call[1] == name and (first == nil or call[2] == first) then total = total + 1 end
	end
	return total
end

--- Makes one native call answer a refusal at its nth use, or at every use.
--- @param name string Native port name.
--- @param shape string Key of M.REFUSALS.
--- @param nth number|nil
--- @return function hook For M.client's hook option.
function M.refuse(name, shape, nth)
	return function(fake, state)
		local port, used = fake[name], 0
		fake[name] = function(...)
			used = used + 1
			if not state.allow_all and (nth == nil or used == nth) then return M.REFUSALS[shape]() end
			return port(...)
		end
	end
end

return M
