--- tests/unit/metrics/engine/physical/test_stream_refusals.lua

--- ==============================================================================
--- MODULE: Physical Stream Refusals
--- DESCRIPTION:
--- Exact answers of the wire validators, the loss envelope, the retained privacy
--- history and the accounting owner checks.
--- ==============================================================================

local helpers = require("tests.helpers")
local Wire = require("metrics.engine.capture.physical_wire")
local Protocol = require("metrics.engine.capture.physical_protocol")
local Context = require("metrics.engine.capture.physical_context")

local function refused(call, fragment)
	local ok, failure = pcall(call)
	helpers.assert_eq(ok, false, "expected a refusal: " .. tostring(fragment))
	if fragment then helpers.assert_true(tostring(failure):find(fragment, 1, true) ~= nil, tostring(failure)) end
	return failure
end

local IDENTITY = { incarnation = "i", lease = "1", coverage = "fixture_only" }

local function loss(reason)
	return { version = 1, kind = "lost", coverage = "fixture_only", incarnation = "i", lease = "1", reason = reason }
end

helpers.describe("physical wire values", function()
	helpers.it("orders decimals by magnitude, not by spelling", function()
		helpers.assert_eq(Wire.less("9", "10"), true)
		helpers.assert_eq(Wire.less("10", "9"), false)
		helpers.assert_eq(Wire.less("10", "10"), false)
		helpers.assert_eq(Wire.less("19", "21"), true)
		helpers.assert_eq(Wire.successor("1299"), "1300")
		helpers.assert_eq(Wire.successor("8"), "9")
	end)

	helpers.it("accepts integers at both bounds only", function()
		helpers.assert_eq(Wire.integer(2, 2, 4), 2)
		helpers.assert_eq(Wire.integer(4, 2, 4), 4)
		for _, value in ipairs({ 1, 5, 2.5, "3" }) do refused(function() Wire.integer(value, 2, 4) end) end
	end)

	helpers.it("requires exactly the named fields", function()
		Wire.fields({ a = false }, { "a" })
		refused(function() Wire.fields({}, { "a" }) end, "Missing physical field")
		refused(function() Wire.fields({ a = 1, b = 2 }, { "a" }) end, "Unexpected physical field")
		refused(function() Wire.fields("a", {}) end, "Invalid physical object")
	end)

	helpers.it("accepts dense arrays within bounds only", function()
		helpers.assert_eq(Wire.array({ 1, 2 }, 2, 2), 2)
		for _, value in ipairs({ {}, { 1, 2, 3 }, { 1, x = 2 }, "ab" }) do
			refused(function() Wire.array(value, 1, 2) end)
		end
	end)
end)

helpers.describe("physical loss envelope", function()
	helpers.it("types each known reason as a loss and nothing else", function()
		for _, reason in ipairs({ "overflow", "sequence_exhausted", "interrupted" }) do
			local failure = refused(function() Protocol.loss(loss(reason), IDENTITY) end)
			helpers.assert_eq(Protocol.is_loss(failure), true)
			helpers.assert_eq(Protocol.is_unavailable(failure), false)
			helpers.assert_eq(tostring(failure), "Physical stream lost: " .. reason)
		end
		helpers.assert_eq(Protocol.is_loss("Physical stream lost: overflow"), false)
	end)

	helpers.it("refuses a foreign or unknown loss without typing it", function()
		for field, value in pairs({ kind = "batch", coverage = "complete", incarnation = "j",
			lease = "2", reason = "tired", version = 2 }) do
			local frame = loss("overflow")
			frame[field] = value
			local failure = refused(function() Protocol.loss(frame, IDENTITY) end)
			helpers.assert_eq(Protocol.is_loss(failure), false, field)
		end
	end)

	helpers.it("types an unsupported version as unavailable and a bad one as malformed", function()
		local failure = refused(function() Protocol.require_version("opening", 2, 1) end)
		helpers.assert_eq(Protocol.is_unavailable(failure), true)
		helpers.assert_eq({ failure.code, failure.expected, failure.received },
			{ "unsupported_opening_version", 1, 2 })
		for _, value in ipairs({ 0, -1, 1.5, "1" }) do
			local bad = refused(function() Protocol.require_version("opening", value, 1) end,
				"Invalid physical opening version")
			helpers.assert_eq(Protocol.is_unavailable(bad), false)
		end
		Protocol.require_version("opening", 1, 1)
	end)
end)

helpers.describe("physical context history", function()
	helpers.it("needs a positive whole capacity", function()
		for _, capacity in ipairs({ 0, -1, 1.5, "1" }) do
			refused(function() Context.new(capacity, tostring) end, "capacity")
		end
	end)

	helpers.it("refuses an observation without a complete decision and then retires", function()
		for _, context in ipairs({
			{ allowed = 1 }, { allowed = true, epoch = 1 }, { allowed = true, app = "", epoch = 1 },
			{ allowed = true, app = "App" }, { allowed = true, app = "App", epoch = 0 / 0 },
			{ allowed = true, app = "App", epoch = math.huge }, { allowed = true, app = "App", epoch = -math.huge },
		}) do
			local owner = Context.new(2, tostring)
			refused(function() owner.observe(1, context) end)
			refused(function() owner.resolve(1) end, "retired")
		end
	end)

	helpers.it("refuses a formatter that yields no timestamp", function()
		for _, formatted in ipairs({ "", 5 }) do
			local owner = Context.new(1, function() return formatted end)
			owner.observe(0, { allowed = true, app = "App", epoch = 1 })
			refused(function() owner.resolve(0) end, "formatted timestamp")
		end
	end)
end)

helpers.describe("physical accounting owner checks", function()
	helpers.it("names the owner and capture it needs", function()
		local mode = require("metrics.engine.capture.physical_accounting_mode")
		for _, owner in ipairs({ "", 1 }) do
			refused(function() mode.admit(owner, "c", "complete") end, "owner must be a non-empty string")
			refused(function() mode.select_stream(owner) end, "owner must be a non-empty string")
		end
		refused(function() mode.interrupt("o", "c") end, "without a selected stream")
		helpers.assert_eq(mode.credit_source(), mode.SOURCE_LEGACY)
	end)
end)
