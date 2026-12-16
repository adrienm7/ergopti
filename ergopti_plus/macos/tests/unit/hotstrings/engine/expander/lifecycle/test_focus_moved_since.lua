--- tests/unit/hotstrings/engine/expander/lifecycle/test_focus_moved_since.lua

--- ==============================================================================
--- MODULE: Regression — only a focus move starts a word (same-window-reset-mid-word)
--- DESCRIPTION:
--- Every context change advanced one generation and the keymap reset its buffer
--- at a KNOWN word start for all of them. A browser's address bar retitles the
--- window, moves the focused element or lets the classification expire while a
--- word is typed, so « ab », that reset, « c » looked like a word and « c★ »
--- offered and typed « c’est » in the middle of « abc » (maintainer report of
--- 2026-12-09, macOS). The real watchers below drive the real utils module:
--- another application or window moves the focus, a title or the ignore rules
--- do not.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads a fresh utils module with every context watcher captured.
--- @return table utils, table callbacks, function restore
local function load_with_watchers()
	package.loaded["hotstrings.engine.expander.utils"] = nil
	local KU = helpers.load_with_stubs("hotstrings.engine.expander.utils")
	local callbacks = {}
	local original_app_watcher_new = hs.application.watcher.new
	local original_focused_window = hs.window.focusedWindow
	local function watcher() return { start = function(self) return self end, stop = function(self) return self end } end
	hs.application.watcher.new = function(callback) callbacks.app = callback; return watcher() end
	hs.window.focusedWindow = function()
		local app = {
			pid = function() return 9001 end,
			name = function() return "Browser" end,
			newWatcher = function(_self, callback) callbacks.window = callback; return watcher() end,
		}
		return {
			id = function() return 17 end,
			application = function() return app end,
			newWatcher = function(_self, callback) callbacks.title = callback; return watcher() end,
			title = function() return "Start Page" end,
		}
	end
	local function restore()
		KU.stop()
		hs.application.watcher.new = original_app_watcher_new
		hs.window.focusedWindow = original_focused_window
	end
	return KU, callbacks, restore
end

helpers.describe("focus_moved_since: which context changes start a word", function()
	helpers.it("a title or rule change is no focus move, another window or app is (same-window-reset-mid-word)", function()
		local KU, callbacks, restore = load_with_watchers()
		local ok, err = pcall(function()
			local since = KU.start_ignored_win_tracking({}, {})
			helpers.assert_eq(type(since), "number", "tracking opens at a generation")
			helpers.assert_true(KU.prewarm_ignored_win_watchers({}, {}), "the watchers are live")
			helpers.assert_true(type(callbacks.title) == "function" and type(callbacks.window) == "function"
				and type(callbacks.app) == "function", "every watcher callback is captured")
			since = select(2, KU.is_ignored_window({}, {}))

			callbacks.title()
			KU.ignored_window_rules_changed()
			local after_title = select(2, KU.is_ignored_window({}, {}))
			helpers.assert_true(after_title > since, "the title and the rules advance the context")
			helpers.assert_eq(KU.focus_moved_since(since), false,
				"the caret stayed in the same window: « c » after « ab » is not a word start")

			callbacks.window()
			helpers.assert_eq(KU.focus_moved_since(after_title), true, "another window moves the focus")
			helpers.assert_eq(KU.field_changed_since(after_title), true, "another window leaves the field")
			local after_window = select(2, KU.is_ignored_window({}, {}))
			callbacks.app("Editor", hs.application.watcher.activated, {})
			helpers.assert_eq(KU.focus_moved_since(after_window), true, "another application moves the focus")
		end)
		restore()
		if not ok then error(err, 0) end
	end)

	-- A browser retitles its window while its address bar is typed in; emptying
	-- the buffer there lost « ab » of « abc★ » (maintainer report of 2026-12-09).
	helpers.it("only a title change keeps the focused field (same-window-retitle-keeps-word)", function()
		local KU, callbacks, restore = load_with_watchers()
		local ok, err = pcall(function()
			KU.start_ignored_win_tracking({}, {})
			helpers.assert_true(KU.prewarm_ignored_win_watchers({}, {}), "the watchers are live")
			local since = select(2, KU.is_ignored_window({}, {}))
			helpers.assert_eq(KU.field_changed_since(since), false, "nothing changed yet")

			callbacks.title()
			local after_title = select(2, KU.is_ignored_window({}, {}))
			helpers.assert_true(after_title > since, "the title advances the context")
			helpers.assert_eq(KU.field_changed_since(since), false, "a retitle keeps the field and its word")

			KU.ignored_window_rules_changed()
			helpers.assert_eq(KU.field_changed_since(after_title), true,
				"any other change may have left the field: its buffer is emptied")
		end)
		restore()
		if not ok then error(err, 0) end
	end)
end)
