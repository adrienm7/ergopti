--- tests/unit/keyboard/engine/watchers_input/test_watchers_app_hotkey.lua

--- ==============================================================================
--- MODULE: Option+F17, the Previous Application
--- DESCRIPTION:
--- The history of the applications in front, kept from macOS's notifications,
--- and the three ways to bring the previous one back: its bundle identifier, its
--- name, then the running application itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.engine.watchers_input.desk_world")

local PREVIOUS_APP = "alt+f17"

--- The hotkey bound with Mail in front, and a clean log.
local function bound(w)
	w.front = Desk.app("Mail", "com.apple.mail")
	helpers.assert_eq(w.watchers.start_alt_tab_apps_hotkey(), "handle of " .. PREVIOUS_APP)
	w.take()
	return w
end





-- =================================
-- =================================
-- ======= 1/ History ==============
-- =================================
-- =================================

helpers.describe("previous application: the history", function()
	--- What a press asks for, in order.
	local function asked(w)
		w.calls = {}
		w.press(PREVIOUS_APP)
		return w.calls
	end

	helpers.it("goes back to the application left last", function()
		Desk.run(function(w)
			bound(w)
			helpers.assert_eq(asked(w), {}, "only one application was ever in front")
			w.activate("Safari", "com.apple.safari")
			helpers.assert_eq(asked(w), { "bundle com.apple.mail", "name Mail", "running com.apple.mail" })
			w.activate("Notes", "com.apple.notes")
			helpers.assert_eq(asked(w)[1], "bundle com.apple.safari")
			helpers.assert_eq(#w.watchers_made, 1, "one watcher serves every press")
		end)
	end)

	helpers.it("the same application again changes nothing; another one of the same name does", function()
		Desk.run(function(w)
			bound(w)
			w.activate("Safari", "com.apple.safari")
			w.activate("Safari", "com.apple.safari")
			helpers.assert_eq(asked(w)[1], "bundle com.apple.mail")
			w.activate("Safari", "org.clone.safari")
			helpers.assert_eq(asked(w)[1], "bundle com.apple.safari")
			w.activate("Safari Beta", "org.clone.safari")
			helpers.assert_eq(asked(w)[1], "bundle org.clone.safari")
		end)
	end)

	helpers.it("only an activation of a named application counts", function()
		Desk.run(function(w)
			bound(w)
			local notify = w.watchers_made[1].callback
			notify("Safari", Desk.LAUNCHED, Desk.app("Safari", "com.apple.safari"))
			notify("Safari", Desk.ACTIVATED, nil)
			w.activate("", "com.apple.safari")
			w.activate(nil, "com.apple.safari")
			w.activate(12, "com.apple.safari")
			helpers.assert_eq(asked(w), {})
		end)
	end)

	helpers.it("without an application in front at the start, the first one has no previous", function()
		Desk.run(function(w)
			w.watchers.start_alt_tab_apps_hotkey()
			w.activate("Safari", "com.apple.safari")
			helpers.assert_eq(asked(w), {})
			w.activate("Mail", "com.apple.mail")
			helpers.assert_eq(asked(w)[1], "bundle com.apple.safari")
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Bringing It Back ==============
-- ==========================================
-- ==========================================

helpers.describe("previous application: bringing it back", function()
	--- One press after Mail then Safari; `arrange` shapes what macOS answers.
	local function press(arrange, previous)
		local answer, calls
		Desk.run(function(w)
			bound(w)
			if previous then w.activate(previous[1], previous[2]) end
			w.activate("Safari", "com.apple.safari")
			arrange(w)
			answer = w.press(PREVIOUS_APP)
			calls = w.calls
		end)
		return { answer, calls }
	end
	local BUNDLE, NAME, RUNNING = "bundle com.apple.mail", "name Mail", "running com.apple.mail"
	local function raise() error(true, 0) end

	helpers.it("stops at the first way that works", function()
		helpers.assert_eq(press(function(w) w.on_bundle = function() return true end end), { true, { BUNDLE } })
		for _, refusal in ipairs({ function() return false end, function() return nil end,
			function() return "yes" end, raise }) do
			helpers.assert_eq(press(function(w)
				w.on_bundle = refusal
				w.on_name = function() return true end
			end), { true, { BUNDLE, NAME } })
			helpers.assert_eq(press(function(w)
				w.on_name = refusal
				w.running_app = { activate = function() return true end }
			end), { true, { BUNDLE, NAME, RUNNING } })
			helpers.assert_eq(press(function(w)
				w.running_app = { activate = refusal }
			end), { false, { BUNDLE, NAME, RUNNING } })
		end
		helpers.assert_eq(press(function() end), { false, { BUNDLE, NAME, RUNNING } }, "it quit")
	end)

	helpers.it("an application without a bundle identifier is brought back by its name alone", function()
		for _, bundle_id in ipairs({ "", false, 12 }) do
			helpers.assert_eq(press(function() end, { "Tool", bundle_id or nil }), { false, { "name Tool" } })
		end
	end)

	helpers.it("a Hammerspoon without the bundle call uses the name", function()
		helpers.assert_eq(press(function(w)
			_G.hs.application.launchOrFocusByBundleID = nil
			w.on_name = function() return true end
		end), { true, { NAME } })
	end)

	helpers.it("an application in front whose name is empty is not looked for by name", function()
		for _, name in ipairs({ "", false }) do
			Desk.run(function(w)
				w.front = Desk.app(name or nil, "com.example.nameless")
				w.watchers.start_alt_tab_apps_hotkey()
				w.activate("Safari", "com.apple.safari")
				w.press(PREVIOUS_APP)
				helpers.assert_eq(w.calls, { "bundle com.example.nameless", "running com.example.nameless" })
			end)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ The Tracker ==============
-- =====================================
-- =====================================

helpers.describe("previous application: the tracker", function()
	helpers.it("a watcher macOS refuses binds no hotkey, and says why", function()
		for _, case in ipairs({
			{ function() error("no watcher", 0) end, "error: App-switch watcher creation failed: no watcher." },
			{ function() return nil end, "error: App-switch watcher creation failed: nil." },
			{ function(watcher) function watcher.start() error("no start", 0) end return watcher end,
				"error: App-switch watcher failed to start: no start.", 1 },
			{ function(watcher) function watcher.start() return false end return watcher end,
				"error: App-switch watcher failed to start: false.", 1 },
		}) do
			Desk.run(function(w)
				w.on_watcher = case[1]
				helpers.assert_nil(w.watchers.start_alt_tab_apps_hotkey())
				w.expect({ case[2] })
				helpers.assert_eq({ next(w.bindings), w.watchers_made[1].stops }, { nil, case[3] or 0 })
				w.on_watcher = nil
				bound(w)
				helpers.assert_eq({ #w.watchers_made, w.watchers_made[1].stops }, { 2, case[3] or 0 })
				w.activate("Old", "com.old", 1)
				w.activate("Safari", "com.apple.safari")
				w.press(PREVIOUS_APP)
				helpers.assert_eq(w.calls[1], "bundle com.apple.mail", "the refused watcher records nothing")
			end)
		end
	end)

	helpers.it("an activation during the start is part of the history", function()
		Desk.run(function(w)
			w.on_watcher = function(watcher)
				function watcher:start()
					w.activate("Mail", "com.apple.mail")
					w.activate("Safari", "com.apple.safari")
					return self
				end
				return watcher
			end
			w.watchers.start_alt_tab_apps_hotkey()
			w.press(PREVIOUS_APP)
			helpers.assert_eq(w.calls[1], "bundle com.apple.mail")
		end)
	end)

	helpers.it("a refused watcher that will not stop is retried before another is made", function()
		Desk.run(function(w)
			w.on_watcher = function(watcher)
				watcher.refuses = 2
				function watcher.start() return false end
				return watcher
			end
			helpers.assert_nil(w.watchers.start_alt_tab_apps_hotkey())
			w.expect({ "error: Partial app-switch watcher stop failed; retained for retry: false.",
				"error: App-switch watcher failed to start: false." })
			w.on_watcher = nil
			w.activate("Old", "com.old", 1)
			helpers.assert_nil(w.watchers.start_alt_tab_apps_hotkey())
			w.expect({ "error: Retained app-switch watcher stop failed; retained for retry: false." })
			helpers.assert_eq(#w.watchers_made, 1)
			bound(w)
			helpers.assert_eq({ #w.watchers_made, w.watchers_made[1].stops }, { 2, 3 })
			helpers.assert_eq(w.press(PREVIOUS_APP), false)
			helpers.assert_eq(w.calls, {}, "it recorded nothing")
		end)
	end)

	helpers.it("a stop forgets the history and hears nothing more", function()
		Desk.run(function(w)
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), true, "nothing runs yet")
			bound(w)
			w.activate("Safari", "com.apple.safari")
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), true)
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), true)
			helpers.assert_eq(w.watchers_made[1].stops, 1)
			w.expect({})
			w.activate("Old", "com.old", 1)
			w.front = nil
			helpers.assert_eq(w.press(PREVIOUS_APP), false, "a press starts a new history")
			helpers.assert_eq({ #w.watchers_made, w.calls }, { 2, {} })
			w.activate("Notes", "com.apple.notes")
			helpers.assert_eq(w.press(PREVIOUS_APP), false)
			helpers.assert_eq(w.calls, {}, "the application of before the stop is not the previous one")
		end)
	end)

	helpers.it("a tracker that will not stop is named, inert, and stopped by the next try", function()
		Desk.run(function(w)
			bound(w)
			w.watchers_made[1].refuses = 1
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), false)
			w.expect({ "error: App-switch watcher stop failed; retained for retry: false." })
			w.activate("Old", "com.old", 1)
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), true)
			helpers.assert_eq(w.watchers_made[1].stops, 2)
		end)
		Desk.run(function(w)
			bound(w)
			w.watchers_made[1].refuses = 2
			w.watchers.stop_alt_tab_apps_tracker()
			w.take()
			helpers.assert_eq(w.press(PREVIOUS_APP), false, "no history can be kept")
			w.expect({ "error: Retained app-switch watcher stop failed; retained for retry: false." })
			w.watchers.start_alt_tab_apps_hotkey()
			helpers.assert_eq({ #w.watchers_made, w.watchers_made[1].stops }, { 2, 3 })
			w.activate("Old", "com.old", 1)
			w.press(PREVIOUS_APP)
			helpers.assert_eq(w.calls, {}, "the replaced tracker is inert")
		end)
	end)
end)
