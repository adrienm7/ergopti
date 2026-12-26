--- tests/unit/menu/engine/test_programmable_delay_text.lua

--- ==============================================================================
--- MODULE: Programmable Hotstring Delay Text
--- DESCRIPTION:
--- The activation delay the row and its prompt show in milliseconds: no « .0 »
--- on a whole number, whichever Lua the driver runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("menu.engine.programmable_hotstrings")

--- Builds the feature row for a delay and opens its prompt.
--- @param seconds number Stored delay.
--- @return string label The delay row's label.
--- @return string initial The text the prompt starts with.
local function texts(seconds)
	local build, initial
	Menu.build({
		problem = function() return nil end,
		master = function() return true end,
		get = function() return true, seconds end,
		i18n = function(key)
			if key == "common.label_value" then return "{1} = {2}" end
			return key
		end,
		prompt = function(value) initial = tostring(value); return true end,
		refusal = function() end, set = function() return true end, changed = function() end,
		open = function() return true end, reload = function() return true end, create = function() return true end,
		manifest = { build = function(_, _, _, _, options) build = options; return {} end },
	})
	local row = build.feature_rows["hotstrings.dynamic.user_code"]().items[2]
	row.action()
	return row.label, initial
end

helpers.describe("programmable hotstring delay in milliseconds", function()
	helpers.it("writes a fractional second without a decimal point", function()
		for _, case in ipairs({ { 0.5, "500" }, { 2, "2000" }, { 0.29, "290" }, { 1.005, "1005" } }) do
			local label, initial = texts(case[1])
			helpers.assert_eq(label, "hs_config.label_delay = " .. case[2])
			helpers.assert_eq(initial, case[2])
		end
	end)
end)
