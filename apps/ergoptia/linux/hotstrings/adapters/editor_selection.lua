--- hotstrings/adapters/editor_selection.lua

--- ==============================================================================
--- MODULE: Selected Text for a New Hotstring (Linux)
--- DESCRIPTION:
--- Reads the text selected in the focused application when the shortcut that
--- opens the personal editor is pressed, before the editor takes the focus; with
--- nothing selected, the word at the caret.
---
--- FEATURES & RATIONALE:
--- 1. No keystroke is sent. The application publishes the selection as PRIMARY,
---    and the daemon's own selection owner (selection_transaction.lua, which the
---    AI actions use) says through accessibility whether the focused field holds
---    one. A terminal is read like any other application.
--- 2. PRIMARY outlives its selection and belongs to whatever window published it
---    last. It is taken only when the focused field confirms a selection that
---    agrees with it, or, when the field cannot answer, when the X server says
---    the focused application published it. A Wayland compositor does not say
---    who did: the answer is then « nothing selected ».
--- 3. The word at the caret is read only through accessibility, in the same
---    answer that says nothing is selected.
--- 4. A password field, or one whose verdict is unknown, is never read.
--- 5. The text never reaches the log.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local SelectedText = require("hotstrings.engine.catalogue.selected_text")
local Timings = require("core.timing.engine.timings")
local Utf8 = require("core.lifecycle.engine.compat.utf8")
local trim = require("core.text.engine.utils_core").trim

local LOG = "hotstrings.adapters.editor_selection"

-- What accessibility puts where the text holds an image, a link or a paragraph
-- of its own (U+FFFC): PRIMARY has the real text there.
local EMBEDDED_OBJECT = "\239\191\188"

local _daemon = nil




-- ================================
-- ================================
-- ======= 1/ Which text ==========
-- ================================
-- ================================

--- Whether the published text is the one the focused field holds selected: the
--- pieces around the embedded objects follow one another in it.
--- @param published string The PRIMARY text.
--- @param accessible string The field's own text.
--- @return boolean
local function agrees(published, accessible)
	local from = 1
	for piece in (accessible .. EMBEDDED_OBJECT):gmatch("(.-)" .. EMBEDDED_OBJECT) do
		local trimmed = trim(piece)
		if trimmed ~= "" then
			local _, last = published:find(trimmed, from, true)
			if not last then return false end
			from = last + 1
		end
	end
	return from > 1
end

--- Chooses the selected text once the focused field has answered.
--- @param published string|nil The PRIMARY text, nil without a reader for it.
--- @param accessible string|nil The field's own text.
--- @param reason string|nil Why the field gave none.
--- @return string|nil text
--- @return boolean|nil too_long
local function choose(published, accessible, reason)
	if reason == "no_selection" then return nil end
	if reason == "too_long" then return nil, true end
	if accessible and not accessible:find(EMBEDDED_OBJECT, 1, true) then return accessible end
	if accessible and published and agrees(published, accessible) then return published end
	if published and _daemon.owns_primary() then return published end
	return nil
end




-- ================================
-- ================================
-- ======= 2/ Public API ==========
-- ================================
-- ================================

--- Binds the daemon's selection owner and field identity.
--- @param daemon table { read = fn(focus, authorized, callback, context_chars), cancel = fn(),
---   focus_id = fn() -> string|nil, blocks_text = fn() -> boolean,
---   clipboard = { has_primary_reader, read_primary }, owns_primary = fn() -> boolean,
---   after = fn(seconds, fn) }
function M.init(daemon)
	for _, name in ipairs({ "read", "cancel", "focus_id", "blocks_text", "owns_primary", "after" }) do
		if type(daemon) ~= "table" or type(daemon[name]) ~= "function" then
			error("editor_selection.init(): " .. name .. " must be a function", 2)
		end
	end
	_daemon = daemon
end

--- Wires the adapter to the daemon's own owners.
--- @param owners table Holds `selection` (selection_transaction.lua), read at each use.
--- @param focus_guard table The secure-focus guard.
function M.start(owners, focus_guard)
	M.init({
		read = function(...) return owners.selection.read(...) end,
		cancel = function() return owners.selection.cancel() end,
		focus_id = focus_guard.focused_text_identity, blocks_text = focus_guard.blocks_text,
		clipboard = require("clipboard.adapters.clipboard"),
		owns_primary = require("platform.focus.x11_focus").active_window_owns_primary,
		after = require("core.events.timer_scheduler").after,
	})
end

--- Reads the selected text. Every failure is « nothing selected »: the editor
--- opens as it always did.
--- @param done function fn(text|nil, too_long|nil, source|nil), called exactly once.
function M.capture(done)
	if _daemon == nil or _daemon.blocks_text() ~= false then return done(nil) end
	local published = nil
	if _daemon.clipboard.has_primary_reader() then
		local ok, text = _daemon.clipboard.read_primary()
		if ok and text:find("%S") then published = text end
	end

	local receive, is_waiting, receive_word = SelectedText.receiver({
		max_chars = Timings.count("hotstrings", "editor_selection_max_chars"), length = Utf8.len, done = done,
		report = function(outcome, how) Logger.debug(LOG, "Selection for a new hotstring: %s (%s).", outcome, how) end,
	})
	local function answer(accessible, reason, around)
		if around then return receive_word(around, "caret") end
		local text, too_long = choose(published, accessible, reason)
		receive(text, reason or "read", too_long)
	end

	local focus = _daemon.focus_id()
	if not focus then return answer(nil, "selection_unavailable") end
	_daemon.after(Timings.ms("hotstrings", "editor_selection_accessibility_timeout_ms") / 1000, function()
		if not is_waiting() then return end
		answer(nil, "timeout")
		_daemon.cancel()
	end)
	_daemon.read(focus, is_waiting, function(ok, text, reason, _, around)
		if is_waiting() then answer(ok and text or nil, reason, around) end
	end, Timings.count("hotstrings", "editor_caret_context_chars"))
end

return M
