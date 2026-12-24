--- tests/meta/harness/test_luv_owners.lua

--- ==============================================================================
--- MODULE: Product Modules Keep The Real luv Between Test Files
--- DESCRIPTION:
--- See tests/support/core/luv_owners.lua. Whatever files ran before this one in
--- the same process, the shared modules hold the real library, and the runner is
--- what guarantees it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owners = require("tests.support.core.luv_owners")

helpers.describe("luv owners (luv-owner-bound-to-double)", function()
	helpers.it("(luv-owner-bound-to-double) are loaded over the real luv before the first test file", function()
		local ok, luv = pcall(require, "luv")
		if not ok then return end -- The supported Lua 5.4 test mode has no luv.
		for _, name in ipairs(Owners.NAMES) do
			local module = package.loaded[name]
			helpers.assert_type(module, "table", name .. " is loaded by the runner")
			helpers.assert_true(rawequal(Owners.captured(module), luv), name .. " keeps the real luv")
		end
	end)

	helpers.it("(luv-owner-bound-to-double) are bound by the runner before it loads any file", function()
		local file = assert(io.open(helpers.driver_root() .. "/tests/run.lua", "rb"))
		local source = file:read("*a")
		file:close()
		local bound = assert(source:find('require("tests.support.core.luv_owners").bind()', 1, true))
		helpers.assert_true(bound < assert(source:find("RunnerContract.load_modules(", 1, true)))
	end)
end)
