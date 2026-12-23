--- tests/unit/menu/ui/tray/test_canvas_badge_no_leak.lua

--- ==============================================================================
--- MODULE: canvas_badge — canvas handle leak regression
--- DESCRIPTION:
--- Guards against NSWindow handle leaks introduced by canvas_badge.M.prepend_to().
--- The function creates an hs.canvas object to render the pill badge, captures the
--- result as an image via :imageFromCanvas(), then MUST call :delete() before
--- returning to release the underlying NSWindow resource. A missing :delete() call
--- would accumulate one leaked handle per menu rebuild, which on a menu that
--- refreshes every few seconds would exhaust the process window limit over hours.
---
--- ROOT CAUSE ENCODED: the production code has exactly one canvas:delete() call
--- (line 116 of canvas_badge.lua). If a refactor introduces a second code path
--- that returns early, or moves the :delete() call after an error, the counter
--- assertion below will catch it immediately.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ========================================================
-- ========================================================
-- ======= 1/ Canvas Stub and Instrumentation Setup =======
-- ========================================================
-- ========================================================

--- Number of times M.prepend_to() will be called in the battery test.
local CALL_COUNT = 5

--- Dummy image sentinel returned by the mock canvas :imageFromCanvas().
local DUMMY_IMAGE = {}

--- Builds a fresh canvas stub that intercepts hs.canvas.new() and all
--- :delete() calls on the objects it creates. The counters are shared so that
--- the test suite can assert the create/delete balance after any number of
--- M.prepend_to() invocations.
--- @return table canvas_stub  The hs.canvas replacement to pass to load_with_stubs.
--- @return table counters     Shared {create_count, delete_count} tally table.
local function make_canvas_stub()
	local counters = { create_count = 0, delete_count = 0 }

	local canvas_stub = {
		-- Expose level/behavior constant tables so canvas:level() / :behavior()
		-- calls inside the module do not crash on nil indexing.
		windowLevels    = setmetatable({}, { __index = function() return 0 end }),
		windowBehaviors = setmetatable({}, { __index = function() return 0 end }),

		new = function(frame)
			counters.create_count = counters.create_count + 1
			counters.frame = frame

			-- Build a minimal mock canvas object that satisfies the surface the
			-- module calls: appendElements(), imageFromCanvas(), and delete().
			local mock = {}

			function mock:appendElements(...)
				if counters.fail_render then error("render failed") end
				-- Accept any number of element tables; no-op for test purposes
				counters.elements = { ... }
			end

			function mock:imageFromCanvas()
				-- Return a stable sentinel so the calling code can store it as `img`
				return DUMMY_IMAGE
			end

			function mock:delete()
				if counters.fail_delete then error("delete failed") end
				counters.delete_count = counters.delete_count + 1
			end

			return mock
		end,
	}

	return canvas_stub, counters
end





-- ===============================================================
-- ===============================================================
-- ======= 2/ Shared Drawing Stub and Module Instantiation =======
-- ===============================================================
-- ===============================================================

--- Minimal hs.drawing stub: getTextDrawingSize is the only entry point called
--- by canvas_badge. Returning a fixed size keeps the pill geometry deterministic
--- and avoids nil-index crashes from an absent function.
local function make_drawing_stub()
	return {
		getTextDrawingSize = function(_text, _attrs)
			return { w = 60, h = 18 }
		end,
		windowLevels = setmetatable({}, { __index = function() return 0 end }),
	}
end





-- ========================================
-- ========================================
-- ======= 3/ Regression Test Suite =======
-- ========================================
-- ========================================

