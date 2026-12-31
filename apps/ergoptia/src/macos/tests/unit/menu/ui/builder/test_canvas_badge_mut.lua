--- tests/unit/menu/ui/builder/test_canvas_badge_mut.lua

--- ==============================================================================
--- MODULE: Canvas Badge Drawing And Publication
--- DESCRIPTION:
--- States the exact geometry, canvas elements, colours, menu item and measured
--- build of the header pill, and every refusal that leaves the menu without it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.canvas_badge"
local LOG = "canvas_badge: "
local CAPTION = require("core.text._generated.identifiers").product_names.app
local WHITE, BLACK = { white = 1 }, { white = 0 }

--- Runs a body over a fresh badge and its native, manifest and measure doubles.
--- @param body function Receives (badge, fixture).
local function with_badge(body)
	local recorder = Recorder.new("canvas_badge")
	local f = { take = recorder.take, style = "Dark", image = { "image" }, widths = { [CAPTION] = 58 },
		measured = {}, builds = {}, published = nil, started = false }
	local hs_double = {
		host = { interfaceStyle = function() return f.style end },
		drawing = { getTextDrawingSize = function(text, attributes)
			f.measured[#f.measured + 1] = { text = text, font = attributes.font, size = attributes.size }
			local width = f.widths[text]
			if width == "raises" then error("no text system", 0) end
			if width == "nothing" then return nil end
			if width == "number" then return 12 end
			return { w = width, h = 18 }
		end },
		canvas = { new = function(frame)
			recorder.note("canvas new")
			if f.no_canvas then return nil end
			f.frame = frame
			local canvas = {}
			function canvas.appendElements(_, ...)
				if f.on_draw then f.on_draw() end
				if f.draw_raises then error("no context", 0) end
				f.elements = { ... }
			end
			function canvas.imageFromCanvas(self)
				helpers.assert_true(rawequal(self, canvas))
				return f.image
			end
			function canvas.delete(self)
				helpers.assert_true(rawequal(self, canvas))
				recorder.note("canvas delete")
				if f.on_delete then f.on_delete() end
				if f.delete_raises then error("busy window", 0) end
			end
			return canvas
		end },
	}
	local doubles = {
		["core.logger.engine.logger"] = recorder.logger,
		["menu.engine.manifest_menu"] = {
			template_rows = function(key, commands, getters, children)
				f.template = { key = key, commands = commands, children = children,
					paused = getters.macos_badge_is_paused(), active = getters.macos_badge_is_active() }
				if f.frame_rows ~= nil then return f.frame_rows or nil end
				return { { label = CAPTION }, { separator = true } }
			end,
			native_composition = function(key)
				f.composition = key
				if f.no_composition then return nil end
				return function(parts)
					f.published = parts
					if f.compose_answer ~= nil then return f.compose_answer end
					return true
				end
			end,
		},
		["menu.ui.builder.badge_measure"] = {
			is_started = function() return f.started end,
			signature = function(parts)
				f.signed = parts
				return f.signature, f.signature == nil and "incomplete_signature" or nil
			end,
			placement = function(signature)
				f.asked = { signature = signature }
				return f.placement
			end,
			note_build = function(build) f.builds[#f.builds + 1] = build or "none" end,
		},
	}
	Recorder.with_hs(hs_double, function()
		Recorder.with_modules({ MODULE }, doubles, function() body(require(MODULE), f) end)
	end)
end





-- ===========================
-- ===========================
-- ======= 1/ Geometry =======
-- ===========================
-- ===========================

helpers.describe("canvas badge: geometry", function()
	helpers.it("states the calibrated native metrics", function()
		with_badge(function(badge)
			helpers.assert_eq(badge.menu_columns(), { left = 22, trailing = 22, submenu_arrow = 3, font = 14 })
			helpers.assert_eq(badge.menu_font(), { name = ".AppleSystemUIFont", size = 14 })
			helpers.assert_eq(badge.widest_slack(), { ratio = 0.06, points = 8 })
		end)
	end)

	helpers.it("covers the widest row with its slack and centres the pill between the columns", function()
		with_badge(function(badge)
			-- 100 * 1.06 + 8 = 114 ; the pill is 58 + 2 * 8 = 74 wide and 14 + 2 * 10 = 34 high.
			helpers.assert_eq(badge.layout(100, false, 58),
				{ canvas_w = 114, pill_w = 74, pill_h = 34, pill_x = 20, text_x = 20, text_w = 74 })
			helpers.assert_eq(badge.layout(100, true, 58),
				{ canvas_w = 114, pill_w = 74, pill_h = 34, pill_x = 21.5, text_x = 21.5, text_w = 74 })
			helpers.assert_eq(badge.layout(100.5, false, 58.2),
				{ canvas_w = 115, pill_w = 75, pill_h = 34, pill_x = 20, text_x = 20, text_w = 75 })
		end)
	end)

	helpers.it("never draws an image too narrow for the shifted pill", function()
		with_badge(function(badge)
			helpers.assert_eq(badge.layout(0, true, 58),
				{ canvas_w = 77, pill_w = 74, pill_h = 34, pill_x = 3, text_x = 3, text_w = 74 })
			helpers.assert_eq(badge.layout(10, false, 58).canvas_w, 74)
		end)
	end)

	helpers.it("adds the slack to a measured row only", function()
		-- A pill of no width leaves the rows alone to size the image: 1 * 1.06 + 8 = 9.06.
		with_badge(function(badge)
			helpers.assert_eq(badge.layout(0, false, -16).canvas_w, 0)
			helpers.assert_eq(badge.layout(1, false, -16).canvas_w, 10)
		end)
		with_badge(function(badge, f)
			f.widths[CAPTION] = -16
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), 0, "no row, no width")
		end)
	end)

	helpers.it("centres the pill on the measured width of the menu", function()
		with_badge(function(badge, f)
			-- 260 / 2 - 22 - 74 / 2 = 71 in an image of 200 * 1.06 + 8 = 220.
			helpers.assert_eq(badge.layout(200, true, 58, 260),
				{ canvas_w = 220, pill_w = 74, pill_h = 34, pill_x = 71, text_x = 71, text_w = 74, placed_from = 260 })
			helpers.assert_eq(f.take(), {})
			-- The estimate gives 114, too narrow for that place: 260 / 2 - 22 + 74 / 2 = 145.
			helpers.assert_eq(badge.layout(100, true, 58, 260),
				{ canvas_w = 145, pill_w = 74, pill_h = 34, pill_x = 71, text_x = 71, text_w = 74, placed_from = 260 })
			helpers.assert_eq(f.take(), {})
			-- A menu narrower than its own pill is a wrong measurement.
			helpers.assert_eq(badge.layout(100, true, 58, 100),
				{ canvas_w = 114, pill_w = 74, pill_h = 34, pill_x = 0, text_x = 0, text_w = 74, placed_from = 100 })
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "The measured 100.0-point menu is too narrow for its own pill." })
			helpers.assert_eq(badge.layout(100, true, 58, -1),
				{ canvas_w = 114, pill_w = 74, pill_h = 34, pill_x = 21.5, text_x = 21.5, text_w = 74 })
			helpers.assert_eq(f.take(), { "error " .. LOG
				.. "The measured menu width cannot place the pill (invalid_geometry); it keeps its estimated place." })
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Drawing =======
-- ==========================
-- ==========================

--- The elements of the 74-point pill drawn at x = 20.
local function elements(fill, stroke, text_color)
	return {
		{ type = "rectangle", action = stroke and "strokeAndFill" or "fill", fillColor = fill,
			roundedRectRadii = { xRadius = 8, yRadius = 8 }, frame = { x = 20, y = 0, w = 74, h = 34 },
			strokeColor = stroke, strokeWidth = stroke and 1 or nil },
		{ type = "text", text = CAPTION, textColor = text_color, textAlignment = "center", textSize = 14,
			textFont = "Helvetica-Bold", frame = { x = 20, y = 8, w = 74, h = 34 } },
	}
end

helpers.describe("canvas badge: drawing and publication", function()
	helpers.it("draws the pill in each appearance and pause state", function()
		for _, case in ipairs({
			{ style = "Dark", fill = WHITE, text = { white = 0.1 } },
			{ style = "Light", fill = { white = 0.15 }, text = WHITE },
			{ style = "Dark", paused = true, fill = BLACK, stroke = WHITE, text = WHITE },
			{ style = "Light", paused = true, fill = WHITE, stroke = BLACK, text = BLACK },
		}) do
			with_badge(function(badge, f)
				f.style, f.widths.Row = case.style, 100
				helpers.assert_eq(badge.prepend_to({ { title = "Row" } }, { paused = case.paused }, function() end), 114)
				helpers.assert_eq(f.elements, elements(case.fill, case.stroke, case.text))
				helpers.assert_eq(f.frame, { x = 0, y = 0, w = 114, h = 34 })
				helpers.assert_eq(f.template, { key = "macos_canvas_badge_frame", commands = {}, children = {},
					paused = case.paused == true, active = case.paused ~= true })
				helpers.assert_eq(f.composition, "macos_canvas_badge_root")
				helpers.assert_eq(f.take(), { "canvas new",
					"debug " .. LOG .. "Canvas badge built (canvas_w=114 pill_w=74 paused=" .. tostring(case.paused) .. ").",
					"canvas delete" })
			end)
		end
	end)

	helpers.it("publishes the image, its spoken caption and the click above the body", function()
		with_badge(function(badge, f)
			f.widths.Row = 100
			local items, on_click = { { title = "Row" } }, function() end
			badge.prepend_to(items, nil, on_click)
			helpers.assert_true(rawequal(f.published.body, items))
			helpers.assert_eq(f.published.boundary, { { title = "-" } })
			local item = f.published.badge[1]
			helpers.assert_eq(#f.published.badge, 1)
			helpers.assert_true(rawequal(item.image, f.image) and rawequal(item.fn, on_click))
			helpers.assert_eq({ item.title, item.tooltip }, { "", CAPTION })
			helpers.assert_eq(f.builds, { "none", { canvas_w = 114, pill_x = 20, pill_w = 74, left = 22 } })
		end)
	end)

	helpers.it("measures its own text in bold and falls back to eighty points", function()
		with_badge(function(badge, f)
			badge.prepend_to({}, {}, function() end)
			helpers.assert_eq(f.measured, { { text = CAPTION, font = "Helvetica-Bold", size = 14 } })
		end)
		for _, answer in ipairs({ "raises", "nothing" }) do
			with_badge(function(badge, f)
				f.widths[CAPTION] = answer
				helpers.assert_eq(badge.prepend_to({}, {}, function() end), 96)
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Widest Row ========
-- ==============================
-- ==============================

--- The image width for these root rows, a text-less pill being 16 points wide.
local function width_of(rows, widths, drawn_titles, font)
	local column, fixture
	with_badge(function(badge, f)
		for text, width in pairs(widths) do f.widths[text] = width end
		f.widths[CAPTION] = 0
		if font then badge.measure_rows_in(font) end
		column, fixture = badge.prepend_to(rows, {}, function() end, drawn_titles), f
	end)
	return column, fixture
end

helpers.describe("canvas badge: the widest root row", function()
	helpers.it("measures every text title in the menu font, whatever its place", function()
		local column, f = width_of({ { title = "A" }, { title = "B" }, { title = "C" }, { title = "-" }, { title = "" }, {} },
			{ A = 50, B = 100, C = 60, ["-"] = 500, [""] = 500 })
		helpers.assert_eq(column, 114)
		helpers.assert_eq({ f.measured[2], f.measured[4], #f.measured }, {
			{ text = "A", font = ".AppleSystemUIFont", size = 14 }, { text = "C", font = ".AppleSystemUIFont", size = 14 }, 4 })
	end)

	helpers.it("measures in the reading font until the system font is named again", function()
		local _, f = width_of({ { title = "A" } }, { A = 50 }, nil, { name = "Luciole", size = 13 })
		helpers.assert_eq(f.measured[2], { text = "A", font = "Luciole", size = 13 })
		with_badge(function(badge, g)
			g.widths.A = 50
			badge.measure_rows_in({ name = "Luciole", size = 13 })
			badge.measure_rows_in(nil)
			badge.prepend_to({ { title = "A" } }, {}, function() end)
			helpers.assert_eq(g.measured[2].font, ".AppleSystemUIFont")
		end)
	end)

	helpers.it("ignores a title that cannot be measured", function()
		for _, answer in ipairs({ "raises", "nothing", "number", false }) do
			-- 50 * 1.06 + 8 = 61
			helpers.assert_eq(width_of({ { title = "A" }, { title = "B" } }, { A = 50, B = answer }), 61, tostring(answer))
		end
	end)

	helpers.it("measures the title the menu finally draws for a row", function()
		local hinted, plain = { title = "A" }, { title = "B" }
		local column, f = width_of({ hinted, plain }, { A = 10, B = 50, Hinted = 100 }, { [hinted] = "Hinted" })
		helpers.assert_eq(column, 114)
		helpers.assert_eq({ f.measured[2].text, f.measured[3].text }, { "Hinted", "B" })
	end)

	helpers.it("measures a styled title as drawn, table or userdata", function()
		local methods = { getString = function() return "Styled" end }
		for _, styled in ipairs({ { getString = methods.getString }, Recorder.userdata(methods) }) do
			local column, f = width_of({ { title = styled } }, { [styled] = 100, Styled = 20 })
			helpers.assert_eq(column, 114)
			helpers.assert_true(rawequal(f.measured[2].text, styled))
		end
	end)

	helpers.it("does not measure a title without readable text", function()
		for _, title in ipairs({ { getString = function() error("released", 0) end }, { getString = function() return "-" end },
			{ getString = function() return 5 end }, { getString = "text" }, {}, 5, true }) do
			local column, f = width_of({ { title = title } }, { [title] = 300 })
			helpers.assert_eq(#f.measured, 1)
			helpers.assert_eq(column, 16)
		end
	end)

	helpers.it("adds a row icon and its gap, also to a row without a title", function()
		local icon = Recorder.userdata({ size = function() return { w = 16, h = 16 } end })
		-- (80 + 16 + 4) * 1.06 + 8 = 114
		helpers.assert_eq(width_of({ { title = "A", image = icon } }, { A = 80 }), 114)
		local wide = Recorder.userdata({ size = function() return { w = 96, h = 16 } end })
		helpers.assert_eq(width_of({ { image = wide } }, {}), 114)
	end)

	helpers.it("ignores an icon it cannot size", function()
		for _, image in ipairs({ { size = function() return { w = 96 } end },
			Recorder.userdata({ size = function() error("released", 0) end }),
			Recorder.userdata({ size = function() return 96 end }),
			Recorder.userdata({ size = function() return { w = "96" } end }) }) do
			helpers.assert_eq(width_of({ { title = "A", image = image } }, { A = 50 }), 61)
		end
	end)

	helpers.it("keeps the arrow column when any root row opens a submenu", function()
		for _, rows in ipairs({ { { title = "A", menu = {} }, { title = "A" } }, { { title = "A" }, { title = "A", menu = {} } } }) do
			with_badge(function(badge, f)
				f.widths.A = 100
				badge.prepend_to(rows, {}, function() end)
				helpers.assert_eq(f.elements[1].frame.x, 21.5)
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Measured =======
-- ===========================
-- ===========================

helpers.describe("canvas badge: the content it hands to the centring owner", function()
	helpers.it("signs what the menu draws and places the pill from its measured width", function()
		with_badge(function(badge, f)
			f.started, f.signature, f.placement = true, "sig", { menu_w = 260, confirmed = true }
			f.widths = { [CAPTION] = 58, A = 200, Hinted = 10 }
			local icon = Recorder.userdata({ size = function() return { w = 16, h = 16 } end })
			local hinted = { title = "B" }
			badge.measure_rows_in({ name = "Luciole", size = 13 })
			badge.prepend_to({ { title = "A", menu = {} }, hinted, { image = icon }, { title = "-", checked = true },
				{ title = "A", state = "on" }, { title = "A", state = "mixed" }, { title = "A", state = "off", checked = 1 } },
				{}, function() end, { [hinted] = "Hinted" })
			helpers.assert_eq(f.signed, { font = { name = "Luciole", size = 13 }, submenu = true, caption = CAPTION, rows = {
				{ title = "A", checked = false }, { title = "Hinted", checked = false },
				{ title = "", icon = 16, checked = false }, { title = "-", checked = true },
				{ title = "A", checked = true }, { title = "A", checked = true }, { title = "A", checked = false },
			} })
			helpers.assert_eq(f.asked, { signature = "sig" })
			helpers.assert_eq(f.take()[1], "canvas new", "an identified content logs no error")
			helpers.assert_eq(f.elements[1].frame.x, 71)
			helpers.assert_eq(f.elements[2].frame.x, 71)
			helpers.assert_eq(f.builds, { "none", { signature = "sig", canvas_w = 220, pill_x = 71, pill_w = 74, left = 22,
				placed_from = 260 } })
		end)
	end)

	helpers.it("signs nothing while the owner is stopped", function()
		with_badge(function(badge, f)
			f.signature = "sig"
			badge.prepend_to({}, {}, function() end)
			helpers.assert_eq(f.signed, nil)
			helpers.assert_eq(f.asked, {})
			helpers.assert_eq(f.take()[1], "canvas new")
		end)
	end)

	helpers.it("keeps the estimate when the content cannot be identified", function()
		with_badge(function(badge, f)
			f.started = true
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), 74)
			helpers.assert_eq(f.take()[1],
				"error " .. LOG .. "The menu content cannot be identified (incomplete_signature); the pill keeps its estimated place.")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 5/ Refusals =======
-- ===========================
-- ===========================

helpers.describe("canvas badge: refusals", function()
	helpers.it("refuses a declared frame that is not a caption and a boundary", function()
		for _, rows in ipairs({ false, { { label = CAPTION } }, { { label = CAPTION }, { separator = true }, {} },
			{ { label = 5 }, { separator = true } }, { { label = "" }, { separator = true } },
			{ { label = CAPTION }, { separator = 1 } } }) do
			with_badge(function(badge, f)
				f.frame_rows = rows
				helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
				helpers.assert_eq(f.take(), { "error " .. LOG .. "Declared canvas badge presentation refused." })
				helpers.assert_eq(f.builds, { "none" })
			end)
		end
	end)

	helpers.it("refuses an undeclared or refused root composition", function()
		with_badge(function(badge, f)
			f.no_composition = true
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			helpers.assert_eq(f.take(), { "error " .. LOG .. "Declared canvas badge root composition refused." })
		end)
		with_badge(function(badge, f)
			f.compose_answer = 1
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			helpers.assert_eq(f.take()[4], "error " .. LOG .. "Completed canvas badge root publication refused.")
			helpers.assert_eq(f.builds, { "none" }, "an unpublished pill is not measured")
		end)
	end)

	helpers.it("answers false without a canvas, and draws the next time", function()
		with_badge(function(badge, f)
			f.no_canvas = true
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			helpers.assert_eq(f.take(), { "canvas new" })
			f.no_canvas = false
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), 74)
		end)
	end)

	helpers.it("releases the canvas and names a drawing that failed or gave no image", function()
		with_badge(function(badge, f)
			f.draw_raises = true
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			helpers.assert_eq(f.take(), { "canvas new", "canvas delete",
				"error " .. LOG .. "Canvas badge rendering failed: no context" })
			f.draw_raises, f.image = false, nil
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			helpers.assert_eq(f.take()[4], "error " .. LOG .. "Canvas badge rendering failed: nil.")
			helpers.assert_eq(f.published, nil)
		end)
	end)

	helpers.it("keeps a canvas it could not release and draws no other before it is", function()
		with_badge(function(badge, f)
			local refused = "error " .. LOG .. "Canvas badge cleanup failed; exact canvas retained."
			f.delete_raises = true
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			local lines = f.take()
			helpers.assert_eq({ lines[3], lines[4] }, { "canvas delete", refused })
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), false)
			helpers.assert_eq(f.take(), { "canvas delete", refused })
			f.delete_raises = false
			helpers.assert_eq(badge.prepend_to({}, {}, function() end), 74)
			lines = f.take()
			helpers.assert_eq({ lines[1], lines[2], lines[4], #lines }, { "canvas delete", "canvas new", "canvas delete", 4 })
			badge.prepend_to({}, {}, function() end)
			helpers.assert_eq(#f.take(), 3, "a released canvas is not deleted again")
		end)
	end)
end)

helpers.describe("canvas badge: refusals", function()
	helpers.it("refuses a build started while a canvas is drawn or released", function()
		for _, moment in ipairs({ "on_draw", "on_delete" }) do
			with_badge(function(badge, f)
				local nested
				f[moment] = function()
					f[moment] = nil
					nested = badge.prepend_to({}, {}, function() end)
				end
				helpers.assert_eq(badge.prepend_to({}, {}, function() end), 74)
				helpers.assert_eq(nested, false, moment)
				local lines = f.take()
				helpers.assert_eq({ lines[1], lines[3], #lines }, { "canvas new", "canvas delete", 3 })
			end)
		end
	end)
end)
