--- shortcuts/adapters/screen_text_native.lua

--- ==============================================================================
--- MODULE: Screen Text Native Adapter (macOS)
--- DESCRIPTION:
--- The only native calls of the « Capture → texte » action
--- (platform/system/screen_text_ports.lua owns their logic): screencapture's
--- interactive region selection, the scale of the screen it was drawn on, and
--- the pasteboard's plain-text read and write.
---
--- FEATURES & RATIONALE:
--- 1. The selection is screencapture's own (-i), so Escape and the Space bar
---    window mode work as in every macOS capture; -x keeps it silent.
--- 2. Raw answers, no policy: the pure port reads the pasteboard back.
--- ==============================================================================

local M = {}

local ShellRunner = require("core.process.adapters.shell_runner")

local SCREENCAPTURE_BIN = "/usr/sbin/screencapture"

--- Runs screencapture interactively on a region and writes a PNG file.
--- @param path string The file to write.
--- @param on_done function (exit_code, stderr)
--- @return boolean started
function M.select_region(path, on_done)
	local task = ShellRunner.spawn(SCREENCAPTURE_BIN, { "-i", "-x", "-t", "png", path }, function(exit_code, _, stderr)
		on_done(exit_code, stderr)
	end, nil, nil, true)
	return type(task) == "table" and task.start() == true
end

--- The backing scale factor of the screen the pointer is on (1 on an external
--- display, 2 on Retina): the number of pixels per point of a region drawn there.
--- @return number|nil scale The scale; nil when no screen or mode answers.
function M.pointer_screen_scale()
	local screen = hs.mouse.getCurrentScreen()
	local mode = screen and screen:currentMode()
	return mode and mode.scale or nil
end

--- Writes plain text to the pasteboard.
--- @param text string
--- @return boolean accepted
function M.pasteboard_write(text)
	return hs.pasteboard.setContents(text) == true
end

--- Reads the pasteboard's plain text.
--- @return string|nil text
function M.pasteboard_read()
	return hs.pasteboard.getContents()
end

return M
