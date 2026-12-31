--- common/tests/lua/metrics/private_window_contract.lua

--- ==============================================================================
--- MODULE: Private Windows Contract (macOS and Linux)
--- DESCRIPTION:
--- Replays private_window_vectors.json, the titles of private and ordinary windows by
--- language and browser, through the matcher of both drivers. Windows replays the same.
--- ==============================================================================

local M = {}

--- @param helpers table The suite's helpers.
--- @param path string The shared cases.
function M.run(helpers, path)
	local handle = assert(io.open(path, "rb"))
	local cases = require("core.text.engine.json").decode(handle:read("*a")).cases
	handle:close()

	helpers.describe("private windows: the titles of the shared cases", function()
		helpers.it("tells a private window from an ordinary one, by language and browser", function()
			local Private = require("metrics.engine.view.private_window")
			local wrong = {}
			for _, case in ipairs(cases) do
				if Private.matches(case.title) ~= case.private then
					wrong[#wrong + 1] = case.language .. " " .. case.browser .. ": " .. case.title
				end
			end
			helpers.assert_eq(wrong, {})
		end)

		helpers.it("has a title for every word of the list", function()
			local Private = require("metrics.engine.view.private_window")
			local without = {}
			for _, word in ipairs(Private.KEYWORDS) do
				local seen = false
				for _, case in ipairs(cases) do seen = seen or case.private and case.title:find(word, 1, true) ~= nil end
				if not seen then without[#without + 1] = word end
			end
			helpers.assert_eq(without, {})
		end)
	end)
end

return M
