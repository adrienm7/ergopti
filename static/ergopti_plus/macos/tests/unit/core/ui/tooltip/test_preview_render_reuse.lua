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
--- 2. A burst of keystrokes arms one render, [tooltip] preview_render_throttle_ms
---    later, which draws the latest rows.
--- 3. A keystroke that asked for a new preview does not hide the rows: the
---    render replaces or hides them. One that did not still dismisses them.
--- ==============================================================================

local helpers = require("tests.helpers")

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
	helpers.it("folds three keystrokes into one render of the latest rows", function()
		local dependency_names = {
			"platform.input.synthetic_input",
			"core.events.timer_scheduler",
			"hotstrings.engine.expander.utils",
			"ai.engine",
			"ai.engine.prediction.engine",
			"modules.keystats",
			"core.ui.ui.tooltip",
			"core.ui.ui.tooltip.preview_requests",
			"ai.engine.bridge",
		}
		local previous = {}
		for _, name in ipairs(dependency_names) do previous[name] = package.loaded[name] end

		local scheduled = {}
		local shown = {}
		local action_epoch = {}
		package.loaded["platform.input.synthetic_input"] = {
			current_action_epoch = function() return action_epoch end,
		}
		local timer_scheduler = { hotstring_time = function() return _G.hs.timer.secondsSinceEpoch() end }
		function timer_scheduler.cancel(handle)
			if handle.timer == nil then return true end
			handle.timer = nil
			for _, observer in ipairs(handle.observers) do observer() end
			handle.observers = {}
			return true
		end
		function timer_scheduler.onSettled(handle, observer)
			if handle.timer == nil then observer(); return true end
			handle.observers[#handle.observers + 1] = observer
			return true
		end
		function timer_scheduler.after(delay, fn)
			local handle = { timer = {}, delay = delay, observers = {} }
			-- The native order: the handle settles, then the callback runs.
			handle.fn = function()
				timer_scheduler.cancel(handle)
				fn()
			end
			scheduled[#scheduled + 1] = handle
			return handle, true
		end
		package.loaded["core.events.timer_scheduler"] = timer_scheduler
		package.loaded["hotstrings.engine.expander.utils"] = {
			tokens_from_repl = function(value) return value end,
			plain_text = function(value) return value end,
		}
		package.loaded["ai.engine"] = {
			DEFAULT_STATE = { llm_after_hotstring = false, llm_reset_on_nav = true },
		}
		package.loaded["ai.engine.prediction.engine"] = {
			set_runtime_guard = function() end,
			init = function() return true end,
			get_llm_enabled = function() return false end,
			reset = function() return true end,
		}
		package.loaded["modules.keystats"] = {}
		package.loaded["core.ui.ui.tooltip"] = {
			set_runtime_guard = function() end,
			set_accept_callback = function() end,
			set_cancel_callback = function() end,
			set_on_show_callback = function() end,
			set_timeout = function() end,
			tint = function() return {} end,
			glyph = function() return nil, nil end,
			show_stacked = function(rows) shown[#shown + 1] = rows; return true end,
		}
		package.loaded["core.ui.ui.tooltip.preview_requests"] = nil

		local ok, err = pcall(function()
			local Bridge = helpers.load_with_stubs("ai.engine.bridge")
			local Requests = require("core.ui.ui.tooltip.preview_requests")
			local state = {
				buffer = "abc",
				mappings = {},
				groups = {},
				magic_key = "★",
				no_rescan_until = 0,
				DELAYS = { dynamichotstrings = 1 },
				preview_providers = { function(buf) return "repl:" .. buf end },
				is_repeat_feature_enabled = function() return false end,
			}
			require("ai.engine.api.context").seed(state, state.buffer or "", "")
			Bridge.init(state, { preview_star_enabled = true, preview_autocorrect_enabled = true })

			local serial = Requests.serial()
			for _, buf in ipairs({ "a", "ab", "abc" }) do
				state.buffer = buf
				Bridge.update_preview(buf)
			end
			helpers.assert_eq(#scheduled, 1,
				"three keystrokes inside the window must arm a single render, not one per key")
			helpers.assert_eq(scheduled[1].delay, THROTTLE_SEC,
				"the render waits the shared [tooltip] preview_render_throttle_ms")
			helpers.assert_eq(THROTTLE_MS, 30, "the window is 30 ms (maintainer decision 2026-12-12)")
			helpers.assert_eq(Requests.serial() - serial, 3,
				"every keystroke's request is noted for the keyDown dismissal")
			helpers.assert_eq(#shown, 0, "nothing is drawn inside the keyboard callback")

			scheduled[1].fn()
			helpers.assert_eq(#shown, 1, "the window draws exactly once")
			local text = shown[1][1] and shown[1][1].text or ""
			helpers.assert_true(tostring(text):find("abc", 1, true) ~= nil,
				"the single render draws the latest buffer's row, got " .. tostring(text))

			state.buffer = "abcd"
			Bridge.update_preview("abcd")
			helpers.assert_eq(#scheduled, 2, "a keystroke after the render arms the next window")
		end)

		for _, name in ipairs(dependency_names) do package.loaded[name] = previous[name] end
		if not ok then error(err, 0) end
	end)
end)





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
