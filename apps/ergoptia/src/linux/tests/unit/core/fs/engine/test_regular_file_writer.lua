--- tests/unit/core/fs/engine/test_regular_file_writer.lua

--- ==============================================================================
--- MODULE: Nonblocking Regular-File Write Admission
--- DESCRIPTION:
--- Every settings file is written through this door. A pipe or a device must
--- never receive a setting, an existing file must never be truncated before it
--- is known to be one, and a stage must only be removed by the one that made it.
--- The promises are checked on both native routes, libuv and the C library.
--- The diagnostic export's retained descriptor has its own file.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")
local bit = require("bit")
local MODULE = "core.fs.engine.regular_file_writer"
local LUV_CALLS = { "fs_open", "fs_fstat", "fs_close", "fs_lstat", "fs_unlink" }

--- Runs a body over a fresh writer with native modules replaced.
--- @param doubles table { luv, ffi = double or false for none, open = io.open }
--- @param body function Receives the writer.
--- @return any ... What the body returned.
local function with_writer(doubles, body)
	local saved, original_open = {}, io.open
	for _, name in ipairs({ "luv", "ffi" }) do
		saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
		if doubles[name] ~= nil then
			package.loaded[name] = doubles[name] or nil
			if doubles[name] == false then package.preload[name] = function() error("absent in this fixture") end end
		end
	end
	io.open = doubles.open or original_open
	local result = { pcall(function() return body(helpers.fresh_module(MODULE)) end) }
	io.open = original_open
	for name, entry in pairs(saved) do package.loaded[name], package.preload[name] = entry.loaded, entry.preload end
	if not result[1] then error(result[2], 0) end
	return unpack(result, 2, table.maxn(result))
end

--- The real libuv with some calls replaced; false removes one.
--- @param overrides table
--- @return table
local function luv_with(overrides)
	local port = {}
	for _, name in ipairs(LUV_CALLS) do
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
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-writer-XXXXXX"))
	local ok, err = pcall(body, dir)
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

--- Reads a file whole, nil when it does not exist.
--- @param path string
--- @return string|nil
local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- How many descriptors this process holds.
--- @return number
local function descriptors()
	local count, scan = 0, assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

--- Whether a refusal says why.
--- @param failure any
--- @return boolean
local function explained(failure) return type(failure) == "string" and failure ~= "" end

local ROUTES = { libuv = {}, ["C library"] = { luv = {} } }

