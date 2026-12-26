--- tests/unit/ai/engine/bridge/test_bridge_refresh_expiry.lua

--- ==============================================================================
--- MODULE: A timed preview row that expires
--- DESCRIPTION:
--- An automatic mapping can run out of time while its row is built, before the
--- deferred draw, or on screen. Each time the refresh asks the expander again
--- when the text is still the same, and only clears the surface when it is not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")

local action, ledger = Fixture.action, Fixture.ledger

--- A resolver whose timed winner lives `remaining` seconds and which takes
--- `took` seconds to answer; every later answer is the star that is left.
local function expiring(remaining, took)
	local mapping = {}
	return function(world)
		return function()
			if #world.resolved > 1 then return ledger({ action("star", "fallback") }) end
			world.now = world.now + (took or 0)
			local winner = action("literal_auto", "timed", mapping, { remaining_delay = remaining })
			return ledger({ winner, action("star", "fallback") }, winner)
		end
	end, mapping
end

local dismissals = Fixture.recorded

--- A world where one suggestion was already shown and the resolver answers next.
local function after_a_suggestion(options, resolver, scenario)
	Fixture.after_a_suggestion(options, function(world)
		world.resolution = resolver(world)
		scenario(world)
	end)
end

local OVERTAKEN = {
	{ name = "the text changed", change = function(world) world.state.buffer = "words" end },
	{ name = "the AI context changed", change = function(world)
		world.state.llm_context_generation = (world.state.llm_context_generation or 0) + 1
	end },
}


