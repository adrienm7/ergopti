--- tests/unit/core/timing/test_deferred_work_admission.lua

--- ==============================================================================
--- MODULE: Deferred Work Admission
--- DESCRIPTION:
--- Each refusal of the retained one-shot, both sides of the delay bound, and
--- the exact arguments handed to the timer port. An accepted refusal would tell
--- a caller its work is scheduled while nothing will ever run it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.timing.engine.deferred_work", "core.logger.engine.logger", "core.events.timer_scheduler" }

local function with_work(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { calls = {}, errors = {}, tags = {}, answer = function() return {}, true end }
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, fmt, ...)
			f.tags[#f.tags + 1] = tag
			f.errors[#f.errors + 1] = string.format(fmt, ...)
			helpers.assert_true(f.errors[#f.errors] ~= "")
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = { after = function(delay, fn)
			f.calls[#f.calls + 1] = { delay, fn }
			return f.answer()
		end }
		f.work = require("core.timing.engine.deferred_work")
		body(f)
	end)
end

helpers.describe("deferred_work.after", function()
	local function callback() end

	helpers.it("hands the exact delay and callback to the timer port, zero included", function()
		for _, delay in ipairs({ 0, 0.25 }) do
			with_work(function(f)
				helpers.assert_eq(f.work.after(delay, callback, "owner"), true)
				helpers.assert_eq(#f.calls, 1)
				helpers.assert_eq(f.calls[1][1], delay)
				helpers.assert_true(rawequal(f.calls[1][2], callback))
				helpers.assert_eq(f.errors, {})
			end)
		end
	end)

	local invalid = {
		{ "a negative delay", -0.001, callback, "o" }, { "a NaN delay", 0 / 0, callback, "o" },
		{ "an infinite delay", math.huge, callback, "o" }, { "a negative infinity", -math.huge, callback, "o" },
		{ "a string delay", "1", callback, "o" }, { "no callback", 1, nil, "o" },
		{ "a table callback", 1, {}, "o" }, { "no label", 1, callback, nil },
		{ "an empty label", 1, callback, "" }, { "a numeric label", 1, callback, 5 },
	}
	for _, case in ipairs(invalid) do
		helpers.it("refuses " .. case[1] .. " without arming", function()
			with_work(function(f)
				helpers.assert_eq(f.work.after(case[2], case[3], case[4]), false)
				helpers.assert_eq(f.calls, {})
				helpers.assert_eq(#f.errors, 1)
				helpers.assert_eq(f.tags, { "deferred_work" })
			end)
		end)
	end

	local refusals = {
		{ "an uncommitted timer", function() return {}, false end, "did not commit" },
		{ "a refusal with its detail", function() return {}, false, "native detail" end, "native detail" },
		{ "a truthy non-boolean commit", function() return {}, 1 end, "1" },
		{ "a raising port", function() error("port broke") end, "port broke" },
	}
	for _, case in ipairs(refusals) do
		helpers.it("answers false for " .. case[1], function()
			with_work(function(f)
				f.answer = case[2]
				helpers.assert_eq(f.work.after(1, callback, "owner"), false)
				helpers.assert_eq(#f.errors, 1)
				helpers.assert_contains(f.errors[1], case[3])
			end)
		end)
	end
end)

return true
