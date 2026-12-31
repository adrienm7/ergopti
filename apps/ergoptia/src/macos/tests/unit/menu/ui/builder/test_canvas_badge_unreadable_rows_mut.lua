--- tests/unit/menu/ui/builder/test_canvas_badge_unreadable_rows_mut.lua

--- ==============================================================================
--- MODULE: Canvas Badge Unreadable Rows
--- DESCRIPTION:
--- A title or an icon the badge cannot read sizes nothing and is described to
--- the centring owner as absent, never as the raw value or as what a failed
--- native call raised (Lua raises any value, a table of sizes included).
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.canvas_badge"
local CAPTION = require("core.text._generated.identifiers").product_names.app

--- Builds one badge over these rows and returns what it asked and published.
--- @param rows table Root rows.
--- @param sizes table Text -> function answering its native size.
--- @return table outcome { column, signed }
local function build(rows, sizes)
	local outcome = {}
	local canvas = {
		appendElements = function() end,
		imageFromCanvas = function() return { "image" } end,
		delete = function() end,
	}
	local hs_double = {
		host = { interfaceStyle = function() return "Dark" end },
		drawing = { getTextDrawingSize = function(text) return sizes[text]() end },
		canvas = { new = function() return canvas end },
	}
	local doubles = {
		["core.logger.engine.logger"] = Recorder.new("canvas_badge").logger,
		["menu.engine.manifest_menu"] = {
			template_rows = function() return { { label = CAPTION }, { separator = true } } end,
			native_composition = function() return function() return true end end,
		},
		["menu.ui.builder.badge_measure"] = {
			is_started = function() return true end,
			signature = function(parts)
				outcome.signed = parts.rows
				return "sig"
			end,
			placement = function() return nil end,
			note_build = function() end,
		},
	}
	Recorder.with_hs(hs_double, function()
		Recorder.with_modules({ MODULE }, doubles, function()
			outcome.column = require(MODULE).prepend_to(rows, {}, function() end)
		end)
	end)
	return outcome
end

--- A native size of this width.
local function wide(width)
	return function() return { w = width, h = 18 } end
end

--- A native call that raises a value shaped like a size.
local function raises_size()
	error({ w = 500, h = 18 }, 0)
end





-- =============================
-- =============================
-- ======= 1/ Row Titles =======
-- =============================
-- =============================

helpers.describe("canvas badge: unreadable titles", function()
	helpers.it("describes a title that is no text as empty", function()
		local outcome = build({ { title = 42 }, { title = {} }, { title = true }, {} }, { [CAPTION] = wide(58) })
		local empty = { title = "", checked = false }
		helpers.assert_eq(outcome.signed, { empty, empty, empty, empty })
		-- The pill alone: 58 + 2 * 8.
		helpers.assert_eq(outcome.column, 74)
	end)

	helpers.it("ignores a size that was raised or whose width is no number", function()
		for _, size in ipairs({ raises_size, wide("500"), wide({}) }) do
			local outcome = build({ { title = "A" }, { title = "B" } },
				{ [CAPTION] = wide(58), A = size, B = wide(100) })
			-- 100 * 1.06 + 8
			helpers.assert_eq(outcome.column, 114)
			helpers.assert_eq(outcome.signed, { { title = "A", checked = false }, { title = "B", checked = false } })
		end
	end)

	helpers.it("takes eighty points for a caption whose size was raised", function()
		helpers.assert_eq(build({}, { [CAPTION] = raises_size }).column, 96)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Row Icons =======
-- ============================
-- ============================

helpers.describe("canvas badge: unreadable icons", function()
	helpers.it("describes an icon that cannot be sized as no icon", function()
		for _, size in ipairs({ raises_size, wide("16"), function() return nil end }) do
			local outcome = build({ { title = "A", image = Recorder.userdata({ size = size }) } },
				{ [CAPTION] = wide(58), A = wide(100) })
			helpers.assert_eq(outcome.column, 114)
			helpers.assert_eq(outcome.signed, { { title = "A", checked = false } })
		end
	end)
end)
