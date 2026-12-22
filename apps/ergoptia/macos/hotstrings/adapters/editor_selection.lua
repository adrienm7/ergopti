--- hotstrings/adapters/editor_selection.lua

--- ==============================================================================
--- MODULE: Selected Text for a New Hotstring (macOS)
--- DESCRIPTION:
--- Reads the text selected in the front application when the shortcut that opens
--- the personal editor is pressed, before the editor takes the focus; with
--- nothing selected, the word at the caret.
---
--- FEATURES & RATIONALE:
--- 1. The Text actions' own readers, as the {selection} variable uses them:
---    Accessibility first, then their copy-and-restore of the clipboard.
--- 2. Nothing is copied when the focused field itself says that it holds no
---    selection, nor in the Finder, where a copy takes the selected files. An
---    empty field is not believed: VS Code shows one to Accessibility.
--- 3. VS Code and the editors built on it copy the whole line when nothing is
---    selected, and mark that copy: a marked one is no selection.
--- 4. The word at the caret is read only through Accessibility.
--- 5. A password field, or one that cannot be classified, is never read.
--- 6. The text never reaches the log.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")

local LOG = "hotstrings.adapters.editor_selection"

-- Where a copy takes the selected files, not a text.
local COPIES_FILES = { ["com.apple.finder"] = true }

-- The clipboard type Chromium keeps a page's own data in, and what VS Code
-- writes there when it copied a line without a selection.
local LINE_COPY = { type = "org.chromium.web-custom-data",
	mark = ('"isFromEmptySelection":true'):gsub(".", "%0\0") }

--- Whether the copy now on the clipboard is one of a selection.
--- @return boolean
local function is_selection()
	local ok, data = pcall(function() return hs.pasteboard.readDataForUTI(nil, LINE_COPY.type) end)
	return not (ok and type(data) == "string" and data:find(LINE_COPY.mark, 1, true) ~= nil)
end

--- Whether the focused field may be read, asked now: the cached verdict may be
--- the one of the field before it.
--- @param front table|nil The front application.
--- @return boolean
local function may_read(front)
	local Secure = require("platform.focus.secure_field_detector")
	Secure.refresh()
	return front ~= nil and not Secure.isSecureField() and not Secure.isSecureApp(front.name)
end

--- Reads the selected text. Every failure is « nothing selected »: the editor
--- opens as it always did.
--- @param done function fn(text|nil, too_long|nil, source|nil), called exactly once.
function M.capture(done)
	local Desktop = require("hotstrings.adapters.template_desktop")
	local receive, _, receive_word = require("hotstrings.engine.catalogue.selected_text").receiver({
		max_chars = Timings.count("hotstrings", "editor_selection_max_chars"), length = utf8.len, done = done,
		report = function(outcome, how) Logger.debug(LOG, "Selection for a new hotstring: %s (%s).", outcome, how) end,
	})

	local front = Desktop.frontmost(false)
	if not may_read(front) then return receive(nil, "withheld") end
	local text, answered = Desktop.selection_ax()
	if text then return receive(text, "accessibility") end
	local field = require("core.ui.adapters.ax_caret_text").read(Timings.count("hotstrings", "editor_caret_context_chars"))
	local around = field and not field.selected and field.before .. field.after ~= "" and field or nil
	if around or (answered and not field) or COPIES_FILES[front.bundle_id] then return receive_word(around, "caret") end

	-- The copy ends on its own, restoring the clipboard; an abandoned one answers nothing.
	local wait = Timings.sec("debounce", "clipboard_copy_settle_ms") + Timings.sec("hotstrings", "editor_selection_timeout_ms")
	require("core.events.timer_scheduler").after(wait, function() receive(nil, "timeout") end)
	if not Desktop.selection_copy(function(copied) receive(copied, "copy") end, is_selection) then
		receive(nil, "unavailable")
	end
end

return M
