--- tests/unit/core/process/test_system_commands_ports.lua

--- ==============================================================================
--- MODULE: Native Ports of the Trusted Command Resolver
--- DESCRIPTION:
--- The calls that inspect a program, over the native binding and over the C
--- library of a runtime that has none, on the files of a real folder and on
--- answers no healthy system gives.
--- ==============================================================================

local h = require("tests.helpers")
local has_ffi, real_ffi = pcall(require, "ffi")

local MODULE = "core.process.engine.system_commands"

--- Runs a case over the production ports with chosen native libraries.
--- @param luv table|nil Absent when nil.
--- @param ffi table|nil Absent when nil.
--- @param body function Receives (production_deps).
local function with_libraries(luv, ffi, body)
	local restore = h.keep_loaded({ "luv", "ffi" })
	local preloads = { luv = package.preload.luv, ffi = package.preload.ffi }
	for name, library in pairs({ luv = luv or false, ffi = ffi or false }) do
		package.loaded[name] = library or nil
		if not library then package.preload[name] = function() error("no " .. name, 0) end end
	end
	local ok, err = pcall(function() body(assert(loadfile(assert(h.driver_module_path(MODULE))))().production_deps) end)
	package.preload.luv, package.preload.ffi = preloads.luv, preloads.ffi
	restore()
	if not ok then error(err, 0) end
end

--- Runs a case in a folder with a file, a link to it and a dangling link.
local function in_folder(body)
	local base = os.tmpname()
	os.remove(base)
	local quoted = "'" .. base .. "'"
	os.execute("mkdir " .. quoted .. " && printf 'text\\n' > " .. quoted .. "/file && chmod 640 " .. quoted .. "/file && ln -s file " .. quoted .. "/link && ln -s gone " .. quoted .. "/lost && mkfifo " .. quoted .. "/fifo")
	local ok, err = pcall(body, base)
	os.execute("rm -r " .. quoted)
	if not ok then error(err, 0) end
end

--- What the ports answer of such a folder.
local function describes(ports, base)
	local resolved = ports.realpath(base .. "/link")
	h.assert_eq({ resolved, ports.realpath(base .. "/lost"), ports.readlink(base .. "/link"), ports.readlink(base .. "/lost"), ports.readlink(base .. "/file"), ports.readlink(base .. "/none") }, { ports.realpath(base) .. "/file", nil, "file", "gone", nil, nil })
	local file, folder = ports.stat(base .. "/link"), ports.stat(base)
	h.assert_eq({ file.type, file.mode % 4096, folder.type, ports.stat(base .. "/lost"), ports.stat("/").uid, file.uid == folder.uid }, { "file", 416, "directory", nil, 0, true })
	h.assert_true(({ fifo = true, other = true })[ports.stat(base .. "/fifo").type])
	h.assert_eq({ ports.read_file(base .. "/file"), ports.read_file(base .. "/none") }, { "text\n", nil })
	h.assert_eq(ports.getenv, os.getenv)
end

h.describe("trusted commands: the native binding", function()
	h.it("(command-ports) takes from it only what it needs", function()
		local native = { fs_realpath = function(path) return path .. "/real", "extra" end, fs_readlink = function(path) return path .. "/next", "extra" end,
			fs_stat = function(path) return path == "/odd" and 7 or path == "/x" and { type = "file", uid = 3, mode = 5, size = 9 } or nil end }
		with_libraries(native, nil, function(production)
			local ports = production()
			h.assert_eq({ { ports.realpath("/x") }, { ports.readlink("/x") }, ports.stat("/x"), ports.stat("/none"), ports.stat("/odd") }, { { "/x/real" }, { "/x/next" }, { type = "file", uid = 3, mode = 5 } })
		end)
	end)

	h.it("(command-ports) closes the file it read", function()
		with_libraries({}, nil, function(production)
			local ports, open, closed = production(), io.open, 0
			io.open = function(path, mode) -- luacheck: ignore
				h.assert_eq({ path, mode }, { "/x", "rb" })
				return { read = function() return "text" end, close = function() closed = closed + 1 end }
			end
			local ok, text = pcall(ports.read_file, "/x")
			io.open = open -- luacheck: ignore
			h.assert_eq({ ok, text, closed }, { true, "text", 1 })
		end)
	end)

	h.it("(command-ports) reads a real folder", function()
		local present, luv = pcall(require, "luv")
		if not present then return end
		in_folder(function(base) with_libraries(luv, nil, function(production) describes(production(), base) end) end)
	end)

	h.it("(command-ports) cannot do without any", function()
		for _, ffi in ipairs({ false, { os = "OSX" } }) do
			with_libraries(nil, ffi or nil, function(production)
				local line = debug.getinfo(1, "l").currentline + 1
				local ok, err = pcall(function() return (production()) end)
				h.assert_eq(ok, false)
				h.assert_contains(err, "test_system_commands_ports.lua:" .. line .. ": system_commands: this runtime has neither luv nor LuaJIT's FFI to inspect programs")
			end)
		end
	end)
end)

