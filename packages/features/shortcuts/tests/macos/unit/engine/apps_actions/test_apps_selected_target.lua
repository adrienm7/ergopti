--- tests/unit/shortcuts/engine/apps_actions/test_apps_selected_target.lua

--- ==============================================================================
--- MODULE: Opening What a Selection Names
--- DESCRIPTION:
--- Drives what the path-or-search shortcut does with the selected text: which
--- address or path is handed over, what the user is told when nothing can be
--- opened, and what the log records.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local SOURCE = "shortcuts.actions.apps"

local function only_notice(w)
	helpers.assert_eq(#w.notices, 1)
	return w.notices[1]
end

helpers.describe("selected target: addresses and searches", function()
	helpers.it("hands a URL to its handler and logs the whole lifecycle", function()
		World.run(function(w)
			helpers.assert_true(w.apps._open_or_search("https://example.invalid/a"))
			helpers.assert_eq(w.urls, { "https://example.invalid/a" })
			helpers.assert_eq(w.logged("start", "Opening the selected url 'https://example.invalid/a'"), 1)
			helpers.assert_eq(w.logged("success", "Handed the selected url 'https://example.invalid/a'"), 1)
			helpers.assert_eq(#w.notices, 0)
			helpers.assert_eq(w.logs[1].source, SOURCE)
		end)
	end)

	helpers.it("searches the encoded text when it names nothing", function()
		World.run(function(w)
			helpers.assert_true(w.apps._open_or_search("plain words"))
			helpers.assert_eq(#w.urls, 1)
			helpers.assert_contains(w.urls[1], "q:plain words")
		end)
	end)

	helpers.it("treats a handler that answers nothing as opened", function()
		World.run(function(w)
			w.url_result = nil
			helpers.assert_true(w.apps._open_or_search("https://example.invalid"))
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", detail = "the URL handler refused it (false)", arrange = function(w) w.url_result = false end },
		{ name = "raises", detail = "url handler exploded", arrange = function(w) w.url_error = true end },
	}) do
		helpers.it("tells the user when the URL handler " .. case.name, function()
			World.run(function(w)
				case.arrange(w)
				helpers.assert_eq(w.apps._open_or_search("https://example.invalid"), false)
				helpers.assert_eq(only_notice(w),
					{ message = "open_target.open_failed https://example.invalid", kind = "error" })
				helpers.assert_eq(w.logged("error", "Could not open 'https://example.invalid': "), 1)
				helpers.assert_eq(w.logged("error", case.detail), 1)
				helpers.assert_eq(w.logged("success", "Handed"), 0)
			end)
		end)
	end

	helpers.it("does nothing at all for a blank selection", function()
		World.run(function(w)
			helpers.assert_eq(w.apps._open_or_search("   "), false)
			helpers.assert_eq(#w.urls + #w.notices + #w.shells, 0)
			helpers.assert_eq(#w.logs, 0)
		end)
	end)
end)

helpers.describe("selected target: things that cannot be opened", function()
	for _, case in ipairs({
		{ text = "notes.txt", key = "open_target.bare_file_name", target = "notes.txt",
			detail = "a file name without its folder cannot be located" },
		{ text = "C:\\Users", key = "open_target.windows_only", target = "C:\\Users",
			detail = "only Windows can open it" },
		{ text = "/nowhere/file", key = "open_target.missing_path", target = "/nowhere/file",
			detail = "no file or folder exists at that path" },
	}) do
		helpers.it("notifies instead of searching for " .. case.text, function()
			World.run(function(w)
				helpers.assert_eq(w.apps._open_or_search(case.text), false)
				helpers.assert_eq(only_notice(w), { message = case.key .. " " .. case.target, kind = "error" })
				helpers.assert_eq(w.logged("error", case.detail), 1)
				helpers.assert_eq(#w.urls + #w.shells, 0)
			end)
		end)
	end

	helpers.it("logs a notice the system refused, with its reason", function()
		World.run(function(w)
			w.notice_refused = true
			w.apps._open_or_search("notes.txt")
			helpers.assert_eq(w.logged("warn", "The notice for 'notes.txt' was not shown — no notification center."), 1)
		end)
	end)

	helpers.it("logs nothing more when the notice is shown", function()
		World.run(function(w)
			w.apps._open_or_search("notes.txt")
			helpers.assert_eq(w.logged("warn", "was not shown"), 0)
		end)
	end)

	helpers.it("reports a target kind it does not know", function()
		World.run(function(w)
			require("shortcuts.engine.open_target").classify = function() return { kind = "other", target = "x y" } end
			helpers.assert_eq(w.apps._open_or_search("x y"), false)
			helpers.assert_eq(only_notice(w).message, "open_target.open_failed x y")
			helpers.assert_eq(w.logged("error", "unexpected target kind other"), 1)
		end)
	end)
end)

helpers.describe("selected target: paths", function()
	helpers.it("opens an existing path and reports the process result", function()
		World.run(function(w)
			w.files["/srv/data"] = true
			helpers.assert_true(w.apps._open_or_search("/srv/data"))
			helpers.assert_eq({ w.shells[1].kind, w.shells[1].payload }, { "open", "/srv/data" })
			helpers.assert_eq(w.logged("start", "Opening the selected path '/srv/data'"), 1)
			w.shells[1].deliver(true)
			helpers.assert_eq(w.logged("success", "Opened the selected path '/srv/data'."), 1)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("tells the user when open(1) fails", function()
		World.run(function(w)
			w.files["/srv/data"] = true
			w.apps._open_or_search("/srv/data")
			w.shells[1].deliver(false)
			helpers.assert_eq(only_notice(w), { message = "open_target.open_failed /srv/data", kind = "error" })
			helpers.assert_eq(w.logged("error", "open(1) failed"), 1)
			helpers.assert_eq(w.logged("success", "Opened"), 0)
		end)
	end)

	for _, case in ipairs({
		{ name = "status raises", arrange = function(w) w.status_error = true end },
		{ name = "status is unknown", arrange = function(w) w.statuses["/srv/data."] = "unreadable" end },
	}) do
		helpers.it("refuses to guess when the exact path " .. case.name, function()
			World.run(function(w)
				w.files["/srv/data"] = true
				case.arrange(w)
				helpers.assert_eq(w.apps._open_or_search("/srv/data."), false)
				helpers.assert_eq(only_notice(w), { message = "open_target.open_failed /srv/data.", kind = "error" })
				helpers.assert_eq(w.logged("error", "the exact selected path could not be inspected"), 1)
				helpers.assert_eq(#w.shells, 0)
			end)
		end)
	end

	helpers.it("prefers the exact selected name, else the one without punctuation", function()
		World.run(function(w)
			w.files["/srv/data."] = true
			w.apps._open_or_search("/srv/data.")
			w.files["/srv/data."], w.files["/srv/data"] = nil, true
			w.apps._open_or_search("/srv/data.")
			helpers.assert_eq({ w.shells[1].payload, w.shells[2].payload }, { "/srv/data.", "/srv/data" })
		end)
	end)

	helpers.it("answers false and starts nothing while paused", function()
		World.run(function(w)
			w.files["/srv/data"] = true
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.apps._open_or_search("/srv/data"), false)
			helpers.assert_eq(#w.shells, 0)
		end)
	end)
end)
