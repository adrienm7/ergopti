--- tests/unit/core/ui/engine/test_dialog_util_panels.lua

--- ==============================================================================
--- MODULE: Native Panels and Choices of Dialog Util
--- DESCRIPTION:
--- Runs the AppleScript that dialog_util hands to hs.osascript against a small
--- strict model of AppKit's open panel and of the two AppleScript dialogs. The
--- model refuses any statement it does not know, so what is asserted is what the
--- user gets: the panel's settings, the button that is the default, and the value
--- each answer returns to the caller. Reading the script for fragments would
--- accept a panel that never opens.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local OWNERS = { "hs", "tests.stubs.hs", "core.ui.engine.dialog_util", "core.ui.adapters.modal_javascript",
	"core.logger.engine.logger", "core.events.timer_scheduler", "core.process.adapters.shell_runner",
	"platform.focus.running_application", "core.fs.adapters.file_system" }
local HOME = "/Users/fixture"
local THIS_FILE = "test_dialog_util_panels.lua"





-- =====================================
-- =====================================
-- ======= 1/ AppleScript Models =======
-- =====================================
-- =====================================

--- Replaces each string literal of a script by a numbered mark.
--- @param script string
--- @return string marked, table literals The unescaped texts by number.
local function lift_literals(script)
	local literals, out, index = {}, {}, 1
	while index <= #script do
		local char = script:sub(index, index)
		if char ~= '"' then
			out[#out + 1], index = char, index + 1
		else
			local text = {}
			index = index + 1
			while script:sub(index, index) ~= '"' do
				if script:sub(index, index) == "\\" then index = index + 1 end
				assert(index <= #script, "unterminated AppleScript string")
				text[#text + 1], index = script:sub(index, index), index + 1
			end
			index = index + 1
			literals[#literals + 1] = table.concat(text)
			out[#out + 1] = "<" .. #literals .. ">"
		end
	end
	return table.concat(out), literals
end

--- Reads `{<1>, <2>}` as the array of its texts.
local function read_list(source, literals)
	local list = {}
	assert(source:match("^{.*}$"), "not an AppleScript list: " .. source)
	for item in (source:sub(2, -2) .. ", "):gmatch("(.-), ") do
		list[#list + 1] = assert(literals[tonumber(item:match("^<(%d+)>$"))], "not a string: " .. item)
	end
	return list
end

--- Reads one value of a panel setter: a string, a boolean, a list or a file URL.
local function read_value(source, literals)
	if source == "true" or source == "false" then return source == "true" end
	if source:sub(1, 1) == "{" then return read_list(source, literals) end
	local url = source:match("^%(current application's NSURL's fileURLWithPath:<(%d+)>%)$")
	if url then return { url = literals[tonumber(url)] } end
	return assert(literals[tonumber(source:match("^<(%d+)>$"))], "unknown value: " .. source)
end

--- What each fixed statement of an open-panel script does. A statement answers
--- true, and its result, when the script returns there.
local STATEMENTS = {
	["use scripting additions"] = function(run) run.uses.additions = true end,
	["set panel to current application's NSOpenPanel's openPanel()"] = function(run)
		assert(run.uses.AppKit and run.uses.additions, "NSOpenPanel needs AppKit")
		run.panel = {}
	end,
	["set response to panel's runModal()"] = function(run)
		run.shown, run.response = run.panel, run.chosen and "ok" or "cancel"
	end,
	["if response is not (current application's NSModalResponseOK) then return missing value"] = function(run)
		return run.response ~= "ok", nil
	end,
	["set chosenURLs to panel's |URLs|()"] = function(run) run.urls = run.chosen end,
	["if (chosenURLs's |count|()) is 0 then return missing value"] = function(run) return #run.urls == 0, nil end,
	["set chosenURL to chosenURLs's firstObject()"] = function(run) run.picked = assert(run.urls[1], "no URL") end,
	["return (chosenURL's |path|()) as text"] = function(run) return true, assert(run.picked, "no URL") end,
}

--- Runs a statement that carries a value: a framework or a setting of the panel.
local function run_valued(line, run, literals)
	local framework = line:match("^use framework <(%d+)>$")
	if framework then run.uses[literals[tonumber(framework)]] = true; return end
	local setter, value = line:match("^panel's set(%a+):(.+)$")
	if not setter then error("AppleScript syntax error: " .. line) end
	assert(run.panel and not run.shown, "a setting before the panel exists or after it ran")
	assert(run.panel[setter] == nil, "set twice: " .. setter)
	run.panel[setter] = read_value(value, literals)
end

--- Runs an open-panel script. The user's answer is a list of paths, or nil to cancel.
--- @param script string
--- @param chosen table|nil
--- @return any result, table panel The settings the panel opened with.
local function run_open_panel(script, chosen)
	local marked, literals = lift_literals(script)
	local run = { uses = {}, chosen = chosen }
	for line in marked:gmatch("[^\n]+") do
		local statement = STATEMENTS[line]
		if statement then
			local returns, result = statement(run)
			if returns then return result, run.shown end
		else
			run_valued(line, run, literals)
		end
	end
	error("the script returned nothing")
end

--- Runs a choice script: a `display dialog` alert or a `choose from list`.
--- @param script string
--- @param answer string|nil Label the user picks, nil to cancel.
--- @return string result, table dialog What the user saw.
local function run_choice(script, answer)
	local marked, literals = lift_literals(script)
	local function text(mark) return literals[tonumber(mark)] end
	local lines = {}
	for line in marked:gmatch("[^\n]+") do lines[#lines + 1] = line:match("^%s*(.-)%s*$") end
	local message, title, buttons, default, cancel, icon = (lines[2] or ""):match("^set answer to display dialog <(%d+)>"
		.. " with title <(%d+)> buttons (%b{}) default button <(%d+)> cancel button <(%d+)> with icon (%a+)$")
	if message then
		assert(lines[1] == "try" and lines[3] == "return button returned of answer"
			and lines[4] == "on error number -128" and lines[5]:match("^return <%d+>$")
			and lines[6] == "end try" and #lines == 6, "malformed alert: " .. marked)
		local seen = { kind = "alert", message = text(message), title = text(title),
			buttons = read_list(buttons, literals), default = text(default), cancel = text(cancel), icon = icon }
		-- A cancel button raises -128, which the script's handler answers.
		if answer == nil then return text(lines[5]:match("<(%d+)>")), seen end
		return answer, seen
	end
	local items, list_title, prompt, preset, ok, list_cancel = (lines[1] or ""):match("^set picked to choose from list (%b{})"
		.. " with title <(%d+)> with prompt <(%d+)> default items {<(%d+)>} OK button name <(%d+)>"
		.. " cancel button name <(%d+)>$")
	assert(items and lines[2]:match("^if picked is false then return <%d+>$") and lines[3] == "return item 1 of picked"
		and #lines == 3, "malformed list: " .. marked)
	local seen = { kind = "list", message = text(prompt), title = text(list_title), items = read_list(items, literals),
		default = text(preset), ok = text(ok), cancel = text(list_cancel) }
	if answer == nil then return text(lines[2]:match("<(%d+)>")), seen end
	return answer, seen
end





-- ==========================
-- ==========================
-- ======= 2/ Fixture =======
-- ==========================
-- ==========================

--- Loads the real module over recorded native ports, with a known home folder.
--- @param applescript function|nil Answers hs.osascript.applescript(script).
--- @param callback function Receives the module and the ordered native events.
--- @param home string|false|nil The HOME variable; false leaves it unset.
local function with_dialog(applescript, callback, home)
	return helpers.with_stub_scope(OWNERS, function()
		local events = {}
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["platform.focus.running_application"] = { current = function() return nil end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function() error("no process expected") end }
		package.loaded["core.events.timer_scheduler"] = { after = function() error("no timer expected") end }
		package.loaded["core.fs.adapters.file_system"] = { followed_mode = function(path)
			events[#events + 1] = "stat " .. path
			return "present", "file"
		end }
		local real_getenv = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return home ~= false and (home or HOME) or nil end
			return real_getenv(name)
		end
		local ok, Dialog = pcall(helpers.load_with_stubs, "core.ui.engine.dialog_util", {
			focus = function(all) events[#events + 1] = "focus " .. tostring(all) end,
			osascript = { applescript = function(...)
				assert(select("#", ...) == 1, "hs.osascript.applescript takes one script")
				events[#events + 1] = "script"
				return applescript(...)
			end },
		})
		os.getenv = real_getenv
		assert(ok, Dialog)
		return callback(Dialog, events)
	end)
end

--- The bare message of a call that must raise at this file's own line.
local function refusal(call) return Ports.refusal(THIS_FILE, call) end

local FOCUSED = { "focus true", "focus true", "script" }





-- ==============================
-- ==============================
-- ======= 3/ Open Panels =======
-- ==============================
-- ==============================

--- The three panels: how each is opened and the settings it must show.
local PANELS = {
	{
		name = "the application chooser",
		open = function(Dialog) return Dialog.choose_application('Pick "one"', "App \\ title") end,
		failure = "dialog_util.choose_application: the native application picker failed",
		settings = { Title = Ports.BRAND .. "App \\ title", Message = 'Pick "one"', DirectoryURL = { url = "/Applications" },
			CanChooseFiles = true, CanChooseDirectories = false, AllowsMultipleSelection = false,
			AllowedFileTypes = { "app" }, ResolvesAliases = true },
		events = FOCUSED,
	},
	{
		name = "the file-or-folder chooser",
		open = function(Dialog) return Dialog.choose_path('Pick "one"', "Path \\ title", "/Data/note.txt") end,
		failure = "dialog_util.choose_path: the native file-or-folder picker failed",
		settings = { Title = Ports.BRAND .. "Path \\ title", Message = 'Pick "one"', DirectoryURL = { url = "/Data" },
			CanChooseFiles = true, CanChooseDirectories = true, AllowsMultipleSelection = false,
			TreatsFilePackagesAsDirectories = false, ResolvesAliases = true },
		events = { "focus true", "focus true", "stat /Data/note.txt", "script" },
	},
	{
		name = "the layout file chooser",
		open = function(Dialog)
			return Dialog.choose_layout_source('Pick "one"', "Layout \\ title", { "toml", "key_layout" })
		end,
		failure = "dialog_util.choose_layout_source: the native open panel failed",
		settings = { Title = Ports.BRAND .. "Layout \\ title", Message = 'Pick "one"', DirectoryURL = { url = HOME },
			CanChooseFiles = true, CanChooseDirectories = false, AllowsMultipleSelection = false,
			AllowedFileTypes = { "toml", "key_layout" }, ResolvesAliases = true },
		events = FOCUSED,
	},
}

helpers.describe("dialog_util native open panels", function()
	for _, case in ipairs(PANELS) do
		helpers.it(case.name .. " focuses, opens with its settings and returns the chosen path", function()
			local panel
			local function choose(script)
				local path
				path, panel = run_open_panel(script, { "/Data/first", "/Data/second" })
				return true, path
			end
			with_dialog(choose, function(Dialog, events)
				helpers.assert_eq(case.open(Dialog), "/Data/first")
				helpers.assert_eq(panel, case.settings)
				helpers.assert_eq(events, case.events)
			end)
		end)

		helpers.it(case.name .. " returns nil when cancelled, when nothing is chosen and for an unreadable path", function()
			local answers = {
				function(script) return true, (run_open_panel(script, nil)) end,
				function(script) return true, (run_open_panel(script, {})) end,
				function() return true, "" end,
				function() return true, 12 end,
			}
			for index, answer in ipairs(answers) do
				with_dialog(answer, function(Dialog)
					local results = table.pack(case.open(Dialog))
					helpers.assert_eq({ results.n, results[1] }, { 1, nil }, "answer " .. index)
				end)
			end
		end)

		helpers.it(case.name .. " raises a native failure at its caller, even beside a path", function()
			for _, native_ok in ipairs({ false, 1 }) do
				with_dialog(function() return native_ok, "/Data/first" end, function(Dialog)
					helpers.assert_eq(refusal(function() local path = case.open(Dialog); return path end), case.failure)
				end)
			end
		end)
	end

	helpers.it("the file-or-folder panel opens on the home folder when no folder is given", function()
		for _, case in ipairs({ { HOME, HOME }, { false, "/" } }) do
			with_dialog(nil, function(Dialog)
				local _, panel = run_open_panel(Dialog.path_picker_script("m", "t"), nil)
				helpers.assert_eq(panel.DirectoryURL, { url = case[2] })
			end, case[1])
		end
	end)
end)

helpers.describe("dialog_util.path_picker_directory", function()
	local CASES = {
		{ name = "no stored path", stored = nil, expected = HOME, stats = 0 },
		{ name = "a number", stored = 5, expected = HOME, stats = 0 },
		{ name = "an empty path", stored = "", expected = HOME, stats = 0 },
		{ name = "a relative path", stored = "Documents/a.txt", expected = HOME, stats = 0 },
		{ name = "a missing item", stored = "/Data/gone", status = "missing", mode = "directory", expected = HOME, stats = 1 },
		{ name = "a folder", stored = "/Data/dir", status = "present", mode = "directory", expected = "/Data/dir", stats = 1 },
		{ name = "a file", stored = "/Data/dir/a.txt", status = "present", mode = "file", expected = "/Data/dir", stats = 1 },
		{ name = "a file with trailing slashes", stored = "/Data/a.txt//", status = "present", mode = "file",
			expected = "/Data", stats = 1 },
		{ name = "a file at the root", stored = "/a.txt", status = "present", mode = "file", expected = "/", stats = 1 },
		{ name = "a path without a name", stored = "/", status = "present", mode = "file", expected = HOME, stats = 1 },
	}
	for _, case in ipairs(CASES) do
		helpers.it("opens " .. case.name .. " on " .. case.expected, function()
			with_dialog(nil, function(Dialog, events)
				local asked = {}
				local directory = Dialog.path_picker_directory(case.stored, function(path)
					asked[#asked + 1] = path
					return case.status, case.mode
				end)
				helpers.assert_eq(directory, case.expected)
				helpers.assert_eq(asked, case.stats == 1 and { case.stored } or {})
				helpers.assert_eq(events, {}, "the injected probe replaces the file system's")
			end)
		end)
	end
end)

helpers.describe("dialog_util layout file types", function()
	local NO_TYPE = "dialog_util.layout_source_picker_script: no file type to offer"
	local BAD_TYPE = "dialog_util.layout_source_picker_script: a file type is not a lowercase extension"
	local REFUSED = {
		{ nil, NO_TYPE }, { "toml", NO_TYPE }, { {}, NO_TYPE },
		{ { "toml", 5 }, BAD_TYPE }, { { "TOML" }, BAD_TYPE }, { { "" }, BAD_TYPE },
		{ { 'toml"' }, BAD_TYPE }, { { '"toml' }, BAD_TYPE },
	}
	helpers.it("refuses a type that could leave its quotes before focusing anything", function()
		with_dialog(nil, function(Dialog, events)
			for index = 1, #REFUSED do
				local case = REFUSED[index]
				helpers.assert_eq(refusal(function()
					local script = Dialog.layout_source_picker_script("m", "t", case[1])
					return script
				end), case[2], "case " .. index)
				helpers.assert_eq(pcall(Dialog.choose_layout_source, "m", "t", case[1]), false)
			end
			helpers.assert_eq(events, {})
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 4/ Choices =======
-- ==========================
-- ==========================

local TWO = { 'Use "50%" model', "Back\\slash" }
local THREE = { "One 100%d", "Two", "Three" }

helpers.describe("dialog_util.choose", function()
	local SHOWN = {
		{ name = "one choice", choices = { "Fix" }, dialog = { kind = "alert", message = 'Say "why"', title = Ports.BRAND .. "T%s",
			buttons = { "Cancel", "Fix" }, default = "Fix", cancel = "Cancel", icon = "caution" } },
		{ name = "two choices", choices = TWO, dialog = { kind = "alert", message = 'Say "why"', title = Ports.BRAND .. "T%s",
			buttons = { "Cancel", TWO[2], TWO[1] }, default = TWO[1], cancel = "Cancel", icon = "caution" } },
		{ name = "three choices", choices = THREE, dialog = { kind = "list", message = 'Say "why"', title = Ports.BRAND .. "T%s",
			items = THREE, default = THREE[1], ok = "OK", cancel = "Cancel" } },
	}
	for _, case in ipairs(SHOWN) do
		helpers.it("shows " .. case.name .. " and returns the index of each answer, nil when cancelled", function()
			for index = 0, #case.choices do
				local dialog
				with_dialog(function(script)
					local answer
					answer, dialog = run_choice(script, case.choices[index])
					return true, answer
				end, function(Dialog, events)
					local results = table.pack(Dialog.choose("T%s", 'Say "why"', case.choices, "Cancel", "OK"))
					helpers.assert_eq({ results.n, results[1] }, { 1, index > 0 and index or nil })
					helpers.assert_eq(dialog, case.dialog)
					helpers.assert_eq(events, FOCUSED)
				end)
			end
		end)
	end

	helpers.it("refuses choices and labels it could not tell apart before any focus", function()
		local none = "dialog_util.choose: at least one choice is required"
		local distinct = "dialog_util.choose: choices must be distinct non-empty labels"
		local labels = "dialog_util.choose: title, message and button labels are required"
		local cases = {
			{ none, "T", "M", "One", "Cancel", "OK" }, { none, "T", "M", {}, "Cancel", "OK" },
			{ distinct, "T", "M", { "One", 2 }, "Cancel", "OK" }, { distinct, "T", "M", { "" }, "Cancel", "OK" },
			{ distinct, "T", "M", { "One", "One" }, "Cancel", "OK" },
			{ distinct, "T", "M", { "One", "Cancel" }, "Cancel", "OK" },
			{ labels, 1, "M", { "One" }, "Cancel", "OK" }, { labels, "", "M", { "One" }, "Cancel", "OK" },
			{ labels, "T", "", { "One" }, "Cancel", "OK" }, { labels, "T", "M", { "One" }, "", "OK" },
			{ labels, "T", "M", { "One" }, "Cancel", "" },
		}
		with_dialog(nil, function(Dialog, events)
			for index, case in ipairs(cases) do
				helpers.assert_eq(refusal(function()
					local picked = Dialog.choose(case[2], case[3], case[4], case[5], case[6])
					return picked
				end), case[1], "case " .. index)
			end
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("raises on a failed dialog and on an answer it never offered", function()
		local cases = {
			{ { false, "One", "native detail" }, "dialog_util.choose: the dialog failed: native detail" },
			{ { true, 7, "native detail" }, "dialog_util.choose: the dialog failed: native detail" },
			{ { true, "Other" }, "dialog_util.choose: the dialog answered an unknown choice" },
		}
		for _, case in ipairs(cases) do
			with_dialog(function() return table.unpack(case[1]) end, function(Dialog)
				helpers.assert_eq(refusal(function()
					local picked = Dialog.choose("T", "M", { "One" }, "Cancel", "OK")
					return picked
				end), case[2])
			end)
		end
	end)
end)

return true