helpers.describe("canvas_badge: prepend_to deletes every canvas it creates", function()
	helpers.it("cleans up a canvas when native rendering raises", function()
		local canvas, counters = make_canvas_stub()
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", { canvas = canvas, drawing = make_drawing_stub() })
		counters.fail_render = true
		helpers.assert_eq(M.prepend_to({ { title = "Row" } }, {}, function() end), false)
		helpers.assert_eq(counters.create_count, 1)
		helpers.assert_eq(counters.delete_count, 1)
	end)

	helpers.it("retries refused canvas cleanup before allocating another", function()
		local canvas, counters = make_canvas_stub()
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", { canvas = canvas, drawing = make_drawing_stub() })
		counters.fail_delete = true
		helpers.assert_eq(M.prepend_to({ { title = "Row" } }, {}, function() end), false)
		helpers.assert_eq(M.prepend_to({ { title = "Row" } }, {}, function() end), false)
		helpers.assert_eq(counters.create_count, 1, "unsettled canvas blocks a successor")
		counters.fail_delete = false
		M.prepend_to({ { title = "Row" } }, {}, function() end)
		helpers.assert_eq(counters.create_count, 2)
		helpers.assert_eq(counters.delete_count, 2)
	end)
	helpers.it("centres the pill on the whole menu width, not on its own image (2026-11-24)", function()
		-- Field photo of dev.178: the pill spanned about 30 % to 52 % of the menu,
		-- centred in its image while NSMenu draws that image after the state
		-- column and keeps the submenu-arrow column on the right.
		for _, case in ipairs({
			{ width = 20, submenu = false }, { width = 200, submenu = false },
			{ width = 20, submenu = true }, { width = 200, submenu = true },
		}) do
			local canvas, counters = make_canvas_stub()
			local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
				canvas = canvas,
				drawing = { getTextDrawingSize = function(_, attrs)
					return { w = attrs.font == "Helvetica-Bold" and 60 or case.width }
				end },
			})
			local row = { title = "Row", menu = case.submenu and {} or nil }
			M.prepend_to({ row, { title = "Other" } }, {}, function() end)
			local rect = counters.elements[1].frame
			local name = string.format("rows of %d points%s", case.width, case.submenu and " with a submenu" or "")
			helpers.assert_true(rect.x >= 0, name .. ": the pill must not start outside its image")
			helpers.assert_true(rect.x + rect.w <= counters.frame.w, name .. ": the pill must fit inside its image")
			local columns = M.menu_columns()
			helpers.assert_true(type(columns) == "table", name .. ": the menu columns are declared")
			local trailing = columns.trailing + (case.submenu and columns.submenu_arrow or 0)
			local title_column = math.max(case.width, counters.frame.w)
			local menu_w = columns.left + title_column + trailing
			helpers.assert_eq(columns.left + rect.x + rect.w / 2, menu_w / 2, name .. ": the pill is centred on the menu")
			local slack = M.widest_slack()
			helpers.assert_true(counters.frame.w > case.width, name .. ": the image is the widest row, so it sets the column")
			helpers.assert_true(counters.frame.w <= math.max(math.ceil(case.width * (1 + slack.ratio) + slack.points),
				rect.w + math.abs(trailing - columns.left)), name .. ": the image widens the menu by the slack only")
		end
	end)

	helpers.it("spans the title column a hinted row really draws (v1.0.10 photo, 2026-11-26)", function()
		-- The hint of « Suspendre » is drawn after the badge: measured on its plain
		-- caption, the image was narrower than the title column and the pill sat
		-- off the middle.
		local widths = { Suspend = 120, ["Suspend    Opt + Return"] = 230, Layouts = 190 }
		local canvas, counters = make_canvas_stub()
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas = canvas,
			drawing = { getTextDrawingSize = function(text, attrs)
				return { w = attrs.font == "Helvetica-Bold" and 60 or widths[text] }
			end },
		})
		local suspend = { title = "Suspend" }
		local rows = { { title = "Layouts", menu = {} }, suspend }
		M.prepend_to(rows, {}, function() end, { [suspend] = "Suspend    Opt + Return" })
		helpers.assert_true(counters.frame.w > 230, "the image spans the hinted row")
		local rect = counters.elements[1].frame
		local columns = M.menu_columns()
		local menu_w = columns.left + counters.frame.w + columns.trailing + columns.submenu_arrow
		helpers.assert_eq(columns.left + rect.x + rect.w / 2, menu_w / 2, "the pill is centred on the menu")
	end)

	helpers.it("keeps the right columns' excess to the calibrated few points (v1.0.10 photo, 2026-11-26)", function()
		-- A 62-point arrow column put the pill 11 points right of the middle once
		-- the real title column was measured: menu 1205 px, pill 320 px for 74
		-- points, 47 px right of the middle.
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas = make_canvas_stub(), drawing = make_drawing_stub(),
		})
		local columns = M.menu_columns()
		local excess = columns.trailing + columns.submenu_arrow - columns.left
		helpers.assert_true(excess >= 0 and excess <= 6,
			"the submenu columns exceed the state column by " .. tostring(excess) .. " points, not a few")
		local geometry = M.layout(222, true, 58)
		helpers.assert_eq(geometry.pill_x, (geometry.canvas_w + excess - geometry.pill_w) / 2)
	end)

	helpers.it("draws the image wider than the widest measured row (v1.1.1, 2026-12-03)", function()
		-- An underestimated row left the real title column wider than the image,
		-- so the pill, centred on the image, sat left of the menu's middle. Wider
		-- than every estimate, the image is the row that sets the column.
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas = make_canvas_stub(), drawing = make_drawing_stub(),
		})
		local slack = M.widest_slack()
		helpers.assert_true(slack.ratio > 0 and slack.points > 0, "the image keeps a slack over the widest row")
		for _, widest in ipairs({ 120, 222, 400 }) do
			local geometry = M.layout(widest, true, 58)
			helpers.assert_eq(geometry.canvas_w, math.ceil(widest * (1 + slack.ratio) + slack.points),
				widest .. " points: the image exceeds the widest row by the slack")
		end
	end)

	helpers.it("(menu-pill-centre-2026-12-19) centres the pill on the measured menu, not on the estimate", function()
		-- Field photo of v1.2.1-dev.3 (macOS 26.7): menu 1075 px at about 3.45 px
		-- a point, pill centre 46 px left of the middle. The estimate (widest
		-- row 217 points) fell about 27 points short of the column AppKit drew.
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas = make_canvas_stub(), drawing = make_drawing_stub(),
		})
		local menu_w = 1075 / 3.45
		local left = M.menu_columns().left
		local estimate = M.layout(217, true, 58)
		local estimated_offset = left + estimate.pill_x + estimate.pill_w / 2 - menu_w / 2
		helpers.assert_true(estimated_offset < -12, "the estimate alone reproduces the photo's offset")
		local measured = M.layout(217, true, 58, menu_w)
		helpers.assert_eq(measured.canvas_w, estimate.canvas_w, "the image keeps the width the menu was measured with")
		helpers.assert_eq(measured.placed_from, menu_w)
		local offset = left + measured.pill_x + measured.pill_w / 2 - menu_w / 2
		helpers.assert_true(math.abs(offset) <= 1, "the pill stands " .. tostring(offset) .. " points from the middle")
		helpers.assert_true(measured.pill_x >= 0 and measured.pill_x + measured.pill_w <= measured.canvas_w,
			"the pill stays inside its image")
	end)

	helpers.it("centres the caption inside the pill", function()
		local canvas, counters = make_canvas_stub()
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", { canvas = canvas, drawing = make_drawing_stub() })
		M.prepend_to({ { title = "Row", menu = {} } }, {}, function() end)
		local rect, text = counters.elements[1].frame, counters.elements[2].frame
		helpers.assert_eq(counters.elements[2].textAlignment, "center")
		helpers.assert_eq(text.x, rect.x, "the caption box starts with the pill")
		helpers.assert_eq(text.w, rect.w, "the caption box is the pill's width")
	end)

	helpers.it("delete_count equals create_count after a single call", function()
		local canvas_stub, counters = make_canvas_stub()

		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas  = canvas_stub,
			drawing = make_drawing_stub(),
		})

		local items = { { title = "Option A" }, { title = "Option B" } }
		M.prepend_to(items, {}, function() end)

		helpers.assert_eq(
			counters.create_count,
			1,
			"prepend_to must create exactly one canvas per call"
		)
		helpers.assert_eq(
			counters.delete_count,
			counters.create_count,
			"every created canvas must be deleted before prepend_to returns"
		)
	end)


	helpers.it("delete_count equals create_count after " .. CALL_COUNT .. " successive calls", function()
		local canvas_stub, counters = make_canvas_stub()

		-- Re-use the same stub across all calls to accumulate totals. The module
		-- is reloaded fresh for this test so there is no cross-test pollution.
		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas  = canvas_stub,
			drawing = make_drawing_stub(),
		})

		local items = { { title = "Option A" }, { title = "Option B" }, { title = "Option C" } }

		for i = 1, CALL_COUNT do
			-- Pass a fresh copy each time; prepend_to inserts at index 1
			local fresh = {}
			for _, v in ipairs(items) do fresh[#fresh + 1] = v end
			-- Alternate paused state to exercise both pill rendering branches
			local ctx = { paused = (i % 2 == 0) }
			M.prepend_to(fresh, ctx, function() end)
		end

		helpers.assert_eq(
			counters.create_count,
			CALL_COUNT,
			"expected exactly one canvas per prepend_to call"
		)
		helpers.assert_eq(
			counters.delete_count,
			counters.create_count,
			"canvas handle leak detected: delete_count must equal create_count"
		)
	end)


	helpers.it("image captured before delete is available to the caller", function()
		local canvas_stub, _counters = make_canvas_stub()

		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas  = canvas_stub,
			drawing = make_drawing_stub(),
		})

		local items = { { title = "Option A" } }
		M.prepend_to(items, {}, function() end)

		-- prepend_to inserts the badge at index 1; the image field must be the
		-- sentinel returned by our mock :imageFromCanvas()
		helpers.assert_true(
			#items >= 1,
			"prepend_to must insert at least one item into the list"
		)
		helpers.assert_eq(
			items[1].image,
			DUMMY_IMAGE,
			"the image stored on the badge item must be the one from imageFromCanvas"
		)
	end)


	helpers.it("prepend_to inserts badge at position 1 followed by a separator", function()
		local canvas_stub, _counters = make_canvas_stub()

		local M = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas  = canvas_stub,
			drawing = make_drawing_stub(),
		})

		local items = { { title = "Option A" }, { title = "Option B" } }
		M.prepend_to(items, {}, function() end)

		helpers.assert_eq(items[1].title, "",       "badge item title must be an empty string")
		helpers.assert_eq(items[2].title, "-",      "badge item must be followed by a separator")
		helpers.assert_eq(items[3].title, "Option A", "original items must follow the badge + separator")
	end)

