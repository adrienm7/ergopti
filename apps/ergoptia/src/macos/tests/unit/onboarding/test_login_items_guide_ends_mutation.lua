--- tests/unit/onboarding/test_login_items_guide_ends_mutation.lua

--- ==============================================================================
--- MODULE: Login Items Approval Guide Behaviour Tests, ends
--- DESCRIPTION:
--- Drives the guide over a fake dialog owner, scheduler and remap facade and
--- compares the whole call log of every end of a guide.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.login_items_guide_mutation_fixture")

local with_guide = F.with_guide
local drain = F.drain
local tick = F.tick
local started = F.started
local REFUSED = F.REFUSED

local function login_items_guide_ends_cases_3()
	for label, close in pairs({
		["answers false"] = function() return false end,
		["answers no boolean"] = function() return 1 end,
		["raises"] = function() error("native", 0) end,
	}) do
		helpers.it("retries on the next tick a close that " .. label, function()
			with_guide(function(guide, ctx)
				started(guide, ctx)
				ctx.close = close
				ctx.state = "ready"
				tick(ctx)
				helpers.assert_eq(drain(ctx)[3], REFUSED)
				helpers.assert_eq(guide.is_active(), true)
				ctx.state = "requires_approval"
				ctx.tap_holds = false
				tick(ctx)
				helpers.assert_eq(drain(ctx), { "close login_items", REFUSED }, "a closing guide only retries")
				ctx.tap_holds = true
				helpers.assert_eq(guide.reopen(ctx.remap), false)
				helpers.assert_eq(drain(ctx), { "close login_items", REFUSED })
				ctx.spec.on_closed()
				helpers.assert_eq(drain(ctx)[2], "close login_items", "the close owed survives the report")
				ctx.close = nil
				tick(ctx)
				helpers.assert_eq(drain(ctx), { "close login_items", "cancel" })
				helpers.assert_eq(guide.is_active(), false)
			end)
		end)
	end

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("retains its owner until a cancel answering " .. tostring(answer) .. " settles", function()
			with_guide(function(guide, ctx)
				started(guide, ctx)
				ctx.cancel = answer
				ctx.state = "ready"
				tick(ctx)
				helpers.assert_eq(drain(ctx), {
					"success Remap guardian allowed in the background after 1 s; the Login Items steps closed.",
					"close login_items", "cancel", "onSettled",
					"warn The Login Items approval poll did not settle on cancel; its owner is retained." })
				helpers.assert_eq(guide.is_active(), true)
				tick(ctx)
				helpers.assert_eq(drain(ctx), { "cancel" }, "one subscription, and the steps are not closed twice")
				ctx.settle()
				helpers.assert_eq(guide.is_active(), false)
				ctx.state, ctx.cancel = "requires_approval", nil
				helpers.assert_eq(guide.reopen(ctx.remap), true)
				ctx.settle()
				helpers.assert_eq(guide.is_active(), true, "an old settlement cannot drop the next guide")
			end)
		end)
	end
end

helpers.describe("login items guide ends", function()
	login_items_guide_ends_cases_3()
end)
