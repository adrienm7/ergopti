--- tests/unit/metrics/engine/context_tracker/test_word_forgotten_by_pause.lua

--- ==============================================================================
--- MODULE: A Half-Typed Word Is Forgotten By A Pause
--- DESCRIPTION:
--- A paused script keeps nothing of what was being typed: the letters of the
--- word in progress leave the memory with the first window seen while paused,
--- not when the script resumes, which may be hours later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Roi = require("metrics.engine.privacy.trigger_roi")

local TRACKER, PERMISSION = "metrics.engine.context_tracker", "onboarding.adapters.accessibility_permission"

--- Hands the body a tracker over one steady window, its state and the pause switch.
local function with_tracker(body)
	helpers.with_stub_scope({ TRACKER, PERMISSION }, function()
		package.loaded[PERMISSION] = { frontmost_pid = function() return 7 end,
			is_askable = function() return true end, note_read = function() return false end }
		local window = { title = function() return "Document" end, id = function() return 42 end,
			isFullScreen = function() return false end }
		local tracker = helpers.load_with_stubs(TRACKER, {
			application = { watcher = { activated = 1 } },
			window = { focusedWindow = function() return window end },
			axuielement = { windowElement = function() return nil end },
		})
		local pause = { on = false }
		local state = { active_app_name = "Editor", trigger_roi = Roi.new(0, true),
			buffer_events = {}, buffer_text = "", rich_chunks = {} }
		local log = { append_log = function() return true end, flush_buffer = function() return true end }
		helpers.assert_true(tracker.init(state, log, function() return pause.on end))
		tracker.update_private_status()
		body(tracker, state, pause)
	end)
end

helpers.describe("a word half typed when the script is paused", function()
	helpers.it("leaves the memory while the script is still paused", function()
		with_tracker(function(tracker, state, pause)
			Roi.text(state.trigger_roi, "secr", { app = "Editor", window = state.roi_window_id,
				title = state.active_win_title, timestamp = "stamp" }, function() return false end)
			tracker.update_private_status()
			helpers.assert_eq(table.concat(state.trigger_roi.word), "secr", "the same window keeps it")
			pause.on = true
			tracker.update_private_status()
			helpers.assert_eq(state.trigger_roi.word, {})
		end)
	end)
end)
