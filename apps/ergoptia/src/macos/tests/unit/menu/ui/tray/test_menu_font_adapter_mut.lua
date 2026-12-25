--- tests/unit/menu/ui/tray/test_menu_font_adapter_mut.lua

--- ==============================================================================
--- MODULE: Tray Menu Font Adapter Calls
--- DESCRIPTION:
--- The exact font, colours, rows and refusals of the reading-font restyle over
--- a styledtext double.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.small_modules_recorder_mut")

local MODULE = "tray.adapters.menu_font"
local LABEL = { list = "System", name = "labelColor" }
local DISABLED = { list = "System", name = "disabledControlTextColor" }
local FONT = { name = "Luciole", size = 13 }

--- Runs a body over a fresh adapter and a styledtext double.
local function with_font(body)
	local f = { valid = true, asked = {} }
	f.styledtext = {
		defaultFonts = { menu = { name = "System", size = 14 } },
		validFont = function(name)
			f.asked[#f.asked + 1] = name
			return f.valid
		end,
		new = function(text, attributes) return { text = text, attributes = attributes } end,
	}
	Recorder.with_hs({ styledtext = f.styledtext }, function()
		Recorder.with_modules({ MODULE }, {}, function() body(require(MODULE), f) end)
	end)
end

--- A title that already is a styled text.
local function hinted()
	return { setStyle = function(self, attributes) return { merged = self, attributes = attributes } end }
end





-- =============================
-- =============================
-- ======= 1/ Reading ==========
-- =============================
-- =============================

helpers.describe("menu font: reading a file", function()
	helpers.it("reads the bytes in binary mode and closes the handle", function()
		with_font(function(font)
			local previous, events = io.open, {}
			io.open = function(path, mode)
				events[#events + 1] = { path, mode }
				if path == "/faces.json" then
					return {
						read = function(_, format)
							events[#events + 1] = format
							return "bytes"
						end,
						close = function() events[#events + 1] = "close" end,
					}
				end
				if path == "/raise" then error("denied") end
				return nil
			end
			local ok, present, absent, raised = pcall(function()
				return font.read_file("/faces.json"), font.read_file("/none"), font.read_file("/raise")
			end)
			io.open = previous
			helpers.assert_eq(ok, true)
			helpers.assert_eq({ present, absent, raised }, { "bytes" })
			helpers.assert_eq(events, { { "/faces.json", "rb" }, "*a", "close", { "/none", "rb" }, { "/raise", "rb" } })
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Face ============
-- ============================
-- ============================

helpers.describe("menu font: attributes", function()
	helpers.it("takes the face at the system menu size", function()
		with_font(function(font, f)
			local attributes, why = font.font_attributes("Luciole")
			helpers.assert_eq(attributes, { name = "Luciole", size = 14 })
			helpers.assert_eq(why, nil)
			helpers.assert_eq(f.asked, { "Luciole" })
			f.styledtext.defaultFonts.menu.size = 0.5
			helpers.assert_eq(font.font_attributes("Luciole"), { name = "Luciole", size = 0.5 })
		end)
	end)

	helpers.it("refuses a face AppKit does not know", function()
		for _, valid in ipairs({ false, "yes" }) do
			with_font(function(font, f)
				f.valid = valid
				local attributes, why = font.font_attributes("Nope")
				helpers.assert_eq(attributes, nil)
				helpers.assert_eq(why,
					"AppKit knows no font Nope (the launcher registers it for the session)")
			end)
		end
	end)

	helpers.it("refuses a missing menu font size", function()
		for _, fonts in ipairs({ 5, {}, { menu = 5 }, { menu = {} }, { menu = { size = "14" } },
			{ menu = { size = 0 } }, { menu = { size = -2 } } }) do
			with_font(function(font, f)
				f.styledtext.defaultFonts = fonts
				local attributes, why = font.font_attributes("Luciole")
				helpers.assert_eq(attributes, nil)
				helpers.assert_eq(why, "hs.styledtext.defaultFonts gives no menu font size")
			end)
		end
		with_font(function(font, f)
			f.styledtext.defaultFonts = nil
			helpers.assert_eq(select(2, font.font_attributes("Luciole")),
				"hs.styledtext.defaultFonts gives no menu font size")
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Restyle ===========
-- ==============================
-- ==============================

helpers.describe("menu font: restyle", function()
	helpers.it("styles every title of the tree and counts them", function()
		with_font(function(font)
			local styled, plain_table = hinted(), { text = "no setStyle" }
			local userdata = assert(io.tmpfile())
			userdata:close()
			local previous_meta = debug.getmetatable(userdata)
			debug.setmetatable(userdata, { __index = { setStyle = function(self, attributes)
				return { merged = self, attributes = attributes }
			end } })
			local items = {
				{ title = "On" },
				{ title = "Off", disabled = true },
				{ title = "Truthy", disabled = 1 },
				{ title = "-" },
				{ title = "" },
				{ title = plain_table },
				{ title = 7 },
				"not a row",
				false,
				{ title = styled },
				{ title = userdata },
				{ title = "Parent", menu = { { title = "Child", disabled = true }, { menu = { { title = "Deep" } } } } },
			}
			local ok, count, why = pcall(font.restyle, items, FONT)
			local merged_userdata = items[11].title
			debug.setmetatable(userdata, previous_meta)
			helpers.assert_eq(ok, true)
			helpers.assert_eq({ count, why }, { 8 })
			local function plain(text, color) return { text = text, attributes = { font = FONT, color = color } } end
			helpers.assert_eq(items[1].title, plain("On", LABEL))
			helpers.assert_eq(items[2].title, plain("Off", DISABLED))
			helpers.assert_eq(items[3].title, plain("Truthy", LABEL))
			helpers.assert_eq({ items[4].title, items[5].title, items[7].title }, { "-", "", 7 })
			helpers.assert_true(rawequal(items[6].title, plain_table))
			helpers.assert_eq({ items[8], items[9] }, { "not a row", false })
			helpers.assert_true(rawequal(items[10].title.merged, styled))
			helpers.assert_eq(items[10].title.attributes, { font = FONT })
			helpers.assert_true(rawequal(merged_userdata.merged, userdata))
			helpers.assert_eq(merged_userdata.attributes, { font = FONT })
			helpers.assert_eq(items[12].title, plain("Parent", LABEL))
			helpers.assert_eq(items[12].menu[1].title, plain("Child", DISABLED))
			helpers.assert_eq(items[12].menu[2].menu[1].title, plain("Deep", LABEL))
		end)
	end)

	helpers.it("refuses a tree or a font it cannot use", function()
		with_font(function(font)
			local count, why = font.restyle("menu", FONT)
			helpers.assert_eq({ count, why }, { nil, "the menu tree is not a table" })
			for _, bad in ipairs({ false, 5, { size = 13 }, { name = 4, size = 13 }, { name = "A" },
				{ name = "A", size = "13" } }) do
				local items = { { title = "On" } }
				count, why = font.restyle(items, bad or nil)
				helpers.assert_eq(count, nil)
				helpers.assert_eq(why, "no font to draw the menu in")
				helpers.assert_eq(items, { { title = "On" } })
			end
			helpers.assert_eq(font.restyle({}, FONT), 0)
		end)
	end)
end)
