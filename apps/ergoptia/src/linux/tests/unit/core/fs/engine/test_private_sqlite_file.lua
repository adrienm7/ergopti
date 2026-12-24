--- tests/unit/core/fs/engine/test_private_sqlite_file.lua

--- ==============================================================================
--- MODULE: Private SQLite File Admission
--- DESCRIPTION:
--- The typing history holds what the user wrote: its database and the companion
--- files SQLite makes must be readable by their owner alone before a row is
--- read or written, and a file swapped while it is checked must be refused. The
--- promises are checked on both native routes, libuv and the C library.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")
local bit = require("bit")
local MODULE = "core.fs.engine.private_sqlite_file"
local NAMES = { "fs_open", "fs_fstat", "fs_lstat", "fs_stat", "fs_fchmod", "fs_close", "fs_realpath" }

--- Runs a body over a fresh module with native modules replaced.
--- @param doubles table { luv, ffi = double or false for none }
--- @param body function Receives the module.
--- @return any ... What the body returned.
local function with_module(doubles, body)
	local saved = {}
	for _, name in ipairs({ "luv", "ffi" }) do
		saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
		if doubles[name] ~= nil then
			package.loaded[name] = doubles[name] or nil
			if doubles[name] == false then package.preload[name] = function() error("absent in this fixture") end end
		end
	end
	local result = { pcall(function() return body(helpers.fresh_module(MODULE)) end) }
	for name, entry in pairs(saved) do package.loaded[name], package.preload[name] = entry.loaded, entry.preload end
	if not result[1] then error(result[2], 0) end
	return unpack(result, 2, table.maxn(result))
end

--- The real libuv with some calls replaced; false removes one.
--- @param overrides table
--- @return table
local function luv_with(overrides)
	local port = {}
	for _, name in ipairs(NAMES) do
		if overrides[name] ~= false then port[name] = overrides[name] or uv[name] end
	end
	return port
end

--- The real C interface with some of its functions replaced.
--- @param C table Library calls.
--- @param replaced table|nil Functions of the interface itself.
--- @return table
local function interface(C, replaced)
	local double = replaced or {}
	double.C = C
	return setmetatable(double, { __index = real_ffi })
end

--- The real C interface with some library calls replaced.
--- @param overrides table
--- @return table
local function ffi_with(overrides)
	return interface(setmetatable(overrides, { __index = real_ffi.C }))
end

