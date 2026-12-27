--- tests/unit/keyboard/engine/ke_lifecycle/test_lifecycle_ready_banner.lua

--- ==============================================================================
--- MODULE: Karabiner Ready Banner, Its Life
--- DESCRIPTION:
--- One « Karabiner ready » banner per earned lease: delayed, held while the
--- application boots or a recent banner is still cooling down, sent once for the
--- lease that earned it, and gone with every timer when the module stops.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ready_notification_fixture")

local BANNER = { "karabiner.ready_title", "karabiner.ready_body", "success" }
local COOLDOWN_LINE = "Karabiner ready notification skipped (cooldown 10.0s) — will retry."
local FLUSH_LINE = "Flushing pending Karabiner ready notification…"

helpers.describe("The ready banner waits, then is sent once", function()
	helpers.it("says the title and body after the delay", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			lifecycle.notify_ready()
			helpers.assert_eq(ctx.delays, { 2.5 })
			helpers.assert_eq(ctx.banners, {})
			ctx.fire(1)
			helpers.assert_eq(ctx.banners, { BANNER })
			helpers.assert_eq(ctx.lines, { "info [karabiner] Karabiner ready notification sent." })
			ctx.now = 1000
			ctx.fire(1)
			helpers.assert_eq(#ctx.banners, 1, "a consumed timer sends nothing more")
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq({ #ctx.delays, #ctx.lines }, { 1, 1 }, "nothing is left to flush")
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(ctx.timers[1].stops, 0, "a fired timer is no longer owned")
		end)
	end)

	helpers.it("needs an active lease with a token", function()
		for _, lease in ipairs({
			{ "paused", Fixture.TOKEN }, { "active", "" }, { "active", 42 }, { "active", nil },
		}) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				ctx.phase, ctx.token = lease[1], lease[2]
				lifecycle.notify_ready()
				helpers.assert_eq(#ctx.delays, 0)
				helpers.assert_eq(ctx.lines, {
					"debug [karabiner] Karabiner ready notification ignored — no active exact lease." })
			end)
		end
	end)

	helpers.it("is dropped when another lease took over during the delay", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			lifecycle.notify_ready()
			ctx.token = Fixture.OTHER_TOKEN
			ctx.fire(1)
			helpers.assert_eq(ctx.banners, {})
			helpers.assert_eq(ctx.lines, { "debug [karabiner] Karabiner ready notification cancelled — "
				.. "lease generation is no longer active." })
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq({ #ctx.delays, #ctx.lines }, { 1, 1 })
		end)
	end)

	helpers.it("replaces the timer of an earlier request", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			lifecycle.notify_ready()
			lifecycle.notify_ready()
			helpers.assert_eq(ctx.timers[1].stops, 1)
			ctx.fire(1)
			helpers.assert_eq(ctx.banners, {})
			ctx.fire(2)
			helpers.assert_eq(#ctx.banners, 1)
			helpers.assert_eq(Fixture.logged(ctx, "error"), {})
		end)
	end)
end)

helpers.describe("The ready banner is held while the application boots", function()
	helpers.it("and is asked again once, when boot completes", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(ctx.lines, {}, "nothing is pending at load")
			ctx.boot_ready = nil
			lifecycle.notify_ready()
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(#ctx.delays, 0)
			helpers.assert_eq(ctx.lines,
				{ "debug [karabiner] Karabiner ready notification deferred until boot completes." })
			ctx.boot_ready = true
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(ctx.delays, { 2.5 })
			helpers.assert_eq(ctx.lines[2], "debug [karabiner] " .. FLUSH_LINE)
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(#ctx.delays, 1)
			ctx.fire(1)
			helpers.assert_eq(ctx.banners, { BANNER })
		end)
	end)

	helpers.it("a direct request supersedes the held one", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.boot_ready = false
			lifecycle.notify_ready()
			ctx.boot_ready = true
			lifecycle.notify_ready()
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(#ctx.delays, 1)
		end)
	end)

	helpers.it("also when boot restarts during the delay", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			lifecycle.notify_ready()
			ctx.boot_ready = false
			ctx.fire(1)
			helpers.assert_eq(ctx.banners, {})
			helpers.assert_eq(ctx.lines, { "debug [karabiner] Karabiner ready notification postponed — boot not ready." })
			ctx.boot_ready = true
			lifecycle.flush_pending_ready_notification()
			ctx.fire(2)
			helpers.assert_eq(ctx.banners, { BANNER })
		end)
	end)

	helpers.it("and drops the timers it replaces only once", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			Fixture.send_then_request(lifecycle, ctx, 1)
			ctx.fire(2)
			ctx.boot_ready = false
			lifecycle.notify_ready()
			helpers.assert_eq(ctx.timers[3].stops, 1, "the cooldown retry is replaced")
			ctx.boot_ready = true
			lifecycle.notify_ready()
			ctx.boot_ready = false
			lifecycle.notify_ready()
			helpers.assert_eq(ctx.timers[4].stops, 1, "the delay timer is replaced")
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq({ ctx.timers[3].stops, ctx.timers[4].stops }, { 1, 1 })
		end)
	end)
end)

helpers.describe("The ready banner cools down between two sends", function()
	helpers.it("counts the cooldown from the last banner, its limit excluded", function()
		for _, case in ipairs({ { 9.5, 0 }, { 10, 1 } }) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				ctx.now = case[1]
				lifecycle.notify_ready()
				ctx.fire(1)
				helpers.assert_eq(#ctx.banners, case[2], "at second " .. case[1])
			end)
		end
	end)

	helpers.it("retries when the cooldown ends", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			Fixture.send_then_request(lifecycle, ctx, 4)
			ctx.fire(2)
			helpers.assert_eq(#ctx.banners, 1)
			helpers.assert_eq(Fixture.logged(ctx, "debug"), { COOLDOWN_LINE })
			helpers.assert_eq(string.format("%.3f", ctx.delays[3]), "6.100")
			ctx.now = 110.1
			ctx.fire(3)
			helpers.assert_eq(ctx.delays[4], 2.5)
			helpers.assert_eq(ctx.timers[3].stops, 0, "the retry that fired is no longer owned")
			ctx.fire(3)
			helpers.assert_eq(#ctx.delays, 4)
			ctx.fire(4)
			helpers.assert_eq(#ctx.banners, 2)
			helpers.assert_eq(Fixture.logged(ctx, "error"), {})
		end)
	end)

	helpers.it("a retry that finds the application booting leaves it to the boot", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			Fixture.send_then_request(lifecycle, ctx, 1)
			ctx.fire(2)
			ctx.boot_ready = false
			ctx.fire(3)
			helpers.assert_eq(Fixture.logged(ctx, "error"), {})
			ctx.boot_ready = true
			ctx.fire(3)
			helpers.assert_eq(#ctx.delays, 3, "the spent retry does nothing more")
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(#ctx.delays, 4)
		end)
	end)
end)

helpers.describe("Stopping forgets the ready banner", function()
	helpers.it("stops the owned timers once and ignores what still fires", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			lifecycle.notify_ready()
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(ctx.timers[1].stops, 1)
			ctx.fire(1)
			helpers.assert_eq(ctx.banners, {})
		end)
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			Fixture.send_then_request(lifecycle, ctx, 1)
			ctx.fire(2)
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(ctx.timers[3].stops, 1)
			ctx.fire(3)
			helpers.assert_eq(#ctx.delays, 3)
		end)
	end)

	helpers.it("forgets a banner held for the boot", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.boot_ready = false
			lifecycle.notify_ready()
			lifecycle.stop()
			ctx.boot_ready = true
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq({ #ctx.delays, #ctx.lines }, { 0, 1 }, "only the deferral was logged")
		end)
	end)
end)
