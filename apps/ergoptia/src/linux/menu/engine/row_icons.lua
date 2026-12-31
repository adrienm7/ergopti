--- menu/engine/row_icons.lua

--- ==============================================================================
--- MODULE: Tray Menu Row Icons (Linux)
--- DESCRIPTION:
--- The image a menu row shows on its left, as the `image` of a provider row:
--- a language's flag and a bundled app's icon, the pictures the Windows and
--- macOS menus show. The files are generated into the shared tree from their
--- one source ({tools.codegen}/menu/codegen-linux-menu-icons.cjs), because every
--- Linux package ships common and none ships the site images.
---
--- Only the path is decided here. The tray adapter reads the file and logs one
--- it cannot show (tray/adapters/appindicator.lua), and the row is still drawn.
--- ==============================================================================

local M = {}

local Paths = require("core.fs.engine.paths")

-- The generated folder below common, the generator's OUTPUT_DIR.
local FOLDER = "menu/_generated/row_icons/"

--- The flag of a locale.
--- @param code string Locale code, e.g. "fr".
--- @return string|nil Absolute PNG path; nil when the shared tree is missing
---   (core/fs/engine/paths.lua has logged it).
function M.flag(code)
	return Paths.shared(FOLDER .. "flags/" .. code .. ".png")
end

--- The icon of a bundled app.
--- @param id string The app's id, its bundle name in kebab case ("app-cloner").
--- @return string|nil Absolute PNG path, nil as for M.flag.
function M.app(id)
	return Paths.shared(FOLDER .. "apps/" .. id .. ".png")
end

return M
