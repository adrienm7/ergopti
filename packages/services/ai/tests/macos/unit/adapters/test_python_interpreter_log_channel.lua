--- tests/unit/ai/adapters/test_python_interpreter_log_channel.lua

--- ==============================================================================
--- MODULE: Python Resolver — Log Channel
--- DESCRIPTION:
--- A Mac without a usable Python is diagnosed from its log file, so the refusal
--- is filed under the resolver's own name, where a reader looks for it.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"
local RESOLVER = "ai.adapters.python_interpreter"

helpers.describe("native Python resolution log", function()
	helpers.it("files the missing interpreter under the resolver's name", function()
		helpers.with_stub_scope({ RESOLVER, LOGGER }, function()
			local channels = {}
			local silent = function() end
			package.loaded[LOGGER] = setmetatable({
				error = function(channel) channels[#channels + 1] = channel end,
			}, { __index = function() return silent end })
			local resolver = helpers.load_with_stubs(RESOLVER)
			resolver.candidates = function() return {} end
			local path = resolver.resolve()
			helpers.assert_eq({ path, channels[1], #channels }, { nil, RESOLVER, 1 })
		end)
	end)
end)

return true
