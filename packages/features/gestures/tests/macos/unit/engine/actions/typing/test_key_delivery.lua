--- tests/unit/gestures/engine/actions/typing/test_key_delivery.lua

--- ==============================================================================
--- MODULE: Gesture Action Key Delivery
--- DESCRIPTION:
--- The media keys, keystrokes and deferred work a gesture sends: what reaches
--- macOS, and what the log says when macOS refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = require("tests.support.gestures.typing_fixture").it

local function raise() error("native refusal") end
local function answer(value) return function() return value end end

--- Replaces the native media key by one whose phases the case controls.
--- @param w table World.
--- @param case table { phase, construct, post }: what the named phase does.
--- @return table posted The phases macOS was given, in order.
local function native_media_key(w, case)
	local posted = {}
	w.hs.eventtap.event.newSystemKeyEvent = function(key, is_down)
		local phase = is_down and "down" or "up"
		local refused = case.phase == phase
		if refused and case.construct then return case.construct() end
		return {
			post = function()
				posted[#posted + 1] = key .. " " .. phase
				if refused then return case.post() end
				return true
			end,
		}
	end
	return posted
end

helpers.describe("a media key", function()
	it("is pressed then released, and the axis counts as done", function(w)
		helpers.assert_true(w.actions.execute_axis("brightness", true))
		helpers.assert_true(w.actions.execute_axis("brightness", false))
		helpers.assert_eq(w.calls.system_key_posts, {
			{ key = "BRIGHTNESS_UP", is_down = true }, { key = "BRIGHTNESS_UP", is_down = false },
			{ key = "BRIGHTNESS_DOWN", is_down = true }, { key = "BRIGHTNESS_DOWN", is_down = false },
		})
		helpers.assert_eq(#w.log, 0)
	end)

	for _, phase in ipairs({ "down", "up" }) do
		for _, case in ipairs({
			{ "constructs nothing", construct = answer(nil), stage = "construction failed", reason = "nil" },
			{ "constructs false", construct = answer(false), stage = "construction failed", reason = "false" },
			{ "cannot be constructed", construct = raise, stage = "construction failed", reason = "native refusal" },
			{ "posts nothing", post = answer(nil), stage = "post was refused", reason = "nil" },
			{ "posts false", post = answer(false), stage = "post was refused", reason = "false" },
			{ "cannot be posted", post = raise, stage = "post was refused", reason = "native refusal" },
		}) do
			it("whose " .. phase .. " phase " .. case[1] .. " is reported and not done", function(w)
				local posted = native_media_key(w, { phase = phase, construct = case.construct, post = case.post })
				helpers.assert_eq(w.actions.execute_axis("brightness", true), false)
				helpers.assert_eq(#w.log, 1)
				w.expect_log("error", ("System key BRIGHTNESS_UP %s %s: "):format(phase, case.stage))
				w.expect_log("error", case.reason)
				local other = phase == "down" and "up" or "down"
				helpers.assert_eq(posted[phase == "down" and #posted or 1], "BRIGHTNESS_UP " .. other,
					"the other phase is still delivered: no key stays pressed")
			end)
		end
	end
end)

helpers.describe("a keystroke", function()
	it("never blocks the event tap with the default delay", function(w)
		local delays, emit = {}, w.input.emit_key_stroke
		w.input.emit_key_stroke = function(mods, key, delay, tx)
			delays[#delays + 1] = delay
			return emit(mods, key, delay, tx)
		end
		helpers.assert_true(w.actions.execute_axis("words", true))
		helpers.assert_eq(delays, { 0 })
		helpers.assert_eq(w.calls.keys, { { mods = { "alt" }, key = "right" } })
		helpers.assert_eq(#w.log, 0)
	end)

	for mode, reason in pairs({ ["false"] = "false", ["nil"] = "nil", throw = "synthetic key post exploded" }) do
		it("refused with " .. mode .. " is reported with its key", { key_post_mode = mode }, function(w)
			w.actions.execute_axis("words", true)
			helpers.assert_eq(#w.log, 1)
			w.expect_log("error", "synthetic key stroke was refused for right: ")
			w.expect_log("error", reason)
		end)

		it("refused with " .. mode .. " cancels the reload that waits for the save",
			{ key_post_mode = mode }, function(w)
				local _, result = w.run("script_save_reload", "tap_3")
				helpers.assert_eq(result, false)
				helpers.assert_eq(w.calls.rollback, 1)
				helpers.assert_eq(w.calls.fire(w.calls.after[1].token), false)
				helpers.assert_eq(w.calls.reload, 0)
			end)
	end

	it("accepted lets the reload follow the save", function(w)
		local _, result = w.run("script_save_reload", "keyboard__primary_1")
		helpers.assert_eq(result, true)
		helpers.assert_eq(w.calls.after[1].parent, "shortcut_bindings")
		helpers.assert_true(w.calls.fire(w.calls.after[1].token))
		helpers.assert_eq(w.calls.reload, 1)
	end)

	for mode, reason in pairs({
		["false"] = "remains pending: false", ["nil"] = "remains pending: nil", throw = "timer rollback exploded",
	}) do
		it("whose reload timer cannot be canceled (" .. mode .. ") says so",
			{ key_post_mode = "false", rollback_mode = mode }, function(w)
				w.run("script_save_reload", "tap_3")
				w.expect_log("error", "Script save/reload timer rollback remains pending: ")
				w.expect_log("error", reason)
			end)
	end

	it("sent by a shortcut still reloads while only the gestures are paused", function(w)
		helpers.assert_true(w.actions.force_cleanup("gestures"))
		local _, result = w.run("script_save_reload", "keyboard__primary_1")
		helpers.assert_eq(result, true)
	end)
end)

helpers.describe("a deferred line move", function()
	for _, case in ipairs({
		{ "line_up", "line up", { "alt" }, "up" }, { "line_down", "line down", { "alt" }, "down" },
		{ "line_start", "line start", { "cmd" }, "left" }, { "line_end", "line end", { "cmd" }, "right" },
	}) do
		it("sends " .. case[1] .. " once the gesture has returned", function(w)
			helpers.assert_true(w.actions.execute_single(case[1], "keyboard__primary_1"))
			helpers.assert_eq(#w.calls.keys, 0)
			local timer = w.calls.after[1]
			helpers.assert_eq({ timer.delay, timer.label, timer.parent }, { 0, case[2], "shortcut_bindings" })
			helpers.assert_eq(timer.callback(), true)
			helpers.assert_eq(w.calls.keys, { { mods = case[3], key = case[4] } })
		end)
	end

	it("tells its owner when the key was refused", { key_post_mode = "false" }, function(w)
		w.actions.execute_single("line_up", "tap_3")
		helpers.assert_eq(w.calls.after[1].callback(), false)
	end)
end)

helpers.describe("a change of application or window", function()
	for _, case in ipairs({
		{ "app_previous", "previous application", "previous_app", "all_screens" },
		{ "app_previous_screen", "previous application", "previous_app", "this_screen" },
		{ "cmd_shift_tab", "least recent application", "least_recent_app" },
		{ "win_app_prev", "application window", "app_window", -1 },
		{ "win_app_next", "application window", "app_window", 1 },
	}) do
		it("by " .. case[1] .. " happens off the input callback", function(w)
			local asked = {}
			package.loaded["gestures.engine.app_switch"] = {
				[case[3]] = function(...) asked[#asked + 1] = { n = select("#", ...), ... }; return "switched" end,
			}
			local dispatched, scheduled = w.run(case[1], "keyboard__primary_1")
			helpers.assert_eq({ dispatched, scheduled, #asked }, { true, true, 0 })
			local timer = w.calls.after[1]
			helpers.assert_eq({ timer.delay, timer.label, timer.parent }, { 0, case[2], "shortcut_bindings" })
			helpers.assert_eq(timer.callback(), "switched")
			helpers.assert_eq(asked, { { n = case[4] and 1 or 0, case[4] } })
		end)

		it("by " .. case[1] .. " says when it could not be scheduled", { prepare_mode = "nil" }, function(w)
			local _, scheduled = w.run(case[1], "tap_3")
			helpers.assert_eq(scheduled, false)
		end)
	end
end)

helpers.describe("opening a link", function()
	it("opens the link stored for that binding", function(w)
		w.actions.init({ action_params = {} })
		helpers.assert_true(w.actions.set_action_parameter("tap_3", "open_url", "https://example.test/page"))
		w.run("open_url", "tap_3")
		helpers.assert_eq(w.urls, { "https://example.test/page" })
	end)

	it("opens nothing for a value that is no link", function(w)
		w.actions.init({ action_params = { ["tap_3__open_url"] = "file:///private/secret", ["tap_4__open_url"] = 12 } })
		for _, binding in ipairs({ "tap_3", "tap_4", "tap_5" }) do w.run("open_url", binding) end
		helpers.assert_eq(w.urls, {})
	end)

	it("survives a browser that refuses it", function(w)
		w.actions.init({ action_params = {} })
		w.actions.set_action_parameter("tap_3", "open_url", "https://example.test/")
		w.hs.urlevent.openURL = raise
		helpers.assert_true(w.actions.execute_single("open_url", "tap_3"))
	end)
end)

helpers.describe("opening the error log", function()
	it("hands the file to an opener owned by the feature that asked", function(w)
		helpers.with_stub_scope({ "diagnostics.ui.log_openers" }, function()
			package.loaded["diagnostics.ui.log_openers"] = {
				open_today_errors = function(open) return open("/logs/errors.log") and "opened" end,
			}
			local _, opened = w.run("open_error_log", "keyboard__primary_1")
			helpers.assert_eq(opened, "opened")
			helpers.assert_eq(w.calls.open, {
				{ target = "/logs/errors.log", label = "open error log", parent = "shortcut_bindings" },
			})
		end)
	end)
end)
