--- hotstrings/adapters/template_desktop.lua

--- ==============================================================================
--- MODULE: Template Desktop Adapter (Hammerspoon)
--- DESCRIPTION:
--- Every operating system call of the hotstring output templates
--- (packages/features/hotstrings/docs/hotstring-templates.md) on macOS: the frontmost application and
--- window, the browser address (AppleScript through the owned shell runner,
--- Accessibility for Firefox), the clipboard and the selection, the user, the
--- machine, the locale, the battery, the personal folder, a notification, a
--- beep, a URL, a workflow and a new UUID. The provider rules and the operation
--- sequencing live in `hotstrings/engine/template/`; this file only calls hs.*.
---
--- FEATURES & RATIONALE:
--- 1. One owner of the native calls, so the purity ledger counts them here (an
---    `adapters/` folder) and the engine modules stay testable with a fake.
--- 2. Every call is pcall-guarded: an unreadable source answers nil and the
---    provider turns it into `unavailable`, never a thrown error inside the
---    key callback.
--- 3. Existing owners only: the copy-and-restore of the selection is the Text
---    actions' clipboard owner, the AppleScript child is the shell runner, the
---    clipboard is the Clipboard adapter and its borrowing registry.
--- ==============================================================================

local M = {}

local hs = hs
local Logger = require("core.logger.engine.logger")
local Identifiers = require("core.text.engine.identifiers")

local LOG = "hotstrings.adapters.template_desktop"

--- The clipboard family name this feature registers for borrowing checks.
M.CLIPBOARD_FAMILY = Identifiers.hotstring_template.borrower

--- The system sound a `{beep}` plays.
local BEEP_SOUND = "Funk"

--- The osascript executable (the interactive layer never relies on PATH).
local OSASCRIPT_BIN = "/usr/bin/osascript"

--- The stable action parent the copy-and-restore of a selection runs under.
local SELECTION_PARENT = Identifiers.hotstring_template.borrower

--- Calls a native probe; an error is an absent answer.
--- @param fn function
--- @return any
local function probe(fn)
	local ok, value = pcall(fn)
	if ok then return value end
	return nil
end

--- The frontmost application and, on request, the title of its focused window.
--- @param with_title boolean Reads the window title (an Accessibility call).
--- @return table|nil front { name, bundle_id, title }
function M.frontmost(with_title)
	local app = probe(function() return hs.application.frontmostApplication() end)
	if not app then return nil end
	local front = {
		name = probe(function() return app:name() end),
		bundle_id = probe(function() return app:bundleID() end),
	}
	if with_title then
		local window = probe(function() return app:focusedWindow() end)
		front.title = window and probe(function() return window:title() end) or ""
	end
	return front
end

--- Walks the Accessibility tree of the focused window of the frontmost
--- application with `find`.
--- @param find function providers.find_address(root, tree)
--- @return string|nil address
function M.address_bar(find)
	local app = probe(function() return hs.application.frontmostApplication() end)
	if not app then return nil end
	local root = probe(function() return hs.axuielement.applicationElement(app):attributeValue("AXFocusedWindow") end)
	if not root then return nil end
	return find(root, {
		children = function(node) return probe(function() return node:attributeValue("AXChildren") end) end,
		role = function(node) return probe(function() return node:attributeValue("AXRole") end) end,
		value = function(node) return probe(function() return node:attributeValue("AXValue") end) end,
	})
end

--- Runs an AppleScript through the owned shell runner, off the event tap.
--- @param script string
--- @param done function fn(ok, stdout, stderr)
--- @return function cancel Stops the child.
function M.run_osascript(script, done)
	local started, handle = require("core.process.adapters.shell_runner").run(OSASCRIPT_BIN, { "-e", script }, done)
	return function()
		if started and handle then pcall(handle.terminate) end
	end
end

--- The family that borrows the clipboard right now, if any.
--- @return string|nil holder
function M.clipboard_holder()
	return require("clipboard.borrowers").foreign_holder(M.CLIPBOARD_FAMILY)
end

--- The clipboard text.
--- @return string|nil text nil when the clipboard holds no text.
function M.clipboard_text()
	return require("clipboard.adapters.clipboard").read()
end

--- The selected text read directly through Accessibility.
--- @return string|nil text
--- @return boolean|nil answered True when the field itself said what it holds.
function M.selection_ax()
	return require("shortcuts.engine.actions.text").read_ax_selection()
end

--- The selected text through the Text actions' copy-and-restore.
--- @param done function fn(text|nil): nil when nothing was selected.
--- @return boolean started
function M.selection_copy(done)
	return require("shortcuts.engine.actions.text").read_copied_selection(SELECTION_PARENT,
		function(text) done(text) end, function() done(nil) end) == true
end

--- @return string|nil
function M.user()
	return os.getenv("USER")
end

