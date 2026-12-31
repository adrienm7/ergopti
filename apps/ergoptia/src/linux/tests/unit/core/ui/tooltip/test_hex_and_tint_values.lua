--- tests/unit/core/ui/tooltip/test_hex_and_tint_values.lua

--- ==============================================================================
--- MODULE: Hex Colour, Native Theme And Tint Values (Linux)
--- DESCRIPTION:
--- Exact channel values of the hex parser, the generated native theme against
--- its TOML source, and the HSL tint against values computed with Python's
--- colorsys (hue of the accent, fixed lightness and saturation).
--- ==============================================================================

local helpers = require("tests.helpers")
local ColorHex = require("core.ui.engine.color_hex")
local Theme = require("core.ui._generated.native_theme_data")
local Tint = require("core.ui.engine.tooltip.tint")

local function near(actual, expected, what)
	helpers.assert_true(type(actual) == "number" and math.abs(actual - expected) < 1e-9,
		what .. ": " .. tostring(actual) .. " ~= " .. tostring(expected))
end

local function rgb(actual, r, g, b, what)
	helpers.assert_eq(type(actual), "table", what)
	near(actual.red, r, what .. " red")
	near(actual.green, g, what .. " green")
	near(actual.blue, b, what .. " blue")
end

helpers.describe("hex colour parsing", function()
	helpers.it("reads each channel pair of the six and eight digit forms", function()
		rgb(ColorHex.parse("#1a2b3c"), 26 / 255, 43 / 255, 60 / 255, "six digits")
		rgb(ColorHex.parse("1A2B3C"), 26 / 255, 43 / 255, 60 / 255, "without hash, upper case")
		rgb(ColorHex.parse("#1a2b3cff"), 26 / 255, 43 / 255, 60 / 255, "eight digits")
		rgb(ColorHex.parse("#f00fa0"), 240 / 255, 15 / 255, 160 / 255, "boundary nibbles")
	end)

	helpers.it("doubles each digit of the three and four digit forms", function()
		rgb(ColorHex.parse("#1a9"), 17 / 255, 170 / 255, 153 / 255, "three digits")
		rgb(ColorHex.parse("#1a9f"), 17 / 255, 170 / 255, 153 / 255, "four digits")
	end)

	helpers.it("refuses every other length, character and type", function()
		for _, value in ipairs({ "", "#", "1", "12", "12345", "1234567", "123456789", "##123", "12g", "#12345z", " 123" }) do
			helpers.assert_nil(ColorHex.parse(value), "value " .. value)
		end
		helpers.assert_nil(ColorHex.parse(nil), "nil")
		helpers.assert_nil(ColorHex.parse(123), "number")
		helpers.assert_nil(ColorHex.parse({}), "table")
	end)
end)

