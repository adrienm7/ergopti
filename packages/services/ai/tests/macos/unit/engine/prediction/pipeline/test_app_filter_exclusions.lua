--- tests/unit/ai/engine/prediction/pipeline/test_app_filter_exclusions.lua

--- ==============================================================================
--- MODULE: Application Filter Exclusions
--- DESCRIPTION:
--- Which application a stored exclusion names, by path, bundle identifier or
--- name, and the reasons the filter refuses a request before it reads the list.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.app_filter_fixture")
local LogFixture = require("tests.support.ai.agt_log_fixture")

local TAG = "llm.app_filter"

--- Runs the exclusion list alone against one application.
--- @param application table Fields of the focused application.
--- @param exclusions table Stored exclusions.
--- @return boolean blocked
local function excluded(application, exclusions)
	local blocked
	Fixture.with_filter(function(filter, desktop)
		desktop.front = Fixture.application(application)
		blocked = filter.is_blocked({}, exclusions, false, false)
	end)
	return blocked
end

--- @param overrides table|nil Fields to replace; false removes the field.
--- @return table fields One ordinary application.
local function slack(overrides)
	local fields = { bundle = "com.tiny.Slack", path = "/Applications/Slack.app", name = "Slack", pid = 9 }
	for key, value in pairs(overrides or {}) do
		if value == false then fields[key] = nil else fields[key] = value end
	end
	return fields
end

helpers.describe("application filter exclusions", function()
	helpers.it("match a structured path exactly", function()
		helpers.assert_eq(excluded(slack(), { { appPath = "/Applications/Slack.app" } }), true)
		helpers.assert_eq(excluded(slack(), { { appPath = "/Applications/Slack" } }), false)
	end)

	helpers.it("match a structured bundle identifier exactly", function()
		helpers.assert_eq(excluded(slack(), { { bundleID = "com.tiny.Slack" } }), true)
		helpers.assert_eq(excluded(slack(), { { bundleID = "com.tiny.slack" } }), false)
		helpers.assert_eq(excluded(slack(), { { bundleID = "com.tiny" } }), false)
	end)

	helpers.it("read an empty path or identifier as not given", function()
		helpers.assert_eq(excluded(slack(), { { appPath = "", bundleID = "com.tiny.Slack" } }), true)
		helpers.assert_eq(excluded(slack(), { { appPath = "", bundleID = "", name = "Slack" } }), true)
		helpers.assert_eq(excluded(slack({ bundle = false }), { { bundleID = "" } }), false)
		helpers.assert_eq(excluded(slack({ path = false }), { { appPath = "" } }), false)
	end)

	helpers.it("read a path or identifier of another type as not given", function()
		helpers.assert_eq(excluded(slack(), { { appPath = 7, bundleID = 7, name = "Slack" } }), true)
	end)

	helpers.it("match a structured name in either direction", function()
		helpers.assert_eq(excluded(slack({ name = "Slack Beta" }), { { name = "Slack" } }), true)
		helpers.assert_eq(excluded(slack(), { { name = "Slack for Desktop" } }), true)
		helpers.assert_eq(excluded(slack({ name = "Sl.ck" }), { { name = "Slack" } }), false,
			"a name is literal text, never a pattern")
		helpers.assert_eq(excluded(slack(), { { name = "Sl.ck" } }), false)
	end)

	helpers.it("ignore a structured entry that names nothing", function()
		for _, entry in ipairs({ {}, { name = "" }, { name = 7 } }) do
			helpers.assert_eq(excluded(slack(), { entry }), false)
		end
	end)
end)