--- Runs a body in its own folder, then removes the folder.
--- @param body function Receives the folder.
local function with_folder(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-private-db-XXXXXX"))
	local ok, err = pcall(body, dir)
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- Writes a file with the given permissions.
--- @param path string
--- @param text string
--- @param mode number
local function write(path, text, mode)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
	assert(uv.fs_chmod(path, mode))
end

--- The permission bits of a path, nil when it does not exist.
--- @param path string
--- @return number|nil
local function mode_of(path)
	local stat = uv.fs_lstat(path)
	return stat and bit.band(stat.mode, 4095)
end

--- How many descriptors this process holds.
--- @return number
local function descriptors()
	local count, scan = 0, assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

--- Asserts a refusal that says why.
--- @param admitted any
--- @param failure any
--- @param name string|nil
local function refused(admitted, failure, name)
	helpers.assert_eq(admitted, false, name)
	helpers.assert_true(type(failure) == "string" and failure ~= "", name)
end

for route, doubles in pairs({ libuv = {}, ["C library"] = { luv = {}, ffi = ffi_with({}) } }) do
	helpers.describe("private SQLite file through " .. route, function()
		helpers.it("creates the database private and invents no companion", function()
			with_folder(function(dir)
				local before = descriptors()
				local umask = uv.fs_open and require("core.fs.engine.sqlite_privacy_policy").creation_mask
				helpers.assert_eq(umask, 63, "SQLite's own files are private from their creation")
				with_module(doubles, function(Private)
					helpers.assert_eq(Private.creation_mask, 63)
					helpers.assert_eq({ Private.admit(dir .. "/db") }, { true })
					helpers.assert_eq(Private.is_settled(), true)
				end)
				helpers.assert_eq(mode_of(dir .. "/db"), 384)
				for _, suffix in ipairs({ "-journal", "-wal", "-shm" }) do helpers.assert_nil(mode_of(dir .. "/db" .. suffix)) end
				helpers.assert_eq(descriptors(), before)
			end)
		end)

		helpers.it("tightens the database and every companion without touching their bytes", function()
			with_folder(function(dir)
				for _, mode in ipairs({ 420, 384, 2432 }) do
					for _, suffix in ipairs({ "", "-journal", "-wal", "-shm" }) do write(dir .. "/db" .. suffix, "rows" .. suffix, mode) end
					with_module(doubles, function(Private) helpers.assert_eq({ Private.admit(dir .. "/db") }, { true }) end)
					for _, suffix in ipairs({ "", "-journal", "-wal", "-shm" }) do
						helpers.assert_eq(mode_of(dir .. "/db" .. suffix), 384, suffix)
						local handle = assert(io.open(dir .. "/db" .. suffix, "rb"))
						helpers.assert_eq(handle:read("*a"), "rows" .. suffix)
						handle:close()
					end
				end
			end)
		end)

		helpers.it("follows a link to the database and tightens the companions of its target", function()
			with_folder(function(dir)
				write(dir .. "/real", "rows", 420)
				write(dir .. "/real-wal", "rows", 420)
				write(dir .. "/alias-wal", "not SQLite's", 420)
				assert(uv.fs_symlink(dir .. "/real", dir .. "/alias"))
				with_module(doubles, function(Private) helpers.assert_eq({ Private.admit(dir .. "/alias") }, { true }) end)
				helpers.assert_eq({ mode_of(dir .. "/real"), mode_of(dir .. "/real-wal"), mode_of(dir .. "/alias-wal") }, { 384, 384, 420 })
			end)
		end)

		helpers.it("refuses what is not one regular file, without waiting on it", function()
			with_folder(function(dir)
				assert(uv.fs_mkdir(dir .. "/folder", 448))
				assert(os.execute(helpers.program("mkfifo") .. " '" .. dir .. "/pipe'"))
				assert(uv.fs_symlink(dir .. "/none", dir .. "/dangling"))
				write(dir .. "/db", "rows", 384)
				write(dir .. "/victim", "other", 420)
				assert(uv.fs_symlink(dir .. "/victim", dir .. "/db-wal"))
				local before = descriptors()
				with_module(doubles, function(Private)
					for _, name in ipairs({ "folder", "pipe", "dangling", "none/db", "db" }) do
						local admitted, failure = Private.admit(dir .. "/" .. name)
						refused(admitted, failure, name)
						helpers.assert_eq(Private.is_settled(), true)
					end
				end)
				helpers.assert_eq(mode_of(dir .. "/victim"), 420, "a link in a companion's place is never followed")
				helpers.assert_nil(mode_of(dir .. "/none"))
				helpers.assert_eq(descriptors(), before)
			end)
		end)

		helpers.it("refuses a path no file can have", function()
			with_module(doubles, function(Private)
				for _, path in ipairs({ "", 12, false, "\0/tmp/x", "/tmp/x\0y" }) do refused(Private.admit(path)) end
			end)
		end)
	end)
end

helpers.describe("private SQLite file: a file changed while it is checked", function()
	--- Admits a scripted database whose native answers a case changes.
	--- @param change function(name, index, answer) -> replaced answer; index counts the calls of one name.
	--- @param path string|nil
	--- @return boolean admitted
	--- @return string|nil failure
	--- @return table state { calls = names, closes = n, module }
	local function scripted(change)
		local state = { calls = {}, closes = 0, counts = {} }
		local function call(name, answer)
			return function(target, ...)
				state.counts[name] = (state.counts[name] or 0) + 1
				state.calls[#state.calls + 1] = name
				state.arguments = state.arguments or {}
				state.arguments[name] = { target, ... }
				if name == "fs_open" and target ~= "/db" then return nil, "absent", "ENOENT" end
				if name == "fs_close" then state.closes = state.closes + 1 end
				local changed = change and change(name, state.counts[name], answer)
				if changed ~= nil then return unpack(changed, 1, 3) end
				return answer
			end
		end
		local function facts() return { type = "file", mode = 32768 + 384, dev = 5, ino = 6 } end
		local port = { fs_open = call("fs_open", 0), fs_fstat = call("fs_fstat", facts()), fs_lstat = call("fs_lstat", facts()),
			fs_stat = call("fs_stat", facts()), fs_fchmod = call("fs_fchmod", true), fs_close = call("fs_close", true),
			fs_realpath = call("fs_realpath", "/db") }
		local admitted, failure
		with_module({ luv = port }, function(Private)
			state.module = Private
			admitted, failure = Private.admit("/db")
		end)
		return admitted, failure, state
	end

	--- The facts of a healthy file with some replaced.
	--- @param changes table
	--- @return table One answer.
	local function facts(changes)
		local result = { type = "file", mode = 32768 + 384, dev = 5, ino = 6 }
		for key, value in pairs(changes) do result[key] = value end
		return { result }
	end

	helpers.it("admits an already private file without changing it", function()
		local admitted, failure, state = scripted()
		helpers.assert_eq({ admitted, failure, state.closes, state.counts.fs_fchmod }, { true, nil, 1, nil })
		helpers.assert_eq(state.counts.fs_open, 4, "the database and its three companions")
	end)

	helpers.it("refuses a swap seen by any of its checks, and closes what it opened", function()
		local cases = {
			["fstat refuses"] = { "fs_fstat", 1, { nil } }, ["lstat refuses"] = { "fs_lstat", 1, { nil } },
			["second fstat refuses"] = { "fs_fstat", 2, { nil } }, ["second lstat refuses"] = { "fs_lstat", 2, { nil } },
			["stat refuses"] = { "fs_stat", 1, { nil } }, ["alias moved"] = { "fs_realpath", 2, { "/other" } },
			["alias lost"] = { "fs_realpath", 2, { nil } }, ["resolution refused"] = { "fs_realpath", 1, { nil, "denied", "EACCES" } },
		}
		for _, check in ipairs({ { "fs_fstat", 1 }, { "fs_lstat", 1 }, { "fs_fstat", 2 }, { "fs_lstat", 2 }, { "fs_stat", 1 } }) do
			for name, changes in pairs({ kind = { type = "link" }, inode = { ino = 7 }, device = { dev = 4 } }) do
				cases[check[1] .. check[2] .. " " .. name] = { check[1], check[2], facts(changes) }
			end
		end
		for _, check in ipairs({ { "fs_fstat", 2 }, { "fs_lstat", 2 }, { "fs_stat", 1 } }) do
			cases[check[1] .. check[2] .. " mode"] = { check[1], check[2], facts({ mode = 32768 + 420 }) }
		end
		for name, case in pairs(cases) do
			local admitted, failure, state = scripted(function(call, index)
				if call == case[1] and index == case[2] then return case[3] end
			end)
			refused(admitted, failure, name)
			helpers.assert_eq(state.closes, state.counts.fs_open and 1 or 0, name)
			helpers.assert_eq(state.module.is_settled(), true, name)
		end
	end)

	helpers.it("refuses permissions it could not tighten", function()
		local open_mode = facts({ mode = 32768 + 420 })
		for name, answer in pairs({ refused = { nil, "EPERM" }, unacknowledged = { 1 } }) do
			local admitted, failure = scripted(function(call, index)
				if call == "fs_fstat" and index == 1 then return open_mode end
				if call == "fs_fchmod" then return answer end
			end)
			refused(admitted, failure, name)
		end
		local admitted, _, state = scripted(function(call, index) if call == "fs_fstat" and index == 1 then return open_mode end end)
		helpers.assert_eq(admitted, true)
		helpers.assert_eq(state.arguments.fs_fchmod, { 0, 384 })
	end)

	helpers.it("refuses a file whose numbers a double may have rounded", function()
		local top = 2 ^ 53
		for _, bad in ipairs({ top, top * 4, -1, 1.5, false }) do
			for _, key in ipairs({ "dev", "ino" }) do
				local changed = facts({ [key] = bad })
				local admitted, failure = scripted(function(call) if call:match("stat$") then return changed end end)
				refused(admitted, failure, key .. tostring(bad))
			end
		end
		for _, good in ipairs({ 0, top - 1, "18446744073709551615" }) do
			for _, key in ipairs({ "dev", "ino" }) do
				local changed = facts({ [key] = good })
				local admitted = scripted(function(call) if call:match("stat$") then return changed end end)
				helpers.assert_eq(admitted, true, key .. tostring(good))
			end
		end
		for _, key in ipairs({ "dev", "ino" }) do
			local changed = facts({})
			changed[1][key] = nil
			refused(scripted(function(call) if call:match("stat$") then return changed end end))
		end
	end)

	helpers.it("admits nothing more once a descriptor did not close", function()
		for name, answer in pairs({ refused = { nil, "EIO" }, raising = false }) do
			local admitted, failure, state = scripted(function(call)
				if call ~= "fs_close" then return nil end
				if not answer then error("raised") end
				return answer
			end)
			refused(admitted, failure, name)
			helpers.assert_eq(state.module.is_settled(), false)
			local calls = #state.calls
			refused(state.module.admit("/db"))
			helpers.assert_eq(#state.calls, calls, "a descriptor that may be reused is never closed again")
		end
	end)

	helpers.it("refuses a companion it cannot open, unless it is absent", function()
		local port = luv_with({ fs_open = function(path, flags, mode)
			if path:match("%-wal$") then return nil, "denied", "EACCES" end
			return uv.fs_open(path, flags, mode)
		end })
		with_folder(function(dir)
			with_module({ luv = port }, function(Private) refused(Private.admit(dir .. "/db")) end)
		end)
	end)

	helpers.it("refuses a database that vanished after it was resolved", function()
		local admitted, failure = scripted(function(call) if call == "fs_open" then return { nil, "absent", "ENOENT" } end end)
		refused(admitted, failure)
	end)

	helpers.it("opens with flags that neither wait, leak, follow a link nor create a companion", function()
		local flags = {}
		local port = luv_with({ fs_open = function(path, asked, mode)
			flags[#flags + 1] = asked
			helpers.assert_eq(mode, 384)
			return uv.fs_open(path, asked, mode)
		end })
		with_folder(function(dir)
			with_module({ luv = port }, function(Private) helpers.assert_eq({ Private.admit(dir .. "/db") }, { true }) end)
		end)
		local base = 2 + 2048 + 524288 + 131072 -- O_RDWR, O_NONBLOCK, O_CLOEXEC, O_NOFOLLOW.
		helpers.assert_eq(flags, { base + 64, base, base, base })
	end)
end)

helpers.describe("private SQLite file: the C library's answers", function()
	helpers.it("takes the C library when libuv lacks one call", function()
		for _, missing in ipairs(NAMES) do
			with_folder(function(dir)
				local statx = 0
				local ffi = ffi_with({ ergopti_private_statx_query = function(...)
					statx = statx + 1
					return real_ffi.C.ergopti_private_statx_query(...)
				end })
				with_module({ luv = luv_with({ [missing] = false }), ffi = ffi }, function(Private)
					helpers.assert_eq({ Private.admit(dir .. "/db") }, { true })
				end)
				helpers.assert_true(statx > 0, missing)
			end)
		end
	end)

	helpers.it("needs no C library beside a complete libuv", function()
		with_folder(function(dir)
			with_module({ ffi = false }, function(Private) helpers.assert_eq({ Private.admit(dir .. "/db") }, { true }) end)
		end)
	end)

	helpers.it("refuses on a runtime that can check nothing, and creates nothing", function()
		for name, ffi in pairs({ absent = false,
			["another system"] = setmetatable({ os = "OSX" }, { __index = real_ffi }),
			["no statx"] = interface(setmetatable({}, { __index = function(_, symbol)
				if symbol == "ergopti_private_statx_query" then error("missing symbol") end
				return real_ffi.C[symbol]
			end })) }) do
			with_folder(function(dir)
				with_module({ luv = false, ffi = ffi }, function(Private)
					local admitted, failure = Private.admit(dir .. "/db")
					refused(admitted, failure, name)
					helpers.assert_contains(failure, "unavailable")
				end)
				helpers.assert_nil(mode_of(dir .. "/db"), name)
			end)
		end
	end)

	helpers.it("refuses facts the kernel did not report whole", function()
		local function statx_with(change)
			return ffi_with({ ergopti_private_statx_query = function(fd, path, flags, mask, record)
				helpers.assert_eq({ mask % 2, math.floor(mask / 256) % 2 }, { 1, 1 }, "the kind and the inode are asked for")
				local result = real_ffi.C.ergopti_private_statx_query(fd, path, flags, mask, record)
				return change(record) or result
			end })
		end
		for name, case in pairs({
			whole = { function(record) record.mask = 257 end, true },
			["more than asked"] = { function(record) record.mask = 2047 end, true },
			["no kind"] = { function(record) record.mask = 256 end, false },
			["no inode"] = { function(record) record.mask = 1 end, false },
			["other bits only"] = { function(record) record.mask = 512 + 1 end, false },
			["a refusal"] = { function() return -1 end, false },
			["a socket"] = { function(record) record.mode = 49152 + 384 end, false },
		}) do
			with_folder(function(dir)
				with_module({ luv = {}, ffi = statx_with(case[1]) }, function(Private)
					helpers.assert_eq((Private.admit(dir .. "/db")), case[2], name)
				end)
			end)
		end
	end)

	helpers.it("tells two files apart by inode, major and minor device numbers", function()
		for name, changes in pairs({ same = {}, inode = { inode = 1 }, major = { dev_major = 1 }, minor = { dev_minor = 1 } }) do
			local calls = 0
			local ffi = ffi_with({ ergopti_private_statx_query = function(_, _, _, _, record)
				calls = calls + 1
				record.mask, record.mode, record.inode, record.dev_major, record.dev_minor = 257, 32768 + 384, 9, 8, 7
				if calls == 2 then for key, value in pairs(changes) do record[key] = value end end
				return 0
			end })
			with_folder(function(dir)
				with_module({ luv = {}, ffi = ffi }, function(Private)
					helpers.assert_eq((Private.admit(dir .. "/db")), name == "same", name)
				end)
			end)
		end
	end)

	helpers.it("keeps an inode number exact that a double would round", function()
		local calls = 0
		local ffi = ffi_with({ ergopti_private_statx_query = function(_, _, _, _, record)
			calls = calls + 1
			record.mask, record.mode, record.inode = 257, 32768 + 384, 2 ^ 60
			if calls > 1 then record.inode = record.inode + 1 end
			return 0
		end })
		with_folder(function(dir)
			with_module({ luv = {}, ffi = ffi }, function(Private) refused(Private.admit(dir .. "/db")) end)
		end)
	end)

	helpers.it("refuses a record the C compiler laid out otherwise", function()
		for _, call in ipairs({ "sizeof", "offsetof" }) do
			with_folder(function(dir)
				local C = setmetatable({}, { __index = real_ffi.C })
				local ffi = interface(C, { [call] = function() return 27 end })
				with_module({ luv = {}, ffi = ffi }, function(Private) refused(Private.admit(dir .. "/db")) end)
			end)
		end
	end)

	helpers.it("keeps the refusal of each other call", function()
		for symbol, settled in pairs({ ergopti_private_fchmod = true, ergopti_private_close = false }) do
			with_folder(function(dir)
				write(dir .. "/db", "rows", 420)
				local ffi = ffi_with({ [symbol] = function(fd)
					if symbol == "ergopti_private_close" then real_ffi.C.ergopti_private_close(fd) end
					return -1
				end })
				with_module({ luv = {}, ffi = ffi }, function(Private)
					refused(Private.admit(dir .. "/db"))
					helpers.assert_eq(Private.is_settled(), settled, symbol)
				end)
			end)
		end
	end)

	helpers.it("uses descriptor 0 like any other", function()
		local ffi = ffi_with({
			ergopti_private_realpath = function(path, buffer) real_ffi.copy(buffer, path); return buffer end,
			ergopti_private_open = function(path) return path == "/db" and 0 or 1 end,
			ergopti_private_close = function() return 0 end,
			ergopti_private_statx_query = function(_, _, _, _, record)
				record.mask, record.mode, record.inode = 257, 32768 + 384, 9
				return 0
			end,
		})
		with_module({ luv = {}, ffi = ffi }, function(Private) helpers.assert_eq({ Private.admit("/db") }, { true }) end)
	end)
end)
