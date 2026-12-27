--- tests/unit/shortcuts/engine/apps_actions/test_apps_folders_and_apps.lua

--- ==============================================================================
--- MODULE: Downloads, Home Folder, Settings and ChatGPT
--- DESCRIPTION:
--- Drives the fixed navigation actions: which application is brought forward
--- or launched, when the folder is opened, and what a paused feature refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local DOWNLOADS = "/Users/user/Downloads"

local function running_app(w, name, answer)
	local app = { activations = 0 }
	function app:name()
		if name == false then error("no name") end
		return name
	end
	function app:activate()
		self.activations = self.activations + 1
		return answer ~= false
	end
	w.running[#w.running + 1] = app
	return app
end

helpers.describe("Downloads: the existing Finder window", function()
	helpers.it("asks Finder for a window on the Downloads folder", function()
		World.run(function(w)
			helpers.assert_true(w.apps.open_downloads())
			helpers.assert_eq(w.shells[1].kind, "applescript")
			helpers.assert_contains(w.shells[1].payload, "tell application \"Finder\"")
			helpers.assert_contains(w.shells[1].payload, "POSIX file \"" .. DOWNLOADS .. "\"")
		end)
	end)

	helpers.it("opens nothing more when Finder focused it", function()
		World.run(function(w)
			w.apps.open_downloads()
			w.shells[1].deliver(true, "ok")
			w.run_timers()
			helpers.assert_eq(#w.shells, 1)
			helpers.assert_eq(#w.activations + #w.launches, 0)
			helpers.assert_eq(w.logged("info", "Focused existing Finder window for Downloads."), 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "a failed script", ok = false, result = "ok" },
		{ name = "no matching window", ok = true, result = "none" },
	}) do
		helpers.it("opens the folder after " .. case.name, function()
			World.run(function(w)
				w.apps.open_downloads()
				w.shells[1].deliver(case.ok, case.result)
				helpers.assert_eq({ w.shells[2].kind, w.shells[2].payload }, { "open", DOWNLOADS })
				helpers.assert_eq(w.logged("info", "Focused existing"), 0)
				w.shells[2].deliver(true)
				helpers.assert_eq(w.logged("error", "callback failed"), 0)
			end)
		end)
	end

	helpers.it("falls back to a tilde path without a home variable", function()
		World.run(function(w)
			w.env.HOME = nil
			w.apps.open_downloads()
			helpers.assert_contains(w.shells[1].payload, "POSIX file \"~/Downloads\"")
			w.apps.open_finder()
			helpers.assert_eq(w.shells[2].payload, "~")
		end)
	end)
end)

helpers.describe("file manager choice", function()
	helpers.it("activates the running manager of highest priority", function()
		World.run(function(w)
			local nameless = running_app(w, nil)
			local broken = running_app(w, false)
			local other = running_app(w, "Safari")
			local forklift = running_app(w, "ForkLift 4")
			local finder = running_app(w, "Finder")
			helpers.assert_true(w.apps.open_finder())
			helpers.assert_eq(forklift.activations, 1)
			helpers.assert_eq(nameless.activations + broken.activations + other.activations + finder.activations, 0)
			helpers.assert_eq(w.launches, { "qspace", "path finder" })
			helpers.assert_eq(#w.shells, 0, "the folder waits for the manager to be in front")
			w.run_timers()
			helpers.assert_eq(w.shells[1].payload, "/Users/user")
		end)
	end)

	helpers.it("launches instead when the running manager refuses to activate", function()
		World.run(function(w)
			local app = running_app(w, "QSpace Pro", false)
			w.launchable["qspace"] = true
			w.apps.open_finder()
			helpers.assert_eq(app.activations, 1)
			helpers.assert_eq(w.launches, { "qspace" })
			helpers.assert_eq(w.activations, { "qspace" })
		end)
	end)

	helpers.it("still launches when the running applications cannot be read", function()
		World.run(function(w)
			w.running_error = true
			w.launchable["finder"] = true
			w.apps.open_finder()
			helpers.assert_eq(w.launches[#w.launches], "finder")
			helpers.assert_eq(#w.launches, 7)
		end)
	end)

	helpers.it("opens the home folder at once when no manager answers", function()
		World.run(function(w)
			w.apps.open_finder()
			helpers.assert_eq({ w.shells[1].kind, w.shells[1].payload }, { "open", "/Users/user" })
			helpers.assert_eq(#w.timers, 0)
		end)
	end)

	helpers.it("waits for a launched manager before opening Downloads", function()
		World.run(function(w)
			w.launchable["qspace"] = true
			w.apps.open_downloads()
			w.shells[1].deliver(true, "none")
			helpers.assert_eq(#w.shells, 1)
			helpers.assert_eq(w.timers[1].delay, 0.12)
			w.run_timers()
			helpers.assert_eq(w.shells[2].payload, DOWNLOADS)
		end)
	end)
end)

helpers.describe("Settings and ChatGPT", function()
	for _, case in ipairs({
		{ name = "System Settings only", launchable = true, launched = { "System Settings" } },
		{ name = "the older System Preferences", launchable = false,
			launched = { "System Settings", "System Preferences" } },
	}) do
		helpers.it("launches " .. case.name, function()
			World.run(function(w)
				w.launchable["System Settings"] = case.launchable
				helpers.assert_true(w.apps.open_settings())
				helpers.assert_eq(w.launches, case.launched)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "accepted", opened = true, expected = true },
		{ name = "unanswered", opened = nil, expected = true },
		{ name = "refused", opened = false, expected = false },
		{ name = "raising", opened = true, raise = true, expected = false },
	}) do
		helpers.it("answers for a ChatGPT URL the system " .. case.name, function()
			World.run(function(w)
				w.url_result, w.url_error = case.opened, case.raise
				helpers.assert_eq(w.apps.open_chatgpt("https://chat.invalid"), case.expected)
				helpers.assert_eq(w.urls, { "https://chat.invalid" })
				helpers.assert_eq(w.logged("debug", "Opening configured ChatGPT URL."), 1)
			end)
		end)
	end
end)

helpers.describe("paused navigation", function()
	helpers.it("refuses every action without touching the system", function()
		World.run(function(w)
			helpers.assert_true(w.apps.stop_apps_actions())
			helpers.assert_eq(w.apps.open_downloads(), false)
			helpers.assert_eq(w.apps.open_finder(), false)
			helpers.assert_eq(w.apps.open_settings(), false)
			helpers.assert_eq(w.apps.open_chatgpt("https://chat.invalid"), false)
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			helpers.assert_eq(#w.shells + #w.launches + #w.urls + #w.txs, 0)
		end)
	end)

	helpers.it("defers no folder once a pause arrives during the launch", function()
		World.run(function(w)
			w.launchable["qspace"] = true
			w.on_launch = function() w.apps.pause_apps_actions() end
			w.apps.open_finder()
			helpers.assert_eq(#w.timers + #w.shells, 0)
		end)
	end)

	helpers.it("opens no folder once a pause arrives during a failed launch", function()
		World.run(function(w)
			w.on_launch = function() w.apps.pause_apps_actions() end
			w.apps.open_finder()
			helpers.assert_eq(#w.shells, 0)
		end)
	end)
end)

helpers.describe("parent scopes", function()
	for _, case in ipairs({
		{ paused = "", affects = nil },
		{ paused = 42, affects = "shortcut_bindings" },
		{ paused = nil, affects = "shortcut_bindings" },
		{ paused = "shortcut_bindings", affects = "" },
	}) do
		helpers.it("maps the parent " .. tostring(case.paused) .. " to the shortcut scope", function()
			World.run(function(w)
				w.apps.pause_apps_actions(case.paused)
				helpers.assert_true(w.apps.is_apps_actions_paused(case.affects))
				helpers.assert_eq(w.apps.is_apps_actions_paused("gestures"), false)
			end)
		end)
	end

	helpers.it("keeps a named parent apart from the shortcut scope", function()
		World.run(function(w)
			w.apps.pause_apps_actions("gestures")
			w.apps.pause_apps_actions("mutated")
			helpers.assert_eq(w.apps.is_apps_actions_paused(), false)
			helpers.assert_true(w.apps.is_apps_actions_paused("gestures"))
		end)
	end)
end)