for route, doubles in pairs(ROUTES) do
	helpers.describe("regular-file write through " .. route, function()
		helpers.it("overwrites, appends or creates, and hands back a stream alone for the first two", function()
			with_folder(function(dir)
				local before = descriptors()
				with_writer(doubles, function(Writer)
					write(dir .. "/file", "old text")
					assert(uv.fs_symlink(dir .. "/file", dir .. "/link"))
					for _, step in ipairs({ { "file", "a", "+", "old text+" }, { "file", "w", "new", "new" }, { "link", "a", "!", "new!" },
						{ "fresh", "w", "1", "1" }, { "later", "a", "2", "2" } }) do
						local answer = { Writer.open(dir .. "/" .. step[1], step[2]) }
						helpers.assert_eq(table.maxn(answer), 1, "only an exclusive creation carries its cleanup")
						assert(answer[1]:write(step[3]))
						assert(answer[1]:close())
						helpers.assert_eq(read(dir .. "/" .. step[1]), step[4])
					end
				end)
				local status = assert(io.open("/proc/self/status", "r"))
				local umask = tonumber(status:read("*a"):match("Umask:%s*(%d+)"), 8)
				status:close()
				helpers.assert_eq(bit.band(uv.fs_stat(dir .. "/fresh").mode, 511), bit.band(438, bit.bnot(umask)))
				helpers.assert_eq(descriptors(), before, "no descriptor is left behind")
			end)
		end)

		helpers.it("refuses everything but a regular file and changes none of it", function()
			with_folder(function(dir)
				assert(uv.fs_mkdir(dir .. "/folder", 448))
				assert(os.execute(helpers.program("mkfifo") .. " '" .. dir .. "/pipe'"))
				local before = descriptors()
				with_writer(doubles, function(Writer)
					for _, mode in ipairs({ "w", "a" }) do
						-- Without a reader the pipe refuses at once instead of waiting for one.
						for _, path in ipairs({ dir .. "/pipe", dir .. "/folder", dir .. "/none/file" }) do
							local stream, failure, errno = Writer.open(path, mode)
							helpers.assert_eq({ stream, explained(failure) }, { nil, true }, path)
							helpers.assert_true(errno ~= nil and errno ~= 5, "the native reason is kept: " .. path)
						end
						local reader = assert(uv.fs_open(dir .. "/pipe", 2048, 0))
						local stream, failure, errno = Writer.open(dir .. "/pipe", mode)
						helpers.assert_eq({ stream, explained(failure), errno }, { nil, true, 22 })
						assert(uv.fs_close(reader))
						local device, _, device_errno = Writer.open("/dev/null", mode)
						helpers.assert_eq({ device, device_errno }, { nil, 22 })
					end
				end)
				helpers.assert_eq(descriptors(), before)
			end)
		end)

		helpers.it("holds the file with a descriptor that never blocks and no child inherits", function()
			with_folder(function(dir)
				for mode, appends in pairs({ w = 0, a = 1024, wx = 0 }) do
					local original, flags = io.open, nil
					local stream = with_writer({ luv = doubles.luv, open = function(path, stream_mode)
						local held = original((path:gsub("/fd/", "/fdinfo/")), "r")
						flags = tonumber(held:read("*a"):match("flags:%s*(%d+)"), 8)
						held:close()
						return original(path, stream_mode)
					end }, function(Writer) return (Writer.open(dir .. "/" .. mode, mode)) end)
					stream:close()
					helpers.assert_eq({ bit.band(flags, 3), bit.band(flags, 1024), bit.band(flags, 2048), bit.band(flags, 524288) },
						{ 1, appends, 2048, 524288 }, mode .. ": write only, append, O_NONBLOCK, O_CLOEXEC")
				end
			end)
		end)

		helpers.it("creates a stage only where nothing is", function()
			with_folder(function(dir)
				write(dir .. "/taken", "theirs")
				assert(uv.fs_symlink(dir .. "/none", dir .. "/dangling"))
				with_writer(doubles, function(Writer)
					for _, name in ipairs({ "taken", "dangling" }) do
						local stream, failure, errno = Writer.open(dir .. "/" .. name, "wx")
						helpers.assert_eq({ stream, explained(failure) }, { nil, true })
						helpers.assert_true(errno == 17 or errno == "EEXIST")
					end
				end)
				helpers.assert_eq(read(dir .. "/taken"), "theirs")
				helpers.assert_nil(read(dir .. "/none"))
			end)
		end)

		helpers.it("proves the stage's bytes and identity, and removes only its own", function()
			with_folder(function(dir)
				local path = dir .. "/stage"
				with_writer(doubles, function(Writer)
					local answer = { Writer.open(path, "wx") }
					local stream, remove, image, same = answer[1], answer[4], answer[5], answer[6]
					helpers.assert_eq({ answer[2], answer[3], answer[7] }, {}, "no failure, and no pin to release")
					helpers.assert_eq(image(""), true, "an empty stage holds the empty text")
					helpers.assert_eq(image("a"), false)
					assert(stream:write("abc"))
					assert(stream:close())
					for text, expected in pairs({ abc = true, ab = false, abcd = false, abd = false, [""] = false }) do
						helpers.assert_eq(image(text), expected, text)
					end
					helpers.assert_eq(image(nil), false)
					helpers.assert_eq(image(123), false)
					helpers.assert_eq(same(), true)
					-- Every successor exists before the stage leaves, so none reuses its inode.
					write(dir .. "/other", "abc")
					assert(uv.fs_symlink(dir .. "/none", dir .. "/dangling"))
					assert(uv.fs_symlink(dir .. "/moved", dir .. "/link"))
					assert(os.rename(path, dir .. "/moved"))
					helpers.assert_eq({ same(), remove(), image("abc") }, { false, false, false })
					for _, name in ipairs({ "dangling", "link" }) do
						assert(os.rename(dir .. "/" .. name, path))
						helpers.assert_eq({ same(), remove(), image("abc") }, { false, false, false }, "a link is not the stage")
					end
					assert(os.rename(dir .. "/other", path))
					helpers.assert_eq({ same(), remove() }, { false, false })
					helpers.assert_eq(image("abc"), true, "equal bytes at the name are the staged text")
					helpers.assert_eq(read(path), "abc", "a successor is never removed")
					assert(os.remove(path))
					local own = { Writer.open(path, "wx") }
					assert(own[1]:close())
					helpers.assert_eq(own[4](), true)
					helpers.assert_nil(uv.fs_lstat(path))
				end)
			end)
		end)

		helpers.it("removes a stage whose stream could not open and gives the reason", function()
			with_folder(function(dir)
				for name, case in pairs({
					refused = { function() return nil, "too many files", 24 end, "too many files", 24 },
					raising = { function() error("raised") end, nil, 5 },
				}) do
					for _, mode in ipairs({ "wx", "w" }) do
						local path = dir .. "/" .. name .. mode
						local before = descriptors()
						local answer = { with_writer({ luv = doubles.luv, open = case[1] }, function(Writer) return Writer.open(path, mode) end) }
						helpers.assert_nil(answer[1])
						helpers.assert_true(explained(answer[2]) and (case[2] == nil or answer[2] == case[2]))
						helpers.assert_eq(answer[3], case[3])
						helpers.assert_eq(uv.fs_lstat(path) ~= nil, mode == "w", "only a stage is removed")
						helpers.assert_eq(descriptors(), before)
					end
				end
			end)
		end)
	end)
