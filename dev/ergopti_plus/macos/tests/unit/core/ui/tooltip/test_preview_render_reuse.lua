--- tests/unit/core/ui/tooltip/test_preview_render_reuse.lua

--- ==============================================================================
--- MODULE: Regression — the preview is redrawn in place, at most once per
---         throttle window (preview-render-throttle)
--- DESCRIPTION:
--- The hotstring preview was hidden by the keyDown watcher on every keystroke,
--- rendered one runloop tick after each character with no throttle, and its
--- canvas was deleted and recreated whenever the row count changed. Every
--- character paid a native window rebuild, a watcher rebuild and a full layout.
---
--- ROOT CAUSE ENCODED: the same three rules Windows follows since 2026-12-12.
--- 1. The stacked canvas survives a change of row count (replaceElements).
--- 2. The first keystroke is drawn on the next runloop tick; the ones that follow
---    within [tooltip] preview_render_throttle_ms of a draw fold into one render
---    of the latest rows at its end (maintainer decision 2026-12-22, which
---    replaces the fixed wait before every draw).
--- 3. A keystroke that asked for a new preview does not hide the rows: the
---    render replaces or hides them. One that did not still dismisses them.
--- ==============================================================================

local helpers = require("tests.helpers")
local PreviewFixture = require("tests.support.ai.engine.prediction.bridge_preview_fixture")

local THROTTLE_MS = require("core.timing.engine.timings").ms("tooltip", "preview_render_throttle_ms")
local THROTTLE_SEC = THROTTLE_MS / 1000

--- Builds one preview row.
--- @param text string
--- @return table
local function row(text)
	return { text = text, trigger_label = "★", tint = nil, dimmed = false, duration = 0 }
end

--- Builds a fake keyDown event for an ordinary letter.
--- @return table
local function letter_event()
	local e = {}
	function e:getProperty() return 0 end
	function e:getKeyCode() return 0 end
	function e:getFlags() return {} end
	function e:getCharacters() return "a" end
	return e
end





-- ============================================================
-- ============================================================
-- ======= 1/ The canvas survives a change of row count =======
-- ============================================================
-- ============================================================

