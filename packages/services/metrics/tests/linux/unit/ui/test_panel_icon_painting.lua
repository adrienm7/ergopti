--- tests/unit/metrics/ui/test_panel_icon_painting.lua

--- ==============================================================================
--- MODULE: The Panel Speed Icon (Linux)
--- DESCRIPTION:
--- What the panel's icon is made of: its rounded fill in the source color, the
--- digits centered on their ink, a « 1 » drawn as a bar, and the file written.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")
local Icon = require("tests.support.metrics.icon_world")
local Model = require("metrics.engine.wpm_widget_model")

local SIDE = 44

local function canon() return require("metrics.engine.wpm.constants").load() end

local function rgba(hex, alpha)
	local rgb = Model.rgb(hex)
	return { rgb.red, rgb.green, rgb.blue, alpha }
end

local function near(actual, expected, label)
	H.assert_true(math.abs(actual - expected) < 1e-6, label .. ": " .. tostring(actual) .. " ~= " .. tostring(expected))
end

--- Paints one tick of `stats` through the real painter over the fake library.
local function paint(spec, stats, body)
	local lgi, log = Icon.library(spec)
	World.with({ lgi = lgi }, {}, function()
		Readout.readout({ keep_painter = true }, function(W, readout, lines)
			local frame = readout.tick(stats, 100)
			body(log, frame, W, lines, readout)
		end)
	end)
end

