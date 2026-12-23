--- tests/unit/core/ui/tooltip/test_renderer_native_commit.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Native Commit Regression
--- DESCRIPTION:
--- Exercises the production renderer against a faithful canvas double whose
--- native writes and visibility transitions can throw, refuse an update, or
--- return an invalid result. The renderer must never report success unless the
--- requested canvas state can be read back exactly.
---
--- ROOT CAUSE:
--- The renderer wrapped element writes and hide calls in bare pcalls, discarded
--- their outcome, and returned nil. Higher layers could therefore commit their
--- logical hidden/updated state while a stale native canvas remained visible,
--- with no ERROR reaching the file logger.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.tooltip_renderer_fixture")





-- =========================================
-- =========================================
-- ======= 1/ Faithful Canvas Double =======
-- =========================================
-- =========================================

local load_renderer = Fixture.load

--- Builds an element proxy that can reject or throw on one attribute write.
--- @param options table|nil Failure controls.
--- @return table element Canvas element proxy.
--- @return table values Backing values used for outcome assertions.
local function make_element(options)
	options = options or {}
	local values = {
		action = options.initial_action or "fill",
		text = options.initial_text or "old text",
	}
	local element = setmetatable({}, {
		__index = function(_, key)
			if options.throw_on_read == key then
				error("native " .. tostring(key) .. " read failed")
			end
			return values[key]
		end,
		__newindex = function(_, key, value)
			if options.throw_on_write == key then
				error("native " .. tostring(key) .. " write failed")
			end
			if options.refuse_write ~= key then values[key] = value end
		end,
	})
	return element, values
end

--- Builds a canvas double with the documented hide/isShowing contract.
--- @param options table|nil Failure controls.
--- @return table canvas Canvas double.
--- @return table model_values Backing values for the model-info element.
local function make_canvas(options)
	options = options or {}
	local canvas = { showing = options.showing ~= false }
	local element_count = options.element_count or 8
	for index = 1, element_count do
		local element_options = index == 7 and options.model_element or nil
		canvas[index] = select(1, make_element(element_options))
	end
	local model_values
	if element_count >= 7 then
		canvas[7], model_values = make_element(options.model_element)
	end

	function canvas:minimumTextSize()
		return { w = 100, h = 20 }
	end

	function canvas:frame(value)
		if value ~= nil then self.native_frame = value end
		return self.native_frame or { x = 0, y = 0, w = 100, h = 20 }
	end

	function canvas:show()
		if options.show_mode == "throw" then error("native show failed") end
		if options.show_mode ~= "refuse" then self.showing = true end
		if options.show_mode == "nil" then return nil end
		if options.show_mode == "false" then return false end
		return self
	end

	function canvas:hide()
		if options.hide_mode == "throw" then error("native hide failed") end
		if options.hide_mode ~= "refuse" then self.showing = false end
		if options.hide_mode == "nil" then return nil end
		if options.hide_mode == "false" then return false end
		return self
	end

	function canvas:isShowing()
		if options.status_mode == "throw" then error("native status failed") end
		if options.status_mode == "nil" then return nil end
		return self.showing
	end

	return canvas, model_values
end

--- Renders the shortcut column on a panel a footer made wider than the lines.
--- @param blocks table Render blocks.
--- @return table canvas, table renderer
local function render_panel(blocks)
	local renderer = load_renderer()
	local canvas = make_canvas()
	renderer.canvas = canvas
	renderer.resolve_placement = function() return {}, { x = 0, y = 0, w = 2000, h = 1000 } end
	renderer.compute_position = function() return { x = 0, y = 0 } end
	local shown = renderer.render(blocks, { fixed_width = 300 }, function() end)
	helpers.assert_eq(shown, true, "the panel renders")
	return canvas, renderer
end

helpers.describe("tooltip renderer: the shortcut column (llm-shortcut-column)", function()
	Fixture.it("hangs the column from the panel, not from the widest line", function()
		local canvas, renderer = render_panel({ preds = "line", labels_st = "1" })
		local labels = canvas[renderer.ELEM_LABELS]
		helpers.assert_eq(labels.action, "fill")
		helpers.assert_eq(labels.text, "1")
		helpers.assert_eq(labels.frame.w, 300, "the column fills the content width")
		helpers.assert_eq(labels.frame.x, canvas[renderer.ELEM_PREDS].frame.x, "over the lines")
		helpers.assert_eq(labels.frame.h, canvas[renderer.ELEM_PREDS].frame.h, "as tall as the lines")
		helpers.assert_eq(canvas[renderer.ELEM_PREDS].frame.w, 300, "whole lines keep the frame")
	end)

	Fixture.it("stops cut lines before the column", function()
		local canvas, renderer = render_panel({ preds = "line", labels_st = "1", line_limit = 270 })
		helpers.assert_eq(canvas[renderer.ELEM_PREDS].frame.w, 270)
		helpers.assert_eq(canvas[renderer.ELEM_LABELS].frame.w, 300)
	end)

	Fixture.it("skips the element when no row has a chord", function()
		local canvas, renderer = render_panel({ preds = "line" })
		helpers.assert_eq(canvas[renderer.ELEM_LABELS].action, "skip")
	end)
end)