helpers.describe("application filter plain exclusions", function()
	helpers.it("never match a nameless application by name, however short the entry", function()
		for letter in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do
			helpers.assert_eq(excluded(slack({ name = false }), { { name = letter } }), false)
		end
	end)

	helpers.it("match a plain name whole", function()
		helpers.assert_eq(excluded(slack(), { "SLACK" }), true)
		helpers.assert_eq(excluded(slack({ name = "Slack Beta" }), { "Slack" }), false)
		helpers.assert_eq(excluded(slack(), { "Slack Beta" }), false)
		helpers.assert_eq(excluded(slack(), { "" }), false)
		helpers.assert_eq(excluded(slack({ name = false, bundle = false, path = false }), { "" }), false)
	end)

	helpers.it("match a plain path exactly and not as a name", function()
		helpers.assert_eq(excluded(slack(), { "/Applications/Slack.app" }), true)
		helpers.assert_eq(excluded(slack(), { "/applications/slack.app" }), false)
		helpers.assert_eq(excluded(slack({ name = "/Applications/Other.app" }), { "/Applications/Other.app" }), false)
	end)

	helpers.it("refuse a path exclusion when the application path is empty", function()
		helpers.assert_eq(excluded(slack({ path = "" }), { { appPath = "/Applications/Other.app" } }), true)
		helpers.assert_eq(excluded(slack({ path = "" }), { { bundleID = "com.other" }, "Other" }), false,
			"entries that compare no path do not need it")
	end)
end)

helpers.describe("application filter exclusion list", function()
	helpers.it("are read to the end of the list", function()
		helpers.assert_eq(excluded(slack(), { "Mail", { name = "Notes" }, { bundleID = "com.tiny.Slack" } }), true)
		helpers.assert_eq(excluded(slack(), { "Mail", { name = "Notes" } }), false)
	end)

	helpers.it("refuse the request when an entry has no readable shape", function()
		Fixture.with_filter(function(filter, desktop)
			for _, entry in ipairs({ 7, true }) do
				helpers.assert_eq(filter.is_blocked({}, { entry }, false, false), true)
			end
			helpers.assert_eq(LogFixture.count(desktop.lines, "warn"), 2)
			helpers.assert_eq(LogFixture.find(desktop.lines, "warn", "Invalid application exclusion").tag, TAG)
		end)
	end)

	helpers.it("name the application they excluded, or its identifier", function()
		Fixture.with_filter(function(filter, desktop)
			desktop.front = Fixture.application(slack())
			filter.is_blocked({}, { "Slack" }, false, false)
			helpers.assert_not_nil(LogFixture.find(desktop.lines, "debug", "App excluded: 'Slack'"))
			desktop.front = Fixture.application(slack({ name = false }))
			filter.is_blocked({}, { { bundleID = "com.tiny.Slack" } }, false, false)
			helpers.assert_not_nil(LogFixture.find(desktop.lines, "debug", "App excluded: 'com.tiny.Slack'"))
			desktop.front = Fixture.application(slack({ name = false, bundle = false }))
			filter.is_blocked({}, { { appPath = "/Applications/Slack.app" } }, false, false)
			helpers.assert_not_nil(LogFixture.find(desktop.lines, "debug", "App excluded: ''"),
				"an application without identity is reported as such, not under an invented one")
		end)
	end)
end)

