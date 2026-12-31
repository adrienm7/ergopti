--- hotstrings/engine/preview_settings.lua

--- ==============================================================================
--- MODULE: Preview Bubble Settings
--- DESCRIPTION:
--- Owns the four toggles that decide which hotstring previews are shown and
--- whether they are tinted with their category's colour.
---
--- WHY THIS EXISTS:
--- `core/ui/ui/tooltip/preview.lua` has had the four switches since it was written —
--- `M.set_enabled("star"|"autocorrect"|"ai"|"colored", …)`, read by `M.show` and
--- by `accent_for` — and nothing ever called it. The table was initialised to
--- four `true`s at load and stayed that way for the life of the process, so the
--- manifest declared the features for this driver, the renderer honoured them,
--- and the user had no way to reach them. A switch nobody can flip is the same
--- as no switch, except that it reads as one in the manifest.
---
--- That includes `colored`, which is the setting that decides whether previews
--- carry their category's colour at all — the single most visible thing in the
--- whole preview surface.
---
--- FEATURES & RATIONALE:
--- 1. One owner. The four values are read here and written here; the tooltip
---    module is told about changes rather than consulted for them, so there is
---    no second copy to drift.
--- 2. Defaults from the manifest, never re-typed. `hotstrings.preview_*` already
---    declares each default for this driver; repeating `true` here would be a
---    second source that silently wins the day a default changes.
--- 3. Persisted as canonical config.toml leaves, sparse against the manifest.
---    A preference that resets at every restart teaches the user the setting
---    does not work.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Preferences = require("hotstrings.engine.matcher.preferences")
local ManifestReader = require("menu.engine.manifest_reader")
local ConfigKeys = require("settings._generated.keys")

local LOG = "hotstrings.preview_settings"

-- The four toggles, in the order the menu shows them, each mapped to the
-- manifest path its default comes from and the i18n key that labels it.
--
-- An array rather than a map because the menu needs a stable order and a map
-- has none; the lookups below index it once into `_by_name`.
local TOGGLES = {
	{ name = "star",        manifest = ConfigKeys.KEY.HOTSTRINGS_PREVIEW_STAR_ENABLED,        label = "menu.hotstrings.tooltip_magic" },
	{ name = "autocorrect", manifest = ConfigKeys.KEY.HOTSTRINGS_PREVIEW_AUTOCORRECT_ENABLED, label = "menu.hotstrings.tooltip_autocorrect" },
	{ name = "ai",          manifest = ConfigKeys.KEY.HOTSTRINGS_PREVIEW_AI_ENABLED,          label = "menu.hotstrings.tooltip_ai" },
	{ name = "colored",     manifest = ConfigKeys.KEY.HOTSTRINGS_PREVIEW_COLORED_TOOLTIPS,    label = "menu.hotstrings.tooltip_colored" },
	-- The category symbol beside each row's trigger label (2026-11-19), for a
	-- reader who cannot tell the tints apart.
	{ name = "glyphs",      manifest = ConfigKeys.KEY.HOTSTRINGS_PREVIEW_CATEGORY_GLYPHS,     label = "menu.hotstrings.tooltip_glyphs" },
	-- Whether Orca is told the previews and the finished predictions
	-- (2026-11-21); nothing is said without a screen reader either way.
	{ name = "announce",    manifest = ConfigKeys.KEY.HOTSTRINGS_PREVIEW_ANNOUNCEMENTS,       label = "menu.hotstrings.tooltip_announcements" },
}

-- The manifest path is the canonical config.toml leaf: the two name the same
-- setting, so no mapping between them has to be kept right by hand.
local _by_name = nil
local _on_change = nil




-- =========================================
-- =========================================
-- ======= 1/ Reading ======================
-- =========================================
-- =========================================

--- Indexes TOGGLES by name, once.
--- @return table
local function by_name()
	if _by_name then return _by_name end
	_by_name = {}
	for _, toggle in ipairs(TOGGLES) do _by_name[toggle.name] = toggle end
	return _by_name
end

--- The toggles in menu order.
--- @return table Array of { name, manifest, label }.
function M.toggles()
	return TOGGLES
end

