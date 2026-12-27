--- tests/unit/diagnostics/ui/test_metrics_apps_page_late_deliveries.lua

--- ==============================================================================
--- MODULE: Metrics Apps Page Probe Late Deliveries
--- DESCRIPTION:
--- The receipt and its evaluations are handed over by reference. A native answer
--- or timer the runtime delivers afterwards must neither rewrite them nor start
--- new work.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.metrics_apps_page_world")

--- Records every timer callback the probe arms, so one can be delivered again.
local function recording(armed, faults)
	faults.prepare = function(_, env)
		local arm = env.hs.timer.doAfter
		env.hs.timer.doAfter = function(delay, callback)
			armed[#armed + 1] = { delay = delay, callback = callback }
			return arm(delay, callback)
		end
	end
	return faults
end

helpers.describe("metrics apps page probe late deliveries", function()
	helpers.it("ignores an answer that arrives after the receipt", function()
		local world = World.start({ evaluation = function(_, step)
			if step == "readiness" then return { ack = "refused" } end
		end })
		World.drain(world)
		helpers.assert_eq(world.receipt.status, "error")
		helpers.assert_eq(#world.evaluations, 0, "a late answer rewrote the published evaluations")
		helpers.assert_eq(#world.receipt.errors, 1, table.concat(world.receipt.errors, " | "))
		-- Readiness is the only script the refused run submitted.
		helpers.assert_eq(#world.scripts, 1, "a late answer asked the page again")
	end)

	helpers.it("ignores a deadline delivered after the receipt", function()
		local armed = {}
		local world = World.start(recording(armed, {}))
		World.drain(world)
		helpers.assert_eq(world.receipt.status, "ok")
		for _, timer in ipairs(armed) do
			if timer.delay == 40 then timer.callback() end
		end
		helpers.assert_eq(#world.receipt.errors, 0, "a late deadline rewrote a successful receipt")
	end)

	helpers.it("starts nothing when a retirement wait is delivered again", function()
		local armed, published = {}, false
		local world = World.start(recording(armed, {
			delete = function(current)
				current.env.hs.timer.doAfter(0.2, function() debug.setmetatable(current.view, nil) end)
				return true
			end,
			count = function() return published and 1 or nil end,
		}))
		World.drain(world)
		helpers.assert_eq(world.receipt.status, "ok")
		published = true
		for _, timer in ipairs(armed) do
			if timer.delay == 0.05 then timer.callback() end
		end
		helpers.assert_eq(#world.queue, 0, "work was armed after the receipt")
		helpers.assert_eq(#world.receipt.errors, 0)
	end)
end)
