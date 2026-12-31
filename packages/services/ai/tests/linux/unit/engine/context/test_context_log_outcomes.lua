--- tests/unit/ai/engine/context/test_context_log_outcomes.lua

--- ==============================================================================
--- MODULE: AI Typing Context, What It Says It Forgot
--- DESCRIPTION:
--- Each time the typing context is thrown away the log says why, under the
--- module's own tag, and nothing is said when there was nothing to forget.
--- ==============================================================================

local helpers = require("tests.helpers")

local CONTEXT, LOGGER = "ai.engine.api.context", "core.logger.engine.shim"
local SETTINGS = "ai.engine.settings.settings"

--- Runs body(context, lines, state) with a context over fake settings.
local function with_context(body)
	local saved = {}
	for _, name in ipairs({ CONTEXT, LOGGER, SETTINGS }) do saved[name] = package.loaded[name] end
	local lines, state = {}, { active = true, limit = 100, reset = true }
	local function record(level)
		return function(tag, message) lines[#lines + 1] = level .. " " .. tag .. " " .. message end
	end
	package.loaded[LOGGER] = { debug = record("debug"), error = record("error"), warn = record("warn"), info = record("info") }
	local Keys = require("settings._generated.keys")
	package.loaded[SETTINGS] = { get = function(name)
		if name == Keys.LEAF.CONTEXT_LENGTH then return state.limit end
		return state.reset
	end }
	local ok, err = pcall(function()
		local module = helpers.load_module(CONTEXT)
		body(module.new({ is_active = function() return state.active end }), lines, state)
	end)
	for _, name in ipairs({ CONTEXT, LOGGER, SETTINGS }) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

local TAG = " ai.engine.api.context "

helpers.describe("AI typing context log", function()
	helpers.it("says nothing while it is off and holds nothing", function()
		with_context(function(context, lines, state)
			state.active = false
			helpers.assert_eq(context:text(), "")
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("says once what turning the AI off forgot", function()
		with_context(function(context, lines, state)
			context:typed("a")
			state.active = false
			context:text()
			context:text()
			helpers.assert_eq(lines, { "debug" .. TAG .. "AI off — typing context forgotten." })
		end)
	end)

	helpers.it("says an unusable limit cost the context", function()
		with_context(function(context, lines, state)
			state.limit = "many"
			context:text()
			helpers.assert_eq(lines, { "error" .. TAG .. "AI context limit unavailable — typing context forgotten." })
		end)
	end)

	helpers.it("says a private expansion emptied it", function()
		with_context(function(context, lines)
			context:typed("a")
			context:replaced(1, "secret", true)
			helpers.assert_eq(context:text(), "")
			helpers.assert_eq(lines, { "debug" .. TAG .. "Private expansion — typing context forgotten." })
		end)
	end)

	helpers.it("says a navigation emptied it, only when it did", function()
		with_context(function(context, lines, state)
			state.reset = false
			context:typed("a")
			context:navigated()
			helpers.assert_eq(lines, {})
			state.reset = true
			context:navigated()
			helpers.assert_eq(lines, { "debug" .. TAG .. "AI typing context cleared on navigation." })
		end)
	end)
end)
