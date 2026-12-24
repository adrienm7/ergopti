--- tests/unit/core/fs/engine/test_regular_file_reader.lua

--- ==============================================================================
--- MODULE: Nonblocking Regular-File Read Admission
--- DESCRIPTION:
--- Every settings file is read through this door. A named pipe must not freeze
--- the keyboard, an absent file must be told from an unreadable one, and no
--- descriptor may be left behind. The promises are checked on both native
--- routes, libuv and the C library, then on a runtime with neither.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")
local Reader = require("core.fs.engine.regular_file_reader")

--- Runs a body with native modules and functions replaced, then restores them.
--- @param doubles table { luv, ffi = double or false for none, open = io.open, execute = os.execute }
--- @param body function
--- @return any ... What the body returned.
local function with_doubles(doubles, body)
	local saved, original_open, original_execute = {}, io.open, os.execute
	for _, name in ipairs({ "luv", "ffi" }) do
		saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
		if doubles[name] ~= nil then
			package.loaded[name] = doubles[name] or nil
			if doubles[name] == false then package.preload[name] = function() error("absent in this fixture") end end
		end
	end
	io.open, os.execute = doubles.open or original_open, doubles.execute or original_execute
	local result = { pcall(body) }
	io.open, os.execute = original_open, original_execute
	for name, entry in pairs(saved) do package.loaded[name], package.preload[name] = entry.loaded, entry.preload end
	if not result[1] then error(result[2], 0) end
	return unpack(result, 2, table.maxn(result))
end

--- The real libuv with some calls replaced; false removes one.
--- @param overrides table
--- @return table
local function luv_with(overrides)
	local port = {}
	for _, name in ipairs({ "fs_open", "fs_fstat", "fs_close" }) do
		if overrides[name] ~= false then port[name] = overrides[name] or uv[name] end
	end
	return port
end

--- The real C interface with some library calls replaced.
--- @param overrides table
--- @return table
local function ffi_with(overrides)
	return setmetatable({ C = setmetatable(overrides, { __index = real_ffi.C }) }, { __index = real_ffi })
end