--- Asserts that at least one file ERROR contains the requested marker.
--- @param errors table Captured error messages.
--- @param marker string Literal marker.
local function assert_error_logged(errors, marker)
	for _, message in ipairs(errors) do
		if message:find(marker, 1, true) then return end
	end
	error(string.format("expected an ERROR containing %q, got: %s",
		marker, table.concat(errors, " | ")), 2)
end





-- =============================================
-- =============================================
-- ======= 2/ Partial Update Commit Gate =======
-- =============================================
-- =============================================

helpers.describe("tooltip renderer native commit: partial updates", function()
	Fixture.it("returns true only after the element update is observable (renderer-native-commit)", function()
		local renderer = load_renderer()
		local canvas = make_canvas()
		renderer.canvas = canvas

		local updated = renderer.set_element_text(renderer.ELEM_INFO, "new timing")

		helpers.assert_eq(updated, true,
			"a committed native update must return strict true")
		helpers.assert_eq(canvas[renderer.ELEM_INFO].action, "fill")
		helpers.assert_eq(canvas[renderer.ELEM_INFO].text, "new timing")
	end)

	Fixture.it("returns false and logs when a native element write throws (renderer-native-commit)", function()
		local renderer, errors = load_renderer()
		local canvas = make_canvas()
		canvas[renderer.ELEM_INFO] = select(1, make_element({ throw_on_write = "text" }))
		renderer.canvas = canvas

		local updated = renderer.set_element_text(renderer.ELEM_INFO, "new timing")

		helpers.assert_eq(updated, false,
			"a thrown native element write must fail closed")
		assert_error_logged(errors, "Failed to update canvas element")
	end)

	Fixture.it("returns false and logs when a native element refuses the write (renderer-native-commit)", function()
		local renderer, errors = load_renderer()
		local canvas = make_canvas()
		local element, values = make_element({ refuse_write = "text" })
		canvas[renderer.ELEM_INFO] = element
		renderer.canvas = canvas

		local updated = renderer.set_element_text(renderer.ELEM_INFO, "new timing")

		helpers.assert_eq(updated, false,
			"an unobservable native element update must not be reported as committed")
		helpers.assert_eq(values.text, "old text",
			"the double must prove the native write was actually refused")
		assert_error_logged(errors, "did not commit")
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ Show Commit Gate =============
-- =========================================
-- =========================================

helpers.describe("tooltip renderer native commit: show transitions", function()
	local failure_modes = {
		{ label = "throw", options = { show_mode = "throw", showing = false }, marker = "Failed to show" },
		{ label = "nil", options = { show_mode = "nil", showing = false }, marker = "invalid native result" },
		{ label = "false", options = { show_mode = "false", showing = false }, marker = "invalid native result" },
		{ label = "hidden", options = { show_mode = "refuse", showing = false }, marker = "remained hidden" },
	}

	Fixture.it("returns true and starts standard watchers only after native visibility is observable (renderer-native-show-commit)", function()
		local renderer = load_renderer()
		local canvas = make_canvas({ showing = false })
		local callbacks = 0
		renderer.canvas = canvas

		local shown = renderer.render({ preds = "prediction" }, {}, function()
			callbacks = callbacks + 1
			helpers.assert_eq(canvas:isShowing(), true,
				"the callback must run only after the native read-back reports visible")
		end)

		helpers.assert_eq(shown, true, "a verified standard show must return strict true")
		helpers.assert_eq(callbacks, 1, "a committed show must arm its owner exactly once")
	end)

	Fixture.it("rejects every uncommitted standard show without invoking its callback (renderer-native-show-commit)", function()
		for _, case in ipairs(failure_modes) do
			local renderer, errors = load_renderer()
			local canvas = make_canvas(case.options)
			local callbacks = 0
			renderer.canvas = canvas

			local shown = renderer.render({ preds = "prediction" }, {}, function()
				callbacks = callbacks + 1
			end)

			helpers.assert_eq(shown, false,
				case.label .. " standard show must fail closed")
			helpers.assert_eq(callbacks, 0,
				case.label .. " standard show must not arm watchers")
			helpers.assert_eq(canvas:isShowing(), false,
				case.label .. " standard show failure must clean up any partial native visibility")
			assert_error_logged(errors, case.marker)
		end
	end)

	Fixture.it("applies the same native show gate to stacked canvases (renderer-native-show-commit)", function()
		local renderer = load_renderer()
		local committed_canvas = make_canvas({ element_count = #renderer._build_stacked_elements(1), showing = false })
		local callbacks = 0
		renderer.stacked_canvas = committed_canvas

		helpers.assert_eq(renderer.render_stacked({ { text = "expansion" } }, {}, function()
			callbacks = callbacks + 1
			helpers.assert_eq(committed_canvas:isShowing(), true)
		end), true)
		helpers.assert_eq(callbacks, 1)

		for _, case in ipairs(failure_modes) do
			renderer = load_renderer()
			local options = {}
			for key, value in pairs(case.options) do options[key] = value end
			-- One row: the size the stacked canvas keeps, so the double is reused.
			options.element_count = #renderer._build_stacked_elements(1)
			local canvas = make_canvas(options)
			callbacks = 0
			renderer.stacked_canvas = canvas

			local shown = renderer.render_stacked({ { text = "expansion" } }, {}, function()
				callbacks = callbacks + 1
			end)

			helpers.assert_eq(shown, false,
				case.label .. " stacked show must fail closed")
			helpers.assert_eq(callbacks, 0,
				case.label .. " stacked show must not arm watchers")
			helpers.assert_eq(canvas:isShowing(), false,
				case.label .. " stacked show failure must clean up any partial native visibility")
		end
	end)
end)





-- =========================================
-- =========================================
-- ======= 4/ Hide Commit Gate =============
-- =========================================
-- =========================================

helpers.describe("tooltip renderer native commit: hide transitions", function()
	Fixture.it("returns true only after both canvases report hidden (renderer-native-commit)", function()
		local renderer = load_renderer()
		local standard, model_values = make_canvas()
		local stacked = make_canvas()
		renderer.canvas = standard
		renderer.stacked_canvas = stacked

		helpers.assert_eq(renderer.hide(), true)
		helpers.assert_eq(renderer.hide_stacked(), true)
		helpers.assert_eq(standard.showing, false)
		helpers.assert_eq(stacked.showing, false)
		helpers.assert_eq(model_values.action, "skip",
			"standard cleanup must also clear the stable model-info zone")
	end)

	Fixture.it("returns false and logs when either native hide throws (renderer-native-commit)", function()
		local renderer, errors = load_renderer()
		renderer.canvas = make_canvas({ hide_mode = "throw" })
		renderer.stacked_canvas = make_canvas({ hide_mode = "throw" })

		helpers.assert_eq(renderer.hide(), false,
			"a thrown standard-canvas hide must fail closed")
		helpers.assert_eq(renderer.hide_stacked(), false,
			"a thrown stacked-canvas hide must fail closed")
		assert_error_logged(errors, "Failed to hide tooltip canvas")
		assert_error_logged(errors, "Failed to hide stacked tooltip canvas")
	end)

	Fixture.it("rejects nil and false native hide results (renderer-native-commit)", function()
		local renderer, errors = load_renderer()
		renderer.canvas = make_canvas({ hide_mode = "nil" })
		renderer.stacked_canvas = make_canvas({ hide_mode = "false" })

		helpers.assert_eq(renderer.hide(), false,
			"nil violates the documented canvas:hide return contract")
		helpers.assert_eq(renderer.hide_stacked(), false,
			"false violates the documented canvas:hide return contract")
		assert_error_logged(errors, "invalid native result")
	end)

	Fixture.it("rejects a hide that leaves the native surface showing (renderer-native-commit)", function()
		local renderer, errors = load_renderer()
		local standard = make_canvas({ hide_mode = "refuse" })
		local stacked = make_canvas({ hide_mode = "refuse" })
		renderer.canvas = standard
		renderer.stacked_canvas = stacked

		helpers.assert_eq(renderer.hide(), false,
			"a standard canvas still reporting visible must fail closed")
		helpers.assert_eq(renderer.hide_stacked(), false,
			"a stacked canvas still reporting visible must fail closed")
		helpers.assert_eq(standard.showing, true)
		helpers.assert_eq(stacked.showing, true)
		assert_error_logged(errors, "remained visible")
	end)

	Fixture.it("returns true when an optional stacked canvas was never created (renderer-native-commit)", function()
		local renderer = load_renderer()
		renderer.stacked_canvas = nil

		helpers.assert_eq(renderer.hide_stacked(), true,
			"an absent lazy canvas has no native surface left to hide")
	end)
end)
