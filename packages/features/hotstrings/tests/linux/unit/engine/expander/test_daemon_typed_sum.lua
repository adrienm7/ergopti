--- tests/unit/hotstrings/engine/expander/test_daemon_typed_sum.lua

--- ==============================================================================
--- MODULE: Typed Sums In The Running Daemon
--- DESCRIPTION:
--- What the booted daemon types when « = » ends a sum (hotstrings.typed_sums):
--- nothing when the setting is off, the result after it when it writes itself,
--- and otherwise a tooltip whose text a bare Tab types; each time through the
--- ordinary injector, its field admission and its Backspace undo.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

--- Runs a case on a booted daemon in a text editor.
--- @param facts table World facts; `mode_of_sums` and `mode_of_units` are the settings, `language` names the
---   typography language.
--- @param body function(world)
local function with_sums(facts, body)
	facts.foreground = { appId = "gedit", windowTitle = "notes" }
	local language = facts.language or "fr"
	facts.prepare = function(world)
		Optional.with({ "lifecycle", "overlay" })(world)
		local overlay = world.optional["core.ui.ui.tooltip.llm"]
		overlay.show = function(candidates) world.shown = candidates; return true end
		overlay.shows = function(candidates) return world.shown ~= nil and rawequal(world.shown, candidates) end
		overlay.is_showing = function() return world.shown ~= nil end
		overlay.hide = function() world.shown = nil; return true end
		-- Typography is off: the sum only asks for its language.
		package.loaded["hotstrings.engine.dynamic.typography.layer"].typed = function() return nil end
		package.loaded["hotstrings.engine.dynamic.typography.typography_settings"].current = function()
			return { language = language }
		end
	end
	World.ready(facts, function(world)
		assert(require("hotstrings.engine.word_reset").adopt_configuration({
			hotstrings = { typed_sums = facts.mode_of_sums or "off", quick_units = facts.mode_of_units or "off",
				quick_currencies = facts.mode_of_currencies or "off",
				quick_times = facts.mode_of_times or "off",
				quick_dates = facts.mode_of_dates or "off",
				quick_numbers = facts.mode_of_numbers or "off" } }))
		body(world)
	end)
end

--- What a text shows on a fresh daemon.
local function typed(text, facts)
	local shown
	with_sums(facts, function(world)
		world.type(text)
		shown = world.screen
	end)
	return shown
end

helpers.describe("typed sums in the daemon", function()
	helpers.it("types nothing when the setting is off", function()
		with_sums({}, function(world)
			world.type("12 + 30 =")
			helpers.assert_eq(world.screen, "12 + 30 =")
			helpers.assert_eq(#world.injected, 0, "no output")
		end)
	end)

	helpers.it("types the result after « = » when it is on, after the same space", function()
		helpers.assert_eq(typed("12 + 30 =", { mode_of_sums = "write" }), "12 + 30 = 42")
		helpers.assert_eq(typed("12+30=", { mode_of_sums = "write" }), "12+30=42")
	end)

	helpers.it("parts the decimals as the typography language writes them", function()
		helpers.assert_eq(typed("10/4=", { mode_of_sums = "write", language = "fr" }), "10/4=2,5")
		helpers.assert_eq(typed("10/4=", { mode_of_sums = "write", language = "en" }), "10/4=2.5")
	end)

	helpers.it("answers a question about units by its own setting", function()
		local UNITS = { mode_of_units = "write", language = "fr" }
		helpers.assert_eq(typed("10 km en miles =", UNITS), "10 km en miles = 6,21371 mi")
		helpers.assert_eq(typed("12 + 30 =", UNITS), "12 + 30 =", "the sums stay off")
		helpers.assert_eq(typed("10 km en miles =", { mode_of_sums = "write", language = "fr" }), "10 km en miles =")
		helpers.assert_eq(typed("10 km en miles =", { mode_of_units = "offer", language = "fr" }), "10 km en miles =")
	end)

	helpers.it("types nothing after what is no sum", function()
		with_sums({ mode_of_sums = "write" }, function(world)
			world.type("a = 12 = f(2)+3 =")
			helpers.assert_eq(#world.injected, 0, "no output")
		end)
	end)

	helpers.it("keeps the result in the word buffer and records no hotstring use", function()
		with_sums({ mode_of_sums = "write" }, function(world)
			world.type("2+3*4=")
			helpers.assert_eq(world.engine:current_buffer(), "2+3*4=14")
			helpers.assert_eq(#world.injected, 1, "one burst")
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)

	helpers.it("types nothing in a field nobody could read nor where hotstrings are off", function()
		helpers.assert_eq(typed("12+30=", { mode_of_sums = "write", mode = "window" }), "12+30=")
		helpers.assert_eq(typed("12+30=", { mode_of_sums = "write", hotstrings_on = false }), "12+30=")
	end)

	helpers.it("is undone by an immediate Backspace, which gives the sum back", function()
		with_sums({ mode_of_sums = "write" }, function(world)
			world.type("12 + 30 =")
			world.backspace()
			helpers.assert_eq(world.screen, "12 + 30 =")
			helpers.assert_eq(world.engine:current_buffer(), "12 + 30 =")
		end)
	end)
end)

--- Presses the key that takes an offer.
--- @return boolean consumed
local function tab(world, mods) return world.cb.onConsume({ code = 15, mods = mods or {} }) == true end

helpers.describe("the result of a sum, offered by the daemon", function()
	local OFFER = { mode_of_sums = "offer" }
	local function offering(facts)
		local all = {}
		for _, given in ipairs({ OFFER, facts or {} }) do
			for name, value in pairs(given) do all[name] = value end
		end
		return all
	end

	helpers.it("shows the result, types nothing, and Tab types it once", function()
		with_sums(offering(), function(world)
			world.type("12 + 30 =")
			helpers.assert_eq(#world.injected, 0, "nothing is typed by itself")
			helpers.assert_eq(world.shown[1].to_type, "42", "without the space it is typed with")
			helpers.assert_true(tab(world), "Tab does not reach the application")
			helpers.assert_eq(world.screen, "12 + 30 = 42")
			helpers.assert_eq(world.engine:current_buffer(), "12 + 30 = 42")
			helpers.assert_eq(world.shown, nil)
			helpers.assert_eq(tab(world), false, "the next Tab is an ordinary one")
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)

	helpers.it("gives the sum back when Backspace follows the Tab", function()
		with_sums(offering(), function(world)
			world.type("12+30=")
			tab(world)
			helpers.assert_eq(world.screen, "12+30=42")
			world.backspace()
			helpers.assert_eq(world.screen, "12+30=")
			helpers.assert_eq(world.engine:current_buffer(), "12+30=")
		end)
	end)

	helpers.it("lets it go at the next key, at a control key and leaves a Tab with a modifier alone", function()
		for _, leave in ipairs({
			function(world) world.type("x") end,
			function(world) world.control("left") end,
			function(world) world.backspace() end,
		}) do
			with_sums(offering(), function(world)
				world.type("12+30=")
				helpers.assert_eq(tab(world, { shift = true }), false)
				helpers.assert_true(world.shown ~= nil)
				leave(world)
				helpers.assert_eq(world.shown, nil)
				helpers.assert_eq(tab(world), false)
				helpers.assert_eq(#world.injected, 0)
			end)
		end
	end)

	helpers.it("shows nothing after what is no sum nor in a field nobody could read", function()
		for text, facts in pairs({ ["f(2)+3 ="] = {}, ["12+30="] = { mode = "window" } }) do
			with_sums(offering(facts), function(world)
				world.type(text)
				helpers.assert_eq(world.shown, nil, text)
			end)
		end
	end)
end)
