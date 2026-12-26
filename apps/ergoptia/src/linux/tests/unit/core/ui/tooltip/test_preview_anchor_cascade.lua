--- tests/unit/core/ui/tooltip/test_preview_anchor_cascade.lua

--- ==============================================================================
--- MODULE: Preview Anchor Cascade (Linux)
--- DESCRIPTION:
--- Where the preview is placed when each source answers or stays silent: the
--- caret, then the focused window, then the screen, and the bubble that follows
--- a caret which moved. A change of source is reported once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.ui.preview_fixture")

local CARET = { x = 400, y = 300, w = 0, h = 18 }
local CARET_ANCHOR = { type = "caret", x = 400, y = 300, h = 18 }
local WINDOW = { x = 100, y = 50, w = 800, h = 600 }

helpers.describe("preview anchor cascade", function()
	helpers.it("takes the caret first, then the bottom of the window, then nothing", function()
		Fixture.run(nil, function(preview, state)
			state.caret, state.window = CARET, WINDOW
			helpers.assert_eq(preview.resolve_anchor(), CARET_ANCHOR)
			state.x11 = false
			local bottom = { type = "window", x = 500, y = 638, h = 0 }
			helpers.assert_eq(preview.resolve_anchor(), bottom, "Wayland gives no usable caret")
			state.x11, state.caret = true, nil
			helpers.assert_eq(preview.resolve_anchor(), bottom)
			state.window = nil
			helpers.assert_nil(preview.resolve_anchor())
		end)
	end)

	helpers.it("accepts a caret up to the configured height", function()
		Fixture.run(nil, function(preview, state)
			state.caret = { x = 400, y = 300, w = 0, h = 80 }
			helpers.assert_eq(preview.resolve_anchor(), { type = "caret", x = 400, y = 300, h = 80 })
			state.caret = { x = 400, y = 300, w = 0, h = 81 }
			helpers.assert_nil(preview.resolve_anchor())
		end)
	end)

	helpers.it("uses no caret and no inset while the style that bounds them is unknown", function()
		Fixture.run({ init = false }, function(preview, state)
			state.caret, state.window = CARET, WINDOW
			helpers.assert_eq(preview.resolve_anchor(), { type = "window", x = 500, y = 650, h = 0 })
		end)
		Fixture.run({ init = { style = { positioning = {} } } }, function(preview, state)
			state.caret = CARET
			helpers.assert_nil(preview.resolve_anchor())
		end)
	end)

	helpers.it("reports the source once per change, with its name when it is not the caret", function()
		Fixture.run(nil, function(preview, state)
			--- Resolves twice, then returns the levels and the last text logged.
			local function report()
				state.logs = {}
				preview.resolve_anchor()
				preview.resolve_anchor()
				helpers.assert_eq(#state.logs, 1, "a source that stays is reported once")
				return state.logs[1].level, state.logs[1].text
			end
			state.caret, state.window = CARET, WINDOW
			helpers.assert_eq((report()), "debug")
			state.caret = nil
			local level, text = report()
			helpers.assert_eq(level, "info")
			helpers.assert_contains(text, "window")
			state.window = nil
			level, text = report()
			helpers.assert_eq(level, "info")
			helpers.assert_contains(text, "screen")
		end)
	end)

	helpers.it("clamps inside the real screen, else inside a plausible one", function()
		Fixture.run(nil, function(preview, state)
			helpers.assert_eq(preview.screen_frame(), { x = 0, y = 0, w = 1920, h = 1080 })
			state.screen = { x = 0, y = 0, w = 2560, h = 1440 }
			helpers.assert_eq(preview.screen_frame(), { x = 0, y = 0, w = 2560, h = 1440 })
		end)
	end)

	helpers.it("draws at the anchor, on the screen, in the style and colour of the preview", function()
		Fixture.run(nil, function(preview, state)
			state.caret = CARET
			state.screen = { x = 0, y = 0, w = 2560, h = 1440 }
			state.answer = function() return { show_tooltip = true, color = "#00ff00" } end
			helpers.assert_eq(preview.show({ Fixture.candidate("one") }, "star"), true)
			helpers.assert_eq(#state.shows, 1)
			helpers.assert_eq(state.shows[1].rows[1].text, "one")
			helpers.assert_eq(state.shows[1].opts, { style = Fixture.STYLE, accent = { red = 0, green = 1, blue = 0 },
				anchor = CARET_ANCHOR, screen = state.screen })
		end)
	end)
end)

helpers.describe("preview following the caret", function()
	helpers.it("moves the bubble, and a later redraw keeps the place", function()
		Fixture.run(nil, function(preview, state)
			state.window = WINDOW
			preview.show({ Fixture.candidate("one") }, "star")
			state.visible, state.caret, state.logs = true, CARET, {}
			helpers.assert_eq(preview.follow_caret(), true)
			helpers.assert_eq(state.moves, { CARET_ANCHOR })
			helpers.assert_eq({ #state.logs, state.logs[1].level }, { 1, "debug" }, "the new source is reported")
			helpers.assert_eq(preview.redraw(), true)
			helpers.assert_eq(state.shows[2].opts.anchor, CARET_ANCHOR)
		end)
	end)

	helpers.it("moves the suggestions too when no hotstring row is on screen", function()
		Fixture.run(nil, function(preview, state)
			state.visible, state.caret = true, CARET
			helpers.assert_eq(preview.follow_caret(), true)
			helpers.assert_eq(state.moves, { CARET_ANCHOR })
		end)
	end)

	helpers.it("moves nothing while hidden, without a caret or while the window has another owner", function()
		for name, change in pairs({
			hidden = function(state) state.visible = false end,
			unlocated = function(state) state.caret = nil end,
			drawing = function(state) state.guard.render_busy = true end,
		}) do
			Fixture.run(nil, function(preview, state)
				state.visible, state.caret = true, CARET
				change(state)
				helpers.assert_eq(preview.follow_caret(), false, name)
				helpers.assert_eq(#state.moves, 0, name)
			end)
		end
	end)

	helpers.it("keeps the drawn place when the window refused to move", function()
		for _, answer in ipairs({ false, 1 }) do
			Fixture.run(nil, function(preview, state)
				state.window = WINDOW
				preview.show({ Fixture.candidate("one") }, "star")
				state.visible, state.caret, state.logs = true, CARET, {}
				state.move = function() return answer end
				helpers.assert_eq(preview.follow_caret(), false)
				helpers.assert_eq(state.shows[1].opts.anchor.type, "window")
				helpers.assert_eq(#state.logs, 0, "no change of source to report")
			end)
		end
	end)

	helpers.it("leaves a preview that is gone where it was drawn", function()
		for name, leave in pairs({
			hidden = function(preview) preview.hide() end,
			covered = function(preview) preview.note_covered() end,
			failed = function(preview, state) state.show = function() return false end; preview.redraw() end,
		}) do
			Fixture.run(nil, function(preview, state)
				state.window = WINDOW
				preview.show({ Fixture.candidate("one") }, "star")
				leave(preview, state)
				state.visible, state.caret = true, CARET
				helpers.assert_eq(preview.follow_caret(), true, name)
				helpers.assert_eq(state.shows[1].opts.anchor.type, "window", name)
			end)
		end
	end)
end)
