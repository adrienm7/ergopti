--- tests/unit/platform/focus/window_info/test_window_identity.lua

--- ==============================================================================
--- MODULE: Window Identity Port Tests
--- DESCRIPTION:
--- Every read of the focused window or the front application answers a complete
--- identity or the documented absence; only a refused system call is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.window_info"
local FAILED = { "error " .. MODULE }
local EMPTY = { appId = "", windowTitle = "", bundleId = "", executablePath = "" }
local object, raises, nothing = World.object, World.raises, World.nothing

local function answer_table() return {} end

--- Runs body over the adapter; a namespace given as false is absent.
local function with_info(native, body)
	local present = {}
	for name, namespace in pairs(native) do present[name] = namespace or nil end
	World.with_adapter(MODULE, { native = present }, function(info, reported, hs_stub)
		for name, namespace in pairs(native) do hs_stub[name] = namespace or nil end
		body(info, reported)
	end)
end

--- Asserts one answer and the lines it reported.
local function expect(actual, wanted, reported, lines, promise)
	helpers.assert_eq(actual, wanted, promise)
	helpers.assert_eq(reported(), lines, promise .. ": reported lines")
end

--- The worlds in which one native read has no answer, with what is reported.
local function absences(namespace, method)
	return {
		{ { [namespace] = false }, {}, "no namespace" },
		{ { [namespace] = {} }, {}, "no such call" },
		{ { [namespace] = { [method] = nothing } }, {}, "no answer" },
		{ { [namespace] = { [method] = raises } }, FAILED, "a refused call" },
	}
end

helpers.describe("window info: the focused window", function()
	helpers.it("names the application, its bundle and the title", function()
		local focused = object({ title = "Inbox", application = object({ name = "Mail", bundleID = "com.example.mail" }) })
		with_info({ window = { focusedWindow = function() return focused end } }, function(info, reported)
			expect(info.getFocused(),
				{ appId = "Mail", windowTitle = "Inbox", bundleId = "com.example.mail", executablePath = "" },
				reported, {}, "a live window")
		end)
	end)

	helpers.it("leaves empty text for each field that cannot be read", function()
		for _, unreadable in ipairs({ raises, nothing, answer_table }) do
			local app = object({ name = unreadable, bundleID = unreadable })
			with_info({ window = { focusedWindow = function()
				return object({ title = unreadable, application = app })
			end } }, function(info, reported)
				expect(info.getFocused(), EMPTY, reported, {}, "no readable field")
			end)
		end
		for _, unreadable in ipairs({ raises, nothing }) do
			with_info({ window = { focusedWindow = function()
				return object({ title = "Inbox", application = unreadable })
			end } }, function(info, reported)
				expect(info.getFocused(), { appId = "", windowTitle = "Inbox", bundleId = "", executablePath = "" },
					reported, {}, "no readable application")
			end)
		end
	end)

	helpers.it("answers the empty identity when no window has the focus", function()
		for _, case in ipairs(absences("window", "focusedWindow")) do
			with_info(case[1], function(info, reported) expect(info.getFocused(), EMPTY, reported, case[2], case[3]) end)
		end
	end)
end)

helpers.describe("window info: the visible windows", function()
	helpers.it("describes each window in order, closing ones included", function()
		local shown = { object({ title = "One", application = nothing }), object({ title = raises, application = raises }) }
		with_info({ window = { visibleWindows = function() return shown end } }, function(info, reported)
			expect(info.getAll(), { { appId = "", windowTitle = "One", bundleId = "", executablePath = "" }, EMPTY },
				reported, {}, "two windows")
		end)
	end)

	helpers.it("answers an empty list when nothing is listed", function()
		for _, case in ipairs(absences("window", "visibleWindows")) do
			with_info(case[1], function(info, reported) expect(info.getAll(), {}, reported, case[2], case[3]) end)
		end
	end)
end)

