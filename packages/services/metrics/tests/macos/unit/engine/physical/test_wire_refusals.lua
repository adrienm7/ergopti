--- tests/unit/metrics/engine/physical/test_wire_refusals.lua

--- What the wire validation says about a malformed value, and the two Apple
--- pages on which a keyboard may report its fn key.
local helpers = require("tests.helpers")
local Baseline = require("metrics.engine.capture.physical_baseline")
local Wire = require("metrics.engine.capture.physical_wire")

local MAX_SEQUENCE = "18446744073709551615"
local FN_USAGE = 3

local function raises(fragment, callback, ...)
	local ok, failure = pcall(callback, ...)
	helpers.assert_eq(ok, false, fragment)
	helpers.assert_contains(tostring(failure), fragment)
end

helpers.describe("physical wire refusals", function()
	helpers.it("names the malformed value", function()
		raises("Physical sequence exhausted", Wire.successor, MAX_SEQUENCE)
		raises("Invalid physical integer", Wire.integer, 5, 1, 4)
		raises("Invalid physical array", Wire.array, "rows", 0, 10)
		raises("Invalid physical array", Wire.array, nil, 0, 10)
		raises("Sparse physical array", Wire.array, { "a", nil, "c" }, 0, 10)
	end)

	helpers.it("counts a press of fn on either Apple page", function()
		for _, page in ipairs({ 0x00FF, 0xFF01 }) do
			local owner = Baseline.new({ version = Baseline.VERSION, boundary = "200", rows = 2 })
			owner.accept({ version = 1, kind = "baseline", coverage = "complete", incarnation = "i", lease = "1",
				boundary = "200", offset = 0, next = 2, total = 2, complete = true, rows = {
					{ kind = "device", device = "1", keyboard = true, keyboard_type = "iso", elements = 1 },
					{ kind = "key", device = "1", page = page, usage = FN_USAGE, cookie = 9, timestamp = "100",
						down = false } } })
			owner.accept({ version = 1, kind = "baseline_ready", coverage = "complete", incarnation = "i", lease = "1" })
			helpers.assert_eq(owner.transition({ device = "1", page = page, usage = FN_USAGE, cookie = 9,
				has_page = true, has_usage = true, has_cookie = true, value = "1", timestamp = "300" }), "press")
		end
	end)
end)
