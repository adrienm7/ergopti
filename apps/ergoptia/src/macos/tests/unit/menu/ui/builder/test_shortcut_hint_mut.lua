--- tests/unit/menu/ui/builder/test_shortcut_hint_mut.lua

--- ==============================================================================
--- MODULE: Tray Shortcut Hint Layout
--- DESCRIPTION:
--- States the exact spans, fonts, colours and tab stop of the hinted tray rows,
--- the rows a preview leaves alone, and each refusal with its log line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.shortcut_hint"
local LOG = "error menu.shortcut_hint: "
local GREY = { list = "System", name = "secondaryLabelColor" }
local DISABLED = { list = "System", name = "disabledControlTextColor" }
local MENU_FONT = { name = ".AppleSystemUIFont", size = 14 }
local READING = { name = "Luciole", size = 13 }

--- The styled title expected for a row whose hint ends on this stop.
local function styled(label, hint, stop, font, disabled)
	local paragraph = { tabStops = { { location = stop, tabStopType = "right" } } }
	return { spans = {
		{ text = label, attributes = { font = font, paragraphStyle = paragraph, color = disabled and DISABLED or nil } },
		{ text = "\t" .. hint, attributes = { font = font, paragraphStyle = paragraph, color = disabled and DISABLED or GREY } },
	} }
end

