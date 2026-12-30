--- tests/unit/ai/engine/api/test_common_unnamed_file.lua

--- ==============================================================================
--- MODULE: llm.api_common Without a Resolved Path
--- DESCRIPTION:
--- When the shared tree resolves no path for the inference constants, the module
--- serves its mirror without asking the system to open a file that has no name.
--- ==============================================================================

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")

--- Loads the module over one resolver answer.
--- @param answer string|nil What the shared-tree resolver returns.
--- @return table opened Paths handed to io.open while loading, as text.
--- @return table common The loaded module.
local function load_with_path(answer)
	local opened, common = {}, nil
	helpers.with_fresh_modules({
		"ai.engine.api.common", "core.fs.engine.paths", "core.logger.engine.logger",
	}, function()
		-- The real logger opens its own files.
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.fs.engine.paths"] = { shared = function() return answer end }
		local real_open = io.open
		io.open = function(path, ...)
			opened[#opened + 1] = tostring(path)
			return real_open(path, ...)
		end
		local ok, result = pcall(require, "ai.engine.api.common")
		io.open = real_open
		if not ok then error(result, 0) end
		common = result
	end)
	return opened, common
end

helpers.describe("api_common: no path for its files", function()
	for _, answer in ipairs({ "", false }) do
		helpers.it("opens nothing for a resolver answering " .. (answer and "an empty path" or "nothing"), function()
			local opened, common = load_with_path(answer or nil)
			helpers.assert_eq(opened, {})
			helpers.assert_eq(select(1, common.get_retry_policy()), 2)
			helpers.assert_eq(common.OLLAMA_KEEP_ALIVE, "30m")
		end)
	end
end)

return true