end

helpers.describe("regular-file write: native refusals", function()
	--- Opens a stage over doubles and says what is left of it.
	--- @param doubles table
	--- @param mode string|nil "wx" by default.
	--- @return table { stream, errno, left, closed = every opened stream is closed }
	local function attempt(doubles, mode)
		local answer = {}
		with_folder(function(dir)
			local original, opened = io.open, {}
			doubles.open = doubles.open or function(...)
				local handle, detail, code = original(...)
				opened[#opened + 1] = handle
				return handle, detail, code
			end
			local stream, failure, errno = with_writer(doubles, function(Writer) return Writer.open(dir .. "/stage", mode or "wx") end)
			answer = { stream = stream, errno = errno, explained = explained(failure), left = uv.fs_lstat(dir .. "/stage") ~= nil, opened = #opened }
			for _, handle in ipairs(opened) do answer.open = answer.open or io.type(handle) == "file" end
		end)
		return answer
	end

	helpers.it("removes the stage it could not classify", function()
		local function statx_type(mode)
			return function(fd, path, flags, mask, record)
				local result = real_ffi.C.statx(fd, path, flags, mask, record)
				if path == "" then record.mode = mode end
				return result
			end
		end
		for name, case in pairs({
			["libuv device"] = { { luv = luv_with({ fs_fstat = function(fd)
				local stat = uv.fs_fstat(fd); stat.type = "char"; return stat end }) }, 22, false },
			["libuv refuses"] = { { luv = luv_with({ fs_fstat = function() return nil, "EIO" end }) }, 22, true },
			["libuv raises"] = { { luv = luv_with({ fs_fstat = function() error("raised") end }) }, 5, true },
			["C device"] = { { luv = {}, ffi = ffi_with({ statx = statx_type(8192 + 438) }) }, 22, false },
			["C refuses"] = { { luv = {}, ffi = ffi_with({ statx = function(_, _, _, _, record) record.mask, record.mode = 257, 32768; return -1 end }) }, 22, true },
			["C reports no type"] = { { luv = {}, ffi = ffi_with({ statx = function(_, _, _, _, record) record.mask, record.mode = 256, 32768; return 0 end }) }, 22, true },
			["C raises"] = { { luv = {}, ffi = ffi_with({ statx = function() error("raised") end }) }, 5, true },
		}) do
			helpers.assert_eq(attempt(case[1]), { errno = case[2], explained = true, left = case[3], opened = 0 }, name)
		end
	end)

	helpers.it("gives no stream when the descriptor did not close, and removes the stage", function()
		for name, doubles in pairs({
			["libuv refuses"] = { luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end }) },
			["libuv raises"] = { luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); error("raised") end }) },
			["C refuses"] = { luv = {}, ffi = ffi_with({ close = function(fd) real_ffi.C.close(fd); return -1 end }) },
		}) do
			for mode, left in pairs({ wx = false, w = true }) do
				helpers.assert_eq(attempt(doubles, mode), { errno = 5, explained = true, left = left, opened = 1, open = false }, name .. mode)
				doubles.open = nil
			end
		end
	end)

	helpers.it("takes the C library when libuv lacks a call every write needs", function()
		for _, missing in ipairs({ "fs_open", "fs_fstat", "fs_close" }) do
			local answer = attempt({ luv = luv_with({ [missing] = false }) })
			helpers.assert_not_nil(answer.stream, missing)
			answer.stream:close()
		end
	end)

	helpers.it("creates no stage it could not remove, and still writes the rest", function()
		for _, missing in ipairs({ "fs_lstat", "fs_unlink" }) do
			local doubles = { luv = luv_with({ [missing] = false }) }
			helpers.assert_eq(attempt(doubles), { errno = 5, explained = true, left = false, opened = 0 }, missing)
			doubles.open = nil
			local answer = attempt(doubles, "w")
			helpers.assert_not_nil(answer.stream)
			answer.stream:close()
		end
	end)

	helpers.it("creates nothing on a runtime that can classify nothing", function()
		for name, ffi in pairs({ absent = false,
			["another system"] = setmetatable({ os = "OSX" }, { __index = real_ffi }),
			["no statx"] = setmetatable({ C = setmetatable({}, { __index = function(_, symbol)
				if symbol == "statx" then error("missing symbol") end
				return real_ffi.C[symbol]
			end }) }, { __index = real_ffi }) }) do
			for _, mode in ipairs({ "w", "wx" }) do
				helpers.assert_eq(attempt({ luv = false, ffi = ffi }, mode), { errno = 5, explained = true, left = false, opened = 0 }, name)
			end
		end
	end)

	helpers.it("refuses a statx record the C compiler laid out otherwise", function()
		for _, call in ipairs({ "sizeof", "offsetof" }) do
			local answer = attempt({ luv = {}, ffi = setmetatable({ [call] = function() return 27 end }, { __index = real_ffi }) })
			helpers.assert_eq({ answer.stream, answer.errno, answer.opened }, { nil, 5, 0 }, call)
		end
	end)

	helpers.it("asks the kernel for the kind, and for the inode of a stage alone", function()
		for mode, inode in pairs({ wx = 1, w = 0 }) do
			local asked = {}
			local answer = attempt({ luv = {}, ffi = ffi_with({ statx = function(fd, path, flags, mask, record)
				asked[#asked + 1] = { path = path, flags = flags, kind = mask % 2, inode = math.floor(mask / 256) % 2 }
				return real_ffi.C.statx(fd, path, flags, mask, record)
			end }) }, mode)
			answer.stream:close()
			-- An older kernel refuses any flag beside AT_EMPTY_PATH it does not know.
			helpers.assert_eq(asked, { { path = "", flags = 4096, kind = 1, inode = inode } })
		end
	end)

	helpers.it("writes through descriptor 0 like any other", function()
		local paths = {}
		local ffi = ffi_with({ ergopti_write_open = function() return 0 end, close = function() return 0 end,
			statx = function(_, _, _, _, record) record.mask, record.mode = 1, 32768; return 0 end })
		local stream = with_writer({ luv = {}, ffi = ffi, open = function(path, mode) paths[#paths + 1] = path .. mode; return "stream" end },
			function(Writer) return Writer.open("/x", "a") end)
		helpers.assert_eq({ stream, paths }, { "stream", { "/proc/self/fd/0a" } })
	end)

	helpers.it("refuses a path no file can have, a mode it does not know, and a missing image reader", function()
		with_folder(function(dir)
			with_writer({}, function(Writer)
				for _, case in ipairs({ { "", "w" }, { 12, "w" }, { false, "w" }, { "\0" .. dir .. "/x", "w" }, { dir .. "/x\0y", "w" },
					{ dir .. "/x", "r" }, { dir .. "/x", "" }, { dir .. "/x" }, { dir .. "/x", "w+" } }) do
					local stream, failure, errno = Writer.open(case[1], case[2])
					helpers.assert_eq({ stream, explained(failure), errno }, { nil, true, 22 })
				end
				local Reader = require("core.fs.engine.regular_file_reader")
				local original = Reader.open
				Reader.open = nil
				local stream, failure, errno = Writer.open(dir .. "/x", "wx")
				Reader.open = original
				helpers.assert_eq({ stream, explained(failure), errno }, { nil, true, 5 })
			end)
			helpers.assert_nil(uv.fs_lstat(dir .. "/x"))
		end)
	end)
end)
