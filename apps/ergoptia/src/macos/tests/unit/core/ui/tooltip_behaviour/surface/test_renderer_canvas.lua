--- tests/unit/core/ui/tooltip_behaviour/surface/test_renderer_canvas.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Canvas
--- DESCRIPTION:
--- Proves the canvas the tooltip renderer builds, one element's native write, and
--- the show and the hide it verifies.
---
--- WHY:
--- A native refusal that is not noticed leaves pixels nobody owns, or starts the
--- watchers of a tooltip that never appeared.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_renderer_world")

local TAG = "tooltip_renderer"
local RADII = { xRadius = 6, yRadius = 6 }

--- A near-equality for values that went through a power or a hue.
local function rounded(color)
	local copy = {}
	for key, value in pairs(color) do copy[key] = string.format("%.6f", value) end
	return copy
end

helpers.describe("tooltip renderer surface: the canvas", function()
	helpers.it("builds one canvas on every Space above the cursor level, with its eight elements", function()
		World.run(nil, function(renderer, world)
			helpers.assert_eq(#world.canvases, 1)
			local canvas = world.canvases[1]
			helpers.assert_true(rawequal(renderer.canvas, canvas))
			helpers.assert_nil(renderer.stacked_canvas)
			helpers.assert_eq(canvas.frames, { { x = 0, y = 0, w = 0, h = 0 } })
			helpers.assert_eq({ canvas.level_value, canvas.behavior_value }, { 71, 72 })
			helpers.assert_eq({ table.unpack(canvas) }, {
				{ type = "rectangle", action = "fill", roundedRectRadii = RADII },
				{ type = "rectangle", action = "strokeAndFill", fillColor = { white = 0, alpha = 0 },
					strokeColor = { white = 1, alpha = 0.13 }, strokeWidth = 1, roundedRectRadii = RADII },
				{ type = "text" }, { type = "rectangle" }, { type = "text" }, { type = "text" },
				{ type = "text", action = "skip" }, { type = "text", action = "skip" },
			})
			helpers.assert_eq({ renderer.ELEM_BG, renderer.ELEM_BORDER, renderer.ELEM_PREDS, renderer.ELEM_SEPARATOR,
				renderer.ELEM_HINT, renderer.ELEM_INFO, renderer.ELEM_MODEL_INFO, renderer.ELEM_LABELS },
				{ 1, 2, 3, 4, 5, 6, 7, 8 })
			helpers.assert_true(rawequal(world.attached, renderer))
			helpers.assert_eq(renderer.follow_caret, package.loaded["core.ui.ui.tooltip.caret_follow"].follow)
		end)
	end)

	helpers.it("loads without a native canvas and then refuses to draw", function()
		World.run({ no_canvas = true }, function(renderer, world)
			helpers.assert_nil(renderer.canvas)
			helpers.assert_eq(renderer.render({ preds = "text" }, {}), false)
			helpers.assert_eq(renderer.render_stacked({ { text = "row" } }, {}), false)
			helpers.assert_eq(renderer.set_element_text(3, "text"), false)
			helpers.assert_eq(#world.errors, 3)
			helpers.assert_eq(world.errors[3][4], "canvas is unavailable")
			world.events = {}
			helpers.assert_eq(renderer.hide(), true, "an absent surface is a hidden one")
			helpers.assert_eq(renderer.hide_stacked(), true)
			helpers.assert_eq(world.events, { "forget", { "removed", "standard" }, "forget", { "removed", "stacked" } })
		end)
	end)

	helpers.it("shows an sRGB colour through the canvas's darker gamma", function()
		World.run(nil, function(renderer)
			helpers.assert_eq(rounded(renderer.srgb_to_canvas({ red = 0.5, green = 1, blue = 0.25, alpha = 0.3 })),
				rounded({ red = 0.428622, green = 1, blue = 0.183717, alpha = 0.3 }))
			helpers.assert_eq(rounded(renderer.srgb_to_canvas({ white = 0.5, alpha = 0.7 })),
				rounded({ white = 0.428622, alpha = 0.7 }))
		end)
	end)
end)

--- An element whose reads may differ from what was written.
local function element(world, read)
	local written = {}
	local double = setmetatable({}, {
		__index = function(_, key) return read(key, written[key]) end,
		__newindex = function(_, key, value) written[key] = value end,
	})
	world.canvases[1][6] = double
	return written
end

local function faithful(_, value) return value end
local TEXT, ACTION = "text write did not commit", "action write did not commit"

local refusals = {
	{ name = "another plain text", read = function(key, value) return key == "text" and "old" or value end },
	{ name = "a styled text for a plain one", read = function(key, value, world)
		return key == "text" and world.styled("text") or value end },
	{ name = "a plain text for a styled one", styled = true, read = function(key, value)
		return key == "text" and "text" or value end },
	{ name = "the draw action refused", cause = ACTION, read = function(key, value) return key == "text" and value or "skip" end },
	{ name = "the skip action refused", none = true, cause = ACTION, read = function() return "fill" end },
	{ name = "a comparison that raises", styled = true, identical = function() error("native") end },
	{ name = "a comparison that answers no boolean", styled = true, identical = function() return 1 end },
	{ name = "no comparison at all", styled = true, identical = false },
}

helpers.describe("tooltip renderer surface: one element's text", function()
	helpers.it("writes the text, draws it, and skips the element when there is none", function()
		World.run(nil, function(renderer, world)
			local written = element(world, faithful)
			helpers.assert_eq(renderer.set_element_text(6, "text"), true)
			helpers.assert_eq(written, { text = "text", action = "fill" })
			helpers.assert_eq(renderer.set_element_text(6, nil), true)
			helpers.assert_eq(written, { text = "text", action = "skip" })
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("accepts the native copy of a styled text when it is identical", function()
		World.run(nil, function(renderer, world)
			local text = world.styled("text", { size = 1 })
			element(world, function(key, value)
				return key == "text" and world.styled("text", { size = 1 }) or value
			end)
			helpers.assert_eq(renderer.set_element_text(6, text), true)
			element(world, function(key, value)
				return key == "text" and world.styled("text", { size = 2 }) or value
			end)
			helpers.assert_eq(renderer.set_element_text(6, text), false)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

	for _, case in ipairs(refusals) do
		helpers.it("reports " .. case.name, function()
			World.run(nil, function(renderer, world)
				element(world, function(key, value) return (case.read or faithful)(key, value, world) end)
				local text = case.styled and world.styled("text") or "text"
				if case.identical ~= nil then
					debug.getmetatable(world.styled("")).__index.isIdentical = case.identical or nil
				end
				if case.none then text = nil end
				helpers.assert_eq(renderer.set_element_text(6, text), false)
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_eq({ world.errors[1][1], world.errors[1][3], world.errors[1][4] },
					{ TAG, "6", case.cause or TEXT })
			end)
		end)
	end

	helpers.it("reports a comparison method it cannot even look up", function()
		World.run(nil, function(renderer, world)
			element(world, faithful)
			local text = world.styled("text")
			debug.getmetatable(text).__index = function() error("dead userdata") end
			helpers.assert_eq(renderer.set_element_text(6, text), false)
			helpers.assert_eq({ #world.errors, world.errors[1][4] }, { 1, TEXT })
		end)
	end)

	helpers.it("reports an unknown element and a write that raises, each with its cause", function()
		World.run(nil, function(renderer, world)
			helpers.assert_eq(renderer.set_element_text(99, "text"), false)
			world.canvases[1][6] = setmetatable({}, { __newindex = function() error("native write", 0) end })
			helpers.assert_eq(renderer.set_element_text(6, "text"), false)
			helpers.assert_eq({ world.errors[1][3], world.errors[1][4] }, { "99", "element is unavailable" })
			helpers.assert_eq({ world.errors[2][3], world.errors[2][4] }, { "6", "native write" })
		end)
	end)
end)

--- Every way one native visibility call can fail, for a method name. `called`
--- tells whether the native call was reached, `cause` what the report names.
local function faults(method, wrong_state)
	local function answering(value) return function() return value end end
	local function raising() error("native", 0) end
	return {
		{ name = "no method", field = method, value = "missing", called = false, cause = "missing" },
		{ name = "no visibility method", field = "isShowing", value = 3, called = false, cause = "3" },
		{ name = "a call that raises", field = method, value = raising, cause = "native" },
		{ name = "a nil answer", field = method, value = answering(nil), cause = "nil" },
		{ name = "a false answer", field = method, value = answering(false), cause = "false" },
		{ name = "a status that raises", field = "isShowing", value = raising, called = true, cause = "native" },
		{ name = "the wrong state", field = "isShowing", value = answering(wrong_state), called = true },
		{ name = "a status that is no boolean", field = "isShowing", value = answering(1), called = true, cause = "1" },
	}
end

local LABELS = { "tooltip canvas", "stacked tooltip canvas" }

--- Asserts the first report: the canvas it names, then the cause when it has one.
local function assert_report(world, case, label)
	local report = world.errors[1]
	helpers.assert_eq({ report[1], report[3], report[4] }, { TAG, label, case.cause })
	helpers.assert_eq(report.n, case.cause and 4 or 3)
end

--- Whether a native call was recorded.
local function was_called(world, event)
	for _, recorded in ipairs(world.events) do if recorded == event then return true end end
	return false
end

helpers.describe("tooltip renderer surface: a verified show and hide", function()
	for _, case in ipairs(faults("hide", true)) do
		helpers.it("a hide refuses " .. case.name, function()
			World.run(nil, function(renderer, world)
				renderer.render_stacked({ { text = "row" } }, {})
				for index, hide in ipairs({ renderer.hide, renderer.hide_stacked }) do
					local canvas = world.canvases[index]
					canvas[case.field] = case.value
					world.errors, world.events = {}, {}
					helpers.assert_eq(hide(), false)
					helpers.assert_eq(#world.errors, 1)
					assert_report(world, case, LABELS[index])
					if case.called ~= nil then
						helpers.assert_eq(was_called(world, canvas.name .. " hide"), case.called)
					end
				end
			end)
		end)
	end

	for _, case in ipairs(faults("show", false)) do
		helpers.it("a show refuses " .. case.name .. " and hides what it drew", function()
			World.run(nil, function(renderer, world)
				local started = 0
				local function start() started = started + 1 end
				renderer.render_stacked({ { text = "row" } }, {})
				for index, render in ipairs({
					function() return renderer.render({ preds = "text" }, {}, start) end,
					function() return renderer.render_stacked({ { text = "row" } }, {}, start) end,
				}) do
					local canvas = world.canvases[index]
					canvas[case.field] = case.value
					world.errors, world.events = {}, {}
					helpers.assert_eq(render(), false)
					helpers.assert_eq(started, 0, "no watcher starts for a canvas that did not show")
					assert_report(world, case, LABELS[index])
					-- A status nobody can read fails the hide that follows as well.
					helpers.assert_eq(#world.errors, case.field == "isShowing" and case.cause and 2 or 1)
					if case.called ~= nil then
						helpers.assert_eq(was_called(world, canvas.name .. " show"), case.called)
					end
					helpers.assert_contains(helpers.inspect(world.events), "removed")
					helpers.assert_eq(helpers.inspect(world.events):find("announce", 1, true), nil)
				end
			end)
		end)
	end

	helpers.it("a method that cannot be looked up is refused, for a show and a hide", function()
		for _, method in ipairs({ "show", "hide", "isShowing" }) do
			World.run(nil, function(renderer, world)
				local canvas = world.canvases[1]
				canvas[method] = nil
				setmetatable(canvas, { __index = function(_, key)
					if key == method then error("dead canvas", 0) end
				end })
				helpers.assert_eq(renderer.render({ preds = "text" }, {}), method == "hide")
				helpers.assert_eq(renderer.hide(), method == "show")
				helpers.assert_contains(helpers.inspect(world.errors), "dead canvas")
			end)
		end
	end)

	helpers.it("a render whose canvas vanished while it drew is no render", function()
		World.run(nil, function(renderer, world)
			local canvas = world.canvases[1]
			canvas[2] = setmetatable({}, { __newindex = function() renderer.canvas = nil end })
			helpers.assert_eq(renderer.render({ preds = "text" }, {}), false)
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_eq({ world.errors[1][3], world.errors[1].n }, { "tooltip canvas", 3 })
		end)
	end)
end)

helpers.describe("tooltip renderer surface: a verified show and hide (2)", function()
	helpers.it("a hide clears the model header and fails when that write is refused", function()
		World.run(nil, function(renderer, world)
			world.canvases[1][7] = { type = "text", action = "fill" }
			world.events = {}
			helpers.assert_eq(renderer.hide(), true)
			helpers.assert_eq(world.canvases[1][7].action, "skip")
			helpers.assert_eq(world.events, { "forget", { "removed", "standard" }, "standard hide" })
			world.canvases[1][7] = nil
			helpers.assert_eq(renderer.hide(), false)
			helpers.assert_eq(world.canvases[1].showing, false)
		end)
	end)
end)

return true
