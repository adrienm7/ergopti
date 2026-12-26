--- tests/unit/metrics/engine/capture_engine/test_refused_contexts.lua

--- ==============================================================================
--- MODULE: Refused Capture Context Tests
--- DESCRIPTION:
--- Nothing typed while paused, stopped or in an excluded context is kept or
--- counted, and a modifier held across such a span is never credited.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local EXCLUSIONS = {
	{ "a private window", function(s) s.is_private_window = true end, "set_private_filter_enabled" },
	{ "a password field", function(s) s.is_secure_field = true end, "set_secure_field_filter_enabled" },
	{ "the security agent", function(s) s.active_app_bundle = "com.apple.SecurityAgent" end,
		"set_system_auth_filter_enabled" },
	{ "the authentication window", function(s) s.active_app_bundle = "com.apple.CoreAuthUI" end,
		"set_system_auth_filter_enabled" },
}

--- Sends one of each kind of input.
local function use_everything(w)
	w.type("s")
	w.key(1, "s", { cmd = true })
	w.key(8, "c", { cmd = true })
	w.key(36, "\13")
	w.click()
	w.scroll()
	w.modifier(55, { cmd = true })
	w.wait(20)
	w.modifier(55, {})
end

--- Asserts that no capture surface holds anything.
local function assert_nothing_kept(w)
	helpers.assert_eq(w.stored(), {})
	helpers.assert_eq(w.state.buffer_text, "")
	helpers.assert_eq({ #w.shortcuts, #w.clipboard, #w.presses, #w.holds, #w.focus }, { 0, 0, 0, 0, 0 })
	helpers.assert_eq({ w.state.session_mouse_clicks, w.state.session_mouse_scrolls }, { 0, 0 })
	helpers.assert_eq(#w.state.recent_typing_eff, 0)
end

helpers.describe("capture: excluded contexts", function()
	for _, exclusion in ipairs(EXCLUSIONS) do
		World.it("keeps nothing in " .. exclusion[1], function(w)
			w.state.focus_pending_at = w.now
			exclusion[2](w.state)
			use_everything(w)
			assert_nothing_kept(w)
			helpers.assert_eq(w.engine.may_persist(), false)
			helpers.assert_eq(w.engine.context_allows_logging(), false)
		end)

		World.it("records " .. exclusion[1] .. " once its filter is off", function(w)
			w.engine[exclusion[3]](false)
			exclusion[2](w.state)
			w.type("s")
			helpers.assert_eq(w.stored(), { "s" })
			w.engine[exclusion[3]](true)
			w.type("t")
			helpers.assert_eq(w.stored(), { "s" })
		end)
	end

	World.it("keeps nothing from a disabled app, by bundle or by path", function(w)
		w.engine.set_disabled_apps({ { bundleID = "com.example.vault" }, { appPath = "/Apps/Safe.app" } })
		w.state.active_app_bundle = "com.example.vault"
		use_everything(w)
		w.state.active_app_bundle, w.state.active_app_path = "com.example.other", "/Apps/Safe.app"
		use_everything(w)
		assert_nothing_kept(w)
		w.state.active_app_path = "/Apps/Other.app"
		w.type("t")
		helpers.assert_eq(w.stored(), { "t" })
	end)

	World.it("never credits a modifier held into or out of an excluded context", function(w)
		w.modifier(55, { cmd = true })
		w.state.is_secure_field = true
		w.modifier(56, { shift = true })
		w.modifier(55, { shift = true })
		w.modifier(58, { alt = true })
		w.modifier(58, {})
		w.state.is_secure_field = false
		helpers.assert_eq({ #w.holds, #w.presses }, { 0, 1 }, "only the press made before")
		w.modifier(56, {})
		helpers.assert_eq({ #w.holds, #w.presses }, { 0, 1 }, "the release of the hidden press")
		helpers.assert_eq(w.state.prev_flags, {})
		w.modifier(56, { shift = true })
		w.modifier(55, { shift = true })
		helpers.assert_eq(w.presses[2], { 56, "Editor" })
		helpers.assert_eq(w.presses[3], { 55, "Editor" })
	end)
end)

helpers.describe("capture: paused and stopped", function()
	World.it("keeps nothing typed while paused and closes the run before it", function(w)
		w.type("a")
		w.paused = true
		w.state.focus_pending_at = w.now
		use_everything(w)
		helpers.assert_eq(w.stored(), { "a" })
		helpers.assert_eq(#w.rows, 1, "the earlier run is closed")
		helpers.assert_eq({ #w.shortcuts, #w.clipboard, #w.presses, #w.holds, #w.focus }, { 0, 0, 0, 0, 0 })
		helpers.assert_eq({ w.state.session_mouse_clicks, w.state.session_mouse_scrolls }, { 0, 0 })
		helpers.assert_eq(w.engine.may_persist(), false)
	end)

	World.it("never credits a modifier held into or out of a pause", function(w)
		w.modifier(55, { cmd = true })
		w.paused = true
		w.modifier(56, { shift = true })
		w.modifier(55, { shift = true })
		w.modifier(12, {})
		helpers.assert_eq(w.state.prev_flags, {})
		w.paused = false
		w.modifier(56, {})
		helpers.assert_eq({ #w.presses, #w.holds }, { 1, 0 })
		w.modifier(55, { cmd = true })
		w.modifier(56, { shift = true })
		helpers.assert_eq({ w.presses[2], w.presses[3] }, { { 55, "Editor" }, { 56, "Editor" } })
	end)

	World.it("keeps nothing once stopped", function(w)
		w.type("a")
		w.engine.stop()
		local before = #w.stored()
		use_everything(w)
		helpers.assert_eq(#w.stored(), before)
		helpers.assert_eq({ #w.shortcuts, #w.presses }, { 0, 0 })
		helpers.assert_eq(w.engine.may_persist(), false)
		helpers.assert_eq(w.engine.is_running(), false)
	end)

	World.it("denies every writer when the pause cannot be read", function(w)
		w.engine.stop()
		helpers.assert_eq(w.engine.start({ is_paused = function() error("boom") end }), true)
		w.state.is_secure_field = false
		helpers.assert_eq(w.engine.context_allows_logging(), true)
		helpers.assert_eq(w.engine.may_persist(), false)
		w.type("a")
		helpers.assert_eq(w.stored(), {})
	end)

	World.it("lets the key through when recording fails", function(w)
		package.loaded["metrics.engine.journal.log_manager"].log_shortcut = function() error("disk") end
		helpers.assert_eq(w.key(1, "s", { cmd = true }), false)
		w.type("a")
		helpers.assert_eq(w.stored(), { "a" })
	end)
end)

helpers.describe("capture: events the driver cannot claim as the user's", function()
	World.it("stores no tagged event", function(w)
		local batch_owner = w.synthetic.begin("test.capture", "replacement")
		local batch = w.synthetic.begin_callback(batch_owner)
		w.synthetic.keyStroke(batch, {}, "a")
		local _, events = w.synthetic.finish_callback(batch, true)
		w.synthetic.seal(batch_owner)
		local event = events[1]
		event.getType = function() return w.hs.eventtap.event.types.keyDown end
		event.getKeyCode = function() return 0 end
		event.getFlags = function() return {} end
		event.getCharacters = function() return "a" end
		w.dispatch(event)
		helpers.assert_eq(w.stored(), {})
	end)

	World.it("drops an unreadable event, closing the run and forgetting modifiers", function(w)
		w.type("a")
		w.modifier(55, { cmd = true })
		local types = w.hs.eventtap.event.types
		w.dispatch({
			getType = function() return types.keyDown end,
			getKeyCode = function() return 0 end,
			getFlags = function() return {} end,
			getCharacters = function() return "z" end,
			getProperty = function() error("unreadable") end,
		})
		helpers.assert_eq(w.stored(), { "a" })
		helpers.assert_eq(#w.rows, 1)
		helpers.assert_eq({ w.state.modifier_down_at, w.state.prev_flags }, { {}, {} })
	end)
end)
