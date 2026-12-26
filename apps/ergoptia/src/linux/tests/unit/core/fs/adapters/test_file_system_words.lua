--- tests/unit/core/fs/adapters/test_file_system_words.lua

--- ==============================================================================
--- MODULE: File System Refusal Words Tests (Linux)
--- DESCRIPTION:
--- A refused file operation leaves one line in the log, and that line is all a
--- support request has: it names the operation, the step that failed and what
--- the system answered, or the error it raised.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.file_system"
local READER, WRITER = "core.fs.engine.regular_file_reader", "core.fs.engine.regular_file_writer"
local PATH = "/fixture/file"

--- Runs one operation over a scripted stream.
--- @param call function Receives the adapter.
--- @param stream table|nil The stream both owners open; nil refuses the open.
--- @return any answer
--- @return table lines The error lines, formatted.
local function refused(call, stream)
	local restore = helpers.keep_loaded({ "core.logger.engine.shim", READER, WRITER })
	local lines, logger = {}, helpers.make_logger_stub()
	logger.error = function(_, format, ...) lines[#lines + 1] = format:format(...) end
	package.loaded["core.logger.engine.shim"] = logger
	local function open() if stream then return stream end return nil, "open refused" end
	package.loaded[READER], package.loaded[WRITER] = { open = open }, { open = open }
	local ok, answer = pcall(function() return call(helpers.fresh_module(MODULE)) end)
	restore()
	if not ok then error(answer, 0) end
	return answer, lines
end

--- A stream whose steps answer what a case scripts.
--- @param steps table read, write, close: a list to answer, or a text to raise.
--- @return table
local function stream(steps)
	local double = {}
	for _, name in ipairs({ "read", "write", "close" }) do
		double[name] = function()
			local step = steps[name] or { name == "read" and "bytes" or true }
			if type(step) == "string" then error(step, 0) end
			return unpack(step, 1, 2)
		end
	end
	return double
end

local OPERATIONS = {
	read = function(files) return files.read(PATH) end,
	write = function(files) return files.write(PATH, "text") end,
	append = function(files) return files.append(PATH, "text") end,
}

helpers.describe("file system: what a refusal says", function()
	helpers.it("names the operation, the step and the system's own answer or error", function()
		for name, operation in pairs(OPERATIONS) do
			local moved = name == "read" and "read" or "write"
			for _, case in ipairs({
				{ { [moved] = { nil, "EIO" } }, moved .. " failed", "EIO" }, { { [moved] = "raised" }, moved .. " failed", "raised" },
				{ { close = { nil, "ENOSPC" } }, "close failed", "ENOSPC" }, { { close = "raised" }, "close failed", "raised" },
			}) do
				local answer, lines = refused(operation, stream(case[1]))
				helpers.assert_true(not answer, name)
				helpers.assert_eq(#lines, 1, name .. ": " .. case[2])
				helpers.assert_true(lines[1]:match("^" .. name .. "%(%): .*" .. case[2] .. " for '" .. PATH .. "' — " .. case[3] .. "$") ~= nil, lines[1])
			end
		end
	end)

	helpers.it("says that a file to write could not be opened, and why", function()
		for _, name in ipairs({ "write", "append" }) do
			local answer, lines = refused(OPERATIONS[name], nil)
			helpers.assert_eq({ answer, #lines }, { false, 1 }, name)
			helpers.assert_true(lines[1]:match("^" .. name .. "%(%): cannot open .*open refused$") ~= nil, lines[1])
		end
	end)

	helpers.it("refuses a path the system would cut short, in one line", function()
		for _, name in ipairs({ "read", "write", "append", "delete" }) do
			local answer, lines = refused(function(files) return files[name]("/a\0b", "text") end, stream({}))
			helpers.assert_true(not answer, name)
			helpers.assert_eq(lines, { name .. "(): path must be a non-empty string without NUL." }, name)
		end
	end)

	helpers.it("says why a file could not be deleted", function()
		local remove = os.remove
		for label, double in pairs({ EPERM = function() return nil, "EPERM", 1 end, raised = function() error("raised", 0) end }) do
			os.remove = double
			local ok, answer, lines = pcall(refused, function(files) return files.delete(PATH) end)
			os.remove = remove
			helpers.assert_eq({ ok, answer, #lines }, { true, false, 1 }, label)
			helpers.assert_true(lines[1]:match(label .. "$") ~= nil, lines[1])
		end
	end)
end)

return helpers
