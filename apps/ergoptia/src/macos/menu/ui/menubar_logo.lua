--- menu/ui/menubar_logo.lua

--- ==============================================================================
--- MODULE: Menu-bar Logo Choice
--- DESCRIPTION:
--- Chooses the logo file the menu-bar item draws for a variant and a pause
--- state, and the tooltip that names the item.
---
--- FEATURES & RATIONALE:
--- 1. One file per state. A missing disabled logo used to be drawn as the
---    running logo, so a paused driver looked running, and a missing logo was
---    drawn as the title « 🔧 », with nothing in the log (TRAY-05). A missing
---    file is now reported to the caller, which logs it once, draws the warning
---    sign and says in the tooltip that the file is missing.
--- 2. The choice takes its file probe, and the decode is one function here, so
---    both are tested, and replaced in the menu boot fixtures, without a disk.
--- ==============================================================================

local M = {}

--- The title drawn in place of a missing logo, a sign rather than words: the
--- tooltip carries the translated explanation.
M.MISSING_TITLE = "⚠︎"

-- The logo of each [ui] menubar_icon variant, by pause state, under the shared
-- tray folder: v1 running is a byte copy of the site's logo_simple, v2
-- running the only copy of the white logo, the paused ones the site's
-- logo_simple_disabled and logo_black with a pause badge ({tools}/codegen/menu/codegen-tray-paused-icons.cjs), so the paused
-- item differs by its outline, not only by its colours.
local FILES = {
	v1 = { active = "data/ergopti_tray.png",       paused = "_generated/ergopti_tray_paused.png" },
	v2 = { active = "data/ergopti_tray_white.png", paused = "_generated/ergopti_tray_black.png" },
}




-- ==================================
-- ==================================
-- ======= 1/ Choice ================
-- ==================================
-- ==================================

--- The logo file of a variant and a pause state.
--- @param logo_dir string The shared tree's tray folder, ending with a slash.
--- @param variant string A [ui] menubar_icon variant ("v1" or "v2").
--- @param paused boolean Whether the driver is paused.
--- @param exists function Returns true when a path names a readable file.
--- @return string|nil path The logo to draw, nil when its file is missing.
--- @return string|nil missing The missing file, nil when the logo is drawn.
function M.choose(logo_dir, variant, paused, exists)
	local files = FILES[variant]
	if files == nil then error("unknown menu-bar icon variant '" .. tostring(variant) .. "'", 2) end
	local path = logo_dir .. (paused and files.paused or files.active)
	if exists(path) then return path, nil end
	return nil, path
end

--- The locale key of the tooltip naming the item.
--- @param paused boolean Whether the driver is paused.
--- @param missing boolean Whether the state's logo file is missing.
--- @return string
function M.tooltip_key(paused, missing)
	if missing then
		return paused and "accessibility.tray_tip_paused_icon_missing" or "accessibility.tray_tip_icon_missing"
	end
	return paused and "accessibility.tray_tip_paused" or "accessibility.tray_tip"
end

--- Whether a path names a file that can be opened for reading.
--- @param path string
--- @return boolean
function M.file_exists(path)
	local handle = io.open(path, "r")
	if handle == nil then return false end
	handle:close()
	return true
end

--- Decodes a logo file through hs.image.
--- @param path string An existing logo file.
--- @return userdata|nil image The decoded image, nil when it cannot be decoded.
--- @return string|nil reason Why it could not be decoded.
function M.load_image(path)
	local ok, image = pcall(hs.image.imageFromPath, path)
	if not ok then return nil, tostring(image) end
	if image == nil then return nil, "hs.image returned nothing" end
	return image, nil
end

return M
