--- tests/unit/menu/engine/test_badge_centre.lua

--- ==============================================================================
--- MODULE: Badge Centring Geometry Tests
--- DESCRIPTION:
--- The pure rules that centre the tray's header pill on the measured menu:
--- the pill's place, its offset from the middle, the content identity a
--- measured width is keyed by, and the bounded persisted record.
---
--- ROOT CAUSE ENCODED: the pill was centred on an estimate of the menu's
--- width, which four photo calibrations could not keep right (2026-12-19:
--- 13 points left of the middle). These tests pin that a measured width
--- centres the pill whatever the estimate was, and that a width is never
--- applied to a content it was not measured on.
--- ==============================================================================

local helpers = require("tests.helpers")
local Centre = require("menu.engine.badge_centre")
local Json = require("core.text.engine.json")

-- The application's names and folders come from the products manifest (the
-- generated app_dirs and repo_paths), so a rename needs no edit here.
local AppDirs = require("core.fs._generated.app_dirs")
local STEM = require("core.text._generated.repo_paths").products["app.file_stem"]
local SLUG = require("core.text._generated.repo_paths").products["app.slug"]

--- Fills a test text's {LOGS}, {CACHE}, {SUPPORT}, {CONFIG} (the macOS
--- folders), {STEM} and {SLUG} with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = {
		LOGS = AppDirs.macos.relative, CACHE = AppDirs.macos.cache_relative,
		SUPPORT = AppDirs.macos.support_relative, CONFIG = AppDirs.config.macos_relative,
		STEM = STEM, SLUG = SLUG,
	}
	return (text:gsub("{(%u+)}", values))
end

--- A root content, as the badge describes it.
--- @param overrides table|nil Fields to replace.
--- @return table parts
local function parts(overrides)
	local base = {
		os = "26.7.0", font = nil, submenu = true, caption = named("{STEM}"),
		rows = { { title = "Layouts" }, { title = "Suspend    Opt + Return" }, { title = "-" } },
	}
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end





-- ================================
-- ================================
-- ======= 1/ Pill Geometry =======
-- ================================
-- ================================

