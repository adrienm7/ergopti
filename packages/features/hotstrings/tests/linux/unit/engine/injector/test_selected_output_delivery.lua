--- tests/unit/hotstrings/engine/injector/test_selected_output_delivery.lua

--- ==============================================================================
--- MODULE: Selected Output Delivery Receipts
--- DESCRIPTION:
--- Plays the payload and reselection transactions: ordering, reentrancy, cleanup
--- debt and the receipt the caller reads back.
--- ==============================================================================
local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.selected_output_world")

local REFUSAL = "selected output admission or observation refused"

--- Runs `body` on a stage whose preparation succeeded.
local function prepared(text, body)
	World.with(text, function(world, stage)
		helpers.assert_true(stage.prepare())
		body(world, stage)
	end)
end

--- Runs `body` on a stage whose payload was delivered.
local function delivered(body)
	prepared("ok", function(world, stage)
		helpers.assert_true(stage.payload().ok)
		body(world, stage)
	end)
end

helpers.describe("selected output payload admission", function()
	helpers.it("refuses a payload before preparation", function()
		World.with("ok", function(world, stage)
			local result = stage.payload()
			helpers.assert_eq(result, { ok = false, cleanup_ok = true, native_cleanup_ok = true,
				payload_written = false, failed_phase = "payload admission", error = REFUSAL })
			helpers.assert_eq(#world.runs, 0)
		end)
	end)
	helpers.it("writes the payload only once", function()
		delivered(function(world, stage)
			local result = stage.payload()
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failed_phase, "payload admission")
			helpers.assert_eq(#world.runs, 1)
		end)
	end)
	helpers.it("refuses a payload reentering its own transaction", function()
		prepared("ok", function(world, stage)
			local nested, closed
			world.on.run = function()
				nested = stage.payload()
				closed = stage.close()
			end
			stage.payload()
			helpers.assert_eq(nested.failed_phase, "payload admission")
			helpers.assert_eq(closed, false, "a transaction in flight is cleanup debt")
			helpers.assert_eq(#world.runs, 1)
			helpers.assert_true(stage.close())
		end)
	end)
end)

helpers.describe("selected output payload receipt", function()
	for _, text in ipairs({ "ok", "snow" }) do
		helpers.it("reports a clean delivery of " .. text, function()
			prepared(text, function(_, stage)
				helpers.assert_eq(stage.payload(), { ok = true, cleanup_ok = true,
					native_cleanup_ok = true, payload_written = true })
			end)
		end)
	end
	helpers.it("keeps native cleanup debt visible and unsettled", function()
		prepared("ok", function(world, stage)
			world.commit_cleanup = false
			local result = stage.payload()
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.cleanup_ok, false)
			helpers.assert_eq(result.native_cleanup_ok, false)
			helpers.assert_eq(result.failed_phase, "payload")
			helpers.assert_eq(result.error, REFUSAL)
			helpers.assert_eq(stage.close(), false)
		end)
	end)
	helpers.it("names a refused clipboard restoration", function()
		prepared("snow", function(world, stage)
			world.clip_closes = false
			local result = stage.payload()
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failed_phase, "clipboard restoration")
			helpers.assert_eq(result.cleanup_ok, false)
			helpers.assert_eq(result.native_cleanup_ok, true)
			helpers.assert_eq(stage.close(), false)
		end)
	end)
	helpers.it("names a refused send and gives the transaction a positionless reason", function()
		prepared("ok", function(world, stage)
			world.native_sends = false
			local result = stage.payload()
			helpers.assert_eq(result.failed_phase, "payload")
			helpers.assert_eq(result.payload_written, false)
			helpers.assert_true(world.body_failure:find("refused", 1, true) ~= nil, world.body_failure)
			helpers.assert_eq(world.body_failure:find(":%d+:"), nil, "the reason carries no source position")
		end)
	end)
end)

helpers.describe("selected output settlement", function()
	local cases = {
		["the wait throws"] = function() error("controlled wait failure") end,
		["the publication retires during the wait"] = function(world) world.live = false end,
	}
	for name, settle in pairs(cases) do
		helpers.it("does not report a delivery when " .. name, function()
			prepared("ok", function(world, stage)
				world.on.settle = function() settle(world) end
				local result = stage.payload()
				helpers.assert_eq(result.ok, false)
				helpers.assert_true(result.payload_written)
				helpers.assert_eq(result.failed_phase, "payload")
			end)
		end)
	end
end)

helpers.describe("selected output reselection", function()
	helpers.it("refuses a reselection before any payload", function()
		prepared("ok", function(world, stage)
			local result = stage.reselect()
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failed_phase, "reselection admission")
			helpers.assert_eq(#world.runs, 0)
		end)
	end)
	helpers.it("refuses a reselection once the publication retired", function()
		delivered(function(world, stage)
			world.live = false
			helpers.assert_eq(stage.reselect().failed_phase, "reselection admission")
			helpers.assert_eq(#world.runs, 1)
		end)
	end)
	helpers.it("names its two transactions apart for the diagnostic log", function()
		delivered(function(world, stage)
			helpers.assert_true(stage.reselect().ok)
			local first, second = world.runs[1].label, world.runs[2].label
			helpers.assert_true(first:find("payload", 1, true) ~= nil, first)
			helpers.assert_true(second:find("reselection", 1, true) ~= nil, second)
		end)
	end)
	helpers.it("refuses a reselection reentering its own transaction", function()
		delivered(function(world, stage)
			local nested, closed
			world.on.run = function()
				nested = stage.reselect()
				closed = stage.close()
			end
			stage.reselect()
			helpers.assert_eq(nested.failed_phase, "reselection admission")
			helpers.assert_eq(closed, false)
			helpers.assert_eq(#world.runs, 2)
			helpers.assert_true(stage.close())
		end)
	end)
end)

helpers.describe("selected output reselection receipt", function()
	--- Reselects after `arrange` and returns the receipt and the close verdict.
	local function reselected(arrange)
		local result, settled
		delivered(function(world, stage)
			arrange(world)
			result = stage.reselect()
			settled = stage.close()
		end)
		return result, settled
	end
	helpers.it("keeps cleanup debt from the reselection", function()
		local result, settled = reselected(function(world) world.commit_cleanup = false end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.cleanup_ok, false)
		helpers.assert_eq(result.native_cleanup_ok, false)
		helpers.assert_eq(result.failed_phase, "reselection")
		helpers.assert_eq(settled, false)
	end)
	helpers.it("refuses a reselection the transaction did not commit", function()
		local result, settled = reselected(function(world) world.commit_ok = false end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.failed_phase, "reselection")
		helpers.assert_true(settled)
	end)
	helpers.it("refuses a reselection retired while it was on the wire", function()
		local result = reselected(function(world)
			world.on.run = function() world.on.reselect = function() world.live = false end end
		end)
		helpers.assert_eq(result.ok, false)
	end)
end)
