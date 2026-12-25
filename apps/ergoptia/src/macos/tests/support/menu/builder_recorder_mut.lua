--- tests/support/menu/builder_recorder_mut.lua

--- ==============================================================================
--- MODULE: Menu Builder Recorder
--- DESCRIPTION:
--- One ordered transcript of what a menu builder part logs and calls, so a test
--- can state the whole sequence it expects instead of a single symptom of it.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

-- The logger variants a menu builder part may use.
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Creates a recorder and the logger that writes into it.
--- A line reads "<level> <module>: <message>", cut at the first line break: a
--- traceback names checkout paths and is no part of a contract.
--- @param module string The log name of the module under test: the modules it
---   loads share the logger, and their lines are not this transcript's.
--- @return table recorder { logger, note, take }
function M.new(module)
	local recorder = { lines = {} }

	--- Appends one line to the transcript.
	--- @param text string
	function recorder.note(text) recorder.lines[#recorder.lines + 1] = text end

	--- Returns the transcript so far and starts a new one.
	--- @return table lines
	function recorder.take()
		local lines = recorder.lines
		recorder.lines = {}
		return lines
	end

	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(source, message, ...)
			if source ~= module then return end
			local text = select("#", ...) > 0 and string.format(message, ...) or message
			recorder.note(level .. " " .. tostring(source) .. ": " .. tostring(text):match("^[^\n]*"))
		end
	end
	-- The real wrapper: a failing part is an error line and no result.
	logger.build = function(source, label, fn, ctx)
		local ok, result = pcall(fn, ctx)
		if ok then return result end
		logger.error(source, "Build error for \"%s\": %s", label, tostring(result))
		return nil
	end
	recorder.logger = logger
	return recorder
end

--- Runs a body with modules replaced or reloaded, then restores every entry.
--- @param fresh table Module names loaded again inside the body.
--- @param doubles table Module name -> double.
--- @param body function
--- @return ... Body results.
function M.with_modules(fresh, doubles, body)
	local names = {}
	for _, name in ipairs(fresh) do names[#names + 1] = name end
	for name in pairs(doubles) do names[#names + 1] = name end
	return helpers.with_fresh_modules(names, function()
		for name, double in pairs(doubles) do package.loaded[name] = double end
		return body()
	end)
end

--- Runs a body with a whole `hs` double, then restores the previous one.
--- A module captures the global when it loads, so it must be loaded in the body.
--- @param double table
--- @param body function
--- @return ... Body results.
function M.with_hs(double, body)
	local previous, previous_module = rawget(_G, "hs"), package.loaded["hs"]
	_G.hs, package.loaded["hs"] = double, double
	local outcome = table.pack(xpcall(body, debug.traceback))
	_G.hs, package.loaded["hs"] = previous, previous_module
	if not outcome[1] then error(outcome[2], 0) end
	return table.unpack(outcome, 2, outcome.n)
end

--- A userdata answering these methods, as an hs.image or an hs.styledtext is.
--- @param methods table Method name -> function(self).
--- @return userdata
function M.userdata(methods)
	local handle = assert(io.tmpfile())
	handle:close()
	return debug.setmetatable(handle, { __index = methods })
end

return M
