--- tests/unit/metrics/engine/physical/test_named_refusals.lua

--- What the clock, the stream protocol and the media ports say when they
--- refuse an input: a failure in the log must name what was wrong with it.
local helpers = require("tests.helpers")
local Clock = require("metrics.engine.capture.physical_clock")
local Protocol = require("metrics.engine.capture.physical_protocol")

local IDENTITY = { coverage = "complete", incarnation = "fixture", lease = "7" }

--- Asserts that a call raises an error containing the fragment, and answers it.
local function raises(fragment, callback, ...)
	local ok, failure = pcall(callback, ...)
	helpers.assert_eq(ok, false, "the call must raise")
	helpers.assert_contains(tostring(failure), fragment)
	return failure
end

local function timebase(numer, denom)
	return { version = 1, domain = "mach_absolute_time", numer = numer, denom = denom }
end

local function lost(changes)
	local frame = { version = Protocol.OPENING_VERSION, kind = "lost", coverage = IDENTITY.coverage,
		incarnation = IDENTITY.incarnation, lease = IDENTITY.lease, reason = "overflow" }
	for name, value in pairs(changes) do frame[name] = value end
	return frame
end

helpers.describe("physical clock named refusals", function()
	helpers.it("tells an invalid scale from a missing one", function()
		raises("Invalid physical clock timebase", Clock.new, timebase(0, 1))
		raises("Missing physical clock timebase", Clock.new, timebase(1, nil))
		raises("Missing physical clock timebase", Clock.new, timebase(nil, 1))
	end)

	helpers.it("answers integer nanoseconds for a scale received as whole floats", function()
		local convert = Clock.new(timebase(125.0, 3.0))
		helpers.assert_eq(convert("24"), 1000)
		helpers.assert_eq(math.type(convert("24")), "integer")
	end)

	helpers.it("refuses ticks above 64 bits even when their scaled value would fit", function()
		local convert = Clock.new(timebase(1, 3))
		helpers.assert_eq(convert("18446744073709551615"), 6148914691236517205)
		raises("Invalid physical clock timestamp", convert, "18446744073709551616")
		raises("Invalid physical clock timestamp", convert, "100000000000000000000")
	end)

	helpers.it("says that a converted time exceeds the host range", function()
		local convert = Clock.new(timebase(1, 1))
		raises("exceeds host integer range", convert, "9223372036854775808")
		raises("exceeds host integer range", convert, "10000000000000000000")
	end)
end)

helpers.describe("physical protocol named refusals", function()
	helpers.it("names the loss envelope when its version is unknown", function()
		local newer = Protocol.OPENING_VERSION + 1
		local failure = raises("Unsupported physical loss version", Protocol.loss,
			lost({ version = newer }), IDENTITY)
		helpers.assert_eq(failure.code, "unsupported_loss_version")
		helpers.assert_eq(failure.received, newer)
		raises("Invalid physical loss version", Protocol.loss, lost({ version = 0 }), IDENTITY)
	end)

	helpers.it("tells a foreign loss from an unknown reason", function()
		raises("Physical loss identity was refused", Protocol.loss, lost({ lease = "8" }), IDENTITY)
		raises("Unknown physical loss reason", Protocol.loss, lost({ reason = "bored" }), IDENTITY)
	end)
end)

helpers.describe("physical media port named refusals", function()
	helpers.it("names the port that a dependency lacks", function()
		helpers.with_fresh_modules({ "metrics.engine.capture.physical_media_metrics",
			"metrics.engine.aggregator.core", "metrics.engine.journal.log_manager" }, function()
			local policy = { resolve_hid = print }
			package.loaded["metrics.engine.aggregator.core"] = { media_policy = function() return policy end }
			package.loaded["metrics.engine.journal.log_manager"] = {}
			local new = require("metrics.engine.capture.physical_media_metrics").new
			raises("Missing prepared physical media port: is_known", new)
			policy.is_known = print
			raises("Missing prepared physical media port: log_physical_media", new)
		end)
	end)
end)