end)


--- Reads canonical source translations or independently frozen prior captions.
--- @param relative string Shared-tree resource.
--- @return table
local function badge_json(relative)
	local file = assert(io.open(helpers.shared(relative), "rb"))
	local value = require("core.text.engine.json").decode(file:read("*a"))
	file:close()
	return value
end

--- Exercises the real badge producer with controlled native drawing boundaries.
--- @param body function Receives actual module, native effects, renderer and i18n.
local function with_badge_frame(body)
	return helpers.with_stub_scope({ "menu.ui.builder.canvas_badge", "menu.engine.manifest_menu", "menu.engine.renderer",
		"core.i18n.engine.i18n", "core.logger.engine.logger" }, function()
		local canvas, counters = make_canvas_stub()
		counters.draws, counters.texts, counters.events = 0, {}, {}
		local new_canvas = canvas.new
		canvas.new = function(frame)
			local native = new_canvas(frame)
			local append, image, delete = native.appendElements, native.imageFromCanvas, native.delete
			native.appendElements = function(self, ...)
				for _, element in ipairs({ ... }) do
					if element.type == "text" then counters.texts[#counters.texts + 1] = element.text end
				end
				return append(self, ...)
			end
			native.imageFromCanvas = function(self)
				counters.events[#counters.events + 1] = "image"
				return image(self)
			end
			native.delete = function(self)
				counters.events[#counters.events + 1] = "delete"
				return delete(self)
			end
			return native
		end
		local drawing = make_drawing_stub()
		local measure = drawing.getTextDrawingSize
		drawing.getTextDrawingSize = function(...)
			counters.draws = counters.draws + 1
			return measure(...)
		end
		local module = helpers.load_with_stubs("menu.ui.builder.canvas_badge", { canvas = canvas, drawing = drawing })
		return body(module, counters, require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n"))
	end)
end

helpers.describe("canvas badge consumes declared captions and boundary before native rendering", function()
	for _, locale in ipairs({ "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja",
		"ko", "nl", "no", "pl", "pt", "ru", "sv", "tr", "uk", "zh" }) do
		helpers.it("preserves the independently frozen active and paused canvas captions: " .. locale, function()
			with_badge_frame(function(module, effects, _, i18n)
				local prior = badge_json("tests/corpus/menus/macos_canvas_badge_captions.json").captions[locale]
				-- The real translator fills the product names at load: so does this one.
				local strings = require("core.i18n.engine.product_names").fill_catalogue(badge_json("core/i18n/data/locales/" .. locale .. ".json"))
				i18n.get = function(key) return strings[key] or key end
				for _, state in ipairs({ { paused = false, caption = "active" }, { paused = true, caption = "paused" } }) do
					local body = { title = "Independent native root row" }
					local items = { body }
					module.prepend_to(items, { paused = state.paused }, function() return false end)
					helpers.assert_eq(effects.texts[#effects.texts], prior[state.caption])
					helpers.assert_eq(items[1].title, "")
					helpers.assert_eq(items[1].image, DUMMY_IMAGE)
					-- An image with an empty title is silent for VoiceOver
					-- (a11y-canvas-badge-tooltip): its text is the tooltip.
					helpers.assert_eq(items[1].tooltip, prior[state.caption])
					helpers.assert_eq(items[2].title, "-")
					helpers.assert_true(rawequal(items[3], body), "native root row identity and placement survive")
				end
				helpers.assert_eq(effects.create_count, 2)
				helpers.assert_eq(effects.delete_count, 2)
				helpers.assert_eq(effects.events, { "image", "delete", "image", "delete" })
				helpers.assert_true(effects.draws > 0, "the real native draw counter is armed")
			end)
		end)
	end

	for _, section in ipairs({ "macos_canvas_badge_frame", "macos_canvas_badge_active", "macos_canvas_badge_paused" }) do
		helpers.it("refuses withdrawn " .. section .. " before text/canvas reads or item mutation", function()
			with_badge_frame(function(module, effects, renderer)
				renderer.get_root()[section] = {}
				local calls = 0
				local items = { { title = "Independent native root row" } }
				local before = items[1]
				local accepted = module.prepend_to(items, {}, function() calls = calls + 1 end)
				helpers.assert_eq(effects.draws, 0)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(effects.create_count, 0)
				helpers.assert_eq(effects.events, {})
				helpers.assert_eq(#items, 1)
				helpers.assert_true(rawequal(items[1], before))
				helpers.assert_eq(calls, 0)
			end)
		end)
	end

	for _, predicate in ipairs({ "macos_badge_is_paused", "macos_badge_is_active" }) do
		for _, control in ipairs({ "missing", "non_boolean", "throw" }) do
			helpers.it("refuses " .. control .. " actual badge predicate " .. predicate .. " before native reads", function()
				with_badge_frame(function(module, effects, renderer)
					local template = renderer.template_rows
					renderer.template_rows = function(key, commands, getters, children)
						if key == "macos_canvas_badge_frame" then
							if control == "missing" then getters[predicate] = nil
							elseif control == "non_boolean" then getters[predicate] = function() return "false" end
							else getters[predicate] = function() error("independent badge predicate refusal", 0) end end
						end
						return template(key, commands, getters, children)
					end
					local items = { { title = "Independent native root row" } }
					local accepted = module.prepend_to(items, {}, function() end)
					helpers.assert_eq(effects.draws, 0)
					helpers.assert_eq(accepted, false)
					helpers.assert_eq(effects.create_count, 0)
					helpers.assert_eq(#items, 1)
				end)
			end)
		end
	end

	helpers.it("refuses malformed badge content before native reads", function()
		with_badge_frame(function(module, effects, renderer)
			local root = renderer.get_root()
			root.macos_canvas_badge_active[1].type = "unsupported_badge_content"
			local items = { { title = "Independent native root row" } }
			local accepted = module.prepend_to(items, {}, function() end)
			helpers.assert_eq(effects.draws, 0)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(effects.create_count, 0)
			helpers.assert_eq(#items, 1)
		end)
	end)

	helpers.it("refuses a missing root frame before any native measurement", function()
		with_badge_frame(function(module, effects, renderer)
			renderer.get_root().macos_canvas_badge_frame = nil
			local items = { { title = "Independent native root row" } }
			local accepted = module.prepend_to(items, {}, function() end)
			helpers.assert_eq(effects.draws, 0)
			helpers.assert_eq(effects.create_count, 0)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(#items, 1)
		end)
	end)

	helpers.it("refuses a replaced declared boundary before native measurement", function()
		with_badge_frame(function(module, effects, renderer)
			renderer.get_root().macos_canvas_badge_frame[3] = {
				type = "label", id = "malformed_badge_boundary", i18n = "button.ok", platforms = { "hs" }, unavailable = "hide",
			}
			local items = { { title = "Independent native root row" } }
			local accepted = module.prepend_to(items, {}, function() end)
			helpers.assert_eq(effects.draws, 0)
			helpers.assert_eq(effects.create_count, 0)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(#items, 1)
		end)
	end)

	helpers.it("retains the exact native callback identity and refusal", function()
		with_badge_frame(function(module, effects)
			local calls = 0
			local clicked = function(value) calls = calls + 1; return value == "accept" end
			local items = { { title = "Independent native root row" } }
			module.prepend_to(items, { paused = true }, clicked)
			helpers.assert_true(rawequal(items[1].fn, clicked))
			helpers.assert_eq(items[1].fn("refuse"), false)
			helpers.assert_eq(items[1].fn("accept"), true)
			helpers.assert_eq(calls, 2)
			helpers.assert_eq(effects.create_count, 1)
			helpers.assert_eq(effects.delete_count, 1)
		end)
	end)
end)


helpers.describe("canvas badge completed native root composition", function()
	helpers.it("obeys actual canonical placement without rebuilding the native image callback or body", function()
		with_badge_frame(function(module, effects, renderer)
			local declaration = renderer.get_array("macos_canvas_badge_root")
			local first, second = declaration[1], declaration[2]
			local body, clicked = { title = "Actual body" }, 0
			local action = function(...) clicked = clicked + 1; return ... end
			local items = { body }
			local ok, detail = xpcall(function()
				declaration[1], declaration[2] = second, first
				module.prepend_to(items, {}, action)
				helpers.assert_eq(items[1], { title = "-" }, "the actual catalogue orders the boundary before the image")
				helpers.assert_true(rawequal(items[2].image, DUMMY_IMAGE))
				helpers.assert_true(rawequal(items[2].fn, action))
				helpers.assert_true(rawequal(items[3], body))
				helpers.assert_eq(clicked, 0)
				helpers.assert_eq(items[2].fn("native-result"), "native-result")
				helpers.assert_eq(clicked, 1)
				helpers.assert_eq(effects.events, { "image", "delete" })
			end, debug.traceback)
			declaration[1], declaration[2] = first, second
			if not ok then error(detail, 0) end
		end)
	end)
	for _, field in ipairs({ "kind", "id", "target" }) do
		helpers.it("refuses unadmitted completed-root policy before canvas allocation: " .. field, function()
			with_badge_frame(function(module, effects, renderer)
				local row = renderer.get_array("macos_canvas_badge_root")[1]
				local previous = row[field]
				local body = { title = "Actual body" }
				local items = { body }
				local ok, detail = xpcall(function()
					row[field] = field == "target" and true or ""
					helpers.assert_eq(module.prepend_to(items, {}, function() error("must not click") end), false)
					helpers.assert_eq(effects.create_count, 0)
					helpers.assert_eq(effects.delete_count, 0)
					helpers.assert_eq(effects.draws, 0)
					helpers.assert_eq(#items, 1)
					helpers.assert_true(rawequal(items[1], body))
				end, debug.traceback)
				row[field] = previous
				if not ok then error(detail, 0) end
			end)
		end)
	end
	helpers.it("keeps the historical badge boundary even when the native body is empty", function()
		with_badge_frame(function(module, effects)
			local items = {}
			module.prepend_to(items, {}, function() end)
			helpers.assert_eq(#items, 2)
			helpers.assert_true(rawequal(items[1].image, DUMMY_IMAGE))
			helpers.assert_eq(items[2], { title = "-" })
			helpers.assert_eq(effects.create_count, effects.delete_count)
		end)
	end)
end)

helpers.describe("completed root retains independent old physical order vectors", function()
	local prior = badge_json("tests/corpus/menus/macos_native_root_order.json")
	for _, vector in ipairs(prior.vectors) do
		helpers.it("preserves prior object order and boundary ownership: " .. vector.name, function()
			with_badge_frame(function(module, effects, renderer)
				local body, download = { title = "Actual completed body" }, { title = "Completed download", fn = function() return "download-ack" end }
				local items = vector.body_empty and {} or { body }
				local compose = assert(renderer.native_composition("macos_download_root"))
				helpers.assert_eq(compose({ download = vector.download and { download } or {}, body = items }), true)
				if vector.badge then module.prepend_to(items, {}, function() return "image-ack" end) end
				helpers.assert_eq(#items, #vector.expected)
				for index, kind in ipairs(vector.expected) do
					local actual = items[index]
					if kind == "badge" then
						helpers.assert_eq(actual.title, "")
						helpers.assert_true(rawequal(actual.image, DUMMY_IMAGE))
						helpers.assert_eq(actual.fn(), "image-ack")
					elseif kind == "boundary" then helpers.assert_eq(actual, { title = "-" })
					elseif kind == "download" then helpers.assert_true(rawequal(actual, download))
					elseif kind == "body" then helpers.assert_true(rawequal(actual, body))
					else error("unknown independently frozen prior role") end
				end
				helpers.assert_eq(effects.create_count, vector.badge and 1 or 0)
				helpers.assert_eq(effects.create_count, effects.delete_count)
			end)
		end)
	end
end)
