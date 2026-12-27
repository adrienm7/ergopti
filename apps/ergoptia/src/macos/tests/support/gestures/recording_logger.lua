--- tests/support/gestures/recording_logger.lua

--- ==============================================================================
--- MODULE: Recording Logger
--- DESCRIPTION:
--- A logger double that keeps every line it receives with its level and its
--- module, so a test can assert that a failure was reported and what it names.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "evidence", "warn", "error" }

--- Builds one recording logger.
--- @return table logger To place in package.loaded.
--- @return table log { lines, at, assert_one, assert_silent, clear }
function M.new()
	local logger = helpers.make_logger_stub()
	local log = { lines = {} }
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, format, ...)
			log.lines[#log.lines + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end

	--- The texts one module wrote at one level, in order.
	function log.at(level, tag)
		local texts = {}
		for _, line in ipairs(log.lines) do
			if line.level == level and line.tag == tag then texts[#texts + 1] = line.text end
		end
		return texts
	end

	--- Asserts that a module wrote exactly one line at a level, naming every given word.
	function log.assert_one(level, tag, ...)
		local texts = log.at(level, tag)
		helpers.assert_eq(#texts, 1, "one " .. level .. " line of " .. tag .. " is expected")
		for _, word in ipairs({ ... }) do
			helpers.assert_true(texts[1]:find(word, 1, true) ~= nil,
				string.format("'%s' must name '%s'", texts[1], word))
		end
	end

	--- Asserts that a module wrote nothing.
	function log.assert_silent(tag)
		local texts = {}
		for _, line in ipairs(log.lines) do
			if line.tag == tag then texts[#texts + 1] = line.text end
		end
		helpers.assert_eq(texts, {}, tag .. " has nothing to report")
	end

	--- Forgets the lines received so far.
	function log.clear() log.lines = {} end

	return logger, log
end

return M
