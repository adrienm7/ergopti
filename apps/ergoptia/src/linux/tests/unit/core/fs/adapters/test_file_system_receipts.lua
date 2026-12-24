--- tests/unit/core/fs/adapters/test_file_system_receipts.lua

--- ==============================================================================
--- MODULE: File System Read and Write Receipts Tests (Linux)
--- DESCRIPTION:
--- Drives the read and write methods of core/fs/adapters/file_system.lua with
--- native streams that fail at each step. Bytes are returned, and a write is
--- reported done, only after every native step confirmed it; each stream and
--- each pinned descriptor is released once whatever failed before.
---
--- FEATURES & RATIONALE:
--- 1. Streams and pins are replaced at the reader and writer modules the
---    adapter opens files with. The replacements answer with the arity of the
---    real ones.
--- 2. Whether a refusal is an error for the log is behaviour here: a file that
---    is simply absent must not fill the error log.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")

local MODULE = "core.fs.adapters.file_system"
local READER, WRITER = "core.fs.engine.regular_file_reader", "core.fs.engine.regular_file_writer"

--- Loads a private adapter whose log levels are recorded.
--- @return table files
--- @return table records Levels, in order.
local function load_files()
	local restore = helpers.keep_loaded({ "core.logger.engine.shim" })
	local records, logger = {}, helpers.make_logger_stub()
	for _, level in ipairs({ "error", "debug" }) do
		logger[level] = function(owner) records[#records + 1] = level; helpers.assert_eq(owner, MODULE) end
	end
	package.loaded["core.logger.engine.shim"] = logger
	local ok, files = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(files, 0) end
	return files, records
end

--- Replaces one module's open for a callback.
--- @param name string Reader or writer module.
--- @param open function
--- @param callback function
--- @return any ... What the callback returned.
local function with_open(name, open, callback)
	local module = require(name)
	local original = module.open
	module.open = open
	local results = { pcall(callback) }
	module.open = original
	if not results[1] then error(results[2], 0) end
	return unpack(results, 2, 4)
end

--- One native answer: a list of values, or the text "raise".
local function answer(script)
	if script == "raise" then error("native raise", 0) end
	return unpack(script, 1, 3)
end

--- A stream answering from a script and recording its calls.
--- @param script table read, write and close answers.
--- @return table stream
--- @return table calls
local function stream_of(script)
	local calls = {}
	local stream = {}
	for _, method in ipairs({ "read", "write", "close" }) do
		stream[method] = function(self, argument)
			assert(self == stream, "a stream method is called on its stream")
			calls[#calls + 1] = argument == nil and method or method .. " " .. tostring(argument)
			return answer(script[method])
		end
	end
	return stream, calls
end

--- Runs a callback with a private file path, removed afterwards.
--- @param callback function
local function with_file(callback)
	local root = assert(luv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-files-XXXXXX"))
	local ok, err = pcall(callback, root .. "/file", root)
	os.remove(root .. "/file")
	luv.fs_rmdir(root)
	if not ok then error(err, 0) end
end

helpers.describe("file system: reads", function()
	helpers.it("returns bytes only after a confirmed read and close, and logs an absence apart", function()
		local cases = {
			{ "healthy", { read = { "bytes" }, close = { true } }, "bytes", {} },
			{ "empty", { read = { "" }, close = { true } }, "", {} },
			{ "read refused", { read = { nil, "EIO" }, close = { true } }, false, { "error" } },
			{ "read raises", { read = "raise", close = { true } }, false, { "error" } },
			{ "close refused", { read = { "bytes" }, close = { nil, "EIO" } }, false, { "error" } },
			{ "close raises", { read = { "bytes" }, close = "raise" }, false, { "error" } },
			{ "close unconfirmed", { read = { "bytes" }, close = { 0 } }, false, { "error" } },
		}
		for _, case in ipairs(cases) do
			local files, records = load_files()
			local stream, calls = stream_of(case[2])
			local content = with_open(READER, function(path) helpers.assert_eq(path, "/a"); return stream end,
				function() return files.read("/a") end)
			helpers.assert_eq(content or false, case[3], case[1])
			helpers.assert_eq(calls, { "read *a", "close" }, case[1])
			helpers.assert_eq(records, case[4], case[1])
		end
		for _, refusal in ipairs({ { { nil, "absent", 2 }, "debug" }, { "raise", "error" } }) do
			local files, records = load_files()
			helpers.assert_nil(with_open(READER, function() return answer(refusal[1]) end, function() return files.read("/a") end))
			helpers.assert_eq(records, { refusal[2] })
		end
	end)

	helpers.it("bounds a read, whatever the length asked for", function()
		with_file(function(path, root)
			local files = load_files()
			assert(files.write(path, "abc"))
			helpers.assert_eq({ files.read_bounded(path, 2) }, { nil, "too_large" })
			helpers.assert_eq({ files.read_bounded(path, 3) }, { "abc", "ok" })
			helpers.assert_eq({ files.read_bounded(path, 0) }, { nil, "too_large" })
			helpers.assert_eq({ files.read_bounded(root .. "/absent", 3) }, { nil, "absent" })
			assert(files.write(path, ""))
			helpers.assert_eq({ files.read_bounded(path, 0) }, { "", "ok" })
			helpers.assert_eq({ files.read_bounded(root, 3) }, { nil, "error", "source is not a regular file" })
			for _, bound in ipairs({ -1, 1.5, "3", false }) do
				helpers.assert_eq({ files.read_bounded(path, bound) },
					{ nil, "error", "max_bytes must be a non-negative integer" })
			end
			for _, invalid in ipairs({ "", "/a\0b", 7 }) do
				helpers.assert_eq({ files.read_bounded(invalid, 3) },
					{ nil, "error", "path must be a non-empty string without NUL" })
			end
		end)
	end)

	helpers.it("closes a bounded read once and says which native step failed", function()
		local cases = {
			{ { read = { "abcd" }, close = { true } }, { nil, "too_large" } },
			{ { read = { nil }, close = { true } }, { "", "ok" } },
			{ { read = { nil, "EIO", 5 }, close = { true } }, { nil, "error", "EIO" } },
			{ { read = "raise", close = { true } }, { nil, "error", "native raise" } },
			{ { read = { 7, "odd read" }, close = { true } }, { nil, "error", "odd read" } },
			{ { read = { "abc" }, close = { nil, "EIO" } }, { nil, "error", "EIO" } },
			{ { read = { "abc" }, close = { 0, "unconfirmed" } }, { nil, "error", "unconfirmed" } },
			{ { read = { "abc" }, close = "raise" }, { nil, "error", "native raise" } },
		}
		with_file(function(path)
			local files = load_files()
			assert(files.write(path, "x"))
			for index, case in ipairs(cases) do
				local stream, calls = stream_of(case[1])
				local content, status, detail = with_open(READER, function() return stream end,
					function() return files.read_bounded(path, 3) end)
				helpers.assert_eq({ content, status, detail }, case[2], "case " .. index)
				-- One byte past the bound is enough to know the file is longer.
				helpers.assert_eq(calls, { "read 4", "close" }, "case " .. index)
			end
		end)
	end)
end)

helpers.describe("file system: writes", function()
	helpers.it("replaces or appends in the mode asked, after a confirmed write and close", function()
		local cases = {
			{ "boolean receipt", { write = { true }, close = { true } }, true },
			{ "handle receipt", { write = { {} }, close = { true } }, true },
			{ "write refused", { write = { nil, "ENOSPC" }, close = { true } }, false },
			{ "write raises", { write = "raise", close = { true } }, false },
			{ "close refused", { write = { true }, close = { nil, "ENOSPC" } }, false },
			{ "close raises", { write = { true }, close = "raise" }, false },
		}
		for method, mode in pairs({ write = "w", append = "a" }) do
			for _, case in ipairs(cases) do
				local files, records = load_files()
				local stream, calls = stream_of(case[2])
				local opened
				local result = with_open(WRITER, function(path, asked) opened = { path, asked }; return stream end,
					function() return files[method]("/a", "new") end)
				local label = method .. ": " .. case[1]
				helpers.assert_eq(result, case[3], label)
				helpers.assert_eq(opened, { "/a", mode }, label)
				helpers.assert_eq(calls, { "write new", "close" }, label)
				helpers.assert_eq(records, case[3] and {} or { "error" }, label)
			end
			for _, refusal in ipairs({ { nil, "EACCES", "EACCES" }, "raise" }) do
				local files, records = load_files()
				helpers.assert_eq(with_open(WRITER, function() return answer(refusal) end,
					function() return files[method]("/a", "new") end), false)
				helpers.assert_eq(records, { "error" })
			end
			local files, records = load_files()
			for _, arguments in ipairs({ { "", "new" }, { 7, "new" }, { "/a\0b", "new" }, { "/a" }, { "/a", 7 } }) do
				local touched = false
				helpers.assert_eq(with_open(WRITER, function() touched = true; return nil, "opened" end,
					function() return files[method](arguments[1], arguments[2]) end), false)
				helpers.assert_eq(touched, false, "an invalid request opens nothing")
			end
			helpers.assert_eq(records, { "error", "error", "error", "error", "error" })
		end
	end)
end)

helpers.describe("file system: new files", function()
	helpers.it("creates a file once and says why it refused to replace one", function()
		with_file(function(path)
			local files = load_files()
			helpers.assert_eq({ files.write_new(path, "first") }, { true })
			helpers.assert_eq({ files.write_new(path, "second") }, { false, "EEXIST" })
			helpers.assert_eq(files.read(path), "first")
		end)
		local files = load_files()
		for _, arguments in ipairs({ { "", "x" }, { "/a\0b", "x" }, { "/a" }, { "/a", 7 } }) do
			helpers.assert_eq(with_open(WRITER, function() error("an invalid request opens nothing") end,
				function() return { files.write_new(arguments[1], arguments[2]) } end), { false, "invalid" })
		end
		helpers.assert_eq(with_open(WRITER, function() return nil, "no code", nil end,
			function() return { files.write_new("/a", "x") } end), { false, "no code" })
	end)

	helpers.it("confirms a new file only while it is still the one it created", function()
		local CLOSE, WRITE, CHANGED = "descriptor close unconfirmed", "write refused", "file changed"
		local all = { "write new", "close", "owned", "image new", "owned", "release" }
		local unwritten = { "write new", "close", "release" }
		local cases = {
			{ "healthy", {}, { true }, all },
			{ "write refused", { write = { nil, "ENOSPC" } }, { false, WRITE }, unwritten },
			{ "write raises", { write = "raise" }, { false, WRITE }, unwritten },
			{ "close refused", { close = { nil, "EIO" } }, { false, WRITE }, unwritten },
			{ "close unconfirmed", { close = { 0 } }, { false, WRITE }, unwritten },
			{ "close raises", { close = "raise" }, { false, WRITE }, unwritten },
			{ "write refused, pin kept", { write = { nil }, release = { false } }, { false, CLOSE }, unwritten },
			{ "write refused, pin raises", { write = { nil }, release = "raise" }, { false, CLOSE }, unwritten },
			{ "replaced before the check", { owned = { { false }, { true } } }, { false, CHANGED }, all },
			{ "identity unreadable", { owned = { "raise", { true } } }, { false, CHANGED }, all },
			{ "other bytes", { image = { false } }, { false, CHANGED }, all },
			{ "bytes unreadable", { image = "raise" }, { false, CHANGED }, all },
			{ "replaced during the check", { owned = { { true }, { false } } }, { false, CHANGED }, all },
			{ "identity lost during the check", { owned = { { true }, "raise" } }, { false, CHANGED }, all },
			{ "pin kept", { release = { false } }, { false, CLOSE }, all },
			{ "pin raises", { release = "raise" }, { false, CLOSE }, all },
		}
		for _, case in ipairs(cases) do
			local script = case[2]
			local stream, calls = stream_of({ write = script.write or { true }, close = script.close or { true } })
			local checks, opened = 0, nil
			local function open(path, mode, keep)
				opened = { path, mode, keep }
				return stream, nil, nil, function() error("a failed creation must keep the file") end,
					function(expected) calls[#calls + 1] = "image " .. expected; return answer(script.image or { true }) end,
					function()
						checks = checks + 1
						calls[#calls + 1] = "owned"
						return answer(script.owned and script.owned[checks] or { true })
					end,
					function() calls[#calls + 1] = "release"; return answer(script.release or { true }) end
			end
			local files = load_files()
			local result = with_open(WRITER, open, function() return { files.write_new("/a", "new") } end)
			helpers.assert_eq(result, case[3], case[1])
			helpers.assert_eq(calls, case[4], case[1])
			helpers.assert_eq(opened, { "/a", "wx", true }, case[1])
		end
	end)

	helpers.it("closes a new file whose descriptor it cannot keep", function()
		for _, close in ipairs({ { true }, "raise" }) do
			local stream, calls = stream_of({ write = { true }, close = close })
			local files = load_files()
			helpers.assert_eq(with_open(WRITER, function() return stream end,
				function() return { files.write_new("/a", "new") } end), { false, "descriptor ownership unavailable" })
			helpers.assert_eq(calls, { "close" })
		end
	end)
end)

helpers.describe("file system: deletions", function()
	helpers.it("deletes a file, and reports a refusal only when the file is still there", function()
		with_file(function(path, root)
			local files, records = load_files()
			assert(files.write(path, "x"))
			helpers.assert_eq(files.delete(path), true)
			helpers.assert_eq(files.exists(path), false)
			helpers.assert_eq(files.delete(path), true, "an absent file is a deleted one")
			helpers.assert_eq(records, {})
			assert(files.write(path, "x"))
			helpers.assert_eq(files.delete(root), false, "a folder that holds a file")
			for _, invalid in ipairs({ "", "/a\0b", 7 }) do helpers.assert_eq(files.delete(invalid), false) end
			helpers.assert_eq(records, { "error", "error", "error", "error" })
		end)
	end)
end)