--- The default the manifest declares for one toggle.
---
--- No literal fallback: a missing key is a build problem, and answering `true`
--- here would hide it behind a setting that looks deliberate.
--- @param name string
--- @return boolean
function M.default(name)
	local toggle = by_name()[name]
	if not toggle then
		Logger.error(LOG, "default(): '%s' is not a preview toggle.", tostring(name))
		return false
	end
	local value = ManifestReader.default_for(toggle.manifest)
	if type(value) == "boolean" then return value end
	Logger.error(LOG, "The manifest declares no boolean default for '%s'.", toggle.manifest)
	return false
end

--- The value in effect: the user's choice, or the manifest default.
--- @param name string
--- @return boolean
function M.get(name)
	local toggle = by_name()[name]
	if not toggle then
		Logger.error(LOG, "get(): '%s' is not a preview toggle.", tostring(name))
		return false
	end
	return Preferences.get(toggle.manifest)
end

--- Whether the user has chosen something other than the shipped value.
--- @param name string
--- @return boolean
function M.is_customised(name)
	local toggle = by_name()[name]
	if not toggle then return false end
	return Preferences.is_explicit(toggle.manifest) and Preferences.get(toggle.manifest) ~= M.default(name)
end




-- =========================================
-- =========================================
-- ======= 2/ Writing ======================
-- =========================================
-- =========================================

--- Stores one toggle and announces the change.
--- @param name string
--- @param value boolean
--- @return boolean
local function set(name, value, on_notice)
	local toggle = by_name()[name]
	if not toggle then
		Logger.error(LOG, "set(): '%s' is not a preview toggle.", tostring(name))
		return false
	end

	if type(value) ~= "boolean" then
		Logger.error(LOG, "set(): '%s' requires a boolean.", name)
		return false
	end
	local wanted = value
	local saved
	if on_notice then saved = Preferences.set_with_notice(toggle.manifest, wanted, on_notice)
	else saved = Preferences.set(toggle.manifest, wanted) end
	if not saved then
		Logger.error(LOG, "Could not persist '%s' — the change would be lost at restart.", toggle.manifest)
		return false
	end

	Logger.debug(LOG, "Preview toggle %s: %s.", name, tostring(wanted))
	if type(_on_change) == "function" then _on_change(name, wanted) end
	return true
end

function M.set(name, value) return set(name, value) end

--- Flips one toggle.
--- @param name string
--- @return boolean
function M.toggle(name)
	return M.set(name, not M.get(name))
end

--- Flips one value and returns its own case-twin notice acknowledgement.
--- @return boolean committed
--- @return boolean noticed
function M.toggle_with_notice(name)
	local noticed = false
	local committed = set(name, not M.get(name), function() noticed = true end)
	return committed, noticed
end




-- =========================================
-- =========================================
-- ======= 3/ Lifecycle ====================
-- =========================================
-- =========================================

--- Pushes every current value into the preview module.
---
--- Called at boot and after each change, because `core/ui/ui/tooltip/preview.lua` keeps
--- its own copy for the hot path — `M.show` runs on the keystroke that could
--- fire a hotstring, and reading storage there would put a file read in it.
--- @param preview table The ui.tooltip.preview module.
--- @return integer Number of toggles applied.
function M.apply(preview)
	if type(preview) ~= "table" or type(preview.set_enabled) ~= "function" then
		Logger.error(LOG, "apply(): the preview module has no set_enabled — toggles not applied.")
		return 0
	end
	local applied = 0
	for _, toggle in ipairs(TOGGLES) do
		preview.set_enabled(toggle.name, M.get(toggle.name))
		applied = applied + 1
	end
	Logger.debug(LOG, "Applied %d preview toggle(s).", applied)
	return applied
end

--- Registers the callback fired when a toggle changes.
--- @param on_change function|nil Called with (name, value).
function M.init(on_change)
	Logger.start(LOG, "Initializing…")
	if on_change ~= nil and type(on_change) ~= "function" then
		Logger.error(LOG, "M.init(): on_change must be a function — change notifications disabled.")
		on_change = nil
	end
	_on_change = on_change

	local customised = 0
	for _, toggle in ipairs(TOGGLES) do
		if M.is_customised(toggle.name) then customised = customised + 1 end
	end
	Logger.success(LOG, "Initialized (%d toggle(s), %d user-chosen).", #TOGGLES, customised)
end

return M
