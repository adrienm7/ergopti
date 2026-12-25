--- tests/unit/diagnostics/adapters/test_metadata_command_stats_behaviour.lua

--- ==============================================================================
--- MODULE: Synchronous Metadata Command Counter
--- DESCRIPTION:
--- The count and milliseconds the slow-save reports read, with and without a
--- host clock.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.adapters.metadata_command_stats"

--- Runs `body` with a fresh counter and restores the host global afterwards.
local function with_counter(body)
	local previous_hs = _G.hs
	local ok, err = pcall(helpers.with_fresh_modules, { MODULE }, function()
		body(require(MODULE))
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- A host whose monotonic clock answers `now`.
local function host(now)
	return { timer = { absoluteTime = function() return now end } }
end

helpers.describe("metadata command counter", function()
	helpers.it("starts at zero and reads the host's nanoseconds", function()
		with_counter(function(Stats)
			helpers.assert_eq({ Stats.snapshot() }, { 0, 0 })
			_G.hs = host(123)
			helpers.assert_eq(Stats.clock(), 123)
		end)
	end)

	helpers.it("answers no time on a host without a usable clock", function()
		with_counter(function(Stats)
			for _, candidate in ipairs({ false, "hs", {}, { timer = 1 }, { timer = {} },
				{ timer = { absoluteTime = 5 } } }) do
				_G.hs = candidate
				helpers.assert_nil(Stats.clock())
			end
			_G.hs = nil
			helpers.assert_nil(Stats.clock())
		end)
	end)

	helpers.it("accumulates each command and its elapsed milliseconds", function()
		with_counter(function(Stats)
			_G.hs = host(5000000)
			Stats.record(2000000)
			helpers.assert_eq({ Stats.snapshot() }, { 1, 3 })
			Stats.record(4500000)
			helpers.assert_eq({ Stats.snapshot() }, { 2, 3.5 })
		end)
	end)

	helpers.it("counts an untimed command without charging it", function()
		with_counter(function(Stats)
			_G.hs = host(5000000)
			Stats.record(nil)
			helpers.assert_eq({ Stats.snapshot() }, { 1, 0 })
			_G.hs = nil
			Stats.record(1000000)
			helpers.assert_eq({ Stats.snapshot() }, { 2, 0 })
		end)
	end)
end)
