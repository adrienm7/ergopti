--- tests/unit/core/ui/adapters/test_graphics_renderer_ownership.lua

--- ==============================================================================
--- MODULE: Moving and Closing the Preview (Linux)
--- DESCRIPTION:
--- GTK can refuse a move, a hide or a destroy by its answer or by raising, and
--- can call back into the driver from inside one. These cases pin that the shown
--- preview stays owned until GTK says it is gone, and that no call made in the
--- middle of another one takes effect.
--- ==============================================================================

local h = require("tests.helpers")
local RecordingLogger = require("tests.support.core.ui.recording_logger")
local World = require("tests.support.core.ui.renderer_world")

local restore_loaded = World.keep_loaded()

h.describe("the shown preview", function()
	h.it("(preview-window) follows the caret in the size and frame it was drawn with", function()
		local renderer, gtk, log = World.bound()
		h.assert_eq(renderer.move(World.ANCHOR), false, "nothing is on screen yet")
		renderer.realize_window()
		gtk.visible = true
		h.assert_eq(renderer.move(World.ANCHOR), false, "a window without rows has no size to place")
		h.assert_eq({ #log.placed, #log.reports }, { 0, 0 }, "neither is a failure")

		renderer.show(World.ROWS, World.options())
		local caret = { type = "caret", x = 90, y = 7, h = 18 }
		log.at = { x = 99.4, y = 30.5 }
		h.assert_eq(renderer.move(caret), true)
		h.assert_eq({ renderer.position(), gtk.windows[1].calls.show_all }, { { x = 99, y = 31 }, 1 }, "moved, not drawn again")
		h.assert_eq({ log.placed[2].anchor, log.placed[2].size, log.placed[2].screen }, { caret, { w = 60, h = 34 }, World.SCREEN })

		log.at = { x = 1, y = 1 }
		gtk.refuses.move = true
		h.assert_eq(renderer.move(caret), false)
		gtk.refuses.move, gtk.raises.move = nil, "GTK refusal"
		h.assert_eq(renderer.move(caret), false)
		h.assert_eq({ renderer.position(), (RecordingLogger.of_level(log.reports, "error")) }, { { x = 99, y = 31 }, 2 }, "it is still where it was")
		gtk.raises.move = nil
		renderer.hide()
		h.assert_eq(renderer.move(caret), false, "a hidden preview follows nothing")
	end)

	h.it("(preview-window) is hidden once GTK says it is, and stays owned otherwise", function()
		local renderer, gtk, log = World.bound()
		h.assert_eq({ renderer.hide(), renderer.is_visible() }, { true, false }, "there is nothing to hide")
		renderer.show(World.ROWS, World.options())
		h.assert_eq(renderer.hide(), true)
		h.assert_eq({ renderer.is_visible(), #log.reports }, { false, 0 })
		renderer.show(World.ROWS, World.options())
		gtk.refuses.hide = true
		h.assert_eq(renderer.hide(), false)
		gtk.refuses.hide, gtk.raises.hide = nil, "GTK refusal"
		h.assert_eq(renderer.hide(), false)
		h.assert_eq({ renderer.is_visible(), (RecordingLogger.of_level(log.reports, "error")) }, { true, 2 })
		gtk.raises.hide = nil
		h.assert_eq({ renderer.hide(), #gtk.windows }, { true, 1 })
	end)
end)

h.describe("the preview's window is owned until GTK lets it go", function()
	h.it("(preview-window) is on screen only when GTK plainly says so", function()
		local renderer, gtk = World.bound()
		renderer.show(World.ROWS, World.options())
		gtk.visible = 1
		h.assert_eq(renderer.is_visible(), false)
		gtk.windows[1].get_visible = function() error("a dead window") end
		h.assert_eq(renderer.is_visible(), false)
	end)

	h.it("(preview-window) is destroyed once, and a new one is built for the next preview", function()
		local renderer, gtk = World.bound()
		h.assert_eq(renderer.destroy(), true, "there is nothing to destroy")
		renderer.show(World.ROWS, World.options())
		gtk.refuses.destroy = true
		h.assert_eq(renderer.destroy(), false)
		gtk.refuses.destroy, gtk.raises.destroy = nil, "GTK refusal"
		h.assert_eq(renderer.destroy(), false)
		gtk.raises.destroy = nil
		h.assert_eq(renderer.is_visible(), true, "a window GTK kept is still owned")
		h.assert_eq(renderer.destroy(), true)
		h.assert_eq({ renderer.is_visible(), renderer.destroy(), gtk.windows[1].calls.destroy }, { false, true, 3 })
		h.assert_eq(World.drawn_by(gtk.windows[1]).texts, {}, "a late paint of the old window draws nothing")
		h.assert_eq(renderer.show(World.ROWS, World.options()), true)
		h.assert_eq(#gtk.windows, 2)
	end)

	h.it("(preview-window) refuses a call made while GTK runs another one", function()
		local renderer, gtk, log = World.bound()
		renderer.show(World.ROWS, World.options())
		local window, answers = gtk.windows[1], nil
		for _, method in ipairs({ "show_all", "hide", "destroy" }) do
			local original = window[method]
			window[method] = function(...)
				local placed = #log.placed
				answers = { renderer.show(World.ROWS, World.options()), renderer.move(World.ANCHOR), renderer.hide(), renderer.destroy(),
					#log.placed - placed }
				return original(...)
			end
			gtk.visible = true
			local outer = { show_all = "show", hide = "hide", destroy = "destroy" }
			h.assert_eq(renderer[outer[method]](World.ROWS, World.options()), true, method)
			h.assert_eq(answers, { false, false, false, false, 0 }, method)
			window[method] = original
		end
	end)
end)

restore_loaded()
