--- tests/unit/gestures/engine/actions/typing/test_action_scopes.lua

--- ==============================================================================
--- MODULE: Gesture Action Scopes
--- DESCRIPTION:
--- Which feature an action runs for, when a paused feature refuses its actions,
--- and what a pause that arrives during a resume leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = require("tests.support.gestures.typing_fixture").it

local GESTURES, SHORTCUTS = "gestures", "shortcut_bindings"

--- Installs a confirmation double whose answer the test gives later.
local function hold_confirmation(w)
	package.loaded["gestures.engine.action_confirm"] = {
		ask = function(_, answer) w.confirm = answer end,
	}
	local ran = {}
	package.loaded["gestures.engine.system_actions"] = setmetatable({}, {
		__index = function(_, name)
			return function() ran[#ran + 1] = name; return true end
		end,
	})
	package.loaded["gestures.engine.session_actions"] = package.loaded["gestures.engine.system_actions"]
	return ran
end

helpers.describe("gesture Actions state binding", function()
	it("starts on the state it is given and says so", function(w)
		w.actions.init({ action_params = {} })
		w.expect_log("start", "Initializing")
		w.expect_log("success", "Initialized")
		helpers.assert_eq(w.log[1].module, "gestures.actions")
		helpers.assert_eq(#w.log, 2)
	end)

	it("keeps the first state when it is initialized twice", function(w)
		local first, second = { action_params = {} }, { action_params = {} }
		w.actions.init(first)
		w.actions.init(second)
		w.expect_log("warn", "more than once")
		w.expect_log("success", "Initialized")
		helpers.assert_true(w.actions.set_action_parameter("tap_3", "open_url", "https://example.test/"))
		helpers.assert_not_nil(next(first.action_params), "the first state still receives the parameters")
		helpers.assert_nil(next(second.action_params))
	end)

	it("refuses a state that is no table, and stays usable", function(w)
		w.actions.init("not a state")
		w.expect_log("error", "core_state must be a table")
		w.expect_log("success", "Initialized", 0)
		helpers.assert_eq(w.actions.set_action_parameter("tap_3", "open_url", "https://example.test/"), false)
		w.actions.init({ action_params = {} })
		helpers.assert_true(w.actions.set_action_parameter("tap_3", "open_url", "https://example.test/"))
	end)
end)

helpers.describe("the feature an action runs for", function()
	for _, case in ipairs({
		{ "tap_3", GESTURES }, { "swipe_up_3", GESTURES }, { "script__script_altgr_enter", GESTURES },
		{ "keyboard__primary_1", SHORTCUTS }, { "tap_key__1", SHORTCUTS }, { nil, GESTURES },
	}) do
		it("is " .. case[2] .. " for the binding " .. tostring(case[1]), function(w)
			helpers.assert_true(w.actions.execute_single("lock_screen", case[1]))
			helpers.assert_eq(w.calls.mouse_actions, { { name = "lock_screen", parent = case[2] } })
		end)

		it("follows only its own pause for the binding " .. tostring(case[1]), function(w)
			local sibling = case[2] == GESTURES and SHORTCUTS or GESTURES
			helpers.assert_true(w.actions.force_cleanup(sibling))
			helpers.assert_true(w.actions.execute_single("lock_screen", case[1]))
			helpers.assert_true(w.actions.force_cleanup(case[2]))
			helpers.assert_eq(w.actions.execute_single("lock_screen", case[1]), false)
			helpers.assert_eq(#w.calls.mouse_actions, 1)
		end)
	end
end)

helpers.describe("a paused feature refuses its actions", function()
	for _, mode in ipairs({ "false", "nil", "throw" }) do
		it("even when the timer owner refuses the pause with " .. mode, { aux_pause_mode = mode }, function(w)
			helpers.assert_eq(w.actions.force_cleanup(GESTURES), false)
			helpers.assert_eq(w.calls.aux_is_paused(GESTURES), false)
			helpers.assert_eq(w.actions.execute_single("lookup", "tap_3"), false)
			helpers.assert_eq(#w.calls.mouse_post_attempts, 0)
			helpers.assert_true(w.actions.execute_single("lock_screen", "keyboard__primary_1"),
				"the other feature keeps its actions")
		end)
	end

	it("and says why when the pause state cannot be read", { aux_paused_query_mode = "throw" }, function(w)
		helpers.assert_eq(w.actions.execute_single("lock_screen", "tap_3"), false)
		w.expect_log("error", "Auxiliary admission query failed")
		w.expect_log("error", "aux paused query exploded")
		helpers.assert_eq(#w.calls.mouse_actions, 0)
	end)

	it("when the pause state is unknown", { aux_paused_query_mode = "nil" }, function(w)
		helpers.assert_eq(w.actions.execute_single("lock_screen", "tap_3"), false)
		helpers.assert_eq(#w.calls.mouse_actions, 0)
		w.expect_log("error", "Auxiliary admission query failed", 0)
	end)

	it("and logs nothing about the pause state in normal use", function(w)
		helpers.assert_true(w.actions.execute_single("lock_screen", "tap_3"))
		helpers.assert_eq(#w.log, 0)
	end)
end)

helpers.describe("the script chords during a pause", function()
	--- Pauses gestures and counts the driver's pause toggles.
	local function paused(w)
		local toggles = { count = 0 }
		package.loaded["shortcuts.engine.script_control"] = {
			toggle = function() toggles.count = toggles.count + 1 end,
		}
		helpers.assert_true(w.actions.force_cleanup(GESTURES))
		return toggles
	end

	it("still run a script action, so the driver can be resumed", function(w)
		local toggles = paused(w)
		helpers.assert_true(w.actions.execute_single("script_pause_toggle", "script__script_altgr_enter"))
		helpers.assert_eq(toggles.count, 1)
	end)

	for _, binding in ipairs({ "tap_3", "my_script__script_altgr_enter", false }) do
		it("do not lend that right to the binding " .. tostring(binding), function(w)
			local toggles = paused(w)
			helpers.assert_eq(w.actions.execute_single("script_pause_toggle", binding or nil), false)
			helpers.assert_eq(toggles.count, 0)
		end)
	end

	it("run no other action", function(w)
		paused(w)
		helpers.assert_eq(w.actions.execute_single("lock_screen", "script__script_altgr_enter"), false)
		helpers.assert_eq(#w.calls.mouse_actions, 0)
	end)
end)

helpers.describe("a pause that arrives while a feature resumes", function()
	it("wins over the resume", function(w)
		local switcher = require("gestures.adapters.native_app_switcher_action")
		local resume, interrupted = switcher.resume, nil
		switcher.resume = function(parent)
			if interrupted == nil then
				interrupted = false
				interrupted = w.actions.force_cleanup(parent)
			end
			return resume(parent)
		end
		helpers.assert_eq(w.actions.resume_after_cleanup(GESTURES), false)
		switcher.resume = resume
		helpers.assert_eq(interrupted, true)
		helpers.assert_eq(w.actions.execute_single("lock_screen", "tap_3"), false,
			"the feature stays paused")
		helpers.assert_true(w.actions.resume_after_cleanup(GESTURES))
		helpers.assert_true(w.actions.execute_single("lock_screen", "tap_3"))
	end)

	it("lets a confirmed action run when nothing was paused", function(w)
		local ran = hold_confirmation(w)
		helpers.assert_true(w.actions.execute_single("restart_computer", "tap_3"))
		w.confirm()
		helpers.assert_eq(ran, { "restart_computer" })
	end)

	it("revokes a question asked before it, once the feature runs again", function(w)
		local ran = hold_confirmation(w)
		helpers.assert_true(w.actions.execute_single("restart_computer", "tap_3"))
		helpers.assert_true(w.actions.resume_after_cleanup(GESTURES))
		w.confirm()
		helpers.assert_eq(ran, {}, "an old answer must not restart the computer")
		w.expect_log("info", "confirmed after its scope was paused")
	end)
end)
