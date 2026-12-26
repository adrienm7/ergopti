--- tests/unit/metrics/engine/physical/test_refusal_reasons.lua

--- What the accounting policy, baseline, clock and context answer when they
--- refuse: the reason a caller reads, and the warning left for the log.
local helpers = require("tests.helpers")
local Baseline = require("metrics.engine.capture.physical_baseline")
local Clock = require("metrics.engine.capture.physical_clock")
local Context = require("metrics.engine.capture.physical_context")

local OWNER = "physical-capture"

--- Asserts that a call raises an error containing every fragment.
local function raises(callback, ...)
	local ok, failure = pcall(callback)
	helpers.assert_eq(ok, false, "the call must raise")
	for _, fragment in ipairs({ ... }) do
		helpers.assert_true(tostring(failure):find(fragment, 1, true) ~= nil, tostring(failure))
	end
end

--- Loads a fresh accounting policy whose warnings are recorded.
local function with_mode(callback)
	helpers.with_fresh_modules({ "metrics.engine.capture.physical_accounting_mode",
		"core.logger.engine.logger" }, function()
		local warnings = {}
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, message, ...) warnings[#warnings + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		callback(require("metrics.engine.capture.physical_accounting_mode"), warnings)
	end)
end

helpers.describe("physical accounting refusal reasons", function()
	helpers.it("names both owners when another one asks for a transition", function()
		with_mode(function(mode)
			mode.select_stream(OWNER)
			raises(function() mode.release("intruder") end, "intruder", "while '" .. OWNER .. "'")
		end)
	end)

	helpers.it("refuses to end a capture that has no identity", function()
		with_mode(function(mode)
			mode.select_stream(OWNER)
			raises(function() mode.interrupt(OWNER, nil) end, "capture must be a non-empty string")
			helpers.assert_eq(mode.credit_source(), mode.SOURCE_GAP)
		end)
	end)

	helpers.it("warns when coverage is refused and when a capture ends", function()
		with_mode(function(mode, warnings)
			mode.select_stream(OWNER)
			mode.admit(OWNER, "capture-7", "fixture_only")
			helpers.assert_eq(#warnings, 1)
			helpers.assert_true(warnings[1]:find("fixture_only", 1, true) ~= nil, warnings[1])
			mode.admit(OWNER, "capture-8", mode.COMPLETE_COVERAGE)
			mode.interrupt(OWNER, "capture-8")
			helpers.assert_eq(#warnings, 2)
			helpers.assert_true(warnings[2]:find("capture-8", 1, true) ~= nil, warnings[2])
		end)
	end)
end)

helpers.describe("physical baseline refusals", function()
	local DEVICE = "7"

	--- Builds a one-page baseline and its owner.
	local function paged(rows)
		local owner = Baseline.new({ version = Baseline.VERSION, boundary = "200", rows = #rows })
		return owner, { version = 1, kind = "baseline", coverage = "fixture_only", incarnation = "fixture",
			lease = "1", boundary = "200", offset = 0, next = #rows, total = #rows, complete = true, rows = rows }
	end

	helpers.it("refuses a second device while the first one is still missing keys", function()
		local owner, page = paged({
			{ kind = "device", device = DEVICE, keyboard = true, keyboard_type = "ansi", elements = 2 },
			{ kind = "device", device = "8", keyboard = false, keyboard_type = "none", elements = 0 },
		})
		raises(function() owner.accept(page) end, "Incomplete physical baseline device")
	end)

	helpers.it("answers that it failed once a page was refused", function()
		local owner, page = paged({
			{ kind = "device", device = DEVICE, keyboard = true, keyboard_type = "ansi", elements = 1 } })
		page.boundary = "100"
		raises(function() owner.accept(page) end, "boundary changed")
		raises(function() owner.accept(page) end, "baseline is failed")
	end)
end)

helpers.describe("physical clock and context refusals", function()
	helpers.it("names a foreign clock domain", function()
		raises(function() Clock.new({ version = 1, domain = "wall", numer = 1, denom = 1 }) end,
			"Invalid physical clock domain")
	end)

	helpers.it("names a permitted observation without an application", function()
		raises(function() Context.new(2, tostring).observe(1, { allowed = true, epoch = 1 }) end,
			"Missing physical context application")
	end)

	helpers.it("names a hold resolution that reenters itself", function()
		local context, nested
		context = Context.new(2, function()
			nested = { pcall(context.resolve_interval, 1, 2) }
			return "now"
		end)
		context.observe(1, { allowed = true, app = "Editor", epoch = 1 })
		helpers.assert_eq(pcall(context.resolve_interval, 1, 2), false)
		helpers.assert_eq(nested[1], false)
		helpers.assert_true(tostring(nested[2]):find("reentered", 1, true) ~= nil, tostring(nested[2]))
	end)
end)
