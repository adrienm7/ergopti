--- tests/support/keyboard/recorded_module.lua

--- ==============================================================================
--- MODULE: Recorded Module Fixture (macOS keyboard engine)
--- DESCRIPTION:
--- Loads one small module of the keyboard engine against declared doubles and a
--- logger that keeps its lines, so a test can read what a refusal left behind.
--- Every module it replaces is restored afterwards, also when a test fails.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"
local LEVELS = { "trace", "debug", "done", "info", "start", "success", "warn", "error" }





-- =============================
-- =============================
-- ======= 1/ The logger =======
-- =============================
-- =============================

--- A logger with the real one's surface that keeps every formatted line.
--- @return table logger
--- @return table log { lines, count(level), text(level), clear() }
function M.logger()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(channel, format, ...)
			lines[#lines + 1] = { level = level, channel = channel, text = string.format(format, ...) }
		end
	end
	local log = { lines = lines }
	--- Every line of one level, one per row.
	function log.text(level)
		local out = {}
		for _, line in ipairs(lines) do
			if line.level == level then out[#out + 1] = line.text end
		end
		return table.concat(out, "\n")
	end
	function log.count(level)
		local count = 0
		for _, line in ipairs(lines) do
			if line.level == level then count = count + 1 end
		end
		return count
	end
	function log.clear()
		for index = #lines, 1, -1 do lines[index] = nil end
	end
	return logger, log
end





-- =============================
-- =============================
-- ======= 2/ The module =======
-- =============================
-- =============================

--- Runs a scenario against a freshly loaded module.
--- @param name string Dotted name of the module under test.
--- @param doubles table Dotted name -> the table standing for that module.
--- @param scenario function(module, log)
function M.with(name, doubles, scenario)
	local names = { name, LOGGER }
	for double in pairs(doubles) do names[#names + 1] = double end
	helpers.with_stub_scope(names, function()
		local logger, log = M.logger()
		package.loaded[LOGGER] = logger
		for double, value in pairs(doubles) do package.loaded[double] = value end
		scenario(require(name), log)
	end)
end





-- ========================
-- ========================
-- ======= 3/ Files =======
-- ========================
-- ========================

--- Reads a whole file; raises when it cannot.
function M.read_file(path)
	local handle = assert(io.open(path, "rb"))
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Writes a whole file; raises when it cannot.
function M.write_file(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

--- Runs a callback with a fresh folder holding at most the listed files.
--- @param files table Names the callback may create there.
--- @param callback function(dir)
function M.with_folder(files, callback)
	local dir = os.tmpname()
	os.remove(dir)
	local made = os.execute('mkdir "' .. dir .. '"')
	helpers.assert_true(made == true or made == 0, "the test folder must exist")
	local ok, err = xpcall(callback, debug.traceback, dir)
	for _, file in ipairs(files) do os.remove(dir .. "/" .. file) end
	os.execute('rmdir "' .. dir .. '"')
	if not ok then error(err, 0) end
end

--- Runs a callback while one shipped file answers what a case scripts.
--- @param suffix string End of the path whose opening is replaced.
--- @param handle table|nil { read(self), close(self) }; nil refuses the opening.
--- @param callback function(opens) opens.count is the number of openings.
function M.with_shipped_file(suffix, handle, callback)
	local open, opens = io.open, { count = 0 }
	io.open = function(path, ...)
		if type(path) ~= "string" or path:sub(-#suffix) ~= suffix then return open(path, ...) end
		opens.count = opens.count + 1
		if handle == nil then return nil, "no such file" end
		return handle
	end
	local ok, err = xpcall(callback, debug.traceback, opens)
	io.open = open
	if not ok then error(err, 0) end
end

--- A handle that reads the given text and closes well.
--- @param text any What the read answers.
--- @param faults table|nil { read = function, close = function } replacing one step.
--- @return table handle
function M.handle(text, faults)
	faults = faults or {}
	return {
		read = faults.read or function() return text end,
		close = faults.close or function() return true end,
	}
end

--- The ways reading a shipped file can fail once it is open, by name.
--- @param text string A text that would be valid.
--- @return table handles
function M.broken_handles(text)
	local raising = function() error("device lost", 0) end
	return {
		["a read that raises"] = M.handle(text, { read = raising }),
		["a read that answers nothing"] = M.handle(nil),
		["a close that raises"] = M.handle(text, { close = raising }),
		["a close that is not acknowledged"] = M.handle(text, { close = function() return nil, "device lost" end }),
	}
end

return M
