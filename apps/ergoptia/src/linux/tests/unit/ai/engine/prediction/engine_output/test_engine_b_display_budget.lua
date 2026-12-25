--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_display_budget.lua

--- ==============================================================================
--- MODULE: Prediction First Display Budget Ports
--- DESCRIPTION:
--- The chain of ai/engine/prediction/display_budget.lua driven through its
--- ports: which clock and budget it needs, what its first display logs, and
--- which real owners the production ports read.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = { "core.logger.engine.shim", "ai.engine.prediction.display_budget", "core.logger.engine.monotonic" }

--- Runs body with a fresh module over a recording logger.
--- @param body function Receives the module and the recorded lines.
local function with_module(body)
	local restore = helpers.keep_loaded(NAMES)
	local lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["ai.engine.prediction.display_budget"] = nil
	local ok, err = pcall(body, require("ai.engine.prediction.display_budget"), lines)
	restore()
	if not ok then error(err, 0) end
end

--- @return number
local function clock() return 0 end

helpers.describe("prediction display budget: ports", function()
	helpers.it("a chain refuses to start without a table, a clock or a budget reader", function()
		with_module(function(Budget)
			local reason = ": a display budget chain needs a clock and a budget reader"
			for _, ports in ipairs({ "ports", { budget_ms = clock }, { now_ms = clock },
				{ now_ms = 5, budget_ms = clock }, { now_ms = clock, budget_ms = 5 } }) do
				local ok, err = pcall(Budget.start, ports)
				helpers.assert_eq(ok, false)
				helpers.assert_eq((": " .. tostring(err)):sub(-#reason), reason)
			end
		end)
	end)

	helpers.it("the first display is logged under the module's own tag and judged once", function()
		with_module(function(Budget, lines)
			local now, reads = 100, 0
			local chain = Budget.start({ now_ms = function() return now end,
				budget_ms = function() reads = reads + 1; return 50 end })
			helpers.assert_eq(#lines, 0, "starting a chain logs nothing")
			now = 175
			helpers.assert_eq(chain.shown(), 75)
			helpers.assert_eq(#lines, 2)
			helpers.assert_eq(lines[1].level, "debug")
			helpers.assert_eq(lines[1].tag, "ai.engine.prediction.display_budget")
			helpers.assert_contains(lines[1].text, "75 ms")
			helpers.assert_eq(lines[2].level, "warn")
			helpers.assert_eq(lines[2].tag, "ai.engine.prediction.display_budget")
			helpers.assert_contains(lines[2].text, ": prediction.display took 75 ms (budget 50 ms)")
			now = 900
			helpers.assert_nil(chain.shown())
			helpers.assert_eq(#lines, 2)
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("two chains are judged each from its own start", function()
		with_module(function(Budget)
			local now = 10
			local ports = { now_ms = function() return now end, budget_ms = function() return 5000 end }
			local first = Budget.start(ports)
			now = 40
			local second = Budget.start(ports)
			now = 100
			helpers.assert_eq(first.shown(), 90)
			helpers.assert_eq(second.shown(), 60)
		end)
	end)

	helpers.it("the production ports read the daemon's monotonic clock and the display budget", function()
		with_module(function(Budget)
			local function now_ms() return 4242 end
			package.loaded["core.logger.engine.monotonic"] = { now_ms = now_ms }
			local ports = Budget.production_ports()
			helpers.assert_eq(ports.now_ms, now_ms)
			helpers.assert_eq(ports.budget_ms(),
				require("core.timing.engine.timings").ms("budgets", "prediction_display_ms"))
		end)
	end)
end)
