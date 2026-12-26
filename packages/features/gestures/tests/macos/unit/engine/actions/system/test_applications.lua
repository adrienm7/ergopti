--- tests/unit/gestures/engine/actions/system/test_applications.lua

--- ==============================================================================
--- MODULE: Quitting, Killing And Opening Applications
--- DESCRIPTION:
--- Runs the window and application actions on a modeled Mac and reads which
--- applications still run. The application in front is the only one touched, the
--- driver and the desktop shell never are, and every refusal says which
--- application it spared and why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Mac = require("tests.support.gestures.mac_host")

local PARENT = "shortcut_bindings"
local SHELL = { "com.apple.finder", "com.apple.dock", "com.apple.loginwindow" }

--- Safari behind, one application in front.
local function desk_with(pid, bundle_id)
	return { processes = {
		{ pid = 300, bundle_id = "com.apple.Safari", visible = true, windows = {} },
		{ pid = pid, bundle_id = bundle_id, visible = true, frontmost = true, windows = {} },
	} }
end

--- The two actions that end the application in front, and how to see it.
local ENDINGS = {
	{ name = "quit_frontmost_app", label = "Quit the frontmost application", done = "Quit com.apple.TextEdit",
		ended = function(mac)
			for _, process in ipairs(mac.processes) do
				if process.asked_to_quit then return process.bundle_id end
			end
		end },
	{ name = "force_quit_frontmost", label = "Force quit the frontmost application",
		done = "Force quit com.apple.TextEdit",
		ended = function(mac, bundle_id) return not mac.runs(bundle_id) and bundle_id or nil end },
}

