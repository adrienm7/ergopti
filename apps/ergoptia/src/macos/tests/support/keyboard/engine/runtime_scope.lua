--- tests/support/keyboard/engine/runtime_scope.lua

--- ==============================================================================
--- MODULE: Owned Runtime Test Scope
--- DESCRIPTION:
--- Loads the owned runtime modules fresh over a logger that keeps every line, and
--- restores the module cache afterwards. A test reads what was logged by variant
--- and by fact (a state, a reason, a label), never by the whole sentence.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOGGER = "core.logger.engine.logger"
local MODULES = {
	LOGGER,
	"keyboard.adapters.karabiner.ke_paths",
	"keyboard.adapters.runtime.activation",
	"keyboard.adapters.runtime.approval_watch",
	"keyboard.adapters.runtime.owner",
	"keyboard.adapters.runtime.owner_ports",
	"keyboard.adapters.runtime.vhid",
}
local VARIANTS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Builds the recording logger.
--- @return table logger
--- @return table logs { lines, count(variant), one(variant, channel, facts...) }
local function recorder()
	local logger, logs = helpers.make_logger_stub(), { lines = {} }
	for _, variant in ipairs(VARIANTS) do
		logger[variant] = function(channel, message, ...)
			logs.lines[#logs.lines + 1] = { variant = variant, channel = channel, text = string.format(message, ...) }
		end
	end

	--- Counts the lines of one variant.
	--- @param variant string Logger function name.
	--- @return integer count
	function logs.count(variant)
		local total = 0
		for _, line in ipairs(logs.lines) do
			if line.variant == variant then total = total + 1 end
		end
		return total
	end

	--- Asserts that exactly one line of a variant carries every fact, on its channel.
	--- @param variant string Logger function name.
	--- @param channel string Expected log channel.
	--- @param ... string Facts the line must contain.
	function logs.one(variant, channel, ...)
		local facts, found = { ... }, 0
		for _, line in ipairs(logs.lines) do
			local matches = line.variant == variant and line.channel == channel
			for _, fact in ipairs(facts) do matches = matches and line.text:find(fact, 1, true) ~= nil end
			if matches then found = found + 1 end
		end
		helpers.assert_eq(found, 1, variant .. " lines with « " .. table.concat(facts, " », « ") .. " »")
	end

	--- Forgets the lines written so far.
	function logs.clear() logs.lines = {} end
	return logger, logs
end

--- Declares one test that runs over fresh runtime modules and a recording logger.
--- @param name string Test name.
--- @param body function fn(logs).
function M.it(name, body)
	helpers.it(name, function()
		helpers.with_fresh_modules(MODULES, function()
			local logger, logs = recorder()
			package.loaded[LOGGER] = logger
			body(logs)
		end)
	end)
end

--- Asserts that a call raises an error naming what is wrong.
--- @param message string Text the error must contain.
--- @param fn function Call that must raise.
function M.raises(message, fn)
	helpers.assert_contains(tostring(helpers.assert_throws(fn, "expected « " .. message .. " »")), message)
end

return M