helpers.describe("tooltip renderer: the stacked canvas is reused in place", function()
	helpers.it("keeps the same canvas across consecutive stacks of 1, 3 and 2 rows", function()
		local Renderer = helpers.load_with_stubs("core.ui.ui.tooltip.renderer")
		local state = {}
		helpers.assert_true(Renderer.render_stacked({ row("un") }, state, nil),
			"the first stack must render")
		local canvas = Renderer.stacked_canvas
		helpers.assert_not_nil(canvas, "the first render must create the stacked canvas")
		local created = #hs.canvas.__instances

		for _, rows in ipairs({
			{ row("un"), row("deux"), row("trois") },
			{ row("un"), row("deux") },
		}) do
			helpers.assert_true(Renderer.render_stacked(rows, state, nil),
				"a stack of " .. #rows .. " rows must render")
			helpers.assert_true(rawequal(Renderer.stacked_canvas, canvas),
				"a different row count must reuse the native canvas, not delete and recreate it")
			helpers.assert_eq(#Renderer.stacked_canvas, #Renderer._build_stacked_elements(#rows),
				"the reused canvas must carry exactly the elements of the new stack")
			helpers.assert_true(canvas:isShowing(), "the reused canvas stays on screen")
		end
		helpers.assert_eq(#hs.canvas.__instances, created,
			"no native canvas may be created after the first render")
	end)
end)





-- ==================================================================
-- ==================================================================
-- ======= 2/ A burst of keystrokes arms one throttled render =======
-- ==================================================================
-- ==================================================================

helpers.describe("llm_bridge: preview renders are throttled", function()
	helpers.it("draws the first keystroke at once and folds the next ones into one render", function()
		local preview = PreviewFixture.open()
		local ok, err = pcall(function()
			local serial = preview.requests.serial()
			preview.request("a")
			helpers.assert_eq(preview.waits(), { 0 }, "the first preview waits for nothing but the next runloop tick")
			helpers.assert_eq(#preview.draws, 0, "nothing is drawn inside the keyboard callback")
			preview.advance(0)
			helpers.assert_eq(preview.draws, { "a" })

			for _, typed in ipairs({ "ab", "abc", "abcd" }) do preview.request(typed) end
			helpers.assert_eq(preview.waits(), { THROTTLE_SEC },
				"keystrokes inside the window arm a single render, at its end")
			helpers.assert_eq(THROTTLE_MS, 30, "the window is 30 ms (maintainer decision 2026-12-12)")
			helpers.assert_eq(preview.requests.serial() - serial, 4,
				"every keystroke's request is noted for the keyDown dismissal")
			preview.advance(THROTTLE_MS)
			helpers.assert_eq(preview.draws, { "a", "abcd" }, "the window draws exactly once, the latest rows")

			preview.advance(THROTTLE_MS)
			preview.request("abcde")
			helpers.assert_eq(preview.waits(), { 0 }, "a keystroke after the window is drawn at once again")
		end)
		preview.close()
		if not ok then error(err, 0) end
	end)

	helpers.it("lets a draw the surface refused hold back nothing", function()
		local preview = PreviewFixture.open()
		local ok, err = pcall(function()
			preview.refuse_draws = true
			preview.request("a")
			preview.advance(0)
			helpers.assert_eq(#preview.draws, 0)
			preview.refuse_draws = false
			preview.request("ab")
			helpers.assert_eq(preview.waits(), { 0 }, "only pixels on screen open a window")
			preview.advance(0)
			helpers.assert_eq(preview.draws, { "ab" })
		end)
		preview.close()
		if not ok then error(err, 0) end
	end)
end)

require("tests.lua.core_ui.tooltip_draw_throttle_contract").register(helpers, helpers.shared, PreviewFixture.open)





-- ====================================================================
-- ====================================================================
-- ======= 3/ A keystroke that asks for a preview does not hide =======
-- ====================================================================
-- ====================================================================

--- Loads the real hotstring tooltip over a renderer double and a captured tap.
--- @return table module, table calls, function keydown, function restore
local function load_hotstring_tooltip()
	helpers.load_with_stubs("core.logger.engine.logger")
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	local calls = { render = 0, hide_stacked = 0 }
	local previous_renderer = package.loaded["core.ui.ui.tooltip.renderer"]
	package.loaded["core.ui.ui.tooltip.renderer"] = {
		render_stacked = function(_rows, _state, on_shown)
			calls.render = calls.render + 1
			if type(on_shown) == "function" then on_shown() end
			return true
		end,
		hide_stacked = function() calls.hide_stacked = calls.hide_stacked + 1; return true end,
		hide = function() return true end,
	}
	local watchers = {}
	local previous_new = hs.eventtap.new
	hs.eventtap.new = function(types, callback)
		local watcher = { types = types, callback = callback, enabled = false }
		function watcher:start() self.enabled = true; return self end
		function watcher:stop() self.enabled = false; return self end
		function watcher:isEnabled() return self.enabled end
		watchers[#watchers + 1] = watcher
		return watcher
	end
	for _, name in ipairs({ "platform.input.synthetic_input", "diagnostics.adapters.event_provenance",
		"core.events.timer_scheduler", "core.ui.ui.tooltip.preview_requests", "core.ui.ui.tooltip.hotstring" }) do
		package.loaded[name] = nil
	end
	local T = require("core.ui.ui.tooltip.hotstring")
	local keydown_type = hs.eventtap.event.types.keyDown
	local function keydown(e)
		for _, watcher in ipairs(watchers) do
			if #watcher.types == 1 and watcher.types[1] == keydown_type and watcher.enabled then
				return watcher.callback(e)
			end
		end
		error("no live keyDown dismissal watcher", 0)
	end
	local function restore()
		hs.eventtap.new = previous_new
		package.loaded["core.ui.ui.tooltip.renderer"] = previous_renderer
		package.loaded["core.ui.ui.tooltip.hotstring"] = nil
	end
	return T, calls, keydown, restore
end

--- Fires every armed timer due within the throttle window: the key dismissal
--- and the post-callback dispatcher, never the rows' own idle deadline.
local function fire_key_dismissals()
	for _, timer in ipairs(hs.timer.__timers) do
		if timer.running and timer.delay <= THROTTLE_SEC then timer:fire() end
	end
end

helpers.describe("tooltip_hotstring: no hide per keystroke", function()
	helpers.it("keeps the rows when the keystroke requested the next preview", function()
		local T, calls, keydown, restore = load_hotstring_tooltip()
		local ok, err = xpcall(function()
			helpers.assert_true(T.show_stacked({ row("bonjour") }, true), "the preview must show")
			local Requests = require("core.ui.ui.tooltip.preview_requests")
			keydown(letter_event())
			-- The keymap's tap sees the key after the watcher and requests a render.
			Requests.note()
			fire_key_dismissals()
			helpers.assert_true(T.has_visible_rows(),
				"a keystroke that continues the word must leave the rows for its render to replace")
			helpers.assert_eq(calls.hide_stacked, 0, "the canvas must not be hidden between two renders")

			helpers.assert_true(T.show_stacked({ row("bonjour"), row("bonsoir") }, true),
				"the next render reuses the visible surface")
			helpers.assert_eq(calls.hide_stacked, 0, "redrawing never hides first")
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("still dismisses after a keystroke that asked for nothing", function()
		local T, calls, keydown, restore = load_hotstring_tooltip()
		local ok, err = xpcall(function()
			helpers.assert_true(T.show_stacked({ row("bonjour") }, true), "the preview must show")
			keydown(letter_event())
			helpers.assert_true(T.has_visible_rows(), "nothing is hidden inside the eventtap callback")
			fire_key_dismissals()
			helpers.assert_true(not T.has_visible_rows(),
				"a keystroke with no preview request is an authoritative dismissal")
			helpers.assert_true(calls.hide_stacked >= 1, "the canvas itself is hidden")
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)
end)