--- @return string|nil name The computer name without the `.local` suffix.
function M.host()
	local names = probe(function() return hs.host.names() end)
	local first = type(names) == "table" and names[1] or nil
	return type(first) == "string" and (first:gsub("%.local$", "")) or nil
end

--- @return string|nil identifier The system locale (`fr_FR`).
function M.locale()
	return probe(function() return hs.host.locale.current() end)
end

--- @return string|nil code The Ergopti driver language (`fr`).
function M.lang()
	return require("core.i18n.engine.i18n").get_locale()
end

--- @return number|nil percent nil on a Mac without a battery.
function M.battery_percent()
	return probe(function() return hs.battery.percentage() end)
end

--- A field of the personal information.
--- @param field string
--- @return string|nil value
--- @return string|nil reason
function M.personal_info(field)
	local PersonalInfo = require("hotstrings.engine.dynamic.personal_info")
	if not PersonalInfo.is_enabled() then return nil, "unavailable" end
	local value = PersonalInfo.get_info()[field]
	if value == nil then return nil, "not_found" end
	return tostring(value)
end

--- @return string|nil folder The personal hotstrings folder, no trailing slash.
function M.personal_folder()
	local folder = require("settings.engine.paths").get("PersonalHotstringsDir")
	if type(folder) ~= "string" or folder == "" then return nil end
	return (folder:gsub("/+$", ""))
end

--- @param path string
--- @return string|nil real The path with every link resolved, nil when it does not exist.
function M.real_path(path)
	return probe(function() return hs.fs.pathToAbsolute(path) end)
end

--- @param path string
--- @param max_bytes integer
--- @return string|nil text
--- @return string status `ok`, `absent`, `too_large` or `error`.
function M.read_file(path, max_bytes)
	local text, status = require("core.fs.adapters.file_system").read_with_status(path, nil, max_bytes)
	return text, status
end

--- The locale keys of the day and month names, Sunday and January first.
local WEEKDAY_KEYS = {
	"ui_typing.day_0", "ui_typing.day_1", "ui_typing.day_2", "ui_typing.day_3", "ui_typing.day_4",
	"ui_typing.day_5", "ui_typing.day_6",
}
local MONTH_KEYS = {
	"hotstring_template.month_0", "hotstring_template.month_1", "hotstring_template.month_2",
	"hotstring_template.month_3", "hotstring_template.month_4", "hotstring_template.month_5",
	"hotstring_template.month_6", "hotstring_template.month_7", "hotstring_template.month_8",
	"hotstring_template.month_9", "hotstring_template.month_10", "hotstring_template.month_11",
}
local MONTH_SHORT_KEYS = {
	"ui_typing.calendar_month_0", "ui_typing.calendar_month_1", "ui_typing.calendar_month_2",
	"ui_typing.calendar_month_3", "ui_typing.calendar_month_4", "ui_typing.calendar_month_5",
	"ui_typing.calendar_month_6", "ui_typing.calendar_month_7", "ui_typing.calendar_month_8",
	"ui_typing.calendar_month_9", "ui_typing.calendar_month_10", "ui_typing.calendar_month_11",
}

--- The month and weekday names of the driver language (Sunday first), from the
--- locale files: the full months are the template's own keys, the short months
--- and the full weekdays the metrics calendar's.
--- @return table names { months, weekdays, months_short }
function M.names()
	local I18n = require("core.i18n.engine.i18n")
	local names = { months = {}, weekdays = {}, months_short = {} }
	for index, key in ipairs(WEEKDAY_KEYS) do names.weekdays[index] = I18n.get(key) end
	for index, key in ipairs(MONTH_KEYS) do names.months[index] = I18n.get(key) end
	for index, key in ipairs(MONTH_SHORT_KEYS) do names.months_short[index] = I18n.get(key) end
	return names
end

--- @return string uuid A new lowercase version 4 UUID.
function M.uuid()
	return (hs.host.uuid():lower())
end

--- Shows a notification.
--- @param text string
--- @return boolean accepted
function M.notify(text)
	return require("platform.system.notifier").send(text, { kind = "info" })
end

--- Plays the system beep sound.
--- @return boolean played
function M.beep()
	local sound = probe(function() return hs.sound.getByName(BEEP_SOUND) end)
	if not sound then
		Logger.warn(LOG, "The system sound %s is unavailable; no beep was played.", BEEP_SOUND)
		return false
	end
	return probe(function() return sound:play() end) ~= nil
end

--- Opens an address in the default browser.
--- @param url string http or https, checked by the renderer.
--- @return boolean opened
function M.open_url(url)
	return probe(function() return hs.urlevent.openURL(url) end) == true
end

--- Runs one of the user's workflows through the existing owner.
--- @param id string
--- @return boolean started
function M.run_workflow(id)
	return require("shortcuts.engine.workflows").run({ id = id }) == true
end

return M