helpers.describe("preview expiry: while the rows are built", function()
	helpers.it("draws nothing of the old ledger and resolves again behind the callback", function()
		after_a_suggestion(nil, (expiring(0.25, 0.25)), function(world)
			world.type("word")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(#world.resolved, 1)
			world.tick()
			helpers.assert_eq(world.resolved, { "word", "word" })
			world.tick()
			helpers.assert_eq(#world.draws, 1)
			helpers.assert_eq(world.rows()[1].text, "fallback")
			helpers.assert_eq(world.logged("error", ""), {})
			helpers.assert_eq(world.count("reset"), 2, "one per refresh")
		end)
	end)

	helpers.it("draws the winner while an instant is left", function()
		after_a_suggestion(nil, (expiring(0.25, 0.1875)), function(world)
			world.type("word")
			world.tick()
			helpers.assert_eq(world.rows()[1].text, "timed")
			helpers.assert_eq(world.rows()[1].duration, 0.0625)
		end)
	end)

	helpers.it("drops an expired alternative and keeps the winner", function()
		after_a_suggestion(nil, function(world)
			return function()
				world.now = world.now + 0.25
				local winner = action("literal_auto", "winner", {}, { remaining_delay = 0.75 })
				return ledger({ winner, action("literal_auto", "late", {}, { remaining_delay = 0.25 }) }, winner)
			end
		end, function(world)
			world.timeouts = {}
			world.type("word")
			world.tick()
			helpers.assert_eq(#world.resolved, 1)
			helpers.assert_eq(world.timeouts, { 0.5, 0.5 }, "the expired row does not size the surface")
			helpers.assert_eq(#world.rows(), 1)
			helpers.assert_eq(world.rows()[1].text, "winner")
		end)
	end)
end)


helpers.describe("preview expiry: the second resolution overtaken or raising", function()
	for _, case in ipairs(OVERTAKEN) do
		helpers.it("only clears the surface when " .. case.name, function()
			after_a_suggestion(nil, (expiring(0.25, 0.25)), function(world)
				world.type("word")
				case.change(world)
				world.tick()
				helpers.assert_eq(#world.resolved, 1)
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(dismissals(world), { "dismissed:earlier" })
			end)
		end)
	end

	helpers.it("leaves everything to a newer refresh", function()
		after_a_suggestion(nil, (expiring(0.25, 0.25)), function(world)
			world.type("word")
			world.bridge.reset_predictions(true)
			world.tick()
			helpers.assert_eq(#world.resolved, 1)
			helpers.assert_eq(world.count("reset"), 2)
		end)
	end)

	helpers.it("contains and logs a second resolution that raises", function()
		after_a_suggestion(nil, function(world)
			local first = expiring(0.25, 0.25)(world)
			return function()
				if #world.resolved > 1 then error("registry gone", 0) end
				return first()
			end
		end, function(world)
			world.type("word")
			world.tick()
			local errors = world.logged("error", "Hotstring winner-expiry refresh raised: registry gone")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "traceback")
		end)
	end)
end)


helpers.describe("preview expiry: the second resolution that cannot be scheduled", function()
	helpers.it("closes the surface when the second resolution cannot be scheduled", function()
		for _, case in ipairs({ { refusal = "<handle>", text = "(result: <handle>)" },
			{ refusal = function() error("no runloop", 0) end, text = "(result: no runloop" } }) do
			after_a_suggestion(nil, (expiring(0.25, 0.25)), function(world)
				-- The dismissal is written through the same scheduler: only the
				-- first request is refused.
				local refused = false
				world.timer_refusal = function()
					refused = true
					world.timer_refusal = nil
					if type(case.refusal) == "function" then return case.refusal() end
					return case.refusal
				end
				world.type("word")
				helpers.assert_true(refused)
				local errors = world.logged("error", "Hotstring winner-expiry refresh could not be scheduled")
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], case.text)
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(dismissals(world), { "dismissed:earlier" })
				helpers.assert_eq(#world.draws, 0)
			end)
		end
	end)

	helpers.it("names itself when teardown cannot cancel it", function()
		after_a_suggestion(nil, (expiring(0.25, 0.25)), function(world)
			world.type("word")
			world.cancel_refused = true
			helpers.assert_eq(world.bridge.reset_for_teardown(), false)
			helpers.assert_eq(world.logged("error", ""),
				{ "Deferred prediction timer 'winner-expiry refresh' remains owned: false" })
		end)
	end)

	helpers.it("does not reset a refresh that replaced it while scheduling was refused", function()
		after_a_suggestion(nil, (expiring(0.25, 0.25)), function(world)
			world.timer_refusal = function() world.bridge.reset_predictions(true); return nil end
			world.type("word")
			helpers.assert_eq(world.count("reset"), 2)
		end)
	end)
end)


helpers.describe("preview expiry: between the request and the draw", function()
	helpers.it("resolves again when the winner ran out exactly at the draw", function()
		after_a_suggestion(nil, (expiring(0.25)), function(world)
			world.type("word")
			world.now = world.now + 0.25
			world.tick()
			helpers.assert_eq(#world.draws, 0)
			helpers.assert_eq(world.resolved, { "word", "word" })
			world.tick()
			helpers.assert_eq(world.rows()[1].text, "fallback")
			helpers.assert_eq(world.count("reset"), 2)
		end)
	end)

	for _, case in ipairs(OVERTAKEN) do
		helpers.it("only clears the surface at the draw when " .. case.name, function()
			after_a_suggestion(nil, (expiring(0.25)), function(world)
				world.type("word")
				world.now = world.now + 0.25
				case.change(world)
				world.tick()
				helpers.assert_eq(#world.resolved, 1)
				helpers.assert_eq(#world.draws, 0)
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(dismissals(world), { "dismissed:earlier" })
			end)
		end)
	end

	helpers.it("draws the time that is really left and drops what expired meanwhile", function()
		after_a_suggestion({ llm_enabled = true }, function()
			local winner = action("literal_auto", "winner", {}, { remaining_delay = 0.5 })
			return ledger({ action("literal_auto", "late", {}, { remaining_delay = 0.125 }), winner,
				action("literal_auto", "longer", {}, { remaining_delay = 0.75 }) }, winner)
		end, function(world)
			world.timeouts = {}
			world.type("word")
			world.now = world.now + 0.125
			world.tick()
			helpers.assert_eq(#world.rows(), 2)
			helpers.assert_eq(world.rows()[1].text, "winner")
			helpers.assert_eq(world.rows()[1].duration, 0.375)
			helpers.assert_eq(world.rows()[2].duration, 0.625)
			helpers.assert_eq(world.timeouts, { 0.125, 0.375 })
			helpers.assert_eq(world.armed(), "chain:0.4250/1", "the chain follows the surface that was drawn")
		end)
	end)

	helpers.it("lets a shorter later row size the draw", function()
		after_a_suggestion(nil, function()
			return ledger({ action("literal_auto", "winner", {}, { remaining_delay = 0.5 }),
				action("literal_auto", "short", {}, { remaining_delay = 0.25 }) })
		end, function(world)
			world.type("word")
			world.tick()
			helpers.assert_eq(world.timeouts[#world.timeouts], 0.25)
		end)
	end)
end)


helpers.describe("preview expiry: on screen", function()
	helpers.it("resolves again for the same text, with the old promise already withdrawn", function()
		local resolver, mapping = expiring(0.25)
		after_a_suggestion(nil, resolver, function(world)
			world.type("word")
			world.tick()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(mapping, "word"), true)
			local owned_during_refresh = nil
			world.agent = function()
				owned_during_refresh = world.bridge.owns_visible_magic_action(mapping, "word")
			end
			world.rows()[1].on_expire()
			helpers.assert_eq(owned_during_refresh, false)
			helpers.assert_eq(world.resolved, { "word", "word" })
		end)
	end)

	for _, case in ipairs(OVERTAKEN) do
		helpers.it("dismisses the suggestion when " .. case.name, function()
			after_a_suggestion(nil, (expiring(0.25)), function(world)
				world.type("word")
				world.tick()
				world.tick()
				world.telemetry = {}
				case.change(world)
				world.rows()[1].on_expire()
				helpers.assert_eq(#world.resolved, 1)
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(dismissals(world), { "dismissed:typed" })
			end)
		end)
	end
end)

return true