helpers.describe("application filter refusals before the list", function()
	helpers.it("filter nothing before the keymap state exists", function()
		Fixture.with_filter(function(filter, desktop)
			desktop.ignored = true
			helpers.assert_eq(filter.is_blocked(nil, { "Editor" }, true, true), false)
			helpers.assert_nil(desktop.ignored_arguments)
		end)
	end)

	helpers.it("ask the keymap about its own ignored windows", function()
		Fixture.with_filter(function(filter, desktop)
			local titles, patterns = { "Vault" }, { "^Bank" }
			desktop.ignored = true
			helpers.assert_eq(filter.is_blocked({ ignored_window_titles = titles,
				ignored_window_patterns = patterns }, {}, false, false), true)
			helpers.assert_eq(desktop.ignored_arguments, { titles = titles, patterns = patterns })
		end)
	end)

	helpers.it("refuse a field Accessibility did not read, before any application read", function()
		Fixture.with_filter(function(filter, desktop)
			desktop.unread = true
			desktop.window = { application = function() error("not read yet") end }
			helpers.assert_eq(filter.is_blocked({}, {}, false, false), true)
			helpers.assert_eq(#desktop.lines, 1)
			helpers.assert_eq(desktop.lines[1].tag, TAG)
			helpers.assert_eq(desktop.lines[1].text, "Focused field unread — LLM request skipped.")
		end)
	end)
end)

helpers.describe("application filter focused application", function()
	helpers.it("filter nothing when no application has focus", function()
		Fixture.with_filter(function(filter, desktop)
			desktop.front = nil
			helpers.assert_eq(filter.is_blocked({}, { "Editor" }, true, true), false)
			helpers.assert_eq({ desktop.focus_reads, #desktop.lines }, { 0, 0 })
		end)
	end)

	helpers.it("read the application that owns the focused window, not the frontmost one", function()
		Fixture.with_filter(function(filter, desktop)
			local launcher = Fixture.application({ bundle = "com.raycast.macos", name = "Raycast",
				path = "/Applications/Raycast.app", pid = 77 })
			desktop.window = { application = function() return launcher end }
			helpers.assert_eq(filter.focused_app_id(), "com.raycast.macos")
			helpers.assert_eq(filter.is_blocked({}, { "Raycast" }, false, true), true)
			helpers.assert_eq(desktop.ax_pids, { 77 })
			helpers.assert_eq(filter.is_blocked({}, { "Editor" }, false, false), false)
		end)
	end)
end)

helpers.describe("application filter refusal reasons", function()
	helpers.it("tell which refusal happened", function()
		Fixture.with_filter(function(filter, desktop)
			local function reason(secure, url, exclusions)
				for index = #desktop.lines, 1, -1 do desktop.lines[index] = nil end
				helpers.assert_eq(filter.is_blocked({}, exclusions or {}, url, secure), true)
				helpers.assert_eq({ #desktop.lines, desktop.lines[1].level }, { 1, "debug" })
				return desktop.lines[1].text
			end
			Fixture.use_browser(desktop, "com.apple.Safari")
			desktop.attributes = { AXRole = "AXSecureTextField" }
			helpers.assert_eq(reason(true, true), "Secure field focused — LLM request skipped.")
			desktop.attributes = { AXRole = "AXTextField", AXSubrole = "AXURLField" }
			helpers.assert_eq(reason(true, true), "URL bar focused — LLM request skipped.")
			desktop.ax_absent = true
			helpers.assert_eq(reason(true, false), "Focused Accessibility read failed — LLM request skipped: "
				.. "Accessibility application element is unavailable.")
			desktop.ax_error = "AX server gone"
			helpers.assert_eq(reason(true, false),
				"Focused Accessibility read failed — LLM request skipped: AX server gone.")
			desktop.ax_absent, desktop.ax_error = nil, nil
			desktop.focus_error = "Messaging failed"
			helpers.assert_eq(reason(true, false),
				"Focused Accessibility read failed — LLM request skipped: Messaging failed.")
			-- An unreadable identifier could be a browser's: the field is taken for its address bar.
			for _, bundle in ipairs({ 7, function() error("gone") end }) do
				desktop.front = Fixture.application(slack({ bundle = bundle }))
				helpers.assert_eq(reason(false, true), "URL bar focused — LLM request skipped.")
			end
			desktop.front = Fixture.application(slack({ name = 7 }))
			helpers.assert_eq(reason(false, false),
				"Focused application metadata is unreadable — LLM request skipped.")
			desktop.front = Fixture.application(slack({ path = false }))
			helpers.assert_eq(reason(false, false, { "/Applications/Other.app" }),
				"Focused application path is unavailable — LLM request skipped.")
			desktop.front_error = "NSWorkspace gone"
			helpers.assert_eq(reason(false, false),
				"Focused application could not be established — LLM request skipped.")
			desktop.window = { application = function() return nil end }
			helpers.assert_eq(reason(false, false),
				"Focused application could not be established — LLM request skipped.")
		end)
	end)
end)

helpers.describe("application filter names the focused application", function()
	helpers.it("only by a readable bundle identifier", function()
		Fixture.with_filter(function(filter, desktop)
			helpers.assert_eq(filter.focused_app_id(), "test.editor")
			for _, bundle in ipairs({ "", 7, function() error("gone") end }) do
				desktop.front = Fixture.application(slack({ bundle = bundle }))
				helpers.assert_nil(filter.focused_app_id())
			end
			desktop.front = nil
			helpers.assert_nil(filter.focused_app_id())
		end)
	end)
end)