helpers.describe("badge centre: the pill's place on a measured menu", function()
	helpers.it("(menu-pill-centre-2026-12-19) centres the pill on the measured width", function()
		for _, case in ipairs({ { menu = 311.6, left = 22, pill = 74, canvas = 238 },
			{ menu = 200, left = 22, pill = 60, canvas = 150 }, { menu = 480.5, left = 14, pill = 90, canvas = 420 } }) do
			local x, why = Centre.pill_x(case.menu, case.left, case.pill, case.canvas)
			helpers.assert_nil(why)
			helpers.assert_true(math.abs(Centre.offset(case.menu, case.left, x, case.pill)) < 1e-9,
				"the pill's centre is the menu's middle")
		end
	end)

	helpers.it("reads its sizes and tolerances from the shared limits", function()
		local Limits = require("menu.engine.badge_centring_limits")
		helpers.assert_eq(Centre.MAX_ENTRIES, Limits.MAX_ENTRIES)
		helpers.assert_eq(Centre.SAME_WIDTH_POINTS, Limits.SAME_WIDTH_POINTS)
		helpers.assert_eq(Centre.CENTRED_POINTS, Limits.CENTRED_POINTS)
		helpers.assert_true(not pcall(function() return Limits.MAX_ENTRY end),
			"an unknown limit raises instead of reading as nil")
		helpers.assert_true(Centre.plausible_width(Limits.MAX_MENU_POINTS), "the shared bound is a menu")
		helpers.assert_true(not Centre.plausible_width(Limits.MAX_MENU_POINTS + 1),
			"a width past the shared bound is not a menu")
	end)

	helpers.it("names the offset's direction: negative left of the middle", function()
		-- Field photo numbers: menu 1075 px, pill centre 46 px left, 3.45 px a point.
		local menu = 1075 / 3.45
		local offset = Centre.offset(menu, 22, menu / 2 - 22 - 37 - 46 / 3.45, 74)
		helpers.assert_true(math.abs(offset + 46 / 3.45) < 1e-9)
	end)

	helpers.it("keeps the pill inside its image and says it was clamped", function()
		local x, why = Centre.pill_x(600, 22, 74, 120)
		helpers.assert_eq(why, "clamped")
		helpers.assert_eq(x, 120 - 74)
		x, why = Centre.pill_x(40, 22, 74, 120)
		helpers.assert_eq(why, "clamped")
		helpers.assert_eq(x, 0)
	end)

	helpers.it("refuses geometry that cannot describe a menu", function()
		helpers.assert_nil((Centre.pill_x(0 / 0, 22, 74, 200)))
		helpers.assert_nil((Centre.pill_x(300, 22, 74, nil)))
		local x, why = Centre.pill_x(300, 22, 220, 200)
		helpers.assert_nil(x)
		helpers.assert_eq(why, "pill_wider_than_image")
		helpers.assert_true(not Centre.plausible_width(0))
		helpers.assert_true(not Centre.plausible_width(1e6))
		helpers.assert_true(Centre.plausible_width(311.6))
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Content Signature =======
-- ====================================
-- ====================================

helpers.describe("badge centre: a width belongs to the content it was measured on", function()
	helpers.it("gives one content one signature", function()
		helpers.assert_eq(Centre.signature(parts()), Centre.signature(parts()))
	end)

	helpers.it("changes the signature with everything that sizes the menu", function()
		local base = Centre.signature(parts())
		local variants = {
			macos = parts({ os = "26.8.0" }),
			font = parts({ font = { name = "Luciole-Regular", size = 13 } }),
			font_size = parts({ font = { name = "Luciole-Regular", size = 14 } }),
			submenu = parts({ submenu = false }),
			caption = parts({ caption = named("{STEM} ⏸") }),
			row_text = parts({ rows = { { title = "Layouts" }, { title = "Suspend    Opt + Enter" }, { title = "-" } } }),
			row_order = parts({ rows = { { title = "Suspend    Opt + Return" }, { title = "Layouts" }, { title = "-" } } }),
			row_icon = parts({ rows = { { title = "Layouts", icon = 16 }, { title = "Suspend    Opt + Return" }, { title = "-" } } }),
			row_check = parts({ rows = { { title = "Layouts", checked = true }, { title = "Suspend    Opt + Return" }, { title = "-" } } }),
			row_added = parts({ rows = { { title = "Layouts" }, { title = "Suspend    Opt + Return" }, { title = "-" }, { title = "Quit" } } }),
		}
		local seen = { [base] = "base" }
		for name, variant in pairs(variants) do
			local signature = Centre.signature(variant)
			helpers.assert_true(signature ~= nil, name .. " forms a signature")
			helpers.assert_true(seen[signature] == nil, name .. " is told apart from " .. tostring(seen[signature]))
			seen[signature] = name
		end
	end)

	helpers.it("refuses a content without its macOS version", function()
		local signature, why = Centre.signature(parts({ os = "" }))
		helpers.assert_nil(signature)
		helpers.assert_eq(why, "incomplete_signature")
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Width Record =======
-- ===============================
-- ===============================

helpers.describe("badge centre: the persisted widths", function()
	helpers.it("round-trips a record through its stored text", function()
		local record = Centre.new_record()
		helpers.assert_true(Centre.store(record, "a", 311.6, false))
		helpers.assert_true(Centre.store(record, "b", 280, true))
		local back, why = Centre.decode(Centre.encode(record, Json.encode), Json.decode)
		helpers.assert_nil(why)
		helpers.assert_eq(Centre.lookup(back, "a").menu_w, 311.6)
		helpers.assert_eq(Centre.lookup(back, "a").confirmed, false)
		helpers.assert_eq(Centre.lookup(back, "b").confirmed, true)
		helpers.assert_nil(Centre.lookup(back, "c"))
	end)

	helpers.it("starts empty when nothing was stored and refuses a foreign value", function()
		local empty, why = Centre.decode(nil, Json.decode)
		helpers.assert_nil(why)
		helpers.assert_nil(next(empty.entries))
		helpers.assert_eq(select(2, Centre.decode("{\"v\":0,\"entries\":[]}", Json.decode)), "unknown_format")
		helpers.assert_eq(select(2, Centre.decode("not json", Json.decode)), "unknown_format")
		helpers.assert_eq(select(2, Centre.decode(12, Json.decode)), "not_text")
		helpers.assert_eq(select(2, Centre.decode("{\"v\":1,\"entries\":[{\"sig\":\"a\",\"menu_w\":-3}]}", Json.decode)),
			"malformed_entry")
	end)

	helpers.it("keeps the most recently measured contents only", function()
		local record = Centre.new_record()
		for index = 1, Centre.MAX_ENTRIES + 5 do Centre.store(record, "c" .. index, 200 + index, false) end
		local count = 0
		for _ in pairs(record.entries) do count = count + 1 end
		helpers.assert_eq(count, Centre.MAX_ENTRIES)
		helpers.assert_nil(Centre.lookup(record, "c1"), "the oldest content is dropped")
		helpers.assert_true(Centre.lookup(record, "c" .. (Centre.MAX_ENTRIES + 5)) ~= nil)
		helpers.assert_true(not Centre.store(record, "bad", 0 / 0, false), "an implausible width is not recorded")
	end)

	helpers.it("confirms a width only when the build placed from it and the menu kept it", function()
		local previous = { menu_w = 311.6, confirmed = false }
		helpers.assert_true(Centre.confirms(previous, 311.6, 311.8))
		helpers.assert_true(not Centre.confirms(previous, 311.6, 318), "the menu changed width")
		helpers.assert_true(not Centre.confirms(previous, nil, 311.6), "the build placed from the estimate")
		helpers.assert_true(not Centre.confirms(nil, 311.6, 311.6), "nothing was measured before")
		helpers.assert_true(not Centre.confirms({ menu_w = 290 }, 311.6, 311.6), "the build used another width")
	end)
end)
