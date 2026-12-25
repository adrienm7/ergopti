--- tests/unit/ai/engine/bridge/test_bridge_preview_toggles.lua

--- ==============================================================================
--- MODULE: Bridge Preview Toggles
--- DESCRIPTION:
--- A preview on screen promises what the magic key will do. Turning a preview off
--- or changing its look first takes that promise back; when the pixels refuse to
--- leave, the setting must not change and the refusal is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

--- Runs one scenario with the tooltip's appearance setters recording.
--- @param callback function Receives the world and the received values.
local function with_toggles(callback)
	Fixture.with_world(function(world)
		local received = {}
		for _, name in ipairs({ "set_colorization_enabled", "set_announcements_enabled",
			"set_category_glyphs_enabled", "set_accent_color" }) do
			world.tooltip[name] = function(...) received[#received + 1] = { name, ... } end
		end
		callback(world, received)
	end)
end

--- Draws whatever the preview shows for one star and one end-char mapping.
--- @param world table
--- @param kind string "star" or "autocorrect".
--- @return boolean shown Whether a row reached the tooltip.
local function preview_shows(world, kind)
	world.resolve_to(kind)
	world.clear()
	world.type("btw")
	world.turn()
	local shown = world.count("tooltip.show_stacked") > 0
	world.bridge.reset_predictions(true)
	world.clear()
	return shown
end

helpers.describe("AI bridge: preview switches", function()
	helpers.it("each turn off their own kind of row", function()
		with_toggles(function(world)
			helpers.assert_eq({ preview_shows(world, "star"), preview_shows(world, "autocorrect") }, { true, true })
			helpers.assert_eq(world.bridge.set_preview_star_enabled(false), true)
			helpers.assert_eq({ preview_shows(world, "star"), preview_shows(world, "autocorrect") }, { false, true })
			helpers.assert_eq(world.bridge.set_preview_star_enabled(true), true)
			helpers.assert_eq(world.bridge.set_preview_autocorrect_enabled(false), true)
			helpers.assert_eq({ preview_shows(world, "star"), preview_shows(world, "autocorrect") }, { true, false })
			helpers.assert_eq(world.bridge.set_preview_enabled(false), true)
			helpers.assert_eq({ preview_shows(world, "star"), preview_shows(world, "autocorrect") }, { false, false })
			helpers.assert_eq(world.bridge.set_preview_enabled(true), true)
			helpers.assert_eq({ preview_shows(world, "star"), preview_shows(world, "autocorrect") }, { true, true })
		end)
	end)

	helpers.it("read anything but true as off", function()
		with_toggles(function(world)
			for _, setter in ipairs({ "set_preview_star_enabled", "set_preview_autocorrect_enabled", "set_preview_enabled" }) do
				world.bridge.set_preview_enabled(true)
				helpers.assert_eq(world.bridge[setter]("yes"), true)
				local kind = setter == "set_preview_autocorrect_enabled" and "autocorrect" or "star"
				helpers.assert_eq(preview_shows(world, kind), false)
			end
		end)
	end)

	for _, case in ipairs({
		{ setter = "set_preview_star_enabled", label = "Star preview", refusal = "Star-preview disable refused" },
		{ setter = "set_preview_autocorrect_enabled", label = "Autocorrect preview",
			refusal = "Autocorrect-preview disable refused" },
		{ setter = "set_preview_enabled", label = "All hotstring tooltips", refusal = "Hotstring-preview disable refused" },
	}) do
		helpers.it(case.setter .. " says what it set", function()
			with_toggles(function(world)
				world.bridge[case.setter](true)
				world.assert_logged("debug", case.label .. ": on.")
				world.clear()
				world.bridge[case.setter](false)
				world.assert_logged("debug", case.label .. ": off.")
			end)
		end)

		helpers.it(case.setter .. " keeps the preview on when the visible row cannot leave", function()
			with_toggles(function(world)
				world.show_hotstring()
				world.on["tooltip.hide_forced_silent"] = function() return false end
				helpers.assert_eq(world.bridge[case.setter](false), false)
				local errors = world.logged("error")
				helpers.assert_true(errors[#errors]:find(case.refusal, 1, true) ~= nil, errors[#errors])
				helpers.assert_eq(#world.logged("debug"), 0, "a refused change is not announced")
				world.on["tooltip.hide_forced_silent"] = nil
				helpers.assert_eq({ preview_shows(world, "star"), preview_shows(world, "autocorrect") }, { true, true })
			end)
		end)

		helpers.it(case.setter .. " leaves a visible row alone when turned on", function()
			with_toggles(function(world)
				world.show_hotstring()
				helpers.assert_eq(world.bridge[case.setter](true), true)
				helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0)
			end)
		end)
	end
end)

helpers.describe("AI bridge: preview appearance", function()
	for _, case in ipairs({
		{ setter = "set_preview_colored_tooltips", owned = "set_colorization_enabled", label = "Colored tooltips",
			refusal = "Tooltip colorization change refused" },
		{ setter = "set_preview_category_glyphs", owned = "set_category_glyphs_enabled", label = "Category glyphs",
			refusal = "Category glyph change refused" },
	}) do
		helpers.it(case.setter .. " redraws from nothing, then changes the look", function()
			with_toggles(function(world, received)
				local hidden_before
				world.show_hotstring()
				local record = world.tooltip[case.owned]
				world.tooltip[case.owned] = function(value)
					hidden_before = world.count("tooltip.hide_forced_silent")
					record(value)
				end
				helpers.assert_eq(world.bridge[case.setter](true), true)
				helpers.assert_eq(hidden_before, 1, "no bubble keeps the old look")
				helpers.assert_eq(world.logged("debug"), { case.label .. ": on." })
				world.clear()
				helpers.assert_eq(world.bridge[case.setter](false), true)
				helpers.assert_eq(world.logged("debug"), { case.label .. ": off." })
				world.bridge[case.setter]("yes")
				helpers.assert_eq(received, { { case.owned, true }, { case.owned, false }, { case.owned, false } })
			end)
		end)

		helpers.it(case.setter .. " changes nothing while the old bubble cannot leave", function()
			with_toggles(function(world, received)
				world.show_hotstring()
				world.on["tooltip.hide_forced_silent"] = function() return false end
				helpers.assert_eq(world.bridge[case.setter](true), false)
				helpers.assert_eq(received, {})
				local errors = world.logged("error")
				helpers.assert_true(errors[#errors]:find(case.refusal, 1, true) ~= nil, errors[#errors])
			end)
		end)
	end

	helpers.it("changes the announcements without touching the visible preview", function()
		with_toggles(function(world, received)
			world.show_hotstring()
			helpers.assert_eq(world.bridge.set_preview_announcements(true), true)
			helpers.assert_eq(world.logged("debug"), { "Preview announcements: on." })
			world.clear()
			helpers.assert_eq(world.bridge.set_preview_announcements(false), true)
			helpers.assert_eq(world.logged("debug"), { "Preview announcements: off." })
			world.bridge.set_preview_announcements("yes")
			helpers.assert_eq(received, { { "set_announcements_enabled", true },
				{ "set_announcements_enabled", false }, { "set_announcements_enabled", false } })
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0)
		end)
	end)

	helpers.it("tints each kind of row under its own key", function()
		with_toggles(function(world, received)
			local colour = { red = 1, green = 0, blue = 0, alpha = 1 }
			world.bridge.set_preview_star_color(colour)
			world.bridge.set_preview_autocorrect_color(colour)
			world.bridge.set_preview_star_color(nil)
			helpers.assert_eq(received, { { "set_accent_color", "hotstring_star", colour },
				{ "set_accent_color", "hotstring_autocorrect", colour }, { "set_accent_color", "hotstring_star" } })
		end)
	end)
end)
