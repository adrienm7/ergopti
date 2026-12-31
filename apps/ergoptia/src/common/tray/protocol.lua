--- common/tray/protocol.lua

--- ==============================================================================
--- MODULE: Tray Asset Resolution
--- DESCRIPTION:
--- Finds the icon file a tray backend should display.
---
--- WHAT THIS MODULE USED TO BE:
--- A serialiser for com.canonical.dbusmenu XML plus a set of `gdbus` command
--- builders. All of it was deleted with the tray that used it, and the deletion
--- is worth recording rather than hiding: the XML was correct, well tested, and
--- written to a temp file that nothing read — a panel calls GetLayout over
--- D-Bus, it does not open a file. The `gdbus call … RequestName` builder
--- acquired a bus name in a process that then exited, releasing it. SNI is an
--- object a process HOSTS, not a call it makes, so none of it could ever have
--- produced a tray icon. The hosting now happens through
--- linux/tray/adapters/appindicator.lua, and nothing needs a serialiser.
---
--- What remains is the one question that outlived the transport: which file is
--- the icon.
--- ==============================================================================

local M = {}

local WholeFile = require("core.fs.engine.whole_file")




-- =======================================
-- =======================================
-- ======= 1/ Icon resolution ============
-- =======================================
-- =======================================

--- The bundled icons, relative to the shared tree. Byte copies of the site's
--- logo_simple{,_disabled}.png (the manifest's site_img folder) — the logo
--- macOS draws in its menu bar and Windows in its tray — held in common because
--- every Linux package format and the macOS app ship that tree and none ships
--- the site's images. The copies are pinned to their originals by
--- {tools.test}/test-linux-tray-icon-assets.cjs.
local ICONS = {
	active = "/tray/data/ergopti_tray.png",
	paused = "/tray/_generated/ergopti_tray_paused.png",
}

--- Finds the bundled tray icon of a pause state.
---
--- Returns "" when the state's file is missing, and the CALLER must say so
--- (log it, draw a warning sign) rather than use "" as an icon: an empty icon
--- name produces a blank, unclickable space in the panel. A missing paused logo
--- used to resolve to the running one, so a damaged install showed a paused
--- daemon as running without a word (TRAY-05); each state now has only its own.
---
--- Resolved from the SHARED root, not from the driver root. The candidates used
--- to be "<driver root>/../common/tray/data/…", which is wrong on the system
--- packages (the shared tree is a CHILD of /usr/lib/ergopti there), and the
--- assets directory did not exist anyway: every Linux user saw a generic
--- keyboard glyph instead of the logo the other two drivers show.
---
--- The path keeps the shared root's own spelling. It used to be rewritten to
--- backslashes whenever package.config named "\" as the separator, so the same
--- root produced a path that differed from infra.paths' spelling of it; every
--- host opens forward slashes, and the panel receiving the path is on Linux.
--- @param shared_root string|nil Absolute path to the shared tree.
--- @param paused boolean|nil True for the greyed logo shown while paused.
--- @return string path Absolute path to the state's existing icon file, or "".
--- @return string|nil missing The state's absent file, nil when it exists or
---   when there is no shared tree to look in.
function M.resolve_tray_icon(shared_root, paused)
	if type(shared_root) ~= "string" or shared_root == "" then return "", nil end
	local path = shared_root .. (paused and ICONS.paused or ICONS.active)
	local fh = WholeFile.open(path)
	if fh == nil then return "", path end
	fh:close()
	return path, nil
end

return M
