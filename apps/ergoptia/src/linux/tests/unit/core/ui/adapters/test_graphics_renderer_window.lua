--- tests/unit/core/ui/adapters/test_graphics_renderer_window.lua

--- ==============================================================================
--- MODULE: The Preview's Window (Linux)
--- DESCRIPTION:
--- The preview appears on a keystroke, so its window must never take the focus
--- or a click, and must be placed with the size it is about to have. These cases
--- read what the window manager sees when it is mapped, what it paints, and the
--- image drawn without a window.
--- ==============================================================================

local h = require("tests.helpers")
local World = require("tests.support.core.ui.renderer_world")

local restore_loaded = World.keep_loaded()

h.describe("the preview is shown", function()
	h.it("(preview-window) in a bare popup that never takes the focus or a click, named before it is mapped", function()
		for _, case in ipairs({ { role = "tool-tip", reader = false }, { role = "notification", reader = true } }) do
			local renderer, gtk, log = World.bound({ screen_reader = case.reader, text_scale = 1 })
			gtk.visual = "argb"
			h.assert_eq(renderer.show(World.ROWS, World.options()), true)
			local window = gtk.windows[1]
			h.assert_eq(window.mapped, { type = 1, app_paintable = true, decorated = false, skip_taskbar_hint = true,
				skip_pager_hint = true, keep_above = true, accept_focus = false, focus_on_map = false, visual = "argb",
				size = { 60, 34 }, position = { 11, 20 }, role = case.role, name = "abcd; ef" })
			h.assert_eq(window.input_region, { { empty = true }, 0, 0 }, "every click goes through")
			h.assert_eq(window.calls.queue_draw, 1)
			h.assert_eq(renderer.is_visible(), true)
			h.assert_eq(#log.reports, 0)
		end
	end)

	h.it("(preview-window) at the place computed for its own size, frame and offsets", function()
		local renderer, gtk, log = World.bound()
		renderer.show(World.ROWS, World.options())
		h.assert_eq(log.placed, { { anchor = World.ANCHOR, size = { w = 60, h = 34 }, screen = World.SCREEN,
			offsets = { caret_offset_x = 1, caret_offset_y = 2, window_offset_y = 3, screen_margin = 12 } } })
		h.assert_nil(gtk.windows[1].mapped.visual, "a screen without an alpha visual keeps its own")
		local position = renderer.position()
		h.assert_eq(position, { x = 11, y = 20 })
		position.x = 0
		h.assert_eq(renderer.position(), { x = 11, y = 20 }, "the caller gets its own copy")
	end)

	h.it("(preview-window) in one window, painted from the last rows", function()
		local renderer, gtk = World.bound()
		h.assert_nil(renderer.position(), "nowhere before the first preview")
		renderer.realize_window()
		h.assert_eq({ #gtk.windows, gtk.windows[1].calls.realize, gtk.windows[1].mapped == nil }, { 1, 1, true })
		h.assert_eq(World.drawn_by(gtk.windows[1]), { texts = {} }, "an early paint draws nothing")
		renderer.show(World.ROWS, World.options())
		h.assert_eq(World.drawn_by(gtk.windows[1]).texts, { "abcd", "ef" })
		renderer.show({ { text = "new" } }, World.options())
		h.assert_eq(World.drawn_by(gtk.windows[1]).texts, { "new" })
		h.assert_eq(#gtk.windows, 1)
	end)

	h.it("(preview-window) in its category's tint, opaque under high contrast, at the desktop's text scale", function()
		local neutral, tinted = { 0.1, 0.2, 0.3, 0.75 }, { 0.375, 0.125, 0.125, 0.75 }
		local renderer, gtk = World.bound()
		renderer.show(World.ROWS, World.options())
		h.assert_eq(World.drawn_by(gtk.windows[1]).panel, neutral)
		local options = World.options()
		options.accent = { red = 1, green = 0, blue = 0 }
		renderer.show(World.ROWS, options)
		h.assert_eq(World.drawn_by(gtk.windows[1]).panel, tinted)

		renderer, gtk = World.bound({ high_contrast = true, text_scale = 2 })
		renderer.show(World.ROWS, options)
		h.assert_eq(World.drawn_by(gtk.windows[1]).panel, { 0.375, 0.125, 0.125, 1 })
		h.assert_eq(gtk.windows[1].mapped.size, { 100, 54 })
	end)
end)

h.describe("the preview is shown whole, or refused", function()
	h.it("(preview-window) not at all without rows", function()
		local renderer, gtk = World.bound()
		for _, rows in ipairs({ {}, "abcd", 7 }) do h.assert_eq(renderer.show(rows, World.options()), false) end
		h.assert_eq(#gtk.windows, 0)
	end)

	h.it("(preview-window) or refused at the first step GTK refuses", function()
		-- Each refusal, and the step that must not follow it.
		for method, next_step in pairs({ resize = "move", move = "show_all", show_all = "get_window", queue_draw = "none" }) do
			local renderer, gtk = World.bound()
			gtk.refuses[method] = true
			h.assert_eq(renderer.show(World.ROWS, World.options()), false, method)
			h.assert_nil(gtk.windows[1].calls[next_step], method .. " stops the preview")
			gtk.refuses[method] = nil
			h.assert_eq(renderer.show(World.ROWS, World.options()), true, method .. ": the next one is drawn")
		end
	end)

	h.it("(preview-window) even when the pointer cannot be let through, which is noted", function()
		local renderer, gtk, log = World.bound()
		gtk.raises.get_window = "no GDK window"
		h.assert_eq(renderer.show(World.ROWS, World.options()), true)
		h.assert_eq({ #log.reports, log.reports[1].level }, { 1, "debug" })
	end)

	h.it("(preview-window) and a failure reaches the caller as it was raised", function()
		local renderer, gtk = World.bound()
		local failure = { code = 7 }
		gtk.raises.show_all = failure
		local called, raised = pcall(renderer.show, World.ROWS, World.options())
		h.assert_eq({ called, rawequal(raised, failure) }, { false, true })
		gtk.raises.show_all = "GTK refusal"
		h.assert_eq({ pcall(renderer.show, World.ROWS, World.options()) }, { false, "GTK refusal" })
	end)
end)

h.describe("the preview off screen", function()
	h.it("(preview-window) is the image of the panel, rounded to whole pixels", function()
		-- Half a pixel goes up, a quarter down, in both directions.
		for _, case in ipairs({ { 0.25, 61, 35, 60.5, 34.5 }, { 0.125, 60, 34, 60.25, 34.25 } }) do
			local renderer, gtk = World.bound()
			local options = World.options({ pad_x = 10 + case[1], pad_y = 6 + case[1] })
			local result = renderer.paint_offscreen(World.ROWS, options)
			h.assert_eq({ result.image.format, result.image.w, result.image.h }, { "ARGB32", case[2], case[3] })
			h.assert_eq(World.shown_by(result.image.drawn), { panel = { 0.1, 0.2, 0.3, 0.75 }, texts = { "abcd", "ef" } })
			h.assert_eq(result.image.flushed_with, #result.image.drawn, "the pixels are ready to be read")
			h.assert_eq(result.size, { w = case[4], h = case[5] })
			h.assert_eq({ #result.metrics, result.metrics[1].text_w }, { 2, 40 })
			h.assert_eq(result.background, { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.75 })
			h.assert_true(rawequal(result.style, options.style))
			h.assert_eq({ gtk.surfaces[1].format, gtk.surfaces[1].w, gtk.surfaces[1].h }, { "ARGB32", 1, 1 }, "measured on one pixel")
			h.assert_eq(#gtk.windows, 0)
			local rounded = renderer.show(World.ROWS, options) and gtk.windows[1].mapped.size
			h.assert_eq(rounded, { case[2], case[3] }, "the window has the same size")
		end
	end)

	h.it("(preview-window) needs rows, and blames its caller", function()
		local renderer = World.bound()
		for _, rows in ipairs({ {}, "abcd" }) do
			local called, err = pcall(function()
				local image = renderer.paint_offscreen(rows, World.options())
				return image
			end)
			h.assert_eq(called, false)
			h.assert_true(tostring(err):find("test_graphics_renderer_window.*needs rows") ~= nil, tostring(err))
		end
	end)
end)

restore_loaded()
