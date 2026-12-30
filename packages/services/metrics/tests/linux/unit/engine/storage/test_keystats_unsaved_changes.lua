--- tests/unit/metrics/engine/storage/test_keystats_unsaved_changes.lua

--- ==============================================================================
--- MODULE: Keystats Unsaved Changes (Linux)
--- DESCRIPTION:
--- A setting the disk refused, categories that could not be moved, keys that
--- waited too long for their store: nothing on screen tells them, so the log
--- must, and only when they happen.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local logged = require("tests.support.logger_capture")

local APP = "editor"
-- The evdev code of the play key, and how many media keys may wait for a store
local PLAY_SCANCODE, WAITING_LIMIT = 164, 4096

--- Whether an action logs a line of a level that holds a text.
local function tells(level, text, action)
	return table.concat(logged(action), "\n"):find(level .. " [^\n]*" .. text:gsub("%p", "%%%0")) ~= nil
end

helpers.describe("keystats tells what it could not save", function()
	World.it("for each filter and the excluded applications", function(w)
		local changes = {
			["Private-browsing filter state was not persisted"] = function() return w.kl.set_private_filter_enabled(false) end,
			["The excluded applications were not persisted"] = function() return w.kl.set_disabled_apps({ "bank" }) end,
			["Secure-field filter state was not persisted"] = function() return w.kl.set_secure_filter_enabled(false) end,
			["System-auth filter state was not persisted"] = function() return w.kl.set_system_auth_filter_enabled(false) end,
		}
		local Preferences = require("metrics.engine.preferences")
		local set = Preferences.set
		Preferences.set = function() return false end
		local told, answers = {}, {}
		local ok, failure = pcall(function()
			for text, change in pairs(changes) do
				told[text] = tells("error", text, function() answers[text] = change() end)
			end
		end)
		Preferences.set = set
		helpers.assert_true(ok, tostring(failure))
		for text, change in pairs(changes) do
			helpers.assert_eq({ told[text], answers[text] }, { true, false }, text)
			helpers.assert_eq(tells("error", text, change), false, "a saved change is no error")
		end
	end)

	World.it("for old categories it could not read", function(w)
		local Reader = require("metrics.engine.reader.sqlite_reader")
		for _, case in ipairs({ { told = false, legacy = {} }, { told = true } }) do
			Reader.read_legacy_category_scores = function() return case.legacy end
			helpers.assert_eq(tells("warn", "Legacy category scores could not be read",
				function() w.kl.init(Home.options()) end), case.told)
		end
	end)

	World.it("for the media keys that waited too long, never before", function(w)
		w.media_store = false
		local function press() w.kl.record_media_press(APP, PLAY_SCANCODE, "1") end
		local text = "the oldest was dropped"
		helpers.assert_eq(tells("error", text, function() for _ = 1, WAITING_LIMIT do press() end end), false)
		helpers.assert_eq(tells("error", text, press), true)
	end)
end)

helpers.describe("keystats tells what it was asked", function()
	World.it("with each change of the window, the filters and the cache", function(w)
		-- In this order: a private window forbids recording, so a focus change asked
		-- after it is rightly forgotten without a word. A table walked with pairs
		-- draws its order anew in each process and failed one run in several.
		for _, case in ipairs({
			{ "Foreground application: mail.", function() w.kl.on_app_focus("mail", w.now) end },
			{ "Private browsing window: true.", function() w.kl.set_private_window(true) end },
			{ "Private-browsing filter: false.", function() w.kl.set_private_filter_enabled(false) end },
			{ "Secure-field filter: false.", function() w.kl.set_secure_filter_enabled(false) end },
			{ "System-auth filter: false.", function() w.kl.set_system_auth_filter_enabled(false) end },
		}) do
			helpers.assert_eq(tells("debug", case[1], case[2]), true, case[1])
		end
		helpers.assert_eq(tells("info", "Dashboard cache cleared", function() w.kl.clear_cache() end), true)
	end)

	World.it("when the request itself is wrong", function(w)
		local answer
		helpers.assert_eq(tells("error", "needs a known kind and a completion callback",
			function() answer = w.kl.request_metrics_maintenance("purge") end), true)
		helpers.assert_eq(answer, false)
		local ok, failure = pcall(w.kl.on_screen_lock, "locked", w.now)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "A screen lock needs its state and instant")
	end)
end)

helpers.describe("keystats records what is open in one order", function()
	World.it("whatever application was typed in first", function(w)
		for _, app in ipairs({ "mail", "chat", "zed", "browser", "notes" }) do w.type(app, "ab") end
		w.kl.flush()
		local records = w.upserts("open_walk")
		local order = {}
		for app in records[#records][1]:gmatch('"app":"(%a+)"') do order[#order + 1] = app end
		helpers.assert_true(#order > 0, "the record names the applications still open")
		helpers.assert_eq(order, { "browser", "chat", "mail", "notes", "zed" })
	end)
end)
