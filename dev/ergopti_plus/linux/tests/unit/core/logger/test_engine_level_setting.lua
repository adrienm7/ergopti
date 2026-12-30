--- tests/unit/core/logger/test_engine_level_setting.lua

--- ==============================================================================
--- MODULE: Log Level Setting (Linux)
--- DESCRIPTION:
--- Pins the resolution of the stored script.log_level value: the name to variant
--- mapping, the refusals, the default and the « Detailed log » switch.
--- ==============================================================================

local helpers = require("tests.helpers")

local Setting = dofile(helpers.driver_root() .. "/../_shared/core/logger/engine/level_setting.lua")

local NAMES = { "DEBUG", "TRACE", "DONE", "INFO", "START", "SUCCESS", "WARNING", "ERROR" }

-- A core double with the real `level_of(variant) -> number|nil` shape, one
-- distinct number per variant so a swapped mapping shows.
local NUMBERS = { debug = 11, trace = 12, done = 13, info = 21, start = 22, success = 23, warn = 31,
	error = 41 }
local CORE = { level_of = function(variant) return NUMBERS[variant] end }

local function entry(default, values)
	return { default = default or "INFO", enum_values = values or NAMES }
end

--- Asserts that fn raises with `text`, blamed on this file.
local function raises_at_caller(fn, text)
	local ok, err = pcall(fn)
	helpers.assert_true(not ok, "must raise")
	helpers.assert_true(tostring(err):find("test_engine_level_setting.lua", 1, true) ~= nil,
		"blamed on the caller: " .. tostring(err))
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "message: " .. tostring(err))
end





-- =============================
-- =============================
-- ======= 1/ Resolution =======
-- =============================
-- =============================

helpers.describe("level setting: names", function()
	helpers.it("maps every declared name to its own variant's threshold", function()
		local expected = { DEBUG = 11, TRACE = 12, DONE = 13, INFO = 21, START = 22, SUCCESS = 23,
			WARNING = 31, ERROR = 41 }
		for _, name in ipairs(NAMES) do
			helpers.assert_eq(Setting.threshold(name, CORE), expected[name], name)
		end
	end)

	helpers.it("raises for a name or a core without a threshold", function()
		raises_at_caller(function() Setting.threshold("LOUD", CORE) end,
			"level_setting: the logger has no threshold for 'LOUD'")
		raises_at_caller(function()
			Setting.threshold("INFO", { level_of = function() return nil end })
		end, "no threshold for 'INFO'")
	end)

	helpers.it("spells a stored value case-insensitively, among the declared names only", function()
		helpers.assert_eq(Setting.canonical("warning", entry()), "WARNING")
		helpers.assert_eq(Setting.canonical("Info", entry()), "INFO")
		helpers.assert_eq(Setting.canonical("TRACE", entry("INFO", { "INFO", "ERROR" })), nil)
		helpers.assert_eq(Setting.canonical("loud", entry()), nil)
		helpers.assert_eq(Setting.canonical(10, entry()), nil)
		helpers.assert_eq(Setting.canonical(nil, entry()), nil)
	end)

	helpers.it("refuses a broken declaration at the caller", function()
		for _, broken in ipairs({ "x", { enum_values = NAMES }, { default = "INFO" },
			{ default = 1, enum_values = NAMES }, { default = "INFO", enum_values = "INFO" } }) do
			raises_at_caller(function() Setting.canonical("INFO", broken) end,
				"level_setting: invalid script.log_level declaration")
		end
		raises_at_caller(function() Setting.canonical("INFO", nil) end, "invalid script.log_level declaration")
		raises_at_caller(function() Setting.canonical("INFO", entry("INFO", { "INFO", "LOUD" })) end,
			"level_setting: declared level 'LOUD' has no logger variant")
	end)

	helpers.it("resolves a declared value, else the default, and says when it refused", function()
		helpers.assert_eq(Setting.resolve("error", entry(), CORE),
			{ level = "ERROR", threshold = 41, refused = false })
		helpers.assert_eq(Setting.resolve(nil, entry("warning"), CORE),
			{ level = "WARNING", threshold = 31, refused = false })
		helpers.assert_eq(Setting.resolve("loud", entry(), CORE),
			{ level = "INFO", threshold = 21, refused = true })
		helpers.assert_eq(Setting.resolve(false, entry(), CORE),
			{ level = "INFO", threshold = 21, refused = true })
		raises_at_caller(function() Setting.resolve(nil, entry("LOUD"), CORE) end,
			"level_setting: the declared default is not one of its values")
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Detailed Log Switch =======
-- ======================================
-- ======================================

helpers.describe("level setting: detailed log switch", function()
	helpers.it("reads ticked only below the default's threshold", function()
		helpers.assert_eq(Setting.DETAILED_LEVEL, "DEBUG")
		for name, ticked in pairs({ DEBUG = true, TRACE = true, DONE = true, INFO = false, START = true,
			WARNING = false, ERROR = false }) do
			-- START (22) is above INFO (21) in this double: give it the default's own number.
			local core = { level_of = function(v) return v == "start" and 20 or NUMBERS[v] end }
			helpers.assert_eq(Setting.is_detailed(name, entry(), core), ticked, name)
		end
		helpers.assert_eq(Setting.is_detailed("info", entry("warning"), CORE), true,
			"the reference is the declared default, not INFO")
		helpers.assert_eq(Setting.is_detailed(nil, entry(), CORE), false)
		helpers.assert_eq(Setting.is_detailed("loud", entry(), CORE), false)
	end)

	helpers.it("stores the default when ticked, else the detailed level", function()
		helpers.assert_eq(Setting.detailed_toggle_target("debug", entry("warning"), CORE), "WARNING")
		helpers.assert_eq(Setting.detailed_toggle_target(nil, entry(), CORE), "DEBUG")
		helpers.assert_eq(Setting.detailed_toggle_target("ERROR", entry(), CORE), "DEBUG")
		raises_at_caller(function()
			Setting.detailed_toggle_target(nil, entry("INFO", { "INFO" }), CORE)
		end, "level_setting: the detailed level is not one of the declared values")
	end)
end)
