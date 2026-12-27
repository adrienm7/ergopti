--- tests/unit/gestures/engine/actions/test_brightness_receipts.lua

--- ==============================================================================
--- MODULE: Screen Brightness Readbacks
--- DESCRIPTION:
--- What _shared/shortcuts/engine/brightness_actions.lua accepts as proof that the
--- screen changed: a complete receipt of at most sixteen displays, each moved
--- from a whole percentage to the step the user asked for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Brightness = require("shortcuts.engine.brightness_actions")

local data = Brightness.load()

local function row(before, target) return { before = before, target = target, after = target } end

local function receipt(changes)
	local result = { version = data.version, action = "brightness_up", status = "applied",
		displays = { row(40, 45) } }
	for key, value in pairs(changes or {}) do result[key] = value end
	return result
end

local function accepted(answer) return Brightness.acknowledged(data, "brightness_up", answer) end

helpers.describe("screen brightness readbacks (brightness-receipts)", function()
	helpers.it("accepts a complete receipt of one to sixteen displays", function()
		helpers.assert_eq(accepted(receipt()), true)
		local many = {}
		for index = 1, data.max_displays do many[index] = row(100, 100) end
		helpers.assert_eq(accepted(receipt({ displays = many })), true)
		many[#many + 1] = row(100, 100)
		helpers.assert_eq(accepted(receipt({ displays = many })), false)
		helpers.assert_eq(accepted(receipt({ displays = { row(0, 5) } })), true)
	end)

	helpers.it("refuses a receipt that is not this action applied by this version", function()
		for name, answer in pairs({
			nothing = false, version = receipt({ version = data.version + 1 }),
			action = receipt({ action = "brightness_down" }), status = receipt({ status = "failed" }),
			displays = receipt({ displays = "none" }), empty = receipt({ displays = {} }),
		}) do
			helpers.assert_eq(accepted(answer), false, name)
		end
		helpers.assert_eq(accepted(nil), false)
		helpers.assert_eq(accepted("applied"), false)
	end)

	helpers.it("refuses a display without a whole starting percentage", function()
		for name, display in pairs({
			text = "row", missing = { target = 45, after = 45 }, string = { before = "40", target = 45, after = 45 },
			half = { before = 40.5, target = 45.5, after = 45.5 }, negative = row(-1, 4), over = row(101, 100),
		}) do
			helpers.assert_eq(accepted(receipt({ displays = { display } })), false, name)
		end
		helpers.assert_eq(accepted(receipt({ displays = { row(1, 6) } })), true)
		helpers.assert_eq(accepted(receipt({ displays = { row(99, 100) } })), true)
	end)

	helpers.it("refuses a screen that did not reach the step", function()
		helpers.assert_eq(accepted(receipt({ displays = { { before = 40, target = 46, after = 45 } } })), false)
		helpers.assert_eq(accepted(receipt({ displays = { { before = 40, target = 45, after = 44 } } })), false)
		helpers.assert_eq(accepted(receipt({ displays = { row(40, 45), row(40, 40) } })), false)
	end)

	helpers.it("computes the step from the current percentage, within zero and one hundred", function()
		helpers.assert_eq(Brightness.target(data, "brightness_up", 0), 5)
		helpers.assert_eq(Brightness.target(data, "brightness_up", 98), 100)
		helpers.assert_eq(Brightness.target(data, "brightness_up", 100), 100)
		helpers.assert_eq(Brightness.target(data, "brightness_down", 100), 95)
		helpers.assert_eq(Brightness.target(data, "brightness_down", 3), 0)
		helpers.assert_eq(Brightness.target(data, "brightness_down", 1), 0)
	end)

	helpers.it("refuses a percentage that is not one, and an unknown action", function()
		for _, before in ipairs({ -1, 101, 50.5, "50", false }) do
			local ok, err = pcall(Brightness.target, data, "brightness_up", before)
			helpers.assert_eq(ok, false, tostring(before))
			helpers.assert_contains(tostring(err), "integer between zero and one hundred")
		end
		for _, call in ipairs({ function() return Brightness.target(data, "dim", 50) end,
			function() return Brightness.linux_command(data, "dim") end }) do
			local ok, err = pcall(call)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "unknown screen brightness action")
		end
	end)
end)