helpers.describe("ending the application in front", function()
	for _, ending in ipairs(ENDINGS) do
		helpers.it(ending.name .. " ends that one alone", function()
			Mac.run(function(System, mac)
				helpers.assert_eq(System[ending.name](PARENT), true)
				mac.settle()
				helpers.assert_eq(ending.ended(mac, "com.apple.TextEdit"), "com.apple.TextEdit")
				helpers.assert_eq(mac.runs("com.apple.Safari"), true)
				mac.says("start", ending.done)
				mac.says("success", ending.done, "done")
				helpers.assert_eq(mac.log[1].source, "gestures.system_actions")
				helpers.assert_eq(mac.asked, { { label = ending.label, parent = PARENT },
					{ label = ending.done, parent = PARENT } })
				helpers.assert_eq({ mac.lines("warn"), mac.lines("error") }, { {}, {} })
			end, desk_with(4242, "com.apple.TextEdit"))
		end)

		helpers.it(ending.name .. " spares the driver and the desktop shell, and says so", function()
			for _, spared in ipairs({ Mac.OWN_BUNDLE, SHELL[1], SHELL[2], SHELL[3] }) do
				Mac.run(function(System, mac)
					System[ending.name](PARENT)
					mac.settle()
					helpers.assert_nil(ending.ended(mac, spared), spared .. " is spared")
					helpers.assert_eq(#mac.asked, 1, "only the question was asked")
					mac.says("warn", ending.label .. " refused", spared == Mac.OWN_BUNDLE and "use Quit in its menu" or spared)
				end, desk_with(500, spared))
			end
		end)

		helpers.it(ending.name .. " does nothing when the application in front cannot be read", function()
			for _, case in ipairs({
				{ answer = { false, "4242 com.apple.TextEdit", "denied" }, says = "could not be read" },
				{ answer = { true, nil, "" }, says = "could not be read" },
				{ answer = { true, "4242", "" }, says = "unreadable frontmost application '4242'" },
				{ answer = { true, "x com.apple.TextEdit", "" }, says = "unreadable frontmost application" },
			}) do
				Mac.run(function(System, mac)
					mac.answers = { case.answer }
					System[ending.name](PARENT)
					mac.settle()
					helpers.assert_nil(ending.ended(mac, "com.apple.TextEdit"))
					helpers.assert_eq(#mac.asked, 1)
					mac.says("error", ending.label, case.says)
				end, desk_with(4242, "com.apple.TextEdit"))
			end
		end)

		helpers.it(ending.name .. " refuses while the driver does not know its own name", function()
			Mac.run(function(System, mac)
				helpers.assert_eq(System[ending.name](PARENT), false)
				helpers.assert_eq(mac.asked, {}, "it could not spare itself, so it asks nothing")
				mac.says("error", ending.label .. " refused", "no bundle")
			end, { nameless = "no bundle" })
		end)

		helpers.it(ending.name .. " says when it cannot even ask", function()
			Mac.run(function(System) helpers.assert_eq(System[ending.name](PARENT), false) end, { refuse_start = true })
		end)
	end

	helpers.it("an application that stays is told in the log with its reason", function()
		Mac.run(function(System, mac)
			System.force_quit_frontmost(PARENT)
			mac.answers = { { true, "4242 com.apple.TextEdit", "" }, { false, "", "Operation not permitted" } }
			mac.settle()
			mac.says("error", "Force quit com.apple.TextEdit failed", "Operation not permitted")
			helpers.assert_eq(mac.lines("success"), {})
		end, desk_with(4242, "com.apple.TextEdit"))
	end)
end)

helpers.describe("ending the application a question was asked about", function()
	for _, ending in ipairs(ENDINGS) do
		helpers.it(ending.name .. " ends it, though the driver is in front since", function()
			Mac.run(function(System, mac)
				mac.bring_front(500, Mac.OWN_BUNDLE)
				helpers.assert_eq(System[ending.name](PARENT, { pid = 4242, bundle_id = "com.apple.TextEdit" }), true)
				mac.settle()
				helpers.assert_eq(ending.ended(mac, "com.apple.TextEdit"), "com.apple.TextEdit")
				helpers.assert_eq(mac.runs(Mac.OWN_BUNDLE), true)
			end, desk_with(4242, "com.apple.TextEdit"))
		end)

		helpers.it(ending.name .. " says when it could not start", function()
			Mac.run(function(System, mac)
				helpers.assert_eq(System[ending.name](PARENT, { pid = 4242, bundle_id = "com.apple.TextEdit" }), false)
				mac.says("error", ending.done, "could not start")
			end, { refuse_start = true, processes = desk_with(4242, "com.apple.TextEdit").processes })
		end)

		local refused = {
			{ from = { pid = 500, bundle_id = Mac.OWN_BUNDLE }, level = "warn", says = { "use Quit in its menu" } },
			{ from = { pid = 301, bundle_id = SHELL[1] }, level = "warn", says = { SHELL[1], "desktop shell" } },
			{ from = { pid = 302, bundle_id = SHELL[2] }, level = "warn", says = { SHELL[2], "desktop shell" } },
			{ from = { pid = 303, bundle_id = SHELL[3] }, level = "warn", says = { SHELL[3], "desktop shell" } },
			{ from = { pid = 9, bundle_id = "com.apple.TextEdit" }, level = "warn",
				says = { "com.apple.TextEdit", "(pid 9) no longer runs", "nothing" } },
			{ from = { pid = 300, bundle_id = "com.apple.TextEdit" }, level = "warn",
				says = { "com.apple.TextEdit", "(pid 300) no longer runs", "com.apple.Safari" } },
			{ from = { pid = "300", bundle_id = "com.apple.Safari" }, level = "error", says = { "unreadable", "300" } },
			{ from = { pid = 300.5, bundle_id = "com.apple.Safari" }, level = "error", says = { "unreadable", "300.5" } },
			{ from = { pid = 1, bundle_id = "com.apple.launchd" }, level = "error", says = { "unreadable", "pid 1" } },
			{ from = { pid = 0, bundle_id = "kernel" }, level = "error", says = { "unreadable", "pid 0" } },
			{ from = { pid = -300, bundle_id = "group" }, level = "error", says = { "unreadable", "pid -300" } },
			{ from = { pid = 77 }, level = "error", says = { "unreadable application 'nil'" } },
			{ from = {}, level = "error", says = { "unreadable" } },
		}
		for index, case in ipairs(refused) do
			helpers.it(ending.name .. " refuses case " .. index .. ": " .. case.says[1], function()
				local processes = {}
				for _, process in ipairs({ { 500, Mac.OWN_BUNDLE }, { 301, SHELL[1] }, { 302, SHELL[2] }, { 303, SHELL[3] },
					{ 300, "com.apple.Safari" }, { 1, "com.apple.launchd" }, { 0, "kernel" }, { -300, "group" },
					{ 300.5, "com.apple.Safari" } }) do
					processes[#processes + 1] = { pid = process[1], bundle_id = process[2], windows = {} }
				end
				Mac.run(function(System, mac)
					helpers.assert_eq(System[ending.name](PARENT, case.from), false)
					helpers.assert_eq(mac.asked, {}, "nothing is run")
					mac.says(case.level, ending.label .. " refused", table.unpack(case.says))
				end, { processes = processes })
			end)
		end
	end

	helpers.it("the smallest number an application can have is accepted", function()
		Mac.run(function(System, mac)
			helpers.assert_eq(System.force_quit_frontmost(PARENT, { pid = 2, bundle_id = "com.example.first" }), true)
			mac.settle()
			helpers.assert_eq(mac.runs("com.example.first"), false)
		end, { processes = { { pid = 2, bundle_id = "com.example.first", windows = {} } } })
	end)
end)

helpers.describe("windows and applications", function()
	helpers.it("minimize_all minimizes every visible window, one that refuses aside", function()
		local function window(fixed) return { fixed = fixed } end
		local shown = { visible = true, windows = { window(), window(true), window() } }
		local hidden = { visible = false, windows = { window() } }
		local last = { visible = true, windows = { window() } }
		Mac.run(function(System, mac)
			helpers.assert_eq(System.minimize_all(PARENT), true)
			mac.settle()
			helpers.assert_eq({ shown.windows[1].minimized, shown.windows[3].minimized, last.windows[1].minimized },
				{ true, true, true })
			helpers.assert_nil(shown.windows[2].minimized)
			helpers.assert_nil(hidden.windows[1].minimized, "a hidden application is left alone")
			mac.says("success", "Minimize every window")
		end, { processes = { shown, hidden, last } })
	end)

	helpers.it("open_app opens it and names it", function()
		Mac.run(function(System, mac)
			helpers.assert_eq(System.open_app("com.apple.Safari", PARENT), true)
			mac.settle()
			helpers.assert_eq(mac.opened, { "-b com.apple.Safari" })
			mac.says("success", "Open application com.apple.Safari")
		end)
	end)

	helpers.it("open_app refuses a value that names no application", function()
		for _, value in ipairs({ "", " Safari", 42, false }) do
			Mac.run(function(System, mac)
				helpers.assert_eq(System.open_app(value, PARENT), false)
				helpers.assert_eq(mac.asked, {})
				mac.says("error", "invalid application '" .. tostring(value) .. "'")
			end)
		end
	end)
end)
