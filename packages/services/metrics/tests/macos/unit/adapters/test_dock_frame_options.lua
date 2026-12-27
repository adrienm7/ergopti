--- tests/unit/metrics/adapters/test_dock_frame_options.lua

--- The Dock frame reader refuses delays that would never read again or never
--- answer, and counts its recheck delay on the host's monotonic clock.
local helpers = require("tests.helpers")

local NS_PER_S = 1000000000

local function never_read() error("a refused reader must not read") end

helpers.describe("Dock frame reader options", function()
	helpers.it("refuses every missing, malformed or non-positive option", function()
		local Dock = helpers.load_with_stubs("metrics.adapters.dock_frame")
		local cases = {
			none = false, text = "options", empty = {},
			no_timeout = { recheck_s = 10 }, no_recheck = { timeout_s = 1 },
			zero_recheck = { recheck_s = 0, timeout_s = 1 }, text_recheck = { recheck_s = "10", timeout_s = 1 },
			zero_timeout = { recheck_s = 10, timeout_s = 0 }, text_timeout = { recheck_s = 10, timeout_s = "1" },
			clock = { recheck_s = 10, timeout_s = 1, now = 5 },
		}
		for label, options in pairs(cases) do
			if type(options) == "table" then options.read = never_read end
			local ok, failure = pcall(Dock.new, options)
			helpers.assert_eq(ok, false, label)
			helpers.assert_contains(tostring(failure), "needs a positive recheck and a positive timeout")
		end
	end)

	helpers.it("rechecks on the host clock when no clock is given", function()
		local now_ns, reads = 0, 0
		local Dock = helpers.load_with_stubs("metrics.adapters.dock_frame",
			{ timer = { absoluteTime = function() return now_ns end } })
		local reader = Dock.new({ recheck_s = 10, timeout_s = 1, read = function() reads = reads + 1; return {} end })
		reader.frame("screen")
		now_ns = 10 * NS_PER_S - 1
		reader.frame("screen")
		helpers.assert_eq(reads, 1)
		now_ns = 10 * NS_PER_S
		reader.frame("screen")
		helpers.assert_eq(reads, 2)
	end)
end)
