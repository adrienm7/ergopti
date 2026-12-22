--- _shared/tests/lua/core/page_window_contract.lua

--- ==============================================================================
--- MODULE: Page Window Contract
--- DESCRIPTION:
--- A session window is built closed from complete options, and one that misses an
--- option is refused at creation. The driver's own session window is built the
--- same way, so a host that forgets an option fails when it loads.
--- ==============================================================================

local M = {}

--- Registers the contract on one driver.
--- @param helpers table The driver's test helpers.
--- @param required table The options the driver's session window needs.
function M.register(helpers, required)
	local PageWindow = require("core.ui.engine.webview.page_window")
	local SessionWindow = require("core.ui.ui.session_window")

	--- Complete options, minus one.
	local function options_without(missing)
		local options = {}
		for _, field in ipairs(required) do
			if field ~= missing then options[field] = "value of " .. field end
		end
		return options
	end

	helpers.describe("page window", function()
		helpers.it("builds a closed window that keeps its options", function()
			local class = { __index = {} }
			local options = { app_id = "page" }
			local window = PageWindow.create(class, options, { "app_id" })
			helpers.assert_eq(window.options, options)
			helpers.assert_eq(window.active, nil)
			helpers.assert_eq(getmetatable(window), class)
		end)

		helpers.it("refuses missing options", function()
			local accepted, message = pcall(PageWindow.create, {}, nil, {})
			helpers.assert_eq(accepted, false)
			helpers.assert_true(message:find("needs its options", 1, true) ~= nil, message)
		end)

		for _, field in ipairs(required) do
			helpers.it("the driver's session window refuses to exist without its " .. field, function()
				helpers.assert_eq(type(SessionWindow.new(options_without(nil))), "table")
				local accepted, message = pcall(SessionWindow.new, options_without(field))
				helpers.assert_eq(accepted, false)
				helpers.assert_true(tostring(message):find("needs its " .. field, 1, true) ~= nil, tostring(message))
			end)
		end
	end)
end

return M
