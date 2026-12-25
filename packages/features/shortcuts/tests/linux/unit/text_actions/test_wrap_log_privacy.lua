--- tests/unit/shortcuts/text_actions/test_wrap_log_privacy.lua

--- ==============================================================================
--- MODULE: Wrap On Type Log Privacy Tests
--- DESCRIPTION:
--- The pair that wraps a selection names the key the user typed: neither a wrap
--- nor a symbol typed again on an unchanged selection may write it to the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local SHIM = "core.logger.engine.shim"
local CONTROLLER = "shortcuts.engine.wrap_on_type"

--- Types the symbol once over a selection and returns everything logged.
--- @param selected string PRIMARY when the symbol is typed.
--- @return string journal
--- @return boolean consumed
local function type_symbol_over(selected)
	local lines = {}
	local function keep(_, message, ...) lines[#lines + 1] = string.format(message, ...) end
	local shim, controller_module = package.loaded[SHIM], package.loaded[CONTROLLER]
	package.loaded[SHIM] = setmetatable({}, { __index = function() return keep end })
	package.loaded[CONTROLLER] = nil
	local primary = "old"
	local controller = require(CONTROLLER).new({
		is_active = function() return true end,
		get_pair = function() return { left = "§", right = "¶" } end,
		read_primary = function() return true, primary end,
		type_text = function() return true end,
	})
	controller.on_pointer_down()
	primary = selected
	local consumed = controller.on_key({ char = "§", code = 10, mods = { shift = true } })
	package.loaded[SHIM], package.loaded[CONTROLLER] = shim, controller_module
	return table.concat(lines, "\n"), consumed
end

helpers.describe("wrap on type (linux): the typed symbol stays out of the log", function()
	for name, case in pairs({ wrap = { "mot", true }, ["unchanged selection"] = { "old", false } }) do
		helpers.it("says what happened on a " .. name .. " without the pair", function()
			local journal, consumed = type_symbol_over(case[1])
			helpers.assert_eq(consumed, case[2])
			helpers.assert_true(journal:find("selection", 1, true) ~= nil, "the decision is logged")
			helpers.assert_nil(journal:find("§", 1, true), "the typed symbol must not reach the log")
			helpers.assert_nil(journal:find("¶", 1, true), "its closing half names it too")
		end)
	end
end)
