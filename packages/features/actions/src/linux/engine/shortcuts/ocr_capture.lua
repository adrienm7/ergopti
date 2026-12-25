--- shortcuts/engine/actions/ocr_capture.lua

--- ==============================================================================
--- MODULE: OCR Capture to Clipboard (Linux)
--- DESCRIPTION:
--- The « Capture → texte » action (sg_actions.ocr_screenshot, Ctrl+O): the
--- region the user draws, captured by the region cascade into a private
--- temporary folder, read by tesseract, and the text left on the clipboard
--- with a notification. The steps and outcomes are the shared flow's
--- (_shared/shortcuts/engine/ocr_capture.lua). The anti-sleep library's
--- « Ajouter un bouton… » draws its region through select_region too.
---
--- FEATURES & RATIONALE:
--- 1. The region cascade is platform/system/region_capture.lua: the desktop's
---    screenshot portal first under Wayland, then grim and slurp, GNOME and
---    KDE; maim under X11. It runs without blocking the keyboard loop.
--- 2. The private folder is removed when no region was captured; once a
---    caller has the file, it removes the file and the folder (remove_capture).
--- 3. Escape is a quiet cancel; no tool, every tool failing or a selection
---    that never ends is a reason the caller shows.
--- 4. One run at a time: two selectors would fight for the pointer.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")
local Flow = require("shortcuts.engine.ocr_capture")

local LOG = "shortcuts.engine.actions.ocr_capture"

--- The native ports of the region cascade into one private folder.
--- @param destination string The PNG to write.
--- @return table ports For platform/system/region_capture.lua's select.
function M.region_ports(destination)
	local ShellRunner = require("core.process.adapters.shell_runner")
	return {
		wayland = require("platform.system.region_capture").is_wayland(),
		destination = destination,
		run = function(script, file, callback)
			local handle, reason = ShellRunner.run_async("/bin/sh", { "-c", script, "ergopti-region", file },
				{ timeout_ms = Timings.ms("screen_vision", "region_select_timeout_ms") }, callback)
			if not handle then callback({ ok = false, error = tostring(reason) }) end
		end,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
	}
end

--- Lets the user draw a region and captures it into a private PNG.
--- @param callback function (path|nil, reason): reason "cancelled" on Escape,
---   capture_unavailable, capture_tool_missing, capture_failed or capture_timed_out otherwise.
--- @param make_ports function|nil (destination) -> ports, a test seam in place of region_ports.
function M.select_region(callback, make_ports)
	local uv = require("luv")
	local folder = uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-ocr.XXXXXXXX")
	if not folder then
		Logger.error(LOG, "The private capture folder could not be created.")
		return callback(nil, "capture_unavailable")
	end
	local destination = folder .. "/capture.png"
	require("platform.system.region_capture").select((make_ports or M.region_ports)(destination), function(path, reason)
		if path then return callback(path) end
		M.remove_capture(destination)
		callback(nil, reason)
	end)
end

--- Removes a capture file and its private folder.
--- @param path string
function M.remove_capture(path)
	os.remove(path)
	local folder = require("core.fs.engine.native_path").dirname(path)
	if folder and folder:match("/ergopti%-ocr%.[^/]+$") then os.remove(folder) end
end

--- The native ports of one run.
local function default_ports()
	local i18n = require("core.i18n.engine.i18n")
	return {
		select = function(callback) M.select_region(callback) end,
		recognize = function(path, callback)
			require("platform.system.vision.tesseract_ocr").recognize_file(path, { layout = "block",
				locale = require("core.i18n.engine.locale").current_locale() }, function(words, reason)
					-- A missing engine is a red tray row too, not only this run's notice.
					if reason == "ocr_engine_missing" then require("shortcuts.engine.actions.auto_click").vision().report_problem("ocr") end
					callback(words, reason)
				end)
		end,
		set_clipboard = function(text) return require("clipboard.adapters.clipboard").write(text) == true end,
		notify = function(key, level, lines)
			local body = i18n.get(key)
			-- A '%' in a gsub replacement is a capture reference, so the count is escaped.
			local text_utils = require("core.text.engine.utils_core")
			if lines then body = body:gsub("{1}", text_utils.escape_gsub_replacement(tostring(lines))) end
			require("platform.focus.application_notifier").send(body, { level = level })
		end,
		remove = M.remove_capture,
		log = function(level, message, ...) Logger[level](LOG, message, ...) end,
	}
end

local _owner = Flow.owner(function() return default_ports() end,
	function(level, message, ...) Logger[level](LOG, message, ...) end)

--- Binds test ports in place of the native ones.
M._set_ports = _owner.set_ports

--- Runs one capture (Ctrl+O).
--- @return boolean accepted
M.run = _owner.run

return M
