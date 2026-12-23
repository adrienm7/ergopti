--- tests/unit/menu/ui/tray/test_shortcut_hint.lua

--- ==============================================================================
--- MODULE: Tray Shortcut Hints
--- DESCRIPTION:
--- The tray shows, beside « Suspendre », « Recharger » and « Quitter », the
--- chord bound to the same action (maintainer, 2026-11-24), named as the
--- Shortcuts submenu names it, in the secondary label colour, ending on one
--- right-aligned tab stop at the menu's right edge; no hint when no chord runs
--- the action. Replays the shared hint vectors first.
---
--- ROOT CAUSE ENCODED: the three rows showed their caption only, so the chord
--- that pauses, reloads or quits was written nowhere in the tray; then the
--- hint followed its label after four spaces (maintainer, 2026-12-21), where
--- Windows draws it in a right-aligned accelerator column.
--- ==============================================================================

local helpers = require("tests.helpers")
require("tests.lua.keyboard.script_chord_hint_contract").register(helpers,
	require("core.text.engine.json"), helpers.shared(""))

-- A styled text double: the spans it was built from, concatenated by `..`.
local Styled = {}
Styled.__index = Styled
Styled.__concat = function(left, right)
	local spans = {}
	for _, span in ipairs(left.spans) do spans[#spans + 1] = span end
	for _, span in ipairs(right.spans) do spans[#spans + 1] = span end
	return setmetatable({ spans = spans }, Styled)
end
Styled.__tostring = function(self)
	local parts = {}
	for index, span in ipairs(self.spans) do parts[index] = span.text end
	return table.concat(parts)
end
Styled.getString = Styled.__tostring

-- Points per byte the text measure double gives, so a longer text is wider.
local POINTS_PER_BYTE = 7

--- Runs `fn` with styled text and text measure doubles in place.
--- @param fn function
--- @param measure function|nil Text -> width, the byte-count measure by default.
--- @return boolean ok
--- @return any result
local function with_doubles(fn, measure)
	local saved_new, saved_size = hs.styledtext.new, hs.drawing.getTextDrawingSize
	hs.styledtext.new = function(text, attributes)
		return setmetatable({ spans = { { text = text, attributes = attributes } } }, Styled)
	end
	hs.drawing.getTextDrawingSize = function(text)
		-- AppKit lays a right-tabbed line out to its stop: a hint row is as wide
		-- as the stop its first span carries.
		if getmetatable(text) == Styled then
			local paragraph = text.spans[1].attributes.paragraphStyle
			return { w = paragraph.tabStops[1].location, h = 17 }
		end
		return { w = measure and measure(text) or #text * POINTS_PER_BYTE, h = 17 }
	end
	local ok, result = pcall(fn)
	hs.styledtext.new, hs.drawing.getTextDrawingSize = saved_new, saved_size
	return ok, result
end

--- Loads the hint module afresh against the hs stub of this load.
--- @return table Hint
local function load_hint()
	package.loaded["core.ui.adapters.styled_title"] = nil
	package.loaded["menu.ui.builder.shortcut_hint"] = nil
	return helpers.load_with_stubs("menu.ui.builder.shortcut_hint")
end

--- Builds the real tray root with recorded styled titles.
--- @param control table The script-control double.
--- @param paused boolean|nil
--- @param spy function|nil Receives the badge module the builder holds and
---   returns the function that restores it.
--- @return table rows
local function root(control, paused, spy)
	-- The hint and its adapter read the hs stub of this load, not an earlier one.
	package.loaded["core.ui.adapters.styled_title"] = nil
	package.loaded["menu.ui.builder.shortcut_hint"] = nil
	local builder = helpers.load_with_stubs("menu.ui.builder.builder")
	local i18n = require("core.i18n.engine.i18n")
	i18n.build_language_menu_items = function() return {} end
	local restore = spy and spy(package.loaded["menu.ui.builder.canvas_badge"]) or nil
	local ok, rows = with_doubles(function()
		return builder.generate({ paused = paused == true, script_control = control }, {},
			{ reload = function() end, quit = function() end })
	end)
	if restore then restore() end
	if not ok then error(rows, 0) end
	return rows
end

--- A script-control double whose chords hold `assignments` under the real rule.
--- @param assignments table Slot id -> action id.
--- @param chords_on boolean|nil The switch, on by default.
--- @param holder string|nil The key the chords take, the right Option key by default.
--- @return table control
local function control(assignments, chords_on, holder)
	local ScriptChords = require("keyboard.engine.layers.script_chords")
	local catalogue = require("keyboard.engine.layers.script_chord_catalogue").get()
	local double = {
		toggle_script_control = function() return true end,
		script_chord_hint_slot = function(action)
			return ScriptChords.hint_slot(catalogue, assignments, chords_on ~= false, action)
		end,
	}
	double.holder = holder or "right_option"
	double.script_chord_holder = function() return double.holder end
	return double
end

local PRESETS = {
	script_altgr_enter = "script_pause_toggle", script_altgr_backspace = "script_reload",
	script_altgr_delete = "open_personal_shortcuts", script_altgr_escape = "script_quit",
}

--- The root row whose title starts with a locale key's caption.
--- @param rows table
--- @param key string
--- @return table|nil row
local function row_for(rows, key)
	local caption = require("core.i18n.engine.i18n").get(key)
	for _, row in ipairs(rows) do
		local text = type(row.title) == "string" and row.title or (type(row.title) == "table" and tostring(row.title))
		if text and text:sub(1, #caption) == caption then return row end
	end
	return nil
end

helpers.describe("macOS tray shortcut hints (script-chord-tray-hint)", function()
	helpers.it("names each preset chord as the Shortcuts submenu does, in the secondary colour", function()
		local rows = root(control(PRESETS))
		local i18n = require("core.i18n.engine.i18n")
		for key, label in pairs({
			["menu.global.suspend"] = "sg_labels.script_ropt_return",
			["menu.global.reload_macos"] = "sg_labels.script_ropt_backspace",
			["menu.global.quit_macos"] = "sg_labels.script_ropt_escape",
		}) do
			local row = row_for(rows, key)
			helpers.assert_true(row ~= nil, key .. " is drawn")
			helpers.assert_eq(type(row.title), "table", key .. " carries a styled title")
			local spans = row.title.spans
			helpers.assert_eq(#spans, 2, key .. ": the caption, then the hint")
			helpers.assert_eq(spans[1].text, i18n.get(key))
			helpers.assert_true(spans[2].text:find(i18n.get(label), 1, true) ~= nil, key .. " names its chord")
			helpers.assert_eq(spans[2].attributes.color.name, "secondaryLabelColor")
			helpers.assert_eq(spans[1].attributes.color, nil, "the caption keeps the label colour")
			helpers.assert_eq(spans[1].attributes.font.name, spans[2].attributes.font.name, "one menu font")
			helpers.assert_eq(type(row.fn), "function", "the row still runs its action")
		end
	end)

	helpers.it("keeps Suspendre's checkmark beside its hint", function()
		local row = row_for(root(control(PRESETS), true), "menu.global.suspend")
		helpers.assert_eq(row.checked, true)
		helpers.assert_eq(type(row.title), "table")
	end)

	helpers.it("follows a chord moved to another slot and shows the first of two", function()
		local rows = root(control({ script_altgr_enter = "script_quit", script_altgr_escape = "script_quit",
			script_altgr_backspace = "none", script_altgr_delete = "none" }))
		local quit = row_for(rows, "menu.global.quit_macos")
		local i18n = require("core.i18n.engine.i18n")
		helpers.assert_true(quit.title.spans[2].text:find(i18n.get("sg_labels.script_ropt_return"), 1, true) ~= nil)
		helpers.assert_eq(type(row_for(rows, "menu.global.reload_macos").title), "string", "an unbound action has no hint")
	end)

	-- 2026-12-21: the hints stood four spaces after their labels; Windows ends
	-- them together at the menu's right edge (its "\t" accelerator column).
	helpers.it("ends every hint on one right tab stop at the title column (the pill's image)", function()
		local column
		local rows = root(control(PRESETS), false, function(badge)
			local prepend = badge.prepend_to
			badge.prepend_to = function(...)
				column = prepend(...)
				return column
			end
			return function() badge.prepend_to = prepend end
		end)
		helpers.assert_eq(type(column), "number", "the badge publishes the title column's width")
		local i18n = require("core.i18n.engine.i18n")
		for _, key in ipairs({ "menu.global.suspend", "menu.global.reload_macos", "menu.global.quit_macos" }) do
			local spans = row_for(rows, key).title.spans
			helpers.assert_eq(spans[1].text, i18n.get(key), key .. ": the label comes first")
			helpers.assert_eq(spans[2].text:sub(1, 1), "\t", key .. ": a tab, not spaces, leads to the hint")
			for index, span in ipairs(spans) do
				local stops = span.attributes.paragraphStyle and span.attributes.paragraphStyle.tabStops
				helpers.assert_eq(type(stops), "table", key .. " span " .. index .. " carries the tab stop")
				helpers.assert_eq(#stops, 1, key .. ": one stop")
				helpers.assert_eq(stops[1].tabStopType, "right", key .. ": the hint ends on the stop")
				helpers.assert_eq(stops[1].location, column, key .. ": the stop is the menu's title column")
			end
		end
	end)

	helpers.it("never sets the stop inside the widest hinted row", function()
		local Hint = load_hint()
		local i18n = require("core.i18n.engine.i18n")
		local suspend = { title = i18n.get("menu.global.suspend") }
		local quit = { title = i18n.get("menu.global.quit_macos"), disabled = true }
		local ok, count = with_doubles(function()
			return Hint.decorate({ suspend, { title = "-" }, quit }, control(PRESETS), { column = 10 })
		end)
		helpers.assert_true(ok, tostring(count))
		helpers.assert_eq(count, 2)
		local widest = 0
		for _, row in ipairs({ suspend, quit }) do
			local spans = row.title.spans
			local hint = spans[2].text:sub(2)
			widest = math.max(widest, (#spans[1].text + #hint) * POINTS_PER_BYTE + Hint.min_gap())
		end
		for _, row in ipairs({ suspend, quit }) do
			helpers.assert_eq(row.title.spans[1].attributes.paragraphStyle.tabStops[1].location, widest,
				"a column narrower than a hinted row yields to the row's width")
		end
		helpers.assert_eq(quit.title.spans[2].attributes.color.name, "disabledControlTextColor",
			"a disabled row stays grey")
	end)

	helpers.it("measures the stop in the reading font the rows take", function()
		local Hint = load_hint()
		local faces = {}
		local suspend = { title = require("core.i18n.engine.i18n").get("menu.global.suspend") }
		local face = { name = "AtkinsonHyperlegible-Regular", size = 14 }
		local ok, err = with_doubles(function()
			local real = hs.drawing.getTextDrawingSize
			hs.drawing.getTextDrawingSize = function(text, style)
				faces[#faces + 1] = style.font
				return real(text, style)
			end
			return Hint.decorate({ suspend }, control(PRESETS), { font = face })
		end)
		helpers.assert_true(ok, tostring(err))
		helpers.assert_true(#faces > 0, "the widths were measured")
		for _, name in ipairs(faces) do helpers.assert_eq(name, face.name) end
		helpers.assert_eq(suspend.title.spans[1].attributes.font.name, face.name)
	end)

	helpers.it("logs and shows no hint when a width cannot be measured", function()
		local Hint = load_hint()
		local suspend = { title = require("core.i18n.engine.i18n").get("menu.global.suspend") }
		local caption = suspend.title
		local ok, count = with_doubles(function()
			hs.drawing.getTextDrawingSize = function() error("no font") end
			return Hint.decorate({ suspend }, control(PRESETS))
		end)
		helpers.assert_true(ok, tostring(count))
		helpers.assert_eq(count, 0)
		helpers.assert_eq(suspend.title, caption, "the row keeps its caption")
	end)

	helpers.it("shows no hint while the chords' switch is off", function()
		local rows = root(control(PRESETS, false))
		for _, key in ipairs({ "menu.global.suspend", "menu.global.reload_macos", "menu.global.quit_macos" }) do
			helpers.assert_eq(row_for(rows, key).title, require("core.i18n.engine.i18n").get(key))
		end
	end)

	helpers.it("greys the whole styled title of a disabled row", function()
		local Hint = load_hint()
		local ok, title = with_doubles(function()
			return Hint.title("Reload", "Hint", true, { name = ".AppleSystemUIFont", size = 14 }, 200)
		end)
		helpers.assert_true(ok, tostring(title))
		helpers.assert_eq(title.spans[1].attributes.color.name, "disabledControlTextColor")
		helpers.assert_eq(title.spans[2].attributes.color.name, "disabledControlTextColor")
	end)

	-- v1.0.10 field photo of 2026-11-26: the header pill sat right of the menu's
	-- middle because it measured « Suspendre » before its hint made it the
	-- widest row (canvas_badge.lua, « Measured As Drawn »).
	helpers.it("hands the header pill the hinted titles before they are drawn", function()
		local seen
		local ok, rows = pcall(root, control(PRESETS), false, function(badge)
			local prepend = badge.prepend_to
			badge.prepend_to = function(items, ctx, on_click, drawn_titles)
				local suspend = row_for(items, "menu.global.suspend")
				seen = { suspend = suspend, title = suspend and suspend.title,
					drawn = type(drawn_titles) == "table" and suspend and drawn_titles[suspend] or nil }
				return prepend(items, ctx, on_click, drawn_titles)
			end
			return function() badge.prepend_to = prepend end
		end)
		helpers.assert_true(ok, tostring(rows))
		helpers.assert_true(seen ~= nil and seen.suspend ~= nil, "the badge sees the Suspend row")
		helpers.assert_eq(seen.title, require("core.i18n.engine.i18n").get("menu.global.suspend"),
			"the row still holds its plain caption when the badge measures it")
		helpers.assert_eq(type(seen.drawn), "table", "the badge receives the hinted title")
		helpers.assert_eq(tostring(seen.drawn), tostring(row_for(rows, "menu.global.suspend").title),
			"the measured title is the one the menu draws")
	end)

	helpers.it("previews the hinted titles without changing the rows", function()
		local Hint = load_hint()
		local i18n = require("core.i18n.engine.i18n")
		local suspend = { title = i18n.get("menu.global.suspend") }
		local other = { title = "Other" }
		local ok, titles = with_doubles(function()
			return Hint.preview({ suspend, other, { title = "-" } }, control(PRESETS))
		end)
		helpers.assert_true(ok, tostring(titles))
		helpers.assert_eq(suspend.title, i18n.get("menu.global.suspend"), "the row keeps its caption")
		helpers.assert_eq(type(titles[suspend]), "table", "the hinted row has its drawn title")
		helpers.assert_true(tostring(titles[suspend]):find(i18n.get("sg_labels.script_ropt_return"), 1, true) ~= nil)
		helpers.assert_eq(titles[other], nil, "a row without a hint has no preview")
		-- Drawn at its narrowest, so the pill's next image cannot grow from it.
		local spans = titles[suspend].spans
		helpers.assert_eq(spans[1].attributes.paragraphStyle.tabStops[1].location,
			(#spans[1].text + #spans[2].text - 1) * POINTS_PER_BYTE + Hint.min_gap())
	end)
end)

helpers.describe("macOS script chord key (script_control.chord_holder)", function()
	-- 2026-12-19: the tray named « Cmd droit + Entrée » without Karabiner. The
	-- chord is the right Option key the system receives, whatever physical key
	-- sends it (the advised remap sends it from the right Command key).
	helpers.it("is the right Option key the system receives, Karabiner or not", function()
		local script = require("shortcuts.engine.script_control")
		helpers.assert_eq(script.chord_holder(), script.CHORD_HOLDER.RIGHT_OPTION)
		helpers.assert_eq(script.CHORD_HOLDER.RIGHT_COMMAND, nil, "no chord is named with the right Command key")
	end)

	helpers.it("names the shortcuts module's live key through script control", function()
		local shortcuts = require("shortcuts.engine")
		helpers.assert_true(rawequal(shortcuts.script_chord_holder, require("shortcuts.engine.script_control").chord_holder))
	end)
end)
