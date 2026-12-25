--- tests/unit/platform/focus/window_manager/test_named_windows.lua

--- ==============================================================================
--- MODULE: Window Manager Port Tests
--- DESCRIPTION:
--- The port's promises for a window named by an object, an identifier or an
--- application: a plain false, empty text or empty list when nothing answers to
--- the name, the same answer plus one error line when the system refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.window_manager"
local FAILED = { "error " .. MODULE }
local object, raises, nothing = World.object, World.raises, World.nothing

--- The process list of a Mac running these applications.
local function applications(by_name, by_bundle)
	return {
		runningApplications = function() return by_name or {} end,
		applicationsForBundleID = function(id) return { (by_bundle or {})[id] } end,
	}
end

--- Runs body over the adapter; a namespace given as false is absent.
local function with_manager(window, application, body)
	World.with_adapter(MODULE, { native = { window = window, application = application or applications() } },
		function(manager, reported, native)
			if window == false then native.window = nil end
			body(manager, reported)
		end)
end

--- Asserts one answer and the lines it reported.
local function expect(actual, wanted, reported, lines, promise)
	helpers.assert_eq(actual, wanted, promise)
	helpers.assert_eq(reported(), lines, promise .. ": reported lines")
end

--- A window that keeps the order of what was asked of it.
local function focusable(steps, answers)
	local window = { application = object({}), isMinimized = false,
		unminimize = function() steps[#steps + 1] = "unminimize" end,
		focus = function(self) steps[#steps + 1] = "focus"; return self end }
	for name, answer in pairs(answers or {}) do window[name] = answer end
	return object(window)
end

helpers.describe("window manager: activating a window", function()
	helpers.it("focuses a window object without looking it up by identifier", function()
		local steps = {}
		with_manager({ get = raises }, nil, function(manager, reported)
			expect(manager.activate(focusable(steps)), true, reported, {}, "a live window takes the focus")
			helpers.assert_eq(steps, { "focus" }, "a window on screen is not restored first")
		end)
	end)

	helpers.it("leaves the window of an application that exited alone", function()
		local steps = {}
		with_manager({}, nil, function(manager)
			helpers.assert_eq(manager.activate(focusable(steps, { application = nothing, isMinimized = true })), false)
			helpers.assert_eq(steps, {}, "neither restored nor focused")
		end)
	end)

	helpers.it("restores a minimized window before focusing it", function()
		local steps = {}
		with_manager({ get = function(id) return id == 7 and focusable(steps, { isMinimized = true }) or nil end }, nil,
			function(manager, reported)
				expect(manager.activate(7), true, reported, {}, "a minimized window takes the focus")
				helpers.assert_eq(steps, { "unminimize", "focus" }, "restored, then focused")
			end)
	end)

	helpers.it("answers false for a window that refuses, has gone or was never there", function()
		local cases = {
			{ "the focus call answers false", focusable({}, { focus = false }), {} },
			{ "the focus call answers nothing", focusable({}, { focus = nothing }), {} },
			{ "the application has exited", focusable({}, { application = nothing }), {} },
			{ "the focus call raises", focusable({}, { focus = raises }), FAILED },
			{ "no window has this identifier", 404, {} },
		}
		with_manager({ get = nothing }, nil, function(manager, reported)
			for _, case in ipairs(cases) do expect(manager.activate(case[2]), false, reported, case[3], case[1]) end
		end)
	end)

	helpers.it("answers false in silence when the window namespace is missing or partial", function()
		for _, window in ipairs({ false, {} }) do
			with_manager(window, nil, function(manager, reported)
				expect(manager.activate(7), false, reported, {}, "no lookup is available")
			end)
		end
	end)
end)

helpers.describe("window manager: naming an application", function()
	helpers.it("activates an application by its name or its bundle identifier", function()
		local mail = object({ name = "Mail", kind = 1, activate = true })
		with_manager({}, applications({ mail }, { ["com.example.mail"] = mail }), function(manager, reported)
			expect(manager.activate("Mail"), true, reported, {}, "by name")
			expect(manager.activate("com.example.mail"), true, reported, {}, "by bundle identifier")
			expect(manager.activate("Notes"), false, reported, {}, "an application that is not running")
		end)
	end)

	helpers.it("reports only the application's own refusal", function()
		local cases = { { false, {} }, { nothing, {} }, { raises, FAILED } }
		for _, case in ipairs(cases) do
			local app = object({ name = "Mail", kind = 1, activate = case[1] })
			with_manager({}, applications({ app }), function(manager, reported)
				expect(manager.activate("Mail"), false, reported, case[2], "a refused activation is not a success")
			end)
		end
	end)

	helpers.it("terminates the named application and nothing else", function()
		local killed = 0
		local mail = object({ name = "Mail", kind = 1, kill9 = function() killed = killed + 1 end })
		with_manager({}, applications({ mail }), function(manager, reported)
			expect(manager.kill("Notes"), false, reported, {}, "no such application")
			expect(manager.kill(42), false, reported, {}, "a name is text")
			helpers.assert_eq(killed, 0, "nothing was terminated for another name")
			expect(manager.kill("Mail"), true, reported, {}, "the running application")
			helpers.assert_eq(killed, 1, "terminated once")
		end)
	end)

	helpers.it("answers false and reports a termination the system refuses", function()
		local mail = object({ name = "Mail", kind = 1, kill9 = raises })
		with_manager({}, applications({ mail }), function(manager, reported)
			expect(manager.kill("Mail"), false, reported, FAILED, "a refused termination")
		end)
	end)
end)

helpers.describe("window manager: finding a window by its title", function()
	local function windows()
		return { object({ title = raises }), object({ title = nothing }), object({ title = "a.c draft 42" }) }
	end

	helpers.it("matches a literal piece of any title, past the windows that do not answer", function()
		local cases = {
			{ "a.c", true, "the start of a title" }, { "draft", true, "the middle of a title" },
			{ "a.d", false, "a piece no title holds" }, { "a%.c", false, "a pattern is no title" },
			{ "", false, "an empty name matches nothing" }, { 42, false, "a number is no name" },
		}
		with_manager({ allWindows = windows }, nil, function(manager, reported)
			for _, case in ipairs(cases) do expect(manager.exists(case[1]), case[2], reported, {}, case[3]) end
		end)
		with_manager({ allWindows = function() return { object({ title = "abc" }) } end }, nil, function(manager)
			helpers.assert_eq(manager.exists("a.c"), false, "a dot stands for itself")
		end)
	end)

	helpers.it("knows a running application without reading any window", function()
		with_manager({ allWindows = raises }, applications({ object({ name = "Mail", kind = 1 }) }),
			function(manager, reported)
				expect(manager.exists("Mail"), true, reported, {}, "a running application exists")
				expect(manager.exists("Notes"), false, reported, FAILED, "an unreadable window list is reported")
			end)
	end)

	helpers.it("finds nothing in silence without a window list", function()
		for _, window in ipairs({ false, {} }) do
			with_manager(window, nil, function(manager, reported)
				expect(manager.exists("Mail"), false, reported, {}, "no list to search")
				expect(manager.getList(), {}, reported, {}, "no list to read")
			end)
		end
	end)
end)

helpers.describe("window manager: reading titles and identifiers", function()
	helpers.it("lists the identifiers of the windows that answer", function()
		local shown = { object({ id = 4 }), object({ id = raises }), object({ id = nothing }), object({ id = 9 }) }
		with_manager({ visibleWindows = function() return shown end }, nil, function(manager, reported)
			expect(manager.getList(), { 4, 9 }, reported, {}, "a closing window is left out")
		end)
		with_manager({ visibleWindows = raises }, nil, function(manager, reported)
			expect(manager.getList(), {}, reported, FAILED, "a refused list")
		end)
	end)

	helpers.it("reads the title of a window object, an identifier or an application's main window", function()
		local letter = object({ title = "Letter" })
		local list = applications({ object({ name = "Mail", kind = 1, mainWindow = object({ title = "Inbox" }) }),
			object({ name = "Agent", kind = 1, mainWindow = nothing }),
			object({ name = "Hung", kind = 1, mainWindow = raises }),
			object({ name = "Closing", kind = 1, mainWindow = object({ title = raises }) }),
			object({ name = "Untitled", kind = 1, mainWindow = object({ title = nothing }) }) })
		with_manager({ get = function(id) return id == 7 and letter or nil end }, list, function(manager, reported)
			local cases = {
				{ 7, "Letter" }, { 8, "" }, { "Mail", "Inbox" }, { "Agent", "" }, { "Notes", "" },
				{ "Closing", "" }, { "Untitled", "" }, { object({ title = raises }), "" },
				{ object({ title = nothing }), "" },
			}
			for _, case in ipairs(cases) do
				expect(manager.getTitle(case[1]), case[2], reported, {}, "title of " .. tostring(case[1]))
			end
			expect(manager.getTitle("Hung"), "", reported, FAILED, "an application that refuses")
		end)
	end)

	helpers.it("reads a window object without looking it up, and nothing without a lookup", function()
		with_manager({ get = raises }, nil, function(manager, reported)
			expect(manager.getTitle(object({ title = "Letter" })), "Letter", reported, {}, "a window object")
			expect(manager.getTitle(7), "", reported, FAILED, "a refused lookup")
		end)
		for _, window in ipairs({ false, {} }) do
			with_manager(window, nil, function(manager, reported)
				expect(manager.getTitle(7), "", reported, {}, "no lookup is available")
			end)
		end
	end)
end)

helpers.describe("window manager: the focused window", function()
	local NONE = { hwnd = 0, title = "", process = "" }

	helpers.it("names the window, its title and its application", function()
		local focused = object({ id = 12, title = "Inbox", application = object({ name = "Mail" }) })
		with_manager({ focusedWindow = function() return focused end }, nil, function(manager, reported)
			expect(manager.getFocused(), { hwnd = 12, title = "Inbox", process = "Mail" }, reported, {}, "a live window")
		end)
	end)

	helpers.it("fills every field a window leaves unanswered", function()
		for _, answer in ipairs({ raises, nothing, function() return {} end }) do
			local focused = object({ id = answer, title = answer, application = object({ name = answer }) })
			with_manager({ focusedWindow = function() return focused end }, nil, function(manager, reported)
				expect(manager.getFocused(), NONE, reported, {}, "nothing readable")
			end)
		end
		for _, answer in ipairs({ raises, nothing }) do
			local focused = object({ id = 3, title = "Inbox", application = answer })
			with_manager({ focusedWindow = function() return focused end }, nil, function(manager, reported)
				expect(manager.getFocused(), { hwnd = 3, title = "Inbox", process = "" }, reported, {}, "no application")
			end)
		end
	end)

	helpers.it("answers the empty identity when no window has the focus", function()
		for _, case in ipairs({ { false, {} }, { {}, {} }, { { focusedWindow = nothing }, {} },
			{ { focusedWindow = raises }, FAILED } }) do
			with_manager(case[1], nil, function(manager, reported)
				expect(manager.getFocused(), NONE, reported, case[2], "no focused window")
			end)
		end
	end)
end)
