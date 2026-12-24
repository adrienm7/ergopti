--- tests/unit/core/ui/adapters/test_overlay_accessibility.lua

--- ==============================================================================
--- MODULE: Overlay Accessibility (Linux)
--- DESCRIPTION:
--- What a screen reader is told of a drawn preview, row by row, and how the
--- preview's colours and sizes follow the desktop: which rows are read, when a
--- category is named, when the window is a notification, and which style table
--- a keystroke gets back.
--- ==============================================================================

local h = require("tests.helpers")

local I18N = "core.i18n.engine.i18n"
local restore_loaded = h.keep_loaded({ I18N })

--- A fresh copy of the module, over a catalogue that answers "<key>".
--- @return table
local function load_overlay()
	package.loaded[I18N] = { get = function(key) return "<" .. key .. ">" end }
	return h.fresh_module("core.ui.adapters.overlay_accessibility")
end

h.describe("overlay accessibility: the text a screen reader is told", function()
	h.it("(overlay-accessibility) reads what will be sent, its category first and its trigger last", function()
		local overlay = load_overlay()
		local cases = {
			{ "nothing to read", nil, "" },
			{ "rows of another type", "bonjour", "" },
			{ "an entry that is no row", { 7, { text = "a" } }, "a" },
			{ "a text of another type", { { text = 7 }, { text = "a" } }, "a" },
			{ "an empty text", { { text = "", label = "★" }, { text = "a" } }, "a" },
			{ "dimmed and struck rows", { { text = "a", dimmed = true }, { text = "b", struck = true }, { text = "c" } }, "c" },
			{ "several rows", { { text = "a" }, { text = "b" } }, "a; b" },
			{ "a trigger", { { text = "a", label = "★" } }, "a ★" },
			{ "an empty trigger", { { text = "a", label = "" } }, "a" },
			{ "a trigger of another type", { { text = "a", label = 7 } }, "a" },
			{ "a category", { { text = "a", label = "★", glyph = "✓", glyph_name_key = "cat" } }, "<cat>, a ★" },
			{ "a category whose glyph is not shown", { { text = "a", glyph_name_key = "cat" } }, "a" },
			{ "an empty glyph", { { text = "a", glyph = "", glyph_name_key = "cat" } }, "a" },
			{ "a glyph without a name", { { text = "a", glyph = "✓" } }, "a" },
		}
		for _, case in ipairs(cases) do h.assert_eq(overlay.accessible_text(case[2]), case[3], case[1]) end
	end)
end)

h.describe("overlay accessibility: the window's role", function()
	h.it("(overlay-accessibility) is spoken only with the screen reader and the announcements both on", function()
		local overlay = load_overlay()
		h.assert_eq(overlay.announcements_enabled(), true, "announced unless the menu says otherwise")
		local atk = { Role = { NOTIFICATION = "notification", TOOL_TIP = "tool-tip" } }
		local cases = {
			{ announce = true, reader = true, role = "notification" },
			{ announce = true, reader = false, role = "tool-tip" },
			{ announce = false, reader = true, role = "tool-tip" },
			-- Only a true value of the setting announces: a damaged one stays quiet.
			{ announce = "yes", reader = true, role = "tool-tip", enabled = false },
		}
		for index, case in ipairs(cases) do
			overlay.set_announcements_enabled(case.announce)
			h.assert_eq(overlay.announcements_enabled(), case.enabled == nil and case.announce or false, "case " .. index)
			local told = {}
			local window = { get_accessible = function()
				return {
					set_role = function(_, role) told.role = role end,
					set_name = function(_, name) told.name = name end,
				}
			end }
			h.assert_eq(overlay.describe_window(window, atk, { { text = "salut" } }, case.reader), true)
			h.assert_eq(told, { role = case.role, name = "salut" }, "case " .. index)
		end
		h.assert_eq(overlay.describe_window({}, nil, {}, true), false, "without Atk the window stays unnamed")
	end)
end)

h.describe("overlay accessibility: contrast and text scale", function()
	h.it("(overlay-accessibility) high contrast makes the panel opaque in its own colour", function()
		local overlay = load_overlay()
		local panel = { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.85 }
		h.assert_eq(overlay.contrast_background(panel, true), { red = 0.1, green = 0.2, blue = 0.3, alpha = 1 })
		h.assert_eq(overlay.contrast_background(panel, false), { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.85 })
		h.assert_nil(overlay.contrast_background(nil, true), "no panel colour stays none")
	end)

	h.it("(overlay-accessibility) scales the font sizes alone, one table per style and factor", function()
		local overlay = load_overlay()
		local style = { fonts = { main = "Sans" }, sizes = { main = 12, hint = 9 }, layout = { pad_x = 8 } }
		local large = overlay.scaled_style(style, 1.5)
		h.assert_eq(large, { fonts = { main = "Sans" }, sizes = { main = 18, hint = 13.5 }, layout = { pad_x = 8 } })
		h.assert_eq(style.sizes, { main = 12, hint = 9 }, "the shared style is never changed")
		h.assert_true(rawequal(overlay.scaled_style(style, 1.5), large), "a keystroke builds no table")
		h.assert_eq(overlay.scaled_style(style, 2).sizes, { main = 24, hint = 18 }, "a new factor is followed")
		h.assert_eq(overlay.scaled_style({ sizes = { main = 5 } }, 2).sizes, { main = 10 }, "a new style is followed")
		for _, factor in ipairs({ 1, "1.5" }) do
			h.assert_true(rawequal(overlay.scaled_style(style, factor), style), "factor " .. tostring(factor))
		end
		h.assert_true(rawequal(overlay.scaled_style(style, nil), style), "an unread factor keeps the style")
	end)
end)

restore_loaded()