if not has_ffi then return end

h.describe("trusted commands: the C library", function()
	--- An FFI over real memory whose four calls are the case's.
	local function library(calls)
		return setmetatable({ os = "Linux", cdef = function(text) return real_ffi.cdef(text) end, C = setmetatable({}, { __index = function(_, name)
			local call = calls[name:gsub("^ergopti_commands_", "")]
			if call == false then error("missing symbol", 0) end
			return call or real_ffi.C[name]
		end }) }, { __index = real_ffi })
	end

	h.it("(command-ports) reads a real folder as the binding does", function()
		in_folder(function(base) with_libraries(nil, real_ffi, function(production) describes(production(), base) end) end)
		in_folder(function(base) with_libraries(true, real_ffi, function(production) describes(production(), base) end) end)
	end)

	h.it("(command-ports) says when it is too old", function()
		with_libraries(nil, library({ statx = false }), function(production)
			local line = debug.getinfo(1, "l").currentline + 1
			local ok, err = pcall(function() return (production()) end)
			h.assert_eq(ok, false)
			h.assert_contains(err, "test_system_commands_ports.lua:" .. line .. ": system_commands: the C library has no statx")
		end)
	end)

	h.it("(command-ports) gives back each path it was lent", function()
		local freed = 0
		with_libraries(nil, library({ free = function(pointer) freed = freed + 1; real_ffi.C.ergopti_commands_free(pointer) end }), function(production)
			local ports = production()
			h.assert_eq({ ports.realpath("/"), ports.realpath("/nonexistent"), freed }, { "/", nil, 1 })
		end)
	end)

	h.it("(command-ports) refuses a link that may be cut or empty", function()
		local length
		local calls = { readlink = function(_, buffer, size) h.assert_eq(size, 4096); real_ffi.fill(buffer, size, 120); return length end }
		with_libraries(nil, library(calls), function(production)
			local ports = production()
			for answer, kept in pairs({ [-1] = false, [0] = false, [1] = 1, [4095] = 4095, [4096] = false }) do
				length = answer
				local text = ports.readlink("/x")
				h.assert_eq(text and #text or false, kept, tostring(answer))
			end
		end)
	end)

	h.it("(command-ports) believes a record only when it holds its type, mode and owner", function()
		local mask, mode, status
		local calls = { statx = function(folder, path, flags, asked, record)
			h.assert_eq({ folder, path, flags, asked }, { -100, "/x", 0, 11 })
			record.mask, record.uid, record.mode = mask, 70000, mode
			return status
		end }
		with_libraries(nil, library(calls), function(production)
			local ports = production()
			local function stat(...) mask, mode, status = ...; return ports.stat("/x") end
			h.assert_eq(stat(11, 33261, 0), { type = "file", uid = 70000, mode = 33261 })
			h.assert_eq(stat(2047, 16877, 0), { type = "directory", uid = 70000, mode = 16877 })
			h.assert_eq({ real_ffi.sizeof("struct ergopti_commands_statx"), real_ffi.offsetof("struct ergopti_commands_statx", "uid"), real_ffi.offsetof("struct ergopti_commands_statx", "mode") }, { 256, 20, 28 }, "the kernel's own layout")
			h.assert_eq(stat(43, 33261, 0).type, "file", "more than was asked")
			h.assert_eq(stat(11, 4516, 0).type, "other")
			h.assert_eq(stat(11, 41471, 0).type, "other", "a link")
			for _, partial in ipairs({ 0, 1, 2, 3, 8, 9, 10, 2036 }) do h.assert_nil(stat(partial, 33261, 0), tostring(partial)) end
			h.assert_nil(stat(11, 33261, -1))
		end)
	end)
end)
