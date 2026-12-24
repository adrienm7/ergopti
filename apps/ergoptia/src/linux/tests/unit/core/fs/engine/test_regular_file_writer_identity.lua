--- tests/unit/core/fs/engine/test_regular_file_writer_identity.lua

--- ==============================================================================
--- MODULE: Exclusive Write Identity And Diagnostic Pin
--- DESCRIPTION:
--- A stage is removed by comparing file numbers, which a double can round, and
--- the diagnostic export keeps its descriptor until the copy is verified. These
--- cases pin the numbers that count as an identity, the retained descriptor, and
--- the refusal that follows a close nobody acknowledged.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")
local MODULE = "core.fs.engine.regular_file_writer"

--- Runs a body over a fresh writer with native modules replaced.
--- @param doubles table { luv, ffi, open = io.open }
--- @param body function Receives the writer and a folder of its own.
local function with_writer(doubles, body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-identity-XXXXXX"))
	local luv, ffi, original_open = package.loaded.luv, package.loaded.ffi, io.open
	package.loaded.luv, package.loaded.ffi = doubles.luv or luv, doubles.ffi or ffi
	io.open = doubles.open or original_open
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), dir) end)
	package.loaded.luv, package.loaded.ffi, io.open = luv, ffi, original_open
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- The real libuv with some calls replaced.
--- @param overrides table
--- @return table
local function luv_with(overrides) return setmetatable(overrides, { __index = uv }) end

--- The real C interface with some library calls replaced.
--- @param overrides table
--- @return table
local function ffi_with(overrides)
	return setmetatable({ C = setmetatable(overrides, { __index = real_ffi.C }) }, { __index = real_ffi })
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

local ROUTES = { libuv = {}, ["C library"] = { luv = {} } }

helpers.describe("exclusive write: what counts as an identity", function()
	--- What a stage's owner answers when both reads report the given facts.
	--- @param held table|nil Facts of the held descriptor.
	--- @param current table|nil Facts at the name, the held ones by default.
	--- @return table { same, removed, unlinks }
	local function verdict(held, current)
		local unlinks, answer = 0, nil
		with_writer({ luv = luv_with({
			fs_fstat = function() return held end,
			fs_lstat = function() return current end,
			fs_unlink = function() unlinks = unlinks + 1; return true end,
		}) }, function(Writer, dir)
			local stream, _, _, remove, _, same = Writer.open(dir .. "/stage", "wx")
			answer = { same(), remove(), unlinks }
			stream:close()
		end)
		return answer
	end

	helpers.it("is a pair of exact numbers, the same at the name", function()
		local top = 2 ^ 53 - 1
		for _, pair in ipairs({ { 7, 9 }, { 0, 0 }, { top, 1 }, { 1, top } }) do
			local facts = { type = "file", ino = pair[1], dev = pair[2] }
			helpers.assert_eq(verdict(facts, { type = "file", ino = pair[1], dev = pair[2] }), { true, true, 1 })
		end
		for name, current in pairs({
			["another inode"] = { type = "file", ino = 8, dev = 9 },
			["another device"] = { type = "file", ino = 7, dev = 10 },
			["another kind"] = { type = "link", ino = 7, dev = 9 },
			["nothing there"] = false,
		}) do
			helpers.assert_eq(verdict({ type = "file", ino = 7, dev = 9 }, current or nil), { false, false, 0 }, name)
		end
	end)

	helpers.it("is never a number a double may have rounded, or no number", function()
		for _, bad in ipairs({ 2 ^ 53, 2 ^ 60, -1, 1.5, "7" }) do
			for _, facts in ipairs({ { type = "file", ino = bad, dev = 1 }, { type = "file", ino = 1, dev = bad },
				{ type = "file", dev = 1 }, { type = "file", ino = 1 } }) do
				helpers.assert_eq(verdict(facts, facts), { false, false, 0 }, tostring(bad))
			end
		end
	end)

	helpers.it("is refused by a removal the system refuses", function()
		for route, doubles in pairs({ libuv = { luv = luv_with({ fs_unlink = function() return nil, "EPERM" end }) },
			["a raising libuv"] = { luv = luv_with({ fs_unlink = function() error("raised") end }) },
			["C library"] = { luv = {}, ffi = ffi_with({ unlink = function() return -1 end }) } }) do
			with_writer(doubles, function(Writer, dir)
				local stream, _, _, remove, _, same = Writer.open(dir .. "/stage", "wx")
				helpers.assert_eq({ same(), remove() }, { true, false }, route)
				stream:close()
			end)
		end
	end)

	helpers.it("needs both C records to report the inode and to agree on inode and device", function()
		--- Overrides one fact of the held record or of the one at the name.
		local function facts_with(held, current)
			return ffi_with({ statx = function(fd, path, flags, mask, record)
				local result = real_ffi.C.statx(fd, path, flags, mask, record)
				for key, value in pairs(path == "" and held or current) do record[key] = value end
				return result
			end })
		end
		local both = { inode = 5, dev_major = 6, dev_minor = 7 }
		for name, case in pairs({
			["the same"] = { both, both, true },
			["another inode"] = { both, { inode = 4, dev_major = 6, dev_minor = 7 }, false },
			["another major"] = { both, { inode = 5, dev_major = 5, dev_minor = 7 }, false },
			["another minor"] = { both, { inode = 5, dev_major = 6, dev_minor = 6 }, false },
			["no held inode"] = { { mask = 1 }, {}, false },
			["no inode at the name"] = { {}, { mask = 1 }, false },
			["only the inode bits"] = { { mask = 257 }, { mask = 257 }, true },
		}) do
			with_writer({ luv = {}, ffi = facts_with(case[1], case[2]) }, function(Writer, dir)
				local stream, _, _, remove, _, same = Writer.open(dir .. "/stage", "wx")
				helpers.assert_eq({ same(), remove(), uv.fs_lstat(dir .. "/stage") == nil }, { case[3], case[3], case[3] }, name)
				stream:close()
			end)
		end
	end)
end)