helpers.describe("window info: the front application", function()
	helpers.it("answers nil when no application is in front", function()
		for _, case in ipairs(absences("application", "frontmostApplication")) do
			with_info(case[1], function(info, reported)
				expect(info.frontmost_application(), nil, reported, case[2], case[3])
				expect(info.frontmost_application_name(), nil, reported, case[2], case[3] .. ", its name")
			end)
		end
	end)

	helpers.it("answers its identity only when both parts are readable", function()
		local cases = {
			{ { pid = 42, bundleID = "com.example.mail" }, { pid = 42, bundle_id = "com.example.mail" }, "complete" },
			{ { pid = "42", bundleID = "com.example.mail" }, nil, "a process id that is text" },
			{ { pid = 42, bundleID = "" }, nil, "an empty bundle identifier" },
			{ { pid = 42, bundleID = nothing }, nil, "no bundle identifier" },
			{ { pid = 42, bundleID = 7 }, nil, "a bundle identifier that is a number" },
		}
		for _, case in ipairs(cases) do
			with_info({ application = { frontmostApplication = function() return object(case[1]) end } },
				function(info, reported) expect(info.frontmost_application(), case[2], reported, {}, case[3]) end)
		end
	end)

	helpers.it("answers its display name, nil when it has none", function()
		local cases = {
			{ { name = "Terminal" }, "Terminal", {}, "named" }, { { name = "" }, nil, {}, "an empty name" },
			{ { name = nothing }, nil, {}, "no name" }, { { name = 7 }, nil, {}, "a name that is a number" },
			{ {}, nil, {}, "an object without a name" }, { { name = raises }, nil, FAILED, "a refused name" },
		}
		for _, case in ipairs(cases) do
			with_info({ application = { frontmostApplication = function() return object(case[1]) end } },
				function(info, reported)
					expect(info.frontmost_application_name(), case[2], reported, case[3], case[4])
				end)
		end
	end)
end)

helpers.describe("window info: the application behind a process id", function()
	helpers.it("answers the bundle identifier of that very process", function()
		local cases = { { "com.example.mail", "com.example.mail" }, { "", nil }, { nothing, nil }, { 7, nil } }
		for _, case in ipairs(cases) do
			with_info({ application = { applicationForPID = function(pid)
				return pid == 42 and object({ bundleID = case[1] }) or nil
			end } }, function(info, reported)
				expect(info.application_bundle_id(42), case[2], reported, {}, "bundle identifier " .. tostring(case[1]))
				expect(info.application_bundle_id(43), nil, reported, {}, "a process that has quit")
			end)
		end
	end)

	helpers.it("answers nil when the system cannot say", function()
		for _, case in ipairs(absences("application", "applicationForPID")) do
			with_info(case[1], function(info, reported)
				expect(info.application_bundle_id(42), nil, reported, case[2], case[3])
			end)
		end
	end)

	helpers.it("blames the caller that passes no process identifier", function()
		with_info({}, function(info)
			local function careless_caller() info.application_bundle_id("42"); return true end
			local ok, message = pcall(careless_caller)
			helpers.assert_eq(ok, false, "text is no process identifier")
			helpers.assert_contains(message, "test_window_identity.lua", "the error points at the caller")
			helpers.assert_contains(message, "pid must be a number", "the error says what is wrong")
		end)
	end)
end)

helpers.describe("window info: comparing two readings of the focus", function()
	helpers.it("joins the process and the window identifiers", function()
		for _, case in ipairs({ { 1, 1, "1:1" }, { 77, 4, "77:4" }, { 77.0, 4.0, "77:4" } }) do
			with_info({ window = { focusedWindow = function()
				return object({ id = case[2], application = object({ pid = case[1] }) })
			end } }, function(info, reported) expect(info.focused_identity(), case[3], reported, {}, case[3]) end)
		end
	end)

	helpers.it("answers nil for an identifier that cannot tell two windows apart", function()
		local unusable = { 0, -1, 1.5, "8", nothing }
		for _, value in ipairs(unusable) do
			for _, answers in ipairs({ { id = value, application = object({ pid = 77 }) },
				{ id = 4, application = object({ pid = value }) } }) do
				with_info({ window = { focusedWindow = function() return object(answers) end } }, function(info, reported)
					expect(info.focused_identity(), nil, reported, {}, "unusable identifier " .. tostring(value))
				end)
			end
		end
		with_info({ window = { focusedWindow = function() return object({ id = 4, application = nothing }) end } },
			function(info, reported) expect(info.focused_identity(), nil, reported, {}, "no application") end)
	end)

	helpers.it("answers nil when no window has the focus", function()
		for _, case in ipairs(absences("window", "focusedWindow")) do
			with_info(case[1], function(info, reported) expect(info.focused_identity(), nil, reported, case[2], case[3]) end)
		end
	end)
end)
