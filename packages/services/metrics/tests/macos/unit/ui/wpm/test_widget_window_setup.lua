--- tests/unit/metrics/ui/wpm/test_widget_window_setup.lua

--- ==============================================================================
--- MODULE: WPM Widget, The Window It Draws In
--- DESCRIPTION:
--- The widget floats over every space and takes the pointer to be dragged. It is
--- set up in several steps, and the user can switch it off between any two of
--- them: the steps that are left must not touch a window that is gone, nor show
--- one macOS has kept.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local STEPS = { "level", "behavior", "mouseCallback", "canvasMouseEvents", "replaceElements", "show" }

--- Records every setup call of the canvases made from now on; `during` runs in each.
local function record_setup(during)
	local calls = {}
	local renderer = package.loaded["core.ui.adapters.graphics_renderer"]
	local create = renderer.createWindow
	renderer.createWindow = function(options)
		local canvas = create(options)
		for _, name in ipairs(STEPS) do
			local step = canvas[name]
			canvas[name] = function(self, ...)
				calls[#calls + 1] = { name = name, args = { ... } }
				local answer = step(self, ...)
				if during then during(name) end
				return answer
			end
		end
		return canvas
	end
	return calls
end

local function names(calls)
	local out = {}
	for index, call in ipairs(calls) do out[index] = call.name end
	return out
end

local function errors_in(state)
	local out = {}
	for _, line in ipairs(state.logs) do if line.level == "error" then out[#out + 1] = line.message end end
	return out
end

helpers.describe("WPM widget: its window", function()
	helpers.it("floats over every space and tells of the pointer's presses, releases and moves", function()
		with_widget(function(widget)
			local calls = record_setup()
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(names(calls), STEPS)
			helpers.assert_eq(calls[1].args, { hs.drawing.windowLevels.cursor })
			helpers.assert_eq(calls[2].args, { { "canJoinAllSpaces", "stationary" } })
			-- Presses, releases, entries and exits, moves.
			helpers.assert_eq(calls[4].args, { true, true, false, true })
		end)
	end)

	helpers.it("shows its graph from the very first speed", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(true))
			local kinds = {}
			for index, element in ipairs(state.canvases[1].elements) do kinds[index] = element.type end
			helpers.assert_eq(kinds, { "rectangle", "rectangle", "segments", "segments", "text" })
		end)
	end)

	helpers.it("is not drawn again when the widget is switched off while it is moved", function()
		with_widget(function(widget, state)
			local calls = record_setup()
			helpers.assert_true(widget.start(false))
			local canvas, drawn = state.canvases[1], #calls
			local frame = canvas.frame
			canvas.frame = function(self, place)
				local answer = frame(self, place)
				widget.stop()
				return answer
			end
			state.timers[1].run()
			helpers.assert_eq(#calls, drawn)
			helpers.assert_eq(errors_in(state), {})
		end)
	end)

	for index, step in ipairs(STEPS) do
		helpers.it("is left alone once the widget is switched off during « " .. step .. " »", function()
			with_widget(function(widget, state)
				local calls = record_setup(function(name) if name == step then widget.stop() end end)
				helpers.assert_eq(widget.start(false), false)
				helpers.assert_eq(#calls, index, "no later step runs")
				helpers.assert_eq(state.canvases[1].deleted, true)
				helpers.assert_eq(errors_in(state), {})
			end)
		end)

		helpers.it("is left alone when macOS keeps it after a stop during « " .. step .. " »", function()
			with_widget(function(widget, state)
				state.refuse_canvas_delete = true
				local calls = record_setup(function(name) if name == step then widget.stop() end end)
				helpers.assert_eq(widget.start(false), false)
				helpers.assert_eq(#calls, index, "no later step runs")
			end)
		end)

		helpers.it("is replaced when the widget is switched off and on during « " .. step .. " »", function()
			with_widget(function(widget, state)
				local restarted
				local calls = record_setup(function(name)
					if name == step and restarted == nil then
						restarted = false
						widget.stop()
						restarted = widget.start(false)
					end
				end)
				widget.start(false)
				helpers.assert_eq(restarted, true)
				helpers.assert_eq(#calls, index + #STEPS, "only the second window goes through every step")
				helpers.assert_eq({ state.canvases[1].deleted, state.canvases[2].deleted }, { true, false })
				helpers.assert_eq(errors_in(state), {})
			end)
		end)
	end
end)