helpers.describe("generated native theme", function()
	helpers.it("carries the palette and download accents of its TOML source", function()
		local Paths = require("core.fs.engine.paths")
		local handle = assert(io.open(Paths.shared("core/ui/data/native_theme.toml"), "rb"))
		local text = handle:read("*a")
		handle:close()
		-- The colour "ai" names the key of the tooltip constants that types it.
		local constants_handle = assert(io.open(Paths.shared("core/ui/data/tooltip/constants.toml"), "rb"))
		local ai_hex = assert(constants_handle:read("*a"):match('ai_loading_hex%s*=%s*"(#%x+)"')):lower()
		constants_handle:close()

		local palette, accents, entry, section = {}, {}, nil, nil
		for line in text:gmatch("[^\r\n]+") do
			if line == "[[hotstring_palette]]" then
				entry, section = {}, "palette"
				palette[#palette + 1] = entry
			elseif line == "[download_accent]" then
				section = "accent"
			elseif section then
				local key, value = line:match('^([%w_]+)%s*=%s*"([^"]*)"')
				if key == "hex_from" then
					helpers.assert_eq(value, "ai_loading_hex")
					entry.hex = ai_hex
				elseif key then
					(section == "accent" and accents or entry)[key] = value
				end
			end
		end
		helpers.assert_eq(#palette, 14)
		helpers.assert_eq(Theme.hotstring_palette, palette)
		helpers.assert_eq(Theme.download_accent, accents)
	end)
end)

helpers.describe("tooltip tint hue", function()
	helpers.it("places each dominant channel on its sixth of the wheel", function()
		near(Tint.hue_of(1, 0.5, 0.25), (0.25 / 0.75) / 6, "red dominant")
		near(Tint.hue_of(1, 0.25, 0.5), ((-0.25 / 0.75) % 6) / 6, "red dominant, negative wrap")
		near(Tint.hue_of(0.25, 1, 0.5), (0.25 / 0.75 + 2) / 6, "green dominant")
		near(Tint.hue_of(0.5, 0.25, 1), (0.25 / 0.75 + 4) / 6, "blue dominant")
	end)

	helpers.it("has no hue below a chroma of 0.05", function()
		helpers.assert_nil(Tint.hue_of(0.5, 0.5, 0.5))
		helpers.assert_nil(Tint.hue_of(0.04, 0, 0))
		helpers.assert_nil(Tint.hue_of(0, 0.0499, 0))
		near(Tint.hue_of(0.05, 0, 0), 0, "exactly the threshold is chromatic")
		near(Tint.hue_of(0, 0.05, 0), 2 / 6, "threshold green")
	end)
end)

helpers.describe("tooltip tint mix", function()
	local neutral = { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.4 }
	local function mix(requested, lightness, saturation)
		return Tint.mix(requested, { lightness = lightness or 0.3, saturation = saturation or 0.6,
			alpha = 0.75, neutral = neutral })
	end

	helpers.it("imposes lightness and saturation and keeps the hue in every sector", function()
		-- colorsys.hls_to_rgb(h, 0.3, 0.6): max 0.48, min 0.12.
		local hi, lo = 0.48, 0.12
		local function between(f) return lo + (hi - lo) * f end
		local cases = {
			{ { red = 1, green = 0.25, blue = 0 }, hi, between(0.25), lo },
			{ { red = 0.75, green = 1, blue = 0 }, between(0.75), hi, lo },
			{ { red = 0, green = 1, blue = 0.25 }, lo, hi, between(0.25) },
			{ { red = 0, green = 0.75, blue = 1 }, lo, between(0.75), hi },
			{ { red = 0.25, green = 0, blue = 1 }, between(0.25), lo, hi },
			{ { red = 1, green = 0, blue = 0.25 }, hi, lo, between(0.25) },
		}
		for index, case in ipairs(cases) do
			local out = mix(case[1])
			rgb(out, case[2], case[3], case[4], "sector " .. index)
			helpers.assert_eq(out.alpha, 0.75)
		end
	end)

	helpers.it("computes chroma from a lightness above one half", function()
		-- colorsys.hls_to_rgb(0, 0.8, 0.5) = (0.9, 0.7, 0.7)
		rgb(mix({ red = 1, green = 0, blue = 0 }, 0.8, 0.5), 0.9, 0.7, 0.7, "light red")
	end)

	helpers.it("clamps the accent's channels and treats a missing one as zero", function()
		-- red 2 clamps to 1, so the hue is that of (1, 0.5, 0): 30 degrees.
		rgb(mix({ red = 2, green = 0.5 }), 0.48, 0.30, 0.12, "over range")
		rgb(mix({ green = 2, red = 0.5 }), 0.30, 0.48, 0.12, "over range green")
		rgb(mix({ blue = 2, green = 0.5 }), 0.12, 0.30, 0.48, "over range blue")
		rgb(mix({ red = 1, green = -1 }), 0.48, 0.12, 0.12, "under range green")
		rgb(mix({ green = 1, red = -1 }), 0.12, 0.48, 0.12, "under range red")
		rgb(mix({ red = 1, blue = -1 }), 0.48, 0.12, 0.12, "under range blue")
		rgb(mix({ green = 0.5 }), 0.12, 0.48, 0.12, "green alone")
		rgb(mix({ red = 0.5 }), 0.48, 0.12, 0.12, "red alone")
		rgb(mix({ blue = 0.5 }), 0.12, 0.12, 0.48, "blue alone")
	end)

	helpers.it("keeps every output channel within 0 and 1", function()
		-- saturation 2 at lightness 0.5 puts the chroma at 2: 1.5 and -0.5.
		rgb(mix({ red = 1 }, 0.5, 2), 1, 0, 0, "clamp red")
		rgb(mix({ green = 1 }, 0.5, 2), 0, 1, 0, "clamp green")
		rgb(mix({ blue = 1 }, 0.5, 2), 0, 0, 1, "clamp blue")
	end)

	helpers.it("answers the neutral colour without an accent or a hue", function()
		helpers.assert_true(rawequal(mix(nil), neutral))
		helpers.assert_true(rawequal(mix("red"), neutral))
		helpers.assert_true(rawequal(mix({ red = 0.4, green = 0.4, blue = 0.4 }), neutral))
		helpers.assert_true(rawequal(mix({}), neutral))
	end)
end)
