--- tests/unit/onboarding/permission_windows/test_login_items_guide_dead_poll_mutation.lua

--- ==============================================================================
--- MODULE: Login Items Guide, Polls That Outlive Their Guide
--- DESCRIPTION:
--- A poll that was refused, or one still running while a nested firing ended
--- its guide, never shows the steps, and a refused close is retried at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.login_items_guide_mutation_fixture")

local with_guide, drain, tick = F.with_guide, F.drain, F.tick

--- Counts the lines equal to one.
local function count(ctx, wanted) return #ctx.lines_of(wanted) end

--- A guide queued behind the Accessibility steps, whose next poll fires again
--- from inside its guardian read and finds the guardian ready.
local function nested_ready_poll(guide, ctx)
	ctx.accessibility = true
	helpers.assert_eq(guide.reopen(ctx.remap), true)
	ctx.accessibility = false
	drain(ctx)
	local nested = false
	ctx.state = function()
		if nested then return "ready" end
		nested = true
		tick(ctx)
		return "requires_approval"
	end
	tick(ctx)
end

helpers.describe("login items guide: polls that outlive their guide", function()
	helpers.it("does nothing when a refused poll fires anyway", function()
		with_guide(function(guide, ctx)
			ctx.refuse_timer = false
			helpers.assert_eq(guide.reopen(ctx.remap), false)
			drain(ctx)
			tick(ctx)
			helpers.assert_eq(ctx.log, {})
			helpers.assert_eq(guide.is_active(), false)
		end)
	end)

	helpers.it("never shows the steps of a guide a nested firing ended", function()
		with_guide(function(guide, ctx)
			nested_ready_poll(guide, ctx)
			helpers.assert_eq(count(ctx, "show login_items"), 0)
			helpers.assert_eq(guide.is_active(), false)
		end)
	end)

	helpers.it("retries at once a close the nested firing was refused", function()
		with_guide(function(guide, ctx)
			local attempts = 0
			ctx.close = function()
				attempts = attempts + 1
				return attempts > 1
			end
			nested_ready_poll(guide, ctx)
			helpers.assert_eq(attempts, 2)
			helpers.assert_eq(count(ctx, "show login_items"), 0)
			helpers.assert_eq(guide.is_active(), false)
		end)
	end)
end)
