--- tests/unit/keyboard/engine/ke_lifecycle/test_lifecycle_ready_reentrancy.lua

--- ==============================================================================
--- MODULE: Karabiner Ready Banner, Asked For Again While It Is Prepared
--- DESCRIPTION:
--- Flushing a waiting banner first stops its older timers. A timer that asks for
--- the same flush while it stops must not start a second banner: two requests
--- would each retire the other and the banner would be lost. A banner that asks for
--- a new one and then fails leaves the new one alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ready_notification_fixture")

helpers.describe("A waiting ready banner flushed twice at once", function()
	helpers.it("is prepared and sent once", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			Fixture.send_then_request(lifecycle, ctx, 1)
			ctx.fire(2)
			ctx.now = 200
			ctx.timers[3].stop = function() lifecycle.flush_pending_ready_notification() end
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(ctx.delays[4], 2.5)
			helpers.assert_eq(#ctx.delays, 4)
			ctx.fire(4)
			helpers.assert_eq(#ctx.banners, 2)
		end)
	end)
end)

helpers.describe("A ready banner requested by the one that is failing", function()
	helpers.it("replaces it, without a retry or an error", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.on_banner = function()
				ctx.on_banner = nil
				lifecycle.notify_ready()
				error("banner refused", 0)
			end
			lifecycle.notify_ready()
			ctx.fire(1)
			helpers.assert_eq(ctx.delays, { 2.5, 2.5 })
			helpers.assert_eq(Fixture.logged(ctx, "error"), {})
			ctx.fire(2)
			helpers.assert_eq(#ctx.banners, 1)
		end)
	end)
end)