--- Runs a body in its own folder, then removes the folder.
--- @param body function Receives the folder.
local function with_folder(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-reader-XXXXXX"))
	local ok, err = pcall(body, dir)
	assert(os.execute(helpers.program("chmod") .. " -R u+rwx '" .. dir .. "'"))
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- Writes a file whole.
--- @param path string
--- @param text string
local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- How many descriptors this process holds.
--- @return number
local function descriptors()
	local count, scan = 0, assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

--- Opens and reads a path: its text, or nil with the error number.
--- @param open function Reader.open or Reader.open_source.
--- @param path string
--- @return string|nil text
--- @return number|string|nil errno
--- @return string|nil failure
local function answer(open, path)
	local stream, failure, errno = open(path)
	if not stream then return nil, errno, failure end
	local text = stream:read("*a")
	assert(stream:close())
	return text
end

--- Whether a refusal says why.
--- @param failure any
--- @return boolean
local function explained(failure) return type(failure) == "string" and failure ~= "" end

local ROUTES = { libuv = {}, ["C library"] = { luv = {} } }

for route, doubles in pairs(ROUTES) do
	helpers.describe("regular-file read through " .. route, function()
		helpers.it("reads a file or a link to one, and refuses everything else at once", function()
			with_folder(function(dir)
				write(dir .. "/file", "a\0b\n")
				write(dir .. "/shut", "secret")
				assert(uv.fs_chmod(dir .. "/shut", 0))
				assert(uv.fs_symlink(dir .. "/file", dir .. "/link"))
				assert(uv.fs_symlink(dir .. "/none", dir .. "/dangling"))
				assert(uv.fs_mkdir(dir .. "/folder", 448))
				assert(os.execute(helpers.program("mkfifo") .. " '" .. dir .. "/pipe'"))
				local before = descriptors()
				with_doubles(doubles, function()
					for name, expected in pairs({
						file = { "a\0b\n" }, link = { "a\0b\n" }, none = { nil, 2 }, dangling = { nil, 2 },
						folder = { nil, 22 }, pipe = { nil, 22 },
					}) do
						local text, errno, failure = answer(Reader.open, dir .. "/" .. name)
						helpers.assert_eq({ text, errno }, expected, name)
						helpers.assert_eq(explained(failure), expected[1] == nil, name)
						helpers.assert_eq({ answer(Reader.open_source, dir .. "/" .. name) }, { text, errno, failure }, name)
						helpers.assert_eq(Reader.read_source(dir .. "/" .. name), text, name)
					end
					if uv.getuid() ~= 0 then
						local text, errno = answer(Reader.open, dir .. "/shut")
						helpers.assert_nil(text)
						helpers.assert_true(errno == 13 or errno == "EACCES", "an unreadable file is not an absent one")
					end
				end)
				helpers.assert_eq(descriptors(), before, "no descriptor is left behind")
			end)
		end)

		helpers.it("holds the file with a descriptor that never blocks and no child inherits", function()
			with_folder(function(dir)
				write(dir .. "/file", "x")
				local original, flags = io.open, nil
				local call = { luv = doubles.luv, open = function(path, mode)
					local held = original((path:gsub("/fd/", "/fdinfo/")), "r")
					flags = tonumber(held:read("*a"):match("flags:%s*(%d+)"), 8)
					held:close()
					return original(path, mode)
				end }
				helpers.assert_eq(with_doubles(call, function() return answer(Reader.open, dir .. "/file") end), "x")
				local bit = require("bit")
				helpers.assert_eq(bit.band(flags, 3), 0, "read only")
				helpers.assert_eq(bit.band(flags, 2048), 2048, "O_NONBLOCK")
				helpers.assert_eq(bit.band(flags, 524288), 524288, "O_CLOEXEC")
			end)
		end)

		helpers.it("tells a stream that cannot open from one that raises", function()
			with_folder(function(dir)
				write(dir .. "/file", "x")
				local before = descriptors()
				local refused = { luv = doubles.luv, open = function() return nil, "too many files", 24 end }
				helpers.assert_eq({ with_doubles(refused, function() return Reader.open(dir .. "/file") end) }, { nil, "too many files", 24 })
				local raising = { luv = doubles.luv, open = function() error("raised") end }
				local stream, failure, errno = with_doubles(raising, function() return Reader.open(dir .. "/file") end)
				helpers.assert_eq({ stream, errno, explained(failure) }, { nil, 5, true })
				helpers.assert_eq(descriptors(), before)
			end)
		end)
	end)
end

helpers.describe("regular-file read: native refusals", function()
	--- Opens a real file over doubles, with the stream io.open gave on the way.
	--- @param doubles table
	--- @return any stream
	--- @return number|string|nil errno
	--- @return file*|nil opened
	--- @return string|nil failure
	local function open_file(doubles)
		local stream, errno, failure, opened
		with_folder(function(dir)
			write(dir .. "/file", "x")
			local original = io.open
			doubles.open = function(...)
				local handle, detail, code = original(...)
				opened = handle
				return handle, detail, code
			end
			stream, failure, errno = with_doubles(doubles, function() return Reader.open(dir .. "/file") end)
		end)
		return stream, errno, opened, failure
	end

	helpers.it("gives no stream when the descriptor did not close, and closes the stream", function()
		for name, doubles in pairs({
			["libuv refuses"] = { luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end }) },
			["libuv raises"] = { luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); error("raised") end }) },
			["C refuses"] = { luv = {}, ffi = ffi_with({ close = function(fd) real_ffi.C.close(fd); return -1 end }) },
		}) do
			local stream, errno, opened, failure = open_file(doubles)
			helpers.assert_eq({ stream, errno, explained(failure) }, { nil, 5, true }, name)
			helpers.assert_eq(io.type(opened), "closed file", name)
		end
	end)

	helpers.it("reports a close refusal even when no stream was opened", function()
		local refuse = luv_with({ fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end })
		local stream, _, errno = with_doubles({ luv = refuse }, function() return Reader.open("/") end)
		helpers.assert_eq({ stream, errno }, { nil, 5 })
	end)

	helpers.it("opens nothing it could not classify", function()
		local function statx_with(mask, mode)
			return function(_, _, _, _, record) record.mask, record.mode = mask, mode; return 0 end
		end
		for name, case in pairs({
			["fstat refuses"] = { { luv = luv_with({ fs_fstat = function() return nil, "EIO" end }) }, 22 },
			["fstat raises"] = { { luv = luv_with({ fs_fstat = function() error("raised") end }) }, 5 },
			["statx refuses"] = { { luv = {}, ffi = ffi_with({ statx = function(_, _, _, _, record) record.mask, record.mode = 1, 32768; return -1 end }) }, 22 },
			["statx reports no type"] = { { luv = {}, ffi = ffi_with({ statx = statx_with(2, 32768) }) }, 22 },
			["statx raises"] = { { luv = {}, ffi = ffi_with({ statx = function() error("raised") end }) }, 5 },
			["a character device"] = { { luv = {}, ffi = ffi_with({ statx = statx_with(1, 8192 + 438) }) }, 22 },
			["a socket"] = { { luv = {}, ffi = ffi_with({ statx = statx_with(1, 49152 + 438) }) }, 22 },
		}) do
			local stream, errno, opened, failure = open_file(case[1])
			helpers.assert_eq({ stream, errno, opened, explained(failure) }, { nil, case[2], nil, true }, name)
		end
		local stream = open_file({ luv = {}, ffi = ffi_with({ statx = statx_with(3, 32768 + 4095) }) })
		helpers.assert_not_nil(stream, "permission bits and other facts do not change the kind")
		stream:close()
	end)

	helpers.it("asks the kernel about the descriptor alone, and for the kind", function()
		local asked
		local stream = open_file({ luv = {}, ffi = ffi_with({ statx = function(fd, path, flags, mask, record)
			asked = { path = path, flags = flags, kind = mask % 2 }
			return real_ffi.C.statx(fd, path, flags, mask, record)
		end }) })
		stream:close()
		-- An older kernel refuses any flag beside AT_EMPTY_PATH it does not know.
		helpers.assert_eq(asked, { path = "", flags = 4096, kind = 1 })
	end)

	helpers.it("refuses a statx record the C compiler laid out otherwise", function()
		for _, call in ipairs({ "sizeof", "offsetof" }) do
			local ffi = setmetatable({ [call] = function() return 27 end }, { __index = real_ffi })
			local stream, errno, opened = open_file({ luv = {}, ffi = ffi })
			helpers.assert_eq({ stream, errno, opened }, { nil, 5, nil }, call)
		end
	end)

	helpers.it("reads through descriptor 0 like any other", function()
		local opened
		local ffi = ffi_with({ open = function() return 0 end, close = function() return 0 end,
			statx = function(_, _, _, _, record) record.mask, record.mode = 1, 32768; return 0 end })
		local stream = with_doubles({ luv = {}, ffi = ffi, open = function(path) opened = path; return "stream" end },
			function() return Reader.open("/x") end)
		helpers.assert_eq({ stream, opened }, { "stream", "/proc/self/fd/0" })
	end)

	helpers.it("takes the C library when libuv lacks one call", function()
		for _, missing in ipairs({ "fs_open", "fs_fstat", "fs_close" }) do
			local doubles = { luv = luv_with({ [missing] = false }) }
			local stream = open_file(doubles)
			helpers.assert_not_nil(stream, missing)
			stream:close()
		end
	end)

	helpers.it("refuses with EIO on a runtime that can pin nothing", function()
		for name, ffi in pairs({ absent = false,
			["another system"] = setmetatable({ os = "OSX" }, { __index = real_ffi }),
			["no statx"] = setmetatable({ C = setmetatable({}, { __index = function(_, symbol)
				if symbol == "statx" then error("missing symbol") end
				return real_ffi.C[symbol]
			end }) }, { __index = real_ffi }) }) do
			local before = descriptors()
			local stream, errno, opened, failure = open_file({ luv = false, ffi = ffi })
			helpers.assert_eq({ stream, errno, opened, explained(failure) }, { nil, 5, nil, true }, name)
			local _, _, absent = with_doubles({ luv = false, ffi = ffi }, function() return Reader.open("/nonexistent/ergopti") end)
			helpers.assert_eq(absent, 5, name .. ": a file it cannot look for is not announced absent")
			helpers.assert_eq(descriptors(), before, name)
		end
	end)

	helpers.it("refuses a path no file can have", function()
		helpers.assert_eq(Reader.ENOENT, 2)
		for _, path in ipairs({ "", 12, false, "\0/etc/passwd", "/etc/passwd\0x" }) do
			for _, name in ipairs({ "open", "open_source" }) do
				local stream, failure, errno = Reader[name](path)
				helpers.assert_eq({ stream, explained(failure), errno }, { nil, true, 22 })
			end
			helpers.assert_nil(Reader.read_source(path))
		end
	end)
