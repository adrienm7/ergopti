--- tests/unit/shortcuts/engine/keyboard/test_refusal_retry_schedule.lua

--- ==============================================================================
--- MODULE: Refused Shortcut Retry Schedule
--- DESCRIPTION:
--- The bounded series behind a refused hotkey: four retries after 1, 3, 10 and
--- 30 seconds, one line when it succeeds, raises, cannot be scheduled or gives
--- up, and never a retry after a stop or a rebind.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "shortcuts.engine.refusal_retry", "core.events.timer_scheduler",
	"core.logger.engine.logger" }
local TAG = "shortcuts.test_owner"

--- Runs `scenario` over the real series with a recording timer scheduler.
--- @param scenario function(retry, ctx)
local function with_retry(scenario)
	helpers.with_fresh_modules(MODULES, function()
		-- committed/timer/raises shape the next after(); refuse makes cancel answer false.
		local ctx = { timers = {}, cancelled = {}, logs = {}, committed = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn", "error" }) do
			logger[level] = function(tag, template, ...)
				helpers.assert_eq(tag, TAG)
				ctx.logs[#ctx.logs + 1] = level .. ": " .. string.format(template, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, callback)
				if ctx.raises then error("native timer exploded") end
				local handle = { delay = delay, callback = callback }
				if ctx.native then handle.timer = {} end
				ctx.timers[#ctx.timers + 1] = handle
				return handle, ctx.committed
			end,
			cancel = function(handle)
				ctx.cancelled[#ctx.cancelled + 1] = handle
				if ctx.on_cancel then ctx.on_cancel(handle) end
				if ctx.refuse then return false end
				return true
			end,
		}
		scenario(require("shortcuts.engine.refusal_retry"), ctx)
	end)
end

local function delays(ctx)
	local list = {}
	for index, handle in ipairs(ctx.timers) do list[index] = handle.delay end
	return list
end

--- A series whose attempt answers ctx.answer and records its arguments.
local function series_of(retry, ctx)
	ctx.attempts = {}
	ctx.answer = false
	return retry.new(TAG, function(final, index)
		ctx.attempts[#ctx.attempts + 1] = { final, index }
		return ctx.answer
	end)
end

local function fire(ctx, position)
	ctx.timers[position or #ctx.timers].callback()
end





-- ========================================
-- ========================================
-- ======= 1/ The bounded series ==========
-- ========================================
-- ========================================

helpers.describe("refused shortcut retry: the bounded series", function()
	helpers.it("retries after 1, 3, 10 and 30 seconds, then warns once and stops", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			helpers.assert_eq(series.schedule(), true)
			for position = 1, 4 do fire(ctx, position) end
			helpers.assert_eq(delays(ctx), { 1, 3, 10, 30 })
			helpers.assert_eq(ctx.attempts, { { false, 1 }, { false, 2 }, { false, 3 }, { true, 4 } })
			helpers.assert_eq(ctx.logs, { "warn: Some shortcuts are still unregistered after 4 retries; "
				.. "the next keyboard-layout change retries them." })
		end)
	end)

	helpers.it("stops at the retry that registers everything, and says which", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			series.schedule()
			fire(ctx)
			ctx.answer = true
			fire(ctx)
			helpers.assert_eq(delays(ctx), { 1, 3 })
			helpers.assert_eq(ctx.logs, { "info: Refused shortcuts registered on retry 2." })
		end)
	end)

	helpers.it("reports a retry that raised and arms nothing after it", function()
		with_retry(function(retry, ctx)
			local series = retry.new(TAG, function() error("owner broke") end)
			series.schedule()
			fire(ctx)
			helpers.assert_eq(#ctx.timers, 1)
			helpers.assert_eq(#ctx.logs, 1)
			helpers.assert_true(ctx.logs[1]:find("error: Refused shortcut retry 1 raised: ", 1, true) == 1)
			helpers.assert_true(ctx.logs[1]:find("owner broke", 1, true) ~= nil)
		end)
	end)

	helpers.it("arms nothing when the retry itself stopped the series", function()
		with_retry(function(retry, ctx)
			local series
			series = retry.new(TAG, function() series.cancel(); return false end)
			series.schedule()
			fire(ctx)
			helpers.assert_eq(#ctx.timers, 1)
			helpers.assert_eq(ctx.logs, {})
		end)
	end)

	helpers.it("forgets a fired timer that stopped cleanly", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			ctx.answer = true
			series.schedule()
			fire(ctx)
			helpers.assert_eq(series.cancel(), true)
			helpers.assert_eq(#ctx.cancelled, 0, "nothing native is left to stop")
		end)
	end)

	helpers.it("arms no successor while a fired timer cannot be stopped", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			ctx.native = true
			series.schedule()
			ctx.refuse = true
			fire(ctx)
			helpers.assert_eq(#ctx.timers, 1)
			helpers.assert_eq(ctx.logs, { "error: Refused shortcut retry timer cleanup remains pending." })
			ctx.refuse = false
			helpers.assert_eq(series.cancel(), true)
			helpers.assert_eq(ctx.cancelled[#ctx.cancelled], ctx.timers[1])
			local calls = #ctx.cancelled
			series.cancel()
			helpers.assert_eq(#ctx.cancelled, calls, "a stopped timer is not stopped again")
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 2/ Scheduling and cancellation ========
-- ===============================================
-- ===============================================

helpers.describe("refused shortcut retry: scheduling and cancellation", function()
	helpers.it("reports a timer that did not commit and keeps nothing to stop", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			ctx.committed = false
			helpers.assert_eq(series.schedule(), false)
			helpers.assert_eq(#ctx.logs, 1)
			helpers.assert_true(ctx.logs[1]:find("error: Refused shortcut retry 1 could not be scheduled: table",
				1, true) == 1, ctx.logs[1])
			helpers.assert_eq(series.cancel(), true)
			helpers.assert_eq(#ctx.cancelled, 0)
		end)
	end)

	helpers.it("reports a scheduler that raised, with its reason", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			ctx.raises = true
			helpers.assert_eq(series.schedule(), false)
			helpers.assert_true(ctx.logs[1]:find("native timer exploded", 1, true) ~= nil)
			helpers.assert_eq(series.cancel(), true)
			helpers.assert_eq(#ctx.cancelled, 0)
		end)
	end)

	helpers.it("says when the running timer refuses to stop, and keeps it", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			series.schedule()
			ctx.refuse = true
			helpers.assert_eq(series.cancel(), false)
			helpers.assert_eq(ctx.logs, { "error: Refused shortcut retry timer did not cancel: false." })
			ctx.refuse = false
			helpers.assert_eq(series.cancel(), true)
			helpers.assert_eq(ctx.cancelled, { ctx.timers[1], ctx.timers[1] })
			series.cancel()
			helpers.assert_eq(#ctx.cancelled, 2, "a canceled timer is released")
		end)
	end)

	helpers.it("keeps the series a re-entrant schedule installed during a cancel", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			series.schedule()
			ctx.on_cancel = function()
				ctx.on_cancel = nil
				helpers.assert_eq(series.schedule(), true)
			end
			series.cancel()
			helpers.assert_eq(#ctx.timers, 2)
			series.cancel()
			helpers.assert_eq(ctx.cancelled[#ctx.cancelled], ctx.timers[2], "the newer timer is still owned")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Resume and misuse ========
-- =====================================
-- =====================================

helpers.describe("refused shortcut retry: resume after a rebind", function()
	helpers.it("continues with the delay after the retry that rebound", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			for index, expected in ipairs({ 3, 10, 30 }) do
				helpers.assert_eq(series.resume(index), true)
				helpers.assert_eq(ctx.timers[#ctx.timers].delay, expected)
			end
		end)
	end)

	helpers.it("gives up after the last retry, with the warning", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			series.schedule()
			helpers.assert_eq(series.resume(4), false)
			helpers.assert_eq(#ctx.timers, 1, "no fifth retry")
			helpers.assert_eq(#ctx.cancelled, 1, "the running series is stopped")
			helpers.assert_eq(#ctx.logs, 1)
			helpers.assert_true(ctx.logs[1]:find("warn: Some shortcuts are still unregistered", 1, true) == 1)
		end)
	end)

	helpers.it("arms nothing while the running timer cannot be stopped", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			series.schedule()
			ctx.refuse = true
			helpers.assert_eq(series.resume(1), false)
			helpers.assert_eq(#ctx.timers, 1)
		end)
	end)

	helpers.it("refuses an index that names no retry", function()
		with_retry(function(retry, ctx)
			local series = series_of(retry, ctx)
			for _, index in ipairs({ 0, 5, 1.0, "1" }) do
				local ok, err = pcall(series.resume, index)
				helpers.assert_eq(ok, false, "index " .. tostring(index))
				helpers.assert_true(tostring(err):find("needs a retry index", 1, true) ~= nil, tostring(err))
			end
			helpers.assert_eq(#ctx.timers, 0)
		end)
	end)

	helpers.it("refuses a series without a log tag or an attempt", function()
		with_retry(function(retry)
			for _, tag in ipairs({ "", 7, false }) do
				local ok, err = pcall(retry.new, tag, function() end)
				helpers.assert_eq(ok, false, "tag " .. tostring(tag))
				helpers.assert_true(tostring(err):find("needs a log tag", 1, true) ~= nil, tostring(err))
			end
			local ok, err = pcall(retry.new, TAG, "not a function")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("needs an attempt function", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

return true