helpers.describe("exclusive write: the bytes at the name", function()
	--- What the image proof answers once a stage holds "abc".
	--- @param Writer table
	--- @param dir string
	--- @param keep boolean|nil
	--- @return function image
	local function staged(Writer, dir, keep)
		local stream, _, _, _, image = Writer.open(dir .. "/stage", "wx", keep)
		assert(stream:write("abc"))
		assert(stream:close())
		helpers.assert_eq(image("abc"), true)
		return image
	end

	helpers.it("are proven by a complete read and an acknowledged close", function()
		local Reader = require("core.fs.engine.regular_file_reader")
		local original = Reader.open
		local function text() return "abc" end
		local function closed() return true end
		for name, case in pairs({
			["complete"] = { text, closed, true },
			["read raises"] = { function() error("raised") end, closed, false },
			["read refuses"] = { function() return nil, "EIO" end, closed, false },
			["close raises"] = { text, function() error("raised") end, false },
			["close refuses"] = { text, function() return nil, "EIO" end, false },
		}) do
			for _, empty in ipairs({ false, true }) do
				Reader.open = function() return { read = case[1], close = case[2] } end
				local ok, err = pcall(with_writer, {}, function(Writer, dir)
					local stream, _, _, _, image = Writer.open(dir .. "/stage", "wx")
					stream:close()
					helpers.assert_eq(image(empty and "" or "abc"), case[3] and not empty, name)
				end)
				Reader.open = original
				if not ok then error(err, 0) end
			end
		end
		for _, open in ipairs({ function() return nil, "ENOENT", 2 end, function() error("raised") end }) do
			Reader.open = open
			local ok, err = pcall(with_writer, {}, function(Writer, dir)
				local stream, _, _, _, image = Writer.open(dir .. "/stage", "wx")
				stream:close()
				helpers.assert_eq(image(""), false)
			end)
			Reader.open = original
			if not ok then error(err, 0) end
		end
	end)

	helpers.it("are refused when the name cannot be classified", function()
		local broken = false
		local function statx_with(answer)
			return ffi_with({ statx = function(fd, path, flags, mask, record)
				if path ~= "" and broken then return answer(record) end
				return real_ffi.C.statx(fd, path, flags, mask, record)
			end })
		end
		for name, doubles in pairs({
			["libuv refuses"] = { luv = luv_with({ fs_lstat = function(path) if broken then return nil end return uv.fs_lstat(path) end }) },
			["libuv raises"] = { luv = luv_with({ fs_lstat = function(path) if broken then error("raised") end return uv.fs_lstat(path) end }) },
			["statx refuses"] = { luv = {}, ffi = statx_with(function(record) record.mask, record.mode = 1, 32768; return -1 end) },
			["statx reports no kind"] = { luv = {}, ffi = statx_with(function(record) record.mask, record.mode = 2, 32768; return 0 end) },
			["statx reports a device"] = { luv = {}, ffi = statx_with(function(record) record.mask, record.mode = 1, 8192; return 0 end) },
		}) do
			broken = false
			with_writer(doubles, function(Writer, dir)
				local image = staged(Writer, dir)
				broken = true
				helpers.assert_eq(image("abc"), false, name)
			end)
		end
	end)
end)