end)

helpers.describe("configuration source on a runtime without a descriptor API", function()
	--- The runtimes that cannot pin a file: no C interface, or another system's.
	local RUNTIMES = { { luv = false, ffi = false }, { luv = {}, ffi = { os = "OSX" } }, { luv = luv_with({ fs_open = false }), ffi = false },
		{ luv = luv_with({ fs_fstat = false }), ffi = false }, { luv = luv_with({ fs_close = false }), ffi = false } }

	helpers.it("classifies the path before it opens it", function()
		with_folder(function(dir)
			local odd = dir .. "/it's here"
			write(odd, "text")
			assert(uv.fs_mkdir(dir .. "/folder", 448))
			assert(os.execute(helpers.program("mkfifo") .. " '" .. dir .. "/pipe'"))
			for _, runtime in ipairs(RUNTIMES) do
				with_doubles(runtime, function()
					helpers.assert_eq({ answer(Reader.open_source, odd) }, { "text" })
					for name, errno in pairs({ none = 2, folder = 22, pipe = 22 }) do
						local text, code, failure = answer(Reader.open_source, dir .. "/" .. name)
						helpers.assert_eq({ text, code, explained(failure) }, { nil, errno, true }, name)
					end
				end)
			end
		end)
	end)

	helpers.it("reads either receipt of a passed test", function()
		with_folder(function(dir)
			write(dir .. "/file", "text")
			for _, case in ipairs({ { 0, "text" }, { true, "text" }, { 256, nil }, { false, nil }, { nil, nil } }) do
				local doubles = { luv = false, ffi = false, execute = function() return case[1] end }
				helpers.assert_eq((with_doubles(doubles, function() return answer(Reader.open_source, dir .. "/file") end)), case[2])
			end
		end)
	end)

	helpers.it("pins the file as soon as the runtime can", function()
		local probes = 0
		local function execute() probes = probes + 1; return 0 end
		for _, runtime in ipairs({ { ffi = false }, { luv = false }, { luv = {} } }) do
			runtime.execute = execute
			local stream, _, errno = with_doubles(runtime, function() return Reader.open_source("/nonexistent/ergopti") end)
			helpers.assert_eq({ stream, errno }, { nil, 2 })
		end
		helpers.assert_eq(probes, 0)
	end)
end)

helpers.describe("complete source bytes", function()
	helpers.it("are given only once both the read and the close succeeded", function()
		local original = Reader.open_source
		local function raise() error("raised") end
		local function text() return "bytes" end
		local function closed() return true end
		for name, case in pairs({
			["complete"] = { text, closed, "bytes" },
			["read raises"] = { raise, closed },
			["read refuses"] = { function() return nil, "EIO" end, closed },
			["close raises"] = { text, raise },
			["close refuses"] = { text, function() return nil, "EIO" end },
			["close unacknowledged"] = { text, function() return 1 end },
		}) do
			local closes = 0
			Reader.open_source = function()
				return { read = case[1], close = function() closes = closes + 1; return case[2]() end }
			end
			local ok, bytes = pcall(Reader.read_source, "/x")
			Reader.open_source = original
			helpers.assert_eq({ ok, bytes }, { true, case[3] }, name)
			helpers.assert_eq(closes, 1, name)
		end
		Reader.open_source = raise
		local ok, bytes = pcall(Reader.read_source, "/x")
		Reader.open_source = original
		helpers.assert_eq({ ok, bytes }, { true, nil })
	end)
end)
