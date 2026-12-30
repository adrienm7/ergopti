--- tests/unit/metrics/ui/wpm/test_widget_menu_orders.lua

--- ==============================================================================
--- MODULE: WPM Widget, What The Rows Of Its Menu Do
--- DESCRIPTION:
--- Placing the widget, putting it back and applying saved settings: what each
--- answers, what is saved, and the line of the log that tells where the widget
--- went when a user says that it disappeared.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local X, Y, SCALE = "wpm_widget.pos_x", "wpm_widget.pos_y", "wpm_widget.scale"

local function lines_of(level)
	local lines = {}
	package.loaded["core.logger.engine.logger"][level] = function(_, template, ...)
		lines[#lines + 1] = select("#", ...) > 0 and string.format(template, ...) or template
	end
	return lines
end

--- Drags the window by ten points to the right and thirty down.
local function drag(canvas, x, y)
	local pointer = { x = 500, y = 500 }
	hs.mouse = hs.mouse or {}
	hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
	canvas.mouse_callback(canvas, "mouseDown", "_canvas_", x or 5, y or 5)
	pointer = { x = 510, y = 530 }
	canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
	canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
end

helpers.describe("WPM widget: placing it", function()
	for size, saved in pairs({ ["default"] = { [X] = "400", [Y] = "300" },
		["2.0"] = { [X] = "400", [Y] = "300", [SCALE] = "2.0" } }) do
		helpers.it("tells in the log where it went, at the size " .. size, function()
			with_widget(function(widget, state)
				helpers.assert_eq(widget.start(false), true)
				local told, errors = lines_of("debug"), lines_of("error")
				drag(state.canvases[1])
				helpers.assert_eq(told, { "Widget placed at 410,330, size " .. size .. "." })
				helpers.assert_eq(errors, {})
			end, saved)
		end)
	end

	helpers.it("saves nothing before the widget was ever placed", function()
		with_widget(function(widget)
			local writes = 0
			package.loaded["core.fs.adapters.storage"].set = function()
				writes = writes + 1
				return true
			end
			helpers.assert_eq(widget.start(false), true)
			widget._save_placement()
			helpers.assert_eq(writes, 0)
		end)
	end)

	helpers.it("is refused, and says why, while the widget is off", function()
		with_widget(function(widget)
			local errors = lines_of("error")
			helpers.assert_eq(widget.set_editing(true), false)
			helpers.assert_eq(errors, { "WPM widget edit refused: the widget is not running." })
			helpers.assert_eq(widget.is_editing(), false)
		end)
	end)

	helpers.it("tells when it begins and when it ends", function()
		with_widget(function(widget)
			helpers.assert_eq(widget.start(false), true)
			local told = lines_of("info")
			for _, wanted in ipairs({ true, true, false, false }) do
				helpers.assert_eq(widget.set_editing(wanted), true)
			end
			helpers.assert_eq(told, { "WPM widget edit started.", "WPM widget edit ended." })
		end)
	end)

	helpers.it("forgets its button once it ended, though the screen was away", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			helpers.assert_eq(widget.set_editing(true), true)
			local canvas, main = state.canvases[1], hs.screen.mainScreen
			local button = canvas.elements[8].frame
			hs.screen.mainScreen = function() return nil end
			helpers.assert_eq(widget.set_editing(false), true)
			local before = canvas.current_frame.x
			drag(canvas, button.x + 1, button.y + 1)
			hs.screen.mainScreen = main
			helpers.assert_eq(canvas.current_frame.x, before + 10, "the widget is dragged from there like from anywhere")
		end, { [X] = "400", [Y] = "300" })
	end)
end)

helpers.describe("WPM widget: putting it back", function()
	helpers.it("tells in the log that the place and the size are the default ones again", function()
		with_widget(function(widget)
			local told = lines_of("info")
			widget.reset_position()
			helpers.assert_eq(told, { "Widget position and size reset to default." })
		end)
	end)
end)

helpers.describe("WPM widget: applying saved settings", function()
	helpers.it("answers no while macOS keeps what the widget held", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			state.refuse_timer_once = true
			local off = { running = false, colors = true, graph = false }
			helpers.assert_eq(widget.apply_configuration(off), false)
			helpers.assert_eq(widget.apply_configuration(off), true)
		end)
	end)

	helpers.it("names settings that are no settings", function()
		with_widget(function(widget)
			for _, bad in ipairs({ { "text" }, { nil }, { {} }, { { running = 1, colors = true, graph = true } } }) do
				local ok, reason = pcall(widget.apply_configuration, bad[1])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(reason, "invalid WPM scope configuration")
			end
		end)
	end)
end)
