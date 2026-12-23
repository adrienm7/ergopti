--- hotstrings/ui/hotstring_editor/opening.lua

--- ==============================================================================
--- MODULE: Openings of the Hotstring Editor (Linux)
--- DESCRIPTION:
--- Opens the personal editor on a request: the hotstring palette's New and Edit,
--- and the shortcut `open_hotstrings_editor`, which starts a new hotstring with
--- the text selected when it was pressed, the word at the caret or the last word
--- typed.
---
--- FEATURES & RATIONALE:
--- 1. An open editor keeps its document: the request reaches the page, which
---    opens its form or keeps the text as a draft.
--- 2. The shortcut's rule is the one of the macOS driver
---    (_shared/hotstrings/engine/catalogue/selected_text.lua).
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")

local _engine = nil

--- Binds the daemon's engine, which keeps the last word typed from now on.
--- @param engine table The hotstring engine.
function M.init(engine)
	engine:attach_typed_word(require("hotstrings.engine.catalogue.typed_word").new({
		now_ms = require("core.logger.engine.monotonic").now_ms,
		after = function(ms, fn) require("core.events.timer_scheduler").after(ms / 1000, fn) end,
	}))
	_engine = engine
end

--- Opens the editor with a request, bringing it to the front.
--- @param intent table { kind, trigger, output?, source?, too_long? }
--- @return boolean opened
function M.open_with_intent(intent)
	local manager = require("core.ui.ui.webview_manager")
	if manager.current_epoch("hotstring_editor") ~= nil then
		local encoded = Json.encode(intent)
		if type(encoded) ~= "string" then error("the editor's request could not be encoded") end
		manager.eval_js("hotstring_editor", "if(window.openIntent)window.openIntent(" .. encoded .. ")")
		return manager.show("hotstring_editor") == true
	end
	require("hotstrings.ui.hotstring_editor.bridge").set_pending_intent(intent)
	return manager.show("hotstring_editor") == true
end

--- Runs the shortcut that opens the editor.
--- @param toggle function The window toggle, run when no text is selected.
function M.open_from_shortcut(toggle)
	require("hotstrings.engine.catalogue.selected_text").open_from_shortcut({
		in_editor = function() return require("core.ui.ui.webview_manager").is_frontmost("hotstring_editor") end,
		is_open = function() return require("core.ui.ui.webview_manager").current_epoch("hotstring_editor") ~= nil end,
		capture = require("hotstrings.adapters.editor_selection").capture,
		typed_word = function() return _engine:typed_word() end,
		open = M.open_with_intent,
		toggle = toggle,
	})
end

return M
