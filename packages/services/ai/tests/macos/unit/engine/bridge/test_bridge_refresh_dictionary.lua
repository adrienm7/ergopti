--- tests/unit/ai/engine/bridge/test_bridge_refresh_dictionary.lua

--- ==============================================================================
--- MODULE: Dictionary completion offered by the preview refresh
--- DESCRIPTION:
--- A keystroke no hotstring claims may be completed from the dictionary. The
--- offer waits for the eventtap callback to return, gives way to anything newer
--- or already shown, and hands the accepted word to the expander.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")

local SUGGESTION = { word = "hel", output = "hello", erase = 3, suffix = "lo", language = "en" }

--- A world whose dictionary completes the word being typed.
local function offering(fields)
	local options = { completion_wanted = true, completion = SUGGESTION }
	for name, value in pairs(fields or {}) do options[name] = value end
	return options
end


helpers.describe("dictionary completion: the offer", function()
	helpers.it("shows the completion after the callback and types it once accepted", function()
		Fixture.with(offering(), function(world)
			world.type("hel")
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(world.deferred[1].label, "local text offer")
			helpers.assert_eq(#world.completions, 0, "the dictionary is not read inside the eventtap callback")
			world.drain_deferred()
			helpers.assert_eq(world.completions, { { buffer = "hel", at_word_start = true } })
			helpers.assert_eq(world.count("show_local_suggestion"), 1)
			local call = world.calls[#world.calls]
			helpers.assert_eq(call[1], "hello")
			helpers.assert_eq(#world.applied, 0)
			world.apply_result = "typed"
			helpers.assert_eq(call[2](), "typed", "the acceptance answers what the expander answered")
			helpers.assert_eq(#world.applied, 1)
			helpers.assert_true(world.applied[1].completion == SUGGESTION)
			helpers.assert_eq(world.applied[1].buffer, "hel")
			helpers.assert_eq(world.logged("warn", ""), {})
			helpers.assert_eq(world.logged("error", ""), {})
		end)
	end)

	helpers.it("tells the dictionary when the buffer does not start on a word boundary", function()
		Fixture.with(offering({ state = { start_is_word_boundary = false } }), function(world)
			world.type("hel")
			world.drain_deferred()
			helpers.assert_eq(world.completions, { { buffer = "hel", at_word_start = false } })
		end)
	end)

	helpers.it("defers nothing while the completion is switched off", function()
		Fixture.with(offering({ completion_wanted = false }), function(world)
			world.type("hel")
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(world.logged("error", ""), {})
		end)
	end)

	helpers.it("still completes words with the AI and both previews off", function()
		Fixture.with(offering({ keymap = { preview_star_enabled = false, preview_autocorrect_enabled = false } }),
			function(world)
				world.type("hel")
				world.drain_deferred()
				helpers.assert_eq(world.count("show_local_suggestion"), 1)
			end)
	end)

	helpers.it("offers nothing for an empty buffer", function()
		for _, previews in ipairs({ true, false }) do
			Fixture.with(offering({ keymap = { preview_star_enabled = previews,
				preview_autocorrect_enabled = previews } }), function(world)
				world.type("")
				helpers.assert_eq(#world.deferred, 0)
			end)
		end
	end)

	helpers.it("offers nothing when the previous surface could not be reset", function()
		for _, previews in ipairs({ true, false }) do
			Fixture.with(offering({ engine = { reset = false }, keymap = { preview_star_enabled = previews,
				preview_autocorrect_enabled = previews } }), function(world)
				world.type("hel")
				helpers.assert_eq(world.count("reset"), 1)
				helpers.assert_eq(#world.deferred, 0)
			end)
		end
	end)

	helpers.it("leaves the word to a matching hotstring", function()
		Fixture.with(offering({ resolution = Fixture.ledger({ Fixture.action("star", "hello") }) }), function(world)
			world.type("hel")
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)
end)


helpers.describe("dictionary completion: an offer overtaken before it runs", function()
	local OVERTAKEN = {
		{ name = "the predictions were reset", change = function(world) world.bridge.reset_predictions() end },
		{ name = "the text changed", change = function(world) world.state.buffer = "help" end },
		{ name = "the runtime was quarantined", change = function(world) world.epoch = {} end },
		{ name = "something is already on screen", change = function(world) world.visible = true end },
	}
	for _, case in ipairs(OVERTAKEN) do
		helpers.it("is dropped unread when " .. case.name, function()
			Fixture.with(offering(), function(world)
				world.type("hel")
				case.change(world)
				world.drain_deferred()
				helpers.assert_eq(#world.completions, 0)
				helpers.assert_eq(world.count("show_local_suggestion"), 0)
			end)
		end)
	end

	helpers.it("shows nothing when the dictionary knows no completion", function()
		Fixture.with({ completion_wanted = true }, function(world)
			world.type("hel")
			world.drain_deferred()
			helpers.assert_eq(#world.completions, 1)
			helpers.assert_eq(world.count("show_local_suggestion"), 0)
			helpers.assert_eq(world.logged("warn", ""), {})
		end)
	end)
end)


helpers.describe("dictionary completion: refusals are reported", function()
	helpers.it("warns when the engine did not show the word", function()
		Fixture.with(offering({ engine = { show_local_suggestion = false } }), function(world)
			world.type("hel")
			world.drain_deferred()
			helpers.assert_eq(world.logged("warn", ""), { "The driver's own text was not shown." })
		end)
	end)

	helpers.it("logs a deferral the runloop refused", function()
		Fixture.with(offering({ deferral = false }), function(world)
			world.type("hel")
			helpers.assert_eq(world.logged("error", ""), { "The driver's own text could not be scheduled: false." })
		end)
	end)

	helpers.it("contains and logs a deferral that raises", function()
		Fixture.with(offering({ deferral = function() error("queue closed", 0) end }), function(world)
			world.type("hel")
			local errors = world.logged("error", "The driver's own text could not be scheduled: queue closed")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "traceback")
		end)
	end)
end)


helpers.describe("the result of a typed sum: the offer", function()
	helpers.it("is shown before any completion, even with the dictionary off", function()
		for _, wanted in ipairs({ true, false }) do
			local sum = { output = "42" }
			Fixture.with(offering({ completion_wanted = wanted, sum = sum }), function(world)
				world.type("12+30=")
				world.drain_deferred()
				helpers.assert_eq(#world.completions, 0)
				local call = world.calls[#world.calls]
				helpers.assert_eq({ call.name, call[1] }, { "show_local_suggestion", "42" })
				world.apply_result = true
				helpers.assert_eq(call[2](), true)
				helpers.assert_true(world.applied[1].sum == sum)
			end)
		end
	end)
end)

return true
