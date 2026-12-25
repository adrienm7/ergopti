--- tests/unit/platform/input/synthetic_input/records/test_deferred_diagnostics.lua

--- ==============================================================================
--- MODULE: Synthetic Input Deferred Diagnostics Tests
--- DESCRIPTION:
--- A failure met inside an eventtap callback is logged after the callback has
--- returned, in order, by one timer; a diagnostic that no timer accepts is
--- dropped rather than blocking input or coming back later.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

--- Provokes one error diagnostic: text the native constructor cannot build.
--- @param synthetic table Adapter.
--- @param text string|nil Invalid UTF-8 text.
local function provoke(synthetic, text)
	local batch = synthetic.begin_batch(synthetic.begin("unit.diagnostic", "replacement"))
	assert_eq(synthetic.keyStrokes(batch, text or "\255"), false, "the text is refused")
end

helpers.describe("synthetic input: diagnostics wait for the callback to return", function()
	helpers.it("writes every diagnostic with one timer, in order, on its own channel", function()
		World.run(nil, function(synthetic, fixture)
			local before = fixture.do_after_calls
			provoke(synthetic)
			local carrier = require("platform.input.unicode_carrier")
			carrier.note_physical_key("down", carrier.CARRIER_KEYCODES[1])
			local batch = synthetic.begin_batch(synthetic.begin("unit.moved", "replacement"))
			assert_eq(synthetic.keyStrokes(batch, "abcde"), true, "text moved off a held key")
			carrier.note_physical_key("up", carrier.CARRIER_KEYCODES[1])
			provoke(synthetic)
			assert_eq(#fixture.logs, 0, "nothing is written while the callback runs")
			assert_eq(fixture.do_after_calls - before, 1, "one timer for all of them")
			assert_eq(fixture.timers[#fixture.timers].delay, 0, "it fires as soon as the callback returned")
			World.settle(fixture)
			local levels = {}
			for index, line in ipairs(fixture.lines) do levels[index] = line.level end
			assert_eq(levels, { "error", "debug", "error" }, "each at its level, in order")
			assert_eq(World.logged(fixture, "error") + World.logged(fixture, "debug"), 3,
				"all on the adapter's own channel")
			helpers.assert_true(fixture.logs[2]:find("5", 1, true) ~= nil,
				"the values of the line are kept")
			World.settle(fixture)
			assert_eq(#fixture.logs, 3, "each is written once")
			provoke(synthetic)
			World.settle(fixture)
			assert_eq(#fixture.logs, 4, "a later diagnostic gets its own timer")
		end)
	end)

	helpers.it("writes the others when one line cannot be written", function()
		World.run(nil, function(synthetic, fixture)
			local write, calls = fixture.logger.error, 0
			fixture.logger.error = function(...)
				calls = calls + 1
				if calls == 1 then error("disk full") end
				write(...)
			end
			provoke(synthetic)
			provoke(synthetic)
			World.settle(fixture)
			assert_eq(calls, 2, "both lines were tried")
			assert_eq(World.logged(fixture, "error"), 1, "the second one is written")
		end)
	end)
end)

helpers.describe("synthetic input: diagnostics and refusing timers", function()
	helpers.it("drops what no timer accepts instead of keeping it for later", function()
		for label, refuse in pairs({
			["answers nil"] = function(fixture) fixture.fail_next_do_after = true end,
			raises = function(fixture)
				fixture.options.throw_on_do_after_call = fixture.do_after_calls + 1
			end,
		}) do
			World.run(nil, function(synthetic, fixture)
				refuse(fixture)
				provoke(synthetic)
				World.settle(fixture)
				assert_eq(#fixture.logs, 0, label .. ": the line is dropped")
				provoke(synthetic)
				assert_eq(#fixture.logs, 0, label .. ": the next one is still deferred")
				World.settle(fixture)
				assert_eq(#fixture.logs, 1, label .. ": only the new line is written")
			end)
		end
	end)

	helpers.it("does not wait for a timer that already fired", function()
		World.run(nil, function(synthetic, fixture)
			fixture.options.do_after_synchronous = true
			provoke(synthetic)
			provoke(synthetic)
			assert_eq(#fixture.logs, 2, "each line is written by its own timer")
		end)
	end)

	helpers.it("keeps a line raised while the timer was already writing", function()
		World.run(nil, function(synthetic, fixture)
			fixture.options.do_after_synchronous = true
			local write, nested = fixture.logger.error, false
			fixture.logger.error = function(...)
				write(...)
				if nested then return end
				nested = true
				fixture.options.do_after_synchronous = false
				provoke(synthetic)
			end
			provoke(synthetic)
			assert_eq(#fixture.logs, 1, "the first line")
			World.settle(fixture)
			assert_eq(#fixture.logs, 2, "the line raised meanwhile is not lost")
		end)
	end)
end)