--- Runs a body over a fresh module; a text measures ten points a byte unless named.
--- @param body function Receives (hints, fixture).
local function with_hints(body)
	local recorder = Recorder.new("menu.shortcut_hint")
	local f = { take = recorder.take, widths = {}, fonts = {},
		slots = { script_pause_toggle = "pause_slot", script_reload = "reload_slot" } }
	f.control = {
		script_chord_holder = function() return f.holder end,
		script_chord_hint_slot = function(action) return f.slots[action] end,
	}
	f.holder = "right_option"
	Recorder.with_modules({ MODULE }, {
		["core.logger.engine.logger"] = recorder.logger,
		["menu.ui.builder.canvas_badge"] = { menu_font = function() return MENU_FONT end },
		["menu.ui.script_chord_labels"] = { label = function(slot, holder) return slot .. "@" .. holder end },
		["core.ui.adapters.styled_title"] = {
			compose = function(spans) return { spans = spans } end,
			width = function(text, font)
				f.fonts[#f.fonts + 1] = font
				if f.widths[text] ~= nil then return f.widths[text] or nil, "cannot measure " .. text end
				return #text * 10
			end,
		},
		["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end },
		["menu.engine.manifest_menu"] = { get_array = function(key)
			helpers.assert_eq(key, "top_level")
			return { { id = "suspend", i18n = "suspend", platforms = { "hs" } }, { id = "reload", i18n = "reload" },
				{ id = "quit", i18n = "quit", platforms = { "ahk" } } }
		end },
	}, function() body(require(MODULE), f) end)
end





-- =======================
-- =======================
-- ======= 1/ Hint =======
-- =======================
-- =======================

helpers.describe("tray shortcut hint: the chord beside a row", function()
	helpers.it("names the slot with the key it is pressed with", function()
		with_hints(function(hints, f)
			helpers.assert_eq(hints.min_gap(), 24)
			helpers.assert_eq(hints.text(f.control, "script_reload", "right_option"), "reload_slot@right_option")
			helpers.assert_eq(hints.text(f.control, "script_quit", "right_option"), nil)
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("reports an absent script control owner", function()
		with_hints(function(hints, f)
			for _, control in ipairs({ 5, {} }) do
				helpers.assert_eq(hints.text(control, "script_quit", "right_option"), nil)
				helpers.assert_eq(f.take(), {
					LOG .. "The script control owner is absent — the 'script_quit' row shows no shortcut." })
				local rows = { { title = "T:reload" } }
				helpers.assert_eq(hints.decorate(rows, control), 0)
				helpers.assert_eq(f.take(), {
					LOG .. "The script control owner cannot name the chord key — the tray shows no shortcut." })
				helpers.assert_eq(rows, { { title = "T:reload" } })
			end
		end)
	end)

	helpers.it("needs a font and a positive stop", function()
		with_hints(function(hints)
			for _, case in ipairs({ { nil, 10, "needs its font" }, { READING, "10", "needs its tab stop" },
				{ READING, 0, "needs its tab stop" } }) do
				local ok, err = pcall(hints.title, "A", "B", false, case[1], case[2])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "shortcut hint: a title " .. case[3])
			end
			helpers.assert_eq(hints.title("A", "B", false, READING, 0.5), styled("A", "B", 0.5, READING))
			helpers.assert_eq(hints.title("A", "B", true, READING, 10), styled("A", "B", 10, READING, true))
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Shared Stop =======
-- ==============================
-- ==============================

helpers.describe("tray shortcut hint: one shared stop", function()
	helpers.it("ends every hint on the widest hinted row and leaves the others", function()
		with_hints(function(hints, f)
			local rows = { { title = "T:suspend", disabled = true }, { title = "Other" }, { title = "T:reload", disabled = 1 },
				{ title = "T:quit" } }
			helpers.assert_eq(hints.decorate(rows, f.control), 2)
			-- "T:suspend" 90 + 24 + "pause_slot@right_option" 230
			helpers.assert_eq(rows, {
				{ title = styled("T:suspend", "pause_slot@right_option", 344, MENU_FONT, true), disabled = true },
				{ title = "Other" },
				{ title = styled("T:reload", "reload_slot@right_option", 344, MENU_FONT), disabled = 1 },
				{ title = "T:quit" },
			})
			helpers.assert_eq(f.fonts, { MENU_FONT, MENU_FONT, MENU_FONT, MENU_FONT })
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("takes the reading font, and the title column when it is wider", function()
		for column, stop in pairs({ [400] = 400, [344] = 344, [300] = 344, ["400"] = 344 }) do
			with_hints(function(hints, f)
				f.slots.script_pause_toggle = nil
				f.widths["reload_slot@right_option"] = 240
				local rows = { { title = "T:reload" } }
				helpers.assert_eq(hints.decorate(rows, f.control, { font = READING, column = column }), 1)
				helpers.assert_eq(rows, { { title = styled("T:reload", "reload_slot@right_option", stop, READING) } })
				helpers.assert_eq(f.fonts, { READING, READING })
			end)
		end
	end)

	helpers.it("does nothing when no chord or no key is known", function()
		with_hints(function(hints, f)
			f.slots = {}
			local rows = { { title = "T:reload" } }
			helpers.assert_eq(hints.decorate(rows, f.control), 0)
			f.slots, f.holder = { script_reload = "reload_slot" }, nil
			helpers.assert_eq(hints.decorate(rows, f.control), 0)
			helpers.assert_eq(rows, { { title = "T:reload" } })
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("draws no hint at all when one text cannot be measured", function()
		for _, text in ipairs({ "T:reload", "reload_slot@right_option" }) do
			with_hints(function(hints, f)
				f.widths[text] = false
				local rows = { { title = "T:suspend" }, { title = "T:reload" } }
				helpers.assert_eq(hints.decorate(rows, f.control), 0)
				helpers.assert_eq(rows, { { title = "T:suspend" }, { title = "T:reload" } })
				helpers.assert_eq(f.take(), {
					LOG .. "The 'T:reload' row cannot be measured (cannot measure " .. text .. ") — the tray shows no shortcut." })
			end)
		end
	end)
end)





-- ==========================
-- ==========================
-- ======= 3/ Preview =======
-- ==========================
-- ==========================

helpers.describe("tray shortcut hint: preview", function()
	helpers.it("answers the hinted titles at the narrowest stop without touching a row", function()
		with_hints(function(hints, f)
			local other, suspend, reload = { title = "Other" }, { title = "T:suspend", disabled = true }, { title = "T:reload" }
			local titles = hints.preview({ other, 5, suspend, reload }, f.control, READING)
			helpers.assert_eq(titles[other], nil)
			helpers.assert_eq(titles[suspend], styled("T:suspend", "pause_slot@right_option", 344, READING, true))
			helpers.assert_eq(titles[reload], styled("T:reload", "reload_slot@right_option", 344, READING))
			helpers.assert_eq({ other, suspend, reload },
				{ { title = "Other" }, { title = "T:suspend", disabled = true }, { title = "T:reload" } })
		end)
	end)

	helpers.it("previews in the menu font by default", function()
		with_hints(function(hints, f)
			local reload = { title = "T:reload" }
			helpers.assert_eq(hints.preview({ reload }, f.control)[reload],
				styled("T:reload", "reload_slot@right_option", 344, MENU_FONT))
		end)
	end)
end)