for route, doubles in pairs(ROUTES) do
	helpers.describe("diagnostic pin through " .. route, function()
		helpers.it("keeps the created file held until its copy is verified", function()
			with_writer(doubles, function(Writer, dir)
				local path, before = dir .. "/report", descriptors()
				local stream, _, _, remove, image, same, release = Writer.open(path, "wx", true)
				assert(stream:write("abc"))
				helpers.assert_eq(read(path), "abc", "bytes reach the file as they are written")
				assert(stream:close())
				helpers.assert_eq(descriptors(), before + 1, "the pin outlives the stream")
				helpers.assert_eq({ image("abc"), image("abd"), same() }, { true, false, true })
				-- The name is given to another file: the pin still shows the original one.
				assert(os.rename(path, dir .. "/moved"))
				local other = assert(io.open(path, "wb"))
				assert(other:write("other"))
				assert(other:close())
				helpers.assert_eq({ image("abc"), image("other"), same(), remove() }, { true, false, false, false })
				helpers.assert_eq({ release(), release() }, { true, false }, "a pin is released once")
				helpers.assert_eq(descriptors(), before)
				helpers.assert_eq(image("other"), true, "without a pin the name is read")
				helpers.assert_eq(Writer.diagnostic_pin_close_pending(), false)
			end)
		end)

		helpers.it("leaves no pin for an ordinary mode", function()
			with_writer(doubles, function(Writer, dir)
				for _, mode in ipairs({ "w", "a" }) do
					local before = descriptors()
					local answer = { Writer.open(dir .. "/" .. mode, mode, true) }
					helpers.assert_eq(table.maxn(answer), 1)
					assert(answer[1]:close())
					helpers.assert_eq(descriptors(), before)
				end
			end)
		end)
	end)
end

helpers.describe("diagnostic pin: refusals", function()
	helpers.it("refuses every later pin once a close was not acknowledged", function()
		for name, case in pairs({
			["libuv refuses"] = { luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end }) },
			["libuv raises"] = { luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); error("raised") end }) },
			["C refuses"] = { luv = {}, ffi = ffi_with({ close = function(fd) real_ffi.C.close(fd); return -1 end }) },
		}) do
			with_writer(case, function(Writer, dir)
				local answer = { Writer.open(dir .. "/report", "wx", true) }
				answer[1]:close()
				helpers.assert_eq(Writer.diagnostic_pin_close_pending(), false)
				helpers.assert_eq({ answer[7](), answer[7]() }, { false, false }, name)
				helpers.assert_eq(Writer.diagnostic_pin_close_pending(), true, name)
				local stream, failure, errno = Writer.open(dir .. "/next", "wx", true)
				helpers.assert_eq({ stream, errno }, { nil, 5 })
				helpers.assert_contains(failure, "unconfirmed")
				helpers.assert_nil(uv.fs_lstat(dir .. "/next"), "a refused pin creates nothing")
			end)
		end
	end)

	helpers.it("still gives an ordinary stage after an unacknowledged pin", function()
		local refuse = true
		with_writer({ luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); if refuse then return nil, "EIO" end return true end }) },
			function(Writer, dir)
				local answer = { Writer.open(dir .. "/report", "wx", true) }
				answer[1]:close()
				answer[7]()
				refuse = false
				for _, mode in ipairs({ "wx", "w" }) do
					local stream = Writer.open(dir .. "/next" .. mode, mode, mode == "w")
					helpers.assert_not_nil(stream)
					stream:close()
				end
			end)
	end)

	helpers.it("keeps the file it created when no stream opens, and owes nothing once closed", function()
		for name, case in pairs({
			refused = { function() return nil, "too many files", 24 end, 24, true },
			raising = { function() error("raised") end, 5, true },
			["refused, close too"] = { function() return nil, "too many files", 24 end, 5, false },
		}) do
			local luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); return case[3] or nil end })
			with_writer({ luv = luv, open = case[1] }, function(Writer, dir)
				local before = descriptors()
				local stream, _, errno = Writer.open(dir .. "/report", "wx", true)
				helpers.assert_eq({ stream, errno }, { nil, case[2] }, name)
				helpers.assert_not_nil(uv.fs_lstat(dir .. "/report"), "the caller decides what becomes of its report")
				helpers.assert_eq(descriptors(), before)
				helpers.assert_eq(Writer.diagnostic_pin_close_pending(), not case[3], name)
			end)
		end
	end)

	helpers.it("owes nothing when an ordinary stage's descriptor did not close", function()
		with_writer({ luv = luv_with({ fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end }) }, function(Writer, dir)
			for _, case in ipairs({ { "wx", nil }, { "w", true } }) do
				helpers.assert_nil((Writer.open(dir .. "/x", case[1], case[2])))
				helpers.assert_eq(Writer.diagnostic_pin_close_pending(), false)
			end
		end)
	end)

	helpers.it("refuses a stream it cannot make unbuffered, and closes it", function()
		for name, setvbuf in pairs({ refused = function() return nil end, raising = function() error("raised") end }) do
			local closes = 0
			local stream = { setvbuf = function(_, kind)
				helpers.assert_eq(kind, "no")
				return setvbuf()
			end, close = function() closes = closes + 1; return true end }
			with_writer({ open = function() return stream end }, function(Writer, dir)
				local before = descriptors()
				local opened, failure, errno = Writer.open(dir .. "/report", "wx", true)
				helpers.assert_eq({ opened, errno }, { nil, 5 }, name)
				helpers.assert_contains(failure, "unbuffered")
				helpers.assert_eq(closes, 1)
				helpers.assert_eq(descriptors(), before)
			end)
		end
	end)
end)
