--- tests/unit/keyboard/engine/ke_lifecycle/test_lifecycle_ready_faults.lua

--- ==============================================================================
--- MODULE: Karabiner Ready Banner, When a Port Fails
--- DESCRIPTION:
--- A timer that is refused, fires before it is returned, fires although it was
--- refused or cannot be stopped, a banner that raises and a boot setting that
--- cannot be read: each is logged once, by name, and the banner is neither lost
--- nor sent twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ready_notification_fixture")

local CALLBACK_FAILED = "Karabiner ready notification callback failed: "

--- The two ways the timer port refuses, with the reason each is logged with.
local REFUSALS = {
	{ function() error("no timer left", 0) end, "no timer left" },
	{ function() return nil end, "no timer returned" },
}

--- Makes the next banner raise.
--- @param ctx table Fixture context.
local function fail_next_banner(ctx)
	ctx.on_banner = function()
		ctx.on_banner = nil
		error("banner refused", 0)
	end
end

helpers.describe("A refused timer does not lose the ready banner", function()
	helpers.it("the delay is skipped", function()
		for _, refusal in ipairs(REFUSALS) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				ctx.creation[1] = refusal[1]
				lifecycle.notify_ready()
				helpers.assert_eq(#ctx.banners, 1)
				helpers.assert_eq(Fixture.logged(ctx, "error"), {
					"Karabiner ready notification delay timer creation failed: " .. refusal[2] .. "." })
			end)
		end
	end)

	helpers.it("the cooldown is skipped, and counts again from that banner", function()
		for _, refusal in ipairs(REFUSALS) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				ctx.creation[3] = refusal[1]
				Fixture.send_then_request(lifecycle, ctx, 4)
				ctx.fire(2)
				helpers.assert_eq(#ctx.banners, 2)
				helpers.assert_eq(Fixture.logged(ctx, "error"), {
					"Karabiner ready cooldown retry timer creation failed: " .. refusal[2] .. "." })
				helpers.assert_eq(Fixture.logged(ctx, "warn"), {
					"Karabiner ready notification cooldown bypassed because retry scheduling failed." })
				lifecycle.flush_pending_ready_notification()
				helpers.assert_eq({ #ctx.delays, #Fixture.logged(ctx, "debug") }, { 3, 1 },
					"the sent banner is no longer pending")
				ctx.now = 113
				lifecycle.notify_ready()
				ctx.fire(4)
				helpers.assert_eq(#ctx.banners, 2, "nine seconds after the last banner")
			end)
		end
	end)

	helpers.it("a failed banner stays pending for the next flush", function()
		for _, refusal in ipairs(REFUSALS) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				ctx.creation[2] = refusal[1]
				fail_next_banner(ctx)
				lifecycle.notify_ready()
				ctx.fire(1)
				local errors = Fixture.logged(ctx, "error")
				helpers.assert_eq(#errors, 2)
				helpers.assert_eq(errors[2],
					"Karabiner ready notification retry timer creation failed: " .. refusal[2] .. ".")
				lifecycle.flush_pending_ready_notification()
				ctx.fire(3)
				helpers.assert_eq(#ctx.banners, 1)
			end)
		end
	end)
end)

helpers.describe("A timer that fires before it is returned runs once", function()
	helpers.it("for the delay", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.creation[1] = "early"
			lifecycle.notify_ready()
			helpers.assert_eq(#ctx.banners, 1)
			lifecycle.stop()
			helpers.assert_eq(ctx.timers[1].stops, 0)
		end)
	end)

	helpers.it("for the cooldown retry", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.creation[3] = "early"
			Fixture.send_then_request(lifecycle, ctx, 4)
			ctx.fire(2)
			helpers.assert_eq(#ctx.delays, 4)
			helpers.assert_eq(ctx.delays[4], 2.5)
			lifecycle.stop()
			helpers.assert_eq({ ctx.timers[3].stops, ctx.timers[4].stops }, { 0, 1 })
		end)
	end)

	helpers.it("for the retry of a failed banner", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.creation[2] = "early"
			fail_next_banner(ctx)
			lifecycle.notify_ready()
			ctx.fire(1)
			helpers.assert_eq(ctx.delays, { 2.5, 10.1, 2.5 })
			lifecycle.stop()
			helpers.assert_eq({ ctx.timers[2].stops, ctx.timers[3].stops }, { 0, 1 })
		end)
	end)
end)

helpers.describe("A failed ready banner is retried", function()
	helpers.it("once, after the cooldown", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			fail_next_banner(ctx)
			lifecycle.notify_ready()
			ctx.fire(1)
			Fixture.assert_single(ctx, "error", CALLBACK_FAILED .. "banner refused", "stack traceback")
			helpers.assert_eq(ctx.delays, { 2.5, 10.1 })
			ctx.fire(2)
			ctx.fire(2)
			helpers.assert_eq(ctx.delays, { 2.5, 10.1, 2.5 })
			helpers.assert_eq(ctx.timers[2].stops, 0, "the retry that fired is no longer owned")
			ctx.fire(3)
			helpers.assert_eq(#ctx.banners, 1)
			Fixture.assert_single(ctx, "error", CALLBACK_FAILED)
		end)
	end)

	helpers.it("not while the application boots, nor by a spent retry", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			fail_next_banner(ctx)
			lifecycle.notify_ready()
			ctx.fire(1)
			ctx.boot_ready = false
			ctx.fire(2)
			ctx.boot_ready = true
			ctx.fire(2)
			helpers.assert_eq(#ctx.delays, 2)
			Fixture.assert_single(ctx, "error", CALLBACK_FAILED)
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(#ctx.delays, 3)
		end)
	end)

	helpers.it("not after a newer request made while it was failing", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.on_banner = function()
				ctx.on_banner = nil
				lifecycle.stop()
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

helpers.describe("A failed ready banner outlives a failed retry", function()
	helpers.it("again and again while the boot setting cannot be read", function()
		for _, case in ipairs({
			{ function(lifecycle, ctx)
				fail_next_banner(ctx)
				lifecycle.notify_ready()
				ctx.fire(1)
				return 2
			end, "Karabiner ready notification retry callback failed: " },
			{ function(lifecycle, ctx)
				Fixture.send_then_request(lifecycle, ctx, 1)
				ctx.fire(2)
				return 3
			end, "Karabiner ready cooldown retry callback failed: " },
		}) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				local retry = case[1](lifecycle, ctx)
				local before = #Fixture.logged(ctx, "error")
				ctx.storage_error = "setting unreadable"
				ctx.fire(retry)
				local errors = Fixture.logged(ctx, "error")
				helpers.assert_eq(#errors, before + 1)
				local opening = case[2] .. "setting unreadable"
				helpers.assert_eq(errors[#errors]:sub(1, #opening), opening)
				helpers.assert_contains(errors[#errors], "stack traceback")
				helpers.assert_eq(ctx.delays[retry + 1], 10.1)
				ctx.storage_error = nil
				ctx.now = 200
				local sent = #ctx.banners
				ctx.fire(retry + 1)
				ctx.fire(retry + 2)
				helpers.assert_eq(#ctx.banners, sent + 1)
			end)
		end
	end)
end)

helpers.describe("A timer that cannot be stopped is kept for the next stop", function()
	--- Checks a failed stop of one timer: logged by its role, inert, then retried once.
	--- @param prepare function fn(lifecycle, ctx) -> index of the live timer.
	--- @param replace function fn(lifecycle) retiring that timer.
	--- @param role string Role named in the log.
	local function assert_retained(prepare, replace, role)
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			local timer = ctx.timers[prepare(lifecycle, ctx)]
			timer.stop_error = "still scheduled"
			replace(lifecycle, ctx)
			Fixture.assert_single(ctx, "error",
				"Karabiner ready " .. role .. " timer cancellation failed: still scheduled.")
			helpers.assert_eq(timer.stops, 1)
			helpers.assert_eq(lifecycle.stop(), false)
			helpers.assert_eq(timer.stops, 2)
			timer.stop_error = nil
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(timer.stops, 3, "a stopped timer is forgotten")
		end)
	end

	--- Leaves a delay timer armed.
	local function armed_delay(lifecycle)
		lifecycle.notify_ready()
		return 1
	end

	--- Leaves a cooldown retry armed.
	local function armed_retry(lifecycle, ctx)
		Fixture.send_then_request(lifecycle, ctx, 1)
		ctx.fire(2)
		return 3
	end

	helpers.it("whether a stop or a newer request retires it", function()
		for _, replace in ipairs({
			function(lifecycle) helpers.assert_eq(lifecycle.stop(), false) end,
			function(lifecycle) lifecycle.notify_ready() end,
		}) do
			assert_retained(armed_delay, replace, "delay")
			assert_retained(armed_retry, replace, "retry")
		end
	end)

	helpers.it("names a handle that is none or has no stop", function()
		for _, case in ipairs({
			{ function() return true end, "invalid timer handle" },
			{ function() return {} end, "timer stop method unavailable" },
		}) do
			Fixture.with_lifecycle({}, function(lifecycle, ctx)
				ctx.creation[1] = case[1]
				lifecycle.notify_ready()
				helpers.assert_eq(lifecycle.stop(), false)
				Fixture.assert_single(ctx, "error", "Karabiner ready delay timer cancellation failed: ", case[2])
			end)
		end
	end)

	helpers.it("stops a native userdata handle", function()
		local native = require("luv").new_timer()
		native:start(3600000, 0, function() end)
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			ctx.creation[1] = function() return native end
			lifecycle.notify_ready()
			helpers.assert_eq(type(native), "userdata")
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(native:is_active(), false)
		end)
		native:close()
	end)
end)

--- Sends the banner without a delay; callback 1 stays able to fire.
--- @param run function fn(lifecycle, ctx).
local function with_stray(run)
	Fixture.with_lifecycle({}, function(lifecycle, ctx)
		ctx.creation[1] = REFUSALS[2][1]
		lifecycle.notify_ready()
		helpers.assert_eq(#ctx.banners, 1)
		run(lifecycle, ctx)
	end)
end

helpers.describe("A delay timer refused that fires all the same", function()
	helpers.it("does nothing once the module stopped or a newer request was made", function()
		with_stray(function(lifecycle, ctx)
			ctx.now = 200
			lifecycle.stop()
			ctx.fire(1)
			helpers.assert_eq(#ctx.banners, 1)
		end)
		with_stray(function(lifecycle, ctx)
			ctx.now = 200
			lifecycle.notify_ready()
			ctx.fire(1)
			helpers.assert_eq(#ctx.banners, 1)
		end)
	end)

	helpers.it("still keeps the lease's token while boot or cooldown holds it", function()
		with_stray(function(lifecycle, ctx)
			ctx.boot_ready = false
			ctx.fire(1)
			ctx.boot_ready = true
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq(#ctx.delays, 2)
		end)
		with_stray(function(_, ctx)
			ctx.now = 101
			ctx.fire(1)
			ctx.fire(2)
			helpers.assert_eq(#ctx.delays, 3)
		end)
	end)

	helpers.it("forgets a held banner once its lease is gone", function()
		with_stray(function(lifecycle, ctx)
			ctx.boot_ready = false
			ctx.fire(1)
			ctx.boot_ready = true
			ctx.phase = "idle"
			ctx.fire(1)
			lifecycle.flush_pending_ready_notification()
			helpers.assert_eq({ #ctx.delays, #Fixture.logged(ctx, "debug") }, { 1, 2 },
				"one line for each firing, none for a flush")
		end)
	end)
end)

helpers.describe("A delay timer that fires twice replaces the armed retry", function()
	helpers.it("of a cooldown, named by its role", function()
		with_stray(function(lifecycle, ctx)
			ctx.now = 101
			ctx.fire(1)
			local retry = ctx.timers[2]
			retry.stop_error = "still scheduled"
			ctx.creation[3] = REFUSALS[2][1]
			ctx.fire(1)
			helpers.assert_eq(Fixture.logged(ctx, "error")[2],
				"Karabiner ready cooldown-retry timer cancellation failed: still scheduled.")
			helpers.assert_eq(#ctx.banners, 2)
			retry.stop_error = nil
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(retry.stops, 2, "retired once, then stopped once more")
		end)
	end)

	helpers.it("with that of a failed banner, named by its role", function()
		with_stray(function(lifecycle, ctx)
			ctx.now = 101
			ctx.fire(1)
			local retry = ctx.timers[2]
			retry.stop_error = "still scheduled"
			ctx.creation[3] = REFUSALS[2][1]
			ctx.now = 200
			fail_next_banner(ctx)
			ctx.fire(1)
			helpers.assert_eq(Fixture.logged(ctx, "error")[3],
				"Karabiner ready callback-retry timer cancellation failed: still scheduled.")
			retry.stop_error = nil
			helpers.assert_eq(lifecycle.stop(), true)
			helpers.assert_eq(retry.stops, 2, "retired once, then stopped once more")
		end)
	end)
end)
