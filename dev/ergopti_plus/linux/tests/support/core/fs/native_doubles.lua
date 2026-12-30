--- tests/support/core/fs/native_doubles.lua

--- ==============================================================================
--- MODULE: Native File Doubles
--- DESCRIPTION:
--- What the file tests share: a folder of their own, whole-file reads and
--- writes, the count of open descriptors, and the replacement of libuv, of the
--- C interface or of a standard function for the time of one body. Each double
--- keeps every real call a case does not name, so a refusal is the only
--- difference from the native module.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")

local M = {}

-- The standard functions a case may replace, by the name it uses for them.
local STANDARD = { open = { io, "open" }, popen = { io, "popen" }, execute = { os, "execute" }, rename = { os, "rename" },
	remove = { os, "remove" } }

--- Runs a body with modules and standard functions replaced, then puts every one back.
--- @param doubles table Module name -> double, or false to make its require raise;
---   a STANDARD name -> its replacement.
--- @param body function
--- @return any ... What the body returned.
function M.with(doubles, body)
	local modules, standard = {}, {}
	for name, double in pairs(doubles) do
		local place = STANDARD[name]
		if place then
			standard[name] = place[1][place[2]]
			place[1][place[2]] = double
		else
			modules[name] = { loaded = package.loaded[name], preload = package.preload[name] }
			package.loaded[name] = double or nil
			if double == false then package.preload[name] = function() error("absent in this fixture") end end
		end
	end
	local result = { pcall(body) }
	for name, original in pairs(standard) do STANDARD[name][1][STANDARD[name][2]] = original end
	for name, entry in pairs(modules) do package.loaded[name], package.preload[name] = entry.loaded, entry.preload end
	if not result[1] then error(result[2], 0) end
	return unpack(result, 2, table.maxn(result))
end

--- Runs a body over a fresh instance of a module loaded under doubles.
--- @param module_name string
--- @param doubles table See M.with.
--- @param body function Receives the module.
--- @return any ... What the body returned.
function M.with_fresh(module_name, doubles, body)
	return M.with(doubles, function() return body(helpers.fresh_module(module_name)) end)
end

--- The real libuv with some calls replaced; false removes one.
--- @param overrides table
--- @return table
function M.luv_with(overrides)
	return setmetatable({}, { __index = function(_, name)
		if overrides[name] == false then return nil end
		return overrides[name] or uv[name]
	end })
end

--- The real C interface with some library calls, or some of its own functions, replaced.
--- @param calls table Library call -> replacement; false makes the symbol missing.
--- @param own table|nil Function of the interface -> replacement.
--- @return table
function M.ffi_with(calls, own)
	local double = {}
	for name, value in pairs(own or {}) do double[name] = value end
	double.C = setmetatable({}, { __index = function(_, symbol)
		if calls[symbol] == false then error("missing symbol " .. symbol) end
		return calls[symbol] or real_ffi.C[symbol]
	end })
	return setmetatable(double, { __index = real_ffi })
end

--- The runtimes on which a descriptor closes without saying so, by what they answer.
--- @return table<string, table> doubles Each to be given to M.with.
function M.unacknowledged_closes()
	return {
		["libuv refuses"] = { luv = M.luv_with({ fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end }) },
		["libuv raises"] = { luv = M.luv_with({ fs_close = function(fd) uv.fs_close(fd); error("raised") end }) },
		["C refuses"] = { luv = {}, ffi = M.ffi_with({ close = function(fd) real_ffi.C.close(fd); return -1 end }) },
	}
end

--- Runs a body in its own folder, then removes the folder.
--- @param body function Receives the folder.
function M.with_folder(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/linux-files-XXXXXX"))
	local ok, err = pcall(body, dir)
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- Writes a file whole.
--- @param path string
--- @param text string
function M.write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Reads a file whole.
--- @param path string
--- @return string|nil text Nil when it does not exist.
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- How many descriptors this process holds.
--- @return number
function M.descriptors()
	local count, scan = 0, assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

--- Whether a refusal says why.
--- @param failure any
--- @return boolean
function M.explained(failure) return type(failure) == "string" and failure ~= "" end

return M
