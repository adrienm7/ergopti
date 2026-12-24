--- tests/unit/core/text/engine/toml/test_timed_reader.lua

--- ==============================================================================
--- MODULE: Timed TOML Reader Tests
--- DESCRIPTION:
--- The Linux reader is the shared one with parse() timed: it answers and fails
--- exactly as the shared reader of the moment does, and records one phase per
--- finished parse, from the instant the parse began.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, SHARED, STATS = "core.text.engine.toml.reader", "core.text.engine.toml_codec.reader", "metrics.engine.perf.phase_stats"

--- Runs a case over a private reader with a recorded phase clock.
--- @param body function Called with (reader, events, set_shared).
local function with_reader(body)
	local restore, events, instant = helpers.keep_loaded({ MODULE, SHARED, STATS }), {}, 40
	package.loaded[STATS] = {
		now = function() instant = instant + 1; events[#events + 1] = "now " .. instant; return instant end,
		stop = function(phase, started) events[#events + 1] = "stop " .. phase .. " " .. tostring(started) end,
	}
	local ok, failure = pcall(function()
		package.loaded[MODULE] = nil
		body(require(MODULE), events, function(shared) package.loaded[SHARED] = shared end)
	end)
	restore()
	if not ok then error(failure, 0) end
end

helpers.describe("timed TOML reader", function()
	helpers.it("answers the shared parse, document and commitment, inside one toml.parse phase", function()
		with_reader(function(reader, events, set_shared)
			for _, committed in ipairs({ true, false }) do
				local document = {}
				set_shared({ parse = function(path) events[#events + 1] = "parse " .. path; return document, committed end })
				local answered, verdict = reader.parse("/a.toml")
				helpers.assert_eq(answered == document, true)
				helpers.assert_eq(verdict, committed)
			end
			helpers.assert_eq(events, {
				"now 41", "parse /a.toml", "stop toml.parse 41", "now 42", "parse /a.toml", "stop toml.parse 42",
			})
		end)
	end)

	helpers.it("lets a parse failure reach the caller unchanged and records no phase for it", function()
		with_reader(function(reader, events, set_shared)
			local failure = { code = "torn file" }
			set_shared({ parse = function() error(failure, 0) end })
			local ok, raised = pcall(reader.parse, "/a.toml")
			helpers.assert_eq({ ok, raised == failure }, { false, true })
			helpers.assert_eq(events, { "now 41" })
		end)
	end)

	helpers.it("resolves every other function on the shared reader of the moment", function()
		with_reader(function(reader, _, set_shared)
			local first, second = function() end, function() end
			set_shared({ parse_text = first })
			helpers.assert_eq(reader.parse_text == first, true)
			set_shared({ parse_text = second })
			helpers.assert_eq(reader.parse_text == second, true, "a replaced reader is honoured")
			helpers.assert_eq(reader.no_such_function, nil)
		end)
	end)
end)