--- Where the digits of `number` belong on the icon.
local function layout(number)
	local geometry = Model.icon_geometry(canon(), SIDE)
	local widths = {}
	for char in number:gmatch("%d") do widths[#widths + 1] = char == "1" and Icon.INK.I[3] or Icon.INK.other[3] end
	return Model.icon_digit_layout(widths, geometry.gap_px, Icon.INK["1"][4], SIDE, geometry.available_px,
		geometry.min_width_scale), geometry
end

H.describe("panel speed icon", function()
	H.it("is a rounded square filled with the neutral color, twice a panel slot (icon-neutral)", function()
		paint({}, Readout.typing(42, 100), function(log, frame, W)
			local r = SIDE * canon().menubar.icon_radius_ratio
			H.assert_eq(log.created, { { "ARGB32", SIDE, SIDE } })
			local fill = log.fills[1]
			H.assert_eq(fill.colour, rgba(canon().menubar.neutral_background, 1))
			local corners = { { SIDE - r, 0 }, { SIDE, r }, { SIDE, SIDE - r }, { SIDE - r, SIDE }, { r, SIDE },
				{ 0, SIDE - r }, { 0, r }, { r, 0 } }
			H.assert_eq(#fill.path, 9)
			for index, point in ipairs(corners) do
				near(fill.path[index][1], point[1], "x" .. index)
				near(fill.path[index][2], point[2], "y" .. index)
			end
			H.assert_eq(fill.path[9], "closed")
			H.assert_eq(log.written, { "/data/tray_readout/wpm-a.png" })
			H.assert_eq(W.updates[1].opts.icon, log.written[1])
			H.assert_eq(frame.number, "42")
		end)
	end)

	H.it("takes the source color at its opacity (icon-source)", function()
		paint({}, Readout.typing(42, 100, "llm"), function(log)
			H.assert_eq(log.fills[1].colour, rgba(canon().colors.bg_ai, canon().menubar.background_alpha))
		end)
	end)

	H.it("centers each digit's ink on its column in bold, grayscale (icon-digits)", function()
		paint({}, Readout.typing(42, 100), function(log)
			local row, geometry = layout("42")
			H.assert_eq(log.antialias, "GRAY")
			H.assert_eq(log.font.family, "Sans Bold")
			near(log.font.size, geometry.font_px * Icon.SCALE, "font size")
			H.assert_eq(#log.glyphs, 2)
			for index, glyph in ipairs(log.glyphs) do
				H.assert_eq(glyph.text, ({ "4", "2" })[index])
				H.assert_eq(glyph.colour, rgba(canon().menubar.text_color, 1))
				near(glyph.left, row.lefts[index], "left")
				near(glyph.width, row.widths[index], "width")
				near(glyph.baseline_top, row.top, "the flat-digit band starts on the row")
				near(glyph.height, Icon.INK.other[4] * row.scale_y, "height")
			end
		end)
	end)

	H.it("draws the digit one as a plain bar in its column (icon-one)", function()
		paint({}, Readout.typing(14, 100), function(log)
			local row = layout("14")
			H.assert_eq(#log.glyphs, 1)
			H.assert_eq(log.glyphs[1].text, "4")
			local bar = log.fills[2]
			H.assert_eq(bar.colour, rgba(canon().menubar.text_color, 1))
			near(bar.path[1][1], row.lefts[1], "left")
			near(bar.path[1][2], row.top, "top")
			near(bar.path[2][1], row.lefts[1] + row.widths[1], "right")
			near(bar.path[2][2], row.top + row.height, "bottom")
		end)
	end)
end)

H.describe("panel speed icon refusals", function()
	local function refused(spec, stats, said, before)
		local lgi = Icon.library(spec)
		World.with({ lgi = lgi }, {}, function()
			Readout.readout({ keep_painter = true }, function(W, readout, lines)
				if before then before(W) end
				H.assert_nil(readout.tick(stats, 100))
				H.assert_eq(#W.updates, 0)
				H.assert_contains(World.said(lines, "error"), said)
			end)
		end)
	end

	H.it("an image that cannot be written is not shown (icon-write)", function()
		refused({ write = "WRITE_ERROR" }, Readout.typing(42, 100), "refused")
	end)

	H.it("a font without ink for a glyph is named (icon-ink)", function()
		for _, box in ipairs({ { 0, 0, 0, 10 }, { 0, 0, 10, 0 } }) do
			refused({ ink = { ["1"] = box } }, Readout.typing(42, 100), "no ink for '1'")
		end
		refused({ ink = { I = { 0, 0, 0, 0 } } }, Readout.typing(42, 100), "no ink for 'I'")
	end)

	H.it("a stem one pixel wide or high is ink enough (icon-thin)", function()
		for _, box in ipairs({ { 0, 0, 1, 24 }, { 0, 0, 6, 1 } }) do
			paint({ ink = { I = box } }, Readout.typing(42, 100), function(log, _, W)
				H.assert_eq(#log.written, 1)
				H.assert_eq(#W.updates, 1)
			end)
		end
	end)

	H.it("only digits are painted (icon-not-digits)", function()
		refused({}, Readout.typing(-5, 100), "paints digits only", function(W) W.preview = true end)
	end)

	H.it("without the drawing library there is no icon (icon-no-library)", function()
		local loaded, preload = package.loaded.lgi, package.preload.lgi
		package.loaded.lgi, package.preload.lgi = nil, function() error("not installed") end
		local ok, failure = pcall(Readout.readout, { keep_painter = true }, function(W, readout, lines)
			H.assert_nil(readout.tick(Readout.typing(42, 100), 100))
			H.assert_eq(#W.updates, 0)
			H.assert_contains(World.said(lines, "error"), "could not be painted: refused")
		end)
		package.loaded.lgi, package.preload.lgi = loaded, preload
		if not ok then error(failure, 0) end
	end)

	H.it("an unreadable design file paints nothing (icon-no-design)", function()
		local Constants = require("metrics.engine.wpm.constants")
		local reads, good = 0, Constants.load()
		local lgi, log = Icon.library({})
		World.with({ lgi = lgi, ["metrics.engine.wpm.constants"] = {
			load = function() reads = reads + 1; if reads <= 2 then return good end return nil end,
			ledger = Constants.ledger } }, {}, function()
			Readout.readout({ keep_painter = true }, function(_, readout, lines)
				H.assert_nil(readout.tick(Readout.typing(42, 100), 100))
				H.assert_eq(#log.created, 0)
				H.assert_contains(World.said(lines, "error"), "could not be painted: refused")
				H.assert_nil(readout.tick(Readout.typing(42, 101), 101), "nothing at all without it")
			end)
		end)
	end)
end)
