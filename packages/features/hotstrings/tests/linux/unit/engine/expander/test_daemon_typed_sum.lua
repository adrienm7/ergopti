--- tests/unit/hotstrings/engine/expander/test_daemon_typed_sum.lua

--- ==============================================================================
--- MODULE: Typed Sums In The Running Daemon
--- DESCRIPTION:
--- What the booted daemon types when « = » ends a sum (hotstrings.typed_sums_enabled):
--- nothing when the setting is off, the result after it when it is on, through the
--- ordinary injector, its field admission and its Backspace undo.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

--- Runs a case on a booted daemon in a text editor.
--- @param facts table World facts; `on` turns the setting on, `language` names the
---   typography language.
--- @param body function(world)
local function with_sums(facts, body)
	facts.foreground = { appId = "gedit", windowTitle = "notes" }
	local language = facts.language or "fr"
	facts.prepare = function(world)
		Optional.with({ "lifecycle" })(world)
		-- Typography is off: the sum only asks for its language.
		package.loaded["hotstrings.engine.dynamic.typography.layer"].typed = function() return nil end
		package.loaded["hotstrings.engine.dynamic.typography.typography_settings"].current = function()
			return { language = language }
		end
	end
	World.ready(facts, function(world)
		assert(require("hotstrings.engine.word_reset").adopt_configuration({
			hotstrings = { typed_sums_enabled = facts.on == true } }))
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
		helpers.assert_eq(typed("12 + 30 =", { on = true }), "12 + 30 = 42")
		helpers.assert_eq(typed("12+30=", { on = true }), "12+30=42")
	end)

	helpers.it("parts the decimals as the typography language writes them", function()
		helpers.assert_eq(typed("10/4=", { on = true, language = "fr" }), "10/4=2,5")
		helpers.assert_eq(typed("10/4=", { on = true, language = "en" }), "10/4=2.5")
	end)

	helpers.it("types nothing after what is no sum", function()
		with_sums({ on = true }, function(world)
			world.type("a = 12 = f(2)+3 =")
			helpers.assert_eq(#world.injected, 0, "no output")
		end)
	end)

	helpers.it("keeps the result in the word buffer and records no hotstring use", function()
		with_sums({ on = true }, function(world)
			world.type("2+3*4=")
			helpers.assert_eq(world.engine:current_buffer(), "2+3*4=14")
			helpers.assert_eq(#world.injected, 1, "one burst")
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)

	helpers.it("types nothing in a field nobody could read nor where hotstrings are off", function()
		helpers.assert_eq(typed("12+30=", { on = true, mode = "window" }), "12+30=")
		helpers.assert_eq(typed("12+30=", { on = true, hotstrings_on = false }), "12+30=")
	end)

	helpers.it("is undone by an immediate Backspace, which gives the sum back", function()
		with_sums({ on = true }, function(world)
			world.type("12 + 30 =")
			world.backspace()
			helpers.assert_eq(world.screen, "12 + 30 =")
			helpers.assert_eq(world.engine:current_buffer(), "12 + 30 =")
		end)
	end)
end)
