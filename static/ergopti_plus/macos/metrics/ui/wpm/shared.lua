--- metrics/ui/wpm/shared.lua

--- ==============================================================================
--- MODULE: WPM Shared UI Helpers
--- DESCRIPTION:
--- Centralizes reusable logic for WPM-related user interfaces.
---
--- FEATURES & RATIONALE:
--- 1. Source Resolution: Keeps menubar and floating widget synchronized.
--- 2. Live Color Pipeline: The source_variant (= TOML group name) is passed
---    directly to hotstrings_config.resolve() so the widget color always matches
---    the group's _meta.color + any user override. "llm" and the canon's
---    [neutral_sources] take the canon's own colours.
--- 3. Nothing restated: every colour, the neutral sources and the label come
---    from _shared/metrics/data/wpm_widget/constants.toml through the shared model
---    (_shared/metrics/engine/wpm_widget_model.lua), which the Linux driver runs too.
--- ==============================================================================

local M = {}
local hs = hs




-- =================================
-- =================================
-- ======= 1/ Color Mapping ========
-- =================================
-- =================================

local Logger = require("core.logger.engine.logger")
local Paths = require("core.fs.engine.paths")
local TomlCodec = require("core.text.engine.toml_codec")
local WPMModel = require("metrics.engine.wpm_widget_model")

local LOG = "wpm_shared"

-- The shared canon, read once. Its colours, its neutral sources and its
-- fallback accent used to be restated here as literals that had to be kept
-- "byte-identical" with the TOML by hand.
local _canon = nil

--- The shared canon, or nil (logged) when it cannot be read.
--- @return table|nil
function M.canon()
	if _canon then return _canon end
	local canon, err = WPMModel.load(Paths.shared("metrics/data/wpm_widget/constants.toml"), TomlCodec.decode,
		require("core.fs.adapters.file_system").read)
	if not canon then
		Logger.error(LOG, "The WPM canon is unusable (%s).", tostring(err))
		return nil
	end
	_canon = canon
	return _canon
end

-- The dictionary's [ledger], read once (WPMModel.colour_group).
local _ledger = nil

--- The dictionary's [ledger], or nil (logged) when it cannot be read.
--- @return table|nil
local function ledger()
	if _ledger then return _ledger end
	local read, err = WPMModel.load_ledger(Paths.shared("dictionary/data/constants.toml"), TomlCodec.decode,
		require("core.fs.adapters.file_system").read)
	if not read then
		Logger.error(LOG, "The dictionary ledger is unusable (%s).", tostring(err))
		return nil
	end
	_ledger = read
	return _ledger
end

--- A hotstring group's colour: its TOML _meta.color plus any user override.
--- A dictionary source takes its category's colour (WPMModel.colour_group).
--- @param group string
--- @return string|nil
function M.resolve_group_hex(group)
	local ok, hs_cfg = pcall(require, "hotstrings.engine.catalogue.config")
	if not ok or not hs_cfg or type(hs_cfg.resolve) ~= "function" then return nil end
	local owners = ledger()
	if not owners then return nil end
	local resolved = hs_cfg.resolve(WPMModel.colour_group(group, owners), nil)
	return resolved and resolved.color or nil
end

--- The unit under the number, in the user's language.
--- @return string
function M.unit_label()
	return require("core.i18n.engine.i18n").get("menu.metrics.wpm_unit")
end

--- The done button's label on the widget while it is being placed.
--- @return string
function M.edit_done_label()
	return require("core.i18n.engine.i18n").get("menu.metrics.wpm_widget_edit_done")
end





--- =======================================
--- =======================================
--- ======= 2/ Source Normalization =======
--- =======================================
--- =======================================

--- Resolves the active source in a rolling time window.
--- @param stats table Live stats payload from keystats.
--- @param source_color_duration number Active source duration in seconds.
--- @param now_sec number|nil Current timestamp in seconds.
--- @return string Active source name or "none".
function M.get_active_source(stats, source_color_duration, now_sec)
	local now = now_sec or (hs.timer.absoluteTime() / 1000000000)
	return WPMModel.active_source(stats, source_color_duration, now, M.canon())
end

-- =====================================
-- =====================================
-- ======= 3/ Shared UI Helpers ========
-- =====================================
-- =====================================

--- Returns the canonical UI color for a typing source.
--- Color for "hotstring" and "autocorrection" is resolved live from the TOML
--- pipeline so user customizations are reflected without a restart.
--- @param source string Active source name.
--- @param alpha number|nil Opacity to apply.
--- @return table hs.color-compatible table.
function M.get_source_color(source, alpha)
	local canon = M.canon()
	if not canon then return nil end
	return {
		hex   = WPMModel.source_hex(canon, source or "manual", M.resolve_group_hex),
		alpha = type(alpha) == "number" and alpha or 0.8,
	}
end

--- Formats the menubar label with optional non-breaking side spaces.
--- @param display_wpm number Integer MPM value.
--- @param with_nbsp_padding boolean Whether to add side padding.
--- @return string Formatted label.
function M.format_mpm_label(display_wpm, with_nbsp_padding)
	local label = WPMModel.readout_label(display_wpm, M.unit_label())
	if with_nbsp_padding then return "\u{00A0}" .. label .. "\u{00A0}" end
	return label
end

return M
