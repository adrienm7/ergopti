--- platform/system/vision/display_scale.lua

--- ==============================================================================
--- MODULE: Display Scale Reader (Linux)
--- DESCRIPTION:
--- Reads the display scale factor of the X11 session (1, 1.25, 1.5, 2...): how
--- many pixels a toolkit draws per logical unit. A library image of the
--- anti-sleep auto-clicker records it when a button is captured, and the
--- matcher resizes the image by the ratio of the scale it is matched at to it
--- (apps/ergoptia/docs/design/screen-vision.md).
---
--- FEATURES & RATIONALE:
--- 1. Four explicit sources, in this order, the first that answers wins:
---    GDK_SCALE (the integer GTK scale of the environment), QT_SCALE_FACTOR
---    (Qt's factor), `gsettings get org.gnome.desktop.interface scaling-factor`
---    (GNOME's integer scale, 0 meaning automatic, 1 meaning none), then the
---    Xft.dpi X resource read by `xrdb -query` divided by 96 (XFCE, KDE and
---    the fractional scales of X11 desktops). A session where xrdb answers
---    without Xft.dpi runs at the X default of 96 dpi: the scale 1.
--- 2. Unknown stays unknown: when no source answers (no variable, no tool),
---    the scale is nil and the library keeps the image without a capture
---    scale, matched at the fixed fallback factors. Nothing is guessed.
--- 3. Read when the service starts and at each drawn button, not at every
---    tick: it costs two child processes, and a scale change takes effect at
---    the next capture or restart of the driver.
--- ==============================================================================

local M = {}
local SystemCommands = require("core.process.engine.system_commands")

-- The pixels per inch X toolkits take as a scale of 1.
local X_DEFAULT_DPI = 96

--- Reads the scale from ports.
--- @param ports table {
---   getenv(name) -> string|nil,
---   exec(command) -> boolean ok, string output  (ok is false when the tool is missing or fails) }
--- @return number|nil scale A positive number, or nil when no source answers.
--- @return string source The source that answered, "unknown" when none did.
function M.read(ports)
	assert(type(ports) == "table" and type(ports.getenv) == "function" and type(ports.exec) == "function",
		"the display scale reader needs getenv and exec")
	for _, name in ipairs({ "GDK_SCALE", "QT_SCALE_FACTOR" }) do
		local value = tonumber(ports.getenv(name) or "")
		if value and value > 0 then return value, name end
	end
	local gnome = nil
	local ok, output = ports.exec(SystemCommands.path("gsettings") .. " get org.gnome.desktop.interface scaling-factor 2>/dev/null")
	if ok then
		local value = tonumber(tostring(output):match("(%d+)%s*$") or "")
		if value and value >= 2 then return value, "gsettings" end
		gnome = value
	end
	ok, output = ports.exec(SystemCommands.path("xrdb") .. " -query 2>/dev/null")
	if ok then
		local dpi = tonumber(tostring(output):match("Xft%.dpi:%s*([%d%.]+)") or "")
		if dpi and dpi > 0 then return dpi / X_DEFAULT_DPI, "Xft.dpi" end
		return 1, "xrdb"
	end
	if gnome == 1 then return 1, "gsettings" end
	return nil, "unknown"
end

--- The native ports: the environment and a checked shell command.
--- @return table ports
function M.native_ports()
	local ShellRunner = require("core.process.adapters.shell_runner")
	return {
		getenv = os.getenv,
		exec = function(command)
			local ok, output = ShellRunner.exec_checked(command)
			return ok == true, output or ""
		end,
	}
end

return M
