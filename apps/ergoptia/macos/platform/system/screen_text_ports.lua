--- platform/system/screen_text_ports.lua

--- ==============================================================================
--- MODULE: Screen Text Ports (macOS)
--- DESCRIPTION:
--- The pure side of the « Capture → texte » action
--- (shortcuts/engine/actions/ocr_capture.lua): the region selection and the
--- plain-text clipboard write. Every native call goes through
--- shortcuts/adapters/screen_text_native.lua, so this file holds no OS API.
---
--- FEATURES & RATIONALE:
--- 1. The clipboard write is read back: success is never claimed for a text
---    the pasteboard does not hold.
--- 2. A native that raises counts as a refusal, never as a success.
--- 3. The native is injectable, so the logic is proved without a pasteboard.
--- ==============================================================================

local M = {}

--- @return table native The Hammerspoon adapter.
local function default_native()
	return require("shortcuts.adapters.screen_text_native")
end

--- Lets the user select a region and writes it to a PNG file.
--- @param path string The file to write.
--- @param on_done function (exit_code, stderr)
--- @param native table|nil Injected native, the Hammerspoon adapter by default.
--- @return boolean started
function M.select_region(path, on_done, native)
	native = native or default_native()
	local ok, started = pcall(native.select_region, path, on_done)
	return ok and started == true
end

--- The display scale of the screen a region was just drawn on, recorded with a
--- library image of the anti-sleep auto-clicker (apps/ergoptia/docs/design/screen-vision.md).
--- Unknown is an answer: nil when the native cannot say.
--- @param native table|nil Injected native, the Hammerspoon adapter by default.
--- @return number|nil scale A positive scale factor, 2 on Retina.
function M.pointer_screen_scale(native)
	native = native or default_native()
	local ok, scale = pcall(native.pointer_screen_scale)
	if ok and type(scale) == "number" and scale > 0 then return scale end
	return nil
end

--- Puts plain text on the clipboard and reads it back.
--- @param text string
--- @param native table|nil Injected native, the Hammerspoon adapter by default.
--- @return boolean written
function M.set_clipboard(text, native)
	native = native or default_native()
	local ok, accepted = pcall(native.pasteboard_write, text)
	if not ok or accepted ~= true then return false end
	local read_ok, current = pcall(native.pasteboard_read)
	return read_ok and current == text
end

return M
