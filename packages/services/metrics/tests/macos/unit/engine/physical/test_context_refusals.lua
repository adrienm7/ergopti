--- tests/unit/metrics/engine/physical/test_context_refusals.lua

--- What the physical context owner says when it refuses its construction, an
--- observation or a formatted instant, and that it stays retired afterwards.
local helpers = require("tests.helpers")
local Context = require("metrics.engine.capture.physical_context")

local function raises(fragment, callback, ...)
	local ok, failure = pcall(callback, ...)
	helpers.assert_eq(ok, false, fragment)
	helpers.assert_contains(tostring(failure), fragment)
	return failure
end

helpers.describe("physical context refusals", function()
	helpers.it("needs a positive integer capacity and a formatter", function()
		for _, capacity in ipairs({ 0, 1.5, "3" }) do
			raises("Invalid physical context capacity", Context.new, capacity, tostring)
		end
		raises("Missing physical context timestamp formatter", Context.new, 1, nil)
		Context.new(1, tostring).observe(0, { allowed = false })
	end)

	helpers.it("names a malformed observation and retires on it", function()
		local nan = 0 / 0
		for _, case in ipairs({
			{ "Missing physical privacy decision", "private" }, { "Missing physical privacy decision", { allowed = 1 } },
			{ "Missing physical context application", { allowed = true, app = "", epoch = 1 } },
			{ "Missing physical context application", { allowed = true, app = 7, epoch = 1 } },
			{ "Invalid physical context wall clock", { allowed = true, app = "Editor", epoch = "1" } },
			{ "Invalid physical context wall clock", { allowed = true, app = "Editor", epoch = nan } },
			{ "Invalid physical context wall clock", { allowed = true, app = "Editor", epoch = math.huge } },
			{ "Invalid physical context wall clock", { allowed = true, app = "Editor", epoch = -math.huge } },
		}) do
			local context = Context.new(2, tostring)
			context.observe(1, { allowed = false })
			raises(case[1], context.observe, 2, case[2])
			raises("Physical context owner is retired", context.resolve, 1)
			raises("Physical context owner is retired", context.observe, 3, { allowed = false })
		end
	end)

	helpers.it("names a formatter that gives no instant", function()
		for _, answer in ipairs({ "", 12 }) do
			local context = Context.new(1, function() return answer end)
			context.observe(1, { allowed = true, app = "Editor", epoch = 1 })
			raises("Invalid physical context formatted timestamp", context.resolve, 1)
			raises("Invalid physical context formatted timestamp", context.resolve_interval, 1, 2)
		end
	end)

	helpers.it("hands on the formatter's own failure unchanged", function()
		for _, failure in ipairs({ "no clock", { reason = "no clock" } }) do
			local context = Context.new(1, function() error(failure, 0) end)
			context.observe(1, { allowed = true, app = "Editor", epoch = 1 })
			local ok, received = pcall(context.resolve_interval, 1, 2)
			helpers.assert_eq({ ok, received == failure }, { false, true })
		end
	end)

	helpers.it("refuses an instant that no host clock gives", function()
		for _, instant in ipairs({ -1, 1.5, "1" }) do
			local context = Context.new(2, tostring)
			raises("Invalid physical context timestamp", context.observe, instant, { allowed = false })
			context = Context.new(2, tostring)
			context.observe(0, { allowed = false })
			raises("Invalid physical context timestamp", context.resolve, instant)
		end
	end)

	helpers.it("points a reentered resolution at the formatter that did it", function()
		local context, received
		local reenter = assert(load("(...).resolve_interval(1, 2)", "@reentrant_formatter.lua"))
		context = Context.new(1, function()
			local _, failure = pcall(function() reenter(context) end)
			received = failure
			return "now"
		end)
		context.observe(1, { allowed = true, app = "Editor", epoch = 1 })
		raises("revoked during formatting", context.resolve_interval, 1, 2)
		helpers.assert_eq(received, "reentrant_formatter.lua:1: Physical context interval resolution reentered")
	end)

	helpers.it("finds the observation in force among many", function()
		local context = Context.new(8, tostring)
		for index = 1, 7 do context.observe(index * 10, { allowed = true, app = "App" .. index, epoch = index }) end
		for index = 1, 7 do
			helpers.assert_eq(context.resolve(index * 10).app, "App" .. index)
			helpers.assert_eq(context.resolve(index * 10 + 9).app, "App" .. index)
		end
	end)
end)
