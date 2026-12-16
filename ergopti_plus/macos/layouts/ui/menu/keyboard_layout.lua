--- layouts/ui/menu/keyboard_layout.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Menu
--- DESCRIPTION:
--- Provides the « Dispositions et émulation » submenu in the Hammerspoon menu bar.
--- Lets the user install the bundled Ergopti keyboard layout (user or system),
--- open the macOS input-source preferences, pick the menubar icon variant,
--- and inspect / activate any of the input sources currently enabled in macOS.
---
--- FEATURES & RATIONALE:
--- 1. Single source of truth for bundle discovery: the highest version found
---    in static/ergopti/macos/bundles/ wins, so no hardcoded version string.
--- 2. Idempotent install detection: items become disabled with an
---    "Ergopti (<scope>) installé ✅" label when the bundle already lives at
---    the target path, so the user can tell at a glance where it landed.
--- 3. Resilient input-source listing: parsing macOS preferences plist is fragile,
---    so failure paths fall back to opening the Keyboard preferences panel and
---    are logged explicitly — no silent failures.
--- ==============================================================================

local M = {}

local hs            = hs
local Logger        = require("core.logger.engine.logger")
local NativePath = require("core.fs.engine.native_path")
local Manifest      = require("menu.engine.manifest_reader")
local DeferredWork  = require("core.timing.engine.deferred_work")
local Timings       = require("core.timing.engine.timings")
local PhaseStats    = require("metrics.engine.perf.phase_stats")
local notifications = require("core.ui.engine.notifications")
local i18n          = require("core.i18n.engine.i18n")
local KeymapLifecycle = require("menu.ui.keyboard.keymap_lifecycle")
local LayoutManagerWindow = require("layouts.ui.layout_manager")
local install       = require("layouts.engine.registry.install")
local input_sources = require("layouts.engine.input_sources")
-- The disk half of the « sources » stage, kept between rebuilds while watched.
local LayoutSourcesCache = require("layouts.engine.registry.sources_cache")
local NumberRowPolicy = require("layouts.engine.layout.number_row_policy")
local PauseSwitchPolicy = require("layouts.engine.layout.pause_switch_policy")
local LOG           = "menu.keyboard_layout"

M.DEFAULT_STATE = {
	layout_number_row_mode       = Manifest.default_for(require("settings.engine.keys").KEY.LAYOUT_DIRECT_ACCESS_DIGITS),
	layout_pause_switch_enabled = Manifest.default_for(require("settings.engine.keys").KEY.LAYOUT_PAUSE_SWITCH_ENABLED),
	layout_on_pause             = Manifest.default_for(require("settings.engine.keys").KEY.LAYOUT_ON_PAUSE),
	layout_on_resume            = Manifest.default_for(require("settings.engine.keys").KEY.LAYOUT_ON_RESUME),
	-- config.toml [ui] menubar_icon; its values and default are the manifest's.
	menubar_icon                = Manifest.default_for(require("settings.engine.keys").KEY.UI_MENUBAR_ICON),
	-- config.toml [layout] virtual_keyboard: the Karabiner virtual keyboard type.
	layout_virtual_keyboard     = Manifest.default_for(require("settings.engine.keys").KEY.LAYOUT_VIRTUAL_KEYBOARD),
}

-- The phases one build records, so the field run's menu step names the one
-- that costs (number_row runs inside rows).
M.PHASES = {
	"menu_keyboard_layout.sources", "menu_keyboard_layout.bundles", "menu_keyboard_layout.variants",
	"menu_keyboard_layout.rows", "menu_keyboard_layout.number_row",
}





-- ===================================
-- ===================================
-- ======= 1/ Module Constants =======
-- ===================================
-- ===================================

-- Path of the bundles directory relative to the Hammerspoon driver root.
-- Resolved at runtime against base_dir (which already ends with "/")
local BUNDLES_RELDIR = "../../ergopti/macos/bundles/"

-- macOS URL that opens System Settings → Keyboard → Input Sources directly
local KEYBOARD_PREFS_URL = "x-apple.systempreferences:com.apple.preference.keyboard?InputSources"

-- Delay before rebuilding the menu after a bundle install. macOS reloads the
-- input-source list asynchronously; calling hs.keycodes too quickly during
-- that window has been observed to crash Hammerspoon. 1.5 s is a safe margin.
-- Shared cross-driver value ([ui] post_install_refresh_ms).
local POST_INSTALL_REFRESH_DELAY = Timings.sec("ui", "post_install_refresh_ms")

-- Delay before firing a TIS (Text Input Sources) call from a menu-click
-- handler. macOS posts kTISNotifyEnabledKeyboardInputSourcesChanged /
-- kTISNotifySelectedKeyboardInputSourceChanged synchronously when those
-- functions run, and Hammerspoon's hs.keycodes observers can re-enter Lua
-- state mid-handler. Bouncing through hs.timer guarantees the menu click
-- has fully unwound before the TIS call mutates input-source state.
-- Shared cross-driver value ([ui] tis_call_delay_ms).
local TIS_CALL_DELAY = Timings.sec("ui", "tis_call_delay_ms")



-- =================================================
-- =================================================
-- ======= 2/ Extracted-helper aliases =============
-- =================================================
-- =================================================

-- The bundle-install and input-source layers moved to tap_hold/engine/{layout_install,
-- input_sources}.lua (audit F4). Bind their public functions to locals so the
-- submenu builder below reads exactly as it did pre-split, and re-export the
-- unit-test seams the suite pins on M.

local parse_version        = install.parse_version
local version_gt           = install.version_gt
local version_str          = install.version_str
local highest_installed    = install.highest_installed
local install_user         = install.install_user
local install_system       = install.install_system
local pick_latest_bundle   = install.pick_latest_bundle
local USER_LAYOUTS_DIR     = install.USER_LAYOUTS_DIR
local SYSTEM_LAYOUTS_DIR   = install.SYSTEM_LAYOUTS_DIR

local extract_ergopti_version       = input_sources.extract_ergopti_version
local format_ergopti_display        = input_sources.format_ergopti_display
local parse_active_layouts          = input_sources.parse_active_layouts
local compute_active_layouts_fast   = input_sources.compute_active_layouts_fast
local refresh_active_layouts_async  = input_sources.refresh_active_layouts_async
local list_active_keyboard_layouts  = input_sources.list_active_keyboard_layouts
local set_input_source_async        = input_sources.set_input_source_async
local enable_keylayout_source_async = input_sources.enable_keylayout_source_async
local is_legacy_ergopti_id          = input_sources.is_legacy_ergopti_id
local migrate_legacy_id             = input_sources.migrate_legacy_id
local upgrade_active_list_async     = input_sources.upgrade_active_list_async
local clean_layout_name             = input_sources.clean_layout_name
local resolve_installed_ergopti_version = input_sources.resolve_installed_ergopti_version
local ergopti_in_active_layouts     = input_sources.ergopti_in_active_layouts
local build_kl_name_to_tis_id       = input_sources.build_kl_name_to_tis_id

-- Public re-export + section-2 test seams (originally wired just after §2).
M.pick_latest_bundle = pick_latest_bundle
M._parse_version     = parse_version
M._version_gt        = version_gt





--- ==================================
--- ==================================
--- ======= 5/ Submenu Builder =======
--- ==================================
--- ==================================

--- Builds the complete « Dispositions et émulation » submenu item.
--- @param ctx table Global UI context. Must contain ctx.base_dir and ctx.updateMenu.
--- @return table A single hs.menubar item with a populated submenu.
--- Schedules a deferred menu rebuild. macOS reloads its input-source list
--- asynchronously after a bundle is added or removed, and calling hs.keycodes
--- in the middle of that window has been observed to crash Hammerspoon — so
--- we wait POST_INSTALL_REFRESH_DELAY seconds before refreshing.
--- @param update_menu function|nil Callback that rebuilds the menu structure.
local function schedule_menu_refresh(update_menu)
	if type(update_menu) ~= "function" then return false end
	return DeferredWork.after(POST_INSTALL_REFRESH_DELAY,
		update_menu,
		"menu_keyboard_layout.refresh")
end

--- Defers `fn` so it runs AFTER the current menu-click handler has unwound.
--- TIS (Text Input Sources) calls — TISEnableInputSource, TISSelectInputSource,
--- TISDisableInputSource — synchronously trigger macOS input-source change
--- notifications that hs.keycodes observes. Running them inside the menu
--- callback frame has been observed to re-enter Lua state and crash
--- Hammerspoon. A short retained deferral gives the click handler a chance
--- to return before the TIS mutation is dispatched.
--- @param fn function The TIS-touching callback to defer.
local function defer_tis_call(fn)
	if type(fn) ~= "function" then return false end
	return DeferredWork.after(TIS_CALL_DELAY,
		fn,
		"menu_keyboard_layout.tis_call")
end

--- Wraps an install action so that, on success, every legacy Ergopti entry
--- still sitting in the user's enabled-list is replaced by its stable-id
--- counterpart, and the menu is rebuilt after a small delay.
--- @param install_fn function The actual install callback (returns true on success).
--- @param legacy_active table Legacy entries in the active input-source list.
--- @param update_menu function|nil Menu rebuild callback.
local function run_install_and_chain(install_fn, legacy_active, update_menu)
	local called, ok, reason = pcall(install_fn)
	if not called or ok ~= true then
		local key = reason == "launcher_unavailable" and "menu.layout.install_launcher_required"
			or reason == "system_install_unavailable" and "menu.layout.install_system_unavailable"
			or reason == "other_scope_occupied" and "menu.layout.install_other_scope"
			or reason == "other_scope_unverified" and "menu.layout.install_other_scope_unverified" or "menu.layout.install_failed"
		pcall(notifications.notify, i18n.get(key), nil, "error")
	end
	if called and ok == true and type(legacy_active) == "table" and #legacy_active > 0 then
		Logger.info(LOG, "Install succeeded — auto-upgrading %d legacy entry(ies) in the active list.", #legacy_active)
		upgrade_active_list_async(legacy_active, function()
			schedule_menu_refresh(update_menu)
		end)
		return
	end
	schedule_menu_refresh(update_menu)
end

--- Display label of a layout an installed bundle declares: its KeyboardLayout
--- Name without the version its row already shows (Ergopti_v2_2_2_plus is
--- "Ergopti+"), or the name itself for a layout that is not Ergopti.
--- @param name string KeyboardLayout Name from the bundle's Info.plist.
--- @return string
local function variant_label(name)
	local unversioned = (name:gsub("_v%d+[_.]%d+[_.]%d+", ""))
	return format_ergopti_display(unversioned) or name
end

--- Removes the user copy of an Ergopti bundle. Its layouts leave the enabled
--- input sources first, one TIS mutation after the other, so no removed layout
--- stays listed; then the bundle leaves the user folder and the menu is rebuilt.
--- @param bundle_name string Basename of the installed user bundle.
--- @param update_menu function|nil Menu rebuild callback.
local function run_remove_and_refresh(bundle_name, update_menu)
	local bundle_path = NativePath.without_trailing_separators(USER_LAYOUTS_DIR) .. "/" .. bundle_name
	local variants = install.bundle_variants(bundle_path)
	local function finish()
		local removed, reason = install.remove_user(bundle_name)
		if removed then
			pcall(notifications.notify, i18n.get("menu.layout.removed_user"), nil, "success")
		else
			Logger.error(LOG, "The user bundle %s was not removed (%s).", bundle_name, tostring(reason))
			pcall(notifications.notify, i18n.get("menu.layout.remove_failed"), nil, "error")
		end
		schedule_menu_refresh(update_menu)
	end
	local function disable_from(index)
		local variant = variants[index]
		if variant == nil then
			finish()
			return
		end
		input_sources.disable_keylayout_source_async(variant.name, variant_label(variant.name), function(ok, _, reason)
			if not ok then
				-- The bundle leaving the folder still takes the layout away: macOS drops a
				-- stale enabled entry at its next input-source reread.
				Logger.warn(LOG, "Layout '%s' could not leave the input sources: %s.", variant.name, tostring(reason))
			end
			disable_from(index + 1)
		end)
	end
	return defer_tis_call(function() disable_from(1) end)
end

--- Admits one genuine Layout child through its exact shared presentation declaration.
--- @param section string Complete declared frame.
--- @param commands table Native callbacks.
--- @param getters table Captured native data readers.
--- @param children table|nil Genuine provider children.
--- @return table|nil row
local function layout_declared_row(section, commands, getters, children)
	local renderer = require("menu.engine.manifest_menu")
	local rows = type(renderer.template_rows) == "function"
		and renderer.template_rows(section, commands or {}, getters or {}, children or {}) or nil
	if type(rows) ~= "table" or #rows ~= 1 then return nil end
	return rows[1]
end

--- Native record names are literal OS/user data, with declared checked/disabled policy.
local function layout_native_choice(caption, selected, ready, callback)
	return layout_declared_row("layout_native_record_choice", { layout_native_select = callback }, {
		layout_native_caption = function() return caption end,
		layout_native_selected = function() return selected == true end,
		layout_native_ready = function() return ready == true end,
	})
end

--- Builds an install/update menu item for one scope (user or system).
--- The label and click handler are derived from the relationship between the
--- highest installed version and the latest available bundle:
---   - latest already installed → greyed out with a success label
---   - older version installed  → "Mettre à jour (vOLD → vLATEST)"
---   - nothing installed        → "Installer (vLATEST)"
--- @param scope_label string Short scope tag for the menu label ("utilisateur"|"système").
--- @param emoji_install string Emoji prefix shown for the fresh-install label.
--- @param installed table|nil { name, version } from highest_installed(target_dir).
--- @param latest_name string Basename of the latest bundle.
--- @param latest_ver table Numeric components of the latest version.
--- @param do_install function Callback invoked when the user clicks install/update.
--- @return table A single hs.menubar item.
local function build_install_item(scope_label, emoji_install, installed, latest_name, latest_ver, do_install)
	local getters = {
		layout_install_scope = function() return scope_label end,
		layout_install_emoji = function() return emoji_install end,
		layout_install_latest = function() return version_str(latest_ver) end,
		layout_install_old = function() return installed and version_str(installed.version) or "" end,
	}
	if installed and not version_gt(latest_ver, installed.version) then
		return layout_declared_row("layout_bundle_installed", {}, getters)
	end
	if installed then
		return layout_declared_row("layout_bundle_update", { layout_install = do_install }, getters)
	end
	return layout_declared_row("layout_bundle_install", { layout_install = do_install }, getters)
end

--- The number-row rows: the stored choice, applied to the layout typing now by
--- rebuilding it live (layouts/engine/emulation/number_row_live.lua), or greyed with the
--- reason while no layout of ours types. The choice is saved first, then applied.
--- @param state table|nil Live menu state.
--- @param save_prefs function|nil Persists the state.
--- @param update_menu function|nil Redraws the menu.
--- @param render_ctx table The renderer context holding the row commands.
--- @return table rows
local function number_row_rows(state, save_prefs, update_menu, render_ctx)
	local ManifestMenu = require("menu.engine.manifest_menu")
	if type(state) ~= "table" then return NumberRowPolicy.native_rows(ManifestMenu, render_ctx.commands) end
	local Live = require("layouts.engine.emulation.number_row_live")
	-- Timed here rather than around the call: the menu parity proofs read the
	-- provider call shapes of M.build.
	local started = PhaseStats.now()
	local available, reason = Live.available()
	PhaseStats.stop("menu_keyboard_layout.number_row", started)
	-- An emulation typing the number row applies the ordering itself; one with
	-- its base layer or its number row off leaves the row to the system layout.
	local emulating = require("layouts.engine.registry.emulation").status().number_row == true
	available = available or emulating
	local function stored()
		return { order = state.layout_number_row_mode, edges = state.layout_number_row_reorder_edges == true }
	end
	local function store(key, value)
		local previous = state[key]
		state[key] = value
		if type(save_prefs) ~= "function" or save_prefs() ~= true then
			state[key] = previous
			return false
		end
		Logger.info(LOG, "Number-row option %s set to %s.", key, tostring(value))
		if emulating then require("layouts.engine.registry.emulation").reload_if_started() end
		Live.apply(stored(), function(applied, code)
			if not applied and code ~= Live.REASON_NO_SOURCE then
				pcall(notifications.notify, i18n.get("layouts.rows_not_applied"), nil, "error")
			end
			schedule_menu_refresh(update_menu)
		end)
		return true
	end
	if not available then Logger.debug(LOG, "Number-row rows greyed: %s.", tostring(reason)) end
	return NumberRowPolicy.native_rows(ManifestMenu, render_ctx.commands, {
		available = available,
		reason_key = "platform_reason.number_row_live_no_layout",
		get_order = function() return stored().order end,
		get_edges = function() return stored().edges end,
		set_order = function(value) return store("layout_number_row_mode", value) end,
		set_edges = function(value) return store("layout_number_row_reorder_edges", value == true) end,
	})
end

function M.build(ctx)
	local update_menu  = ctx and ctx.updateMenu
	local refresh_icon = ctx and ctx.refresh_icon
	local base_dir     = ctx and ctx.base_dir or ""
	local bundles_dir  = base_dir .. BUNDLES_RELDIR

	-- The block this driver alone has — installing the .bundle layout macOS
	-- needs — is collected for the manifest slot that declares it rather than
	-- appended here. The menubar icon is the manifest's `choice` row: this
	-- driver supplies only its current value and what choosing one does.
	local bundle_rows    = {}
	-- The user bundle removal row, drawn under the user scope install row.
	local user_remove_row = nil
	-- Which layout to switch to when the driver pauses and when it resumes. Three
	-- more rows this driver alone has, for the same reason as the two above: they
	-- name macOS input sources.
	local switching_rows = {}

	-- Pull the live state once so the closures below capture stable values.
	-- list_active_keyboard_layouts() returns rich records {id, name, selected}
	-- filtered to actual keyboard layouts, so the menu never displays
	-- internal services (PressAndHold, CharacterPalette, …).
	-- Each stage is a named phase: the row costs 42 ms on a field Mac but 100 to
	-- 420 ms in some rebuilds (2026-10-30 report), and only the hold report's
	-- phase list can say which stage the slow ones spend it in.
	local stage_started = PhaseStats.now()
	local records    = list_active_keyboard_layouts()
	-- Both Keyboard Layouts scopes, listed once for the whole build: four
	-- readers below each listed both again (eight directory scans and their
	-- plist probes per rebuild), all with the same answer.
	-- Read from the disk only when the scope folders changed since the last
	-- rebuild (layout_sources_cache: FSEvents and the driver's own installs).
	local sources    = LayoutSourcesCache.read(function()
		local scopes = { system = highest_installed(SYSTEM_LAYOUTS_DIR), user = highest_installed(USER_LAYOUTS_DIR) }
		local map, variants = build_kl_name_to_tis_id(scopes)
		return { installed = scopes, kl_name_to_tis = map, variants = variants }
	end)
	local installed  = sources.installed
	-- Build the active-Ergopti set directly from records — the same source used
	-- to display the i18n.get("menu.layout.active_layouts") list below. If an entry appears there
	-- it is truly active; no need to read HIToolbox separately.
	--
	-- records[i].id is the KeyboardLayout Name from HIToolbox (e.g. "Ergopti_v2_2_2_plus"),
	-- NOT a TIS ID. We map it to a stable TIS ID via the installed bundle's keylayout files.
	-- Records whose KeyboardLayout Name doesn't match any installed variant are orphan entries
	-- (old bundle, different version) — we flag them so the menu can offer an upgrade.
	local kl_name_to_tis, installed_variants = sources.kl_name_to_tis or {}, sources.variants
	local active_id_set_pre = {}
	local legacy_active     = {}
	for _, r in ipairs(records) do
		local kl_name = r.id or ""
		local stable_id = kl_name_to_tis[kl_name]
		if stable_id or is_legacy_ergopti_id(kl_name) then
			if stable_id then
				-- Matches an installed variant → genuinely active
				active_id_set_pre[stable_id] = true
			else
				-- No match in the installed bundle → orphan/legacy entry
				legacy_active[#legacy_active + 1] = kl_name
			end
		end
	end
	local list_state = ergopti_in_active_layouts(records, installed)
	PhaseStats.stop("menu_keyboard_layout.sources", stage_started)

	stage_started = PhaseStats.now()
	local latest = M.pick_latest_bundle(bundles_dir)
	-- The list-upgrade only makes sense once the latest bundle is on disk —
	-- TIS can't enable an input source whose .bundle isn't installed.
	-- user_best and system_best are declared here so they remain in scope for the
	-- "Ajouter" submenu closures below (which live outside the `if latest then` block).
	local user_best   = installed.user
	local system_best = installed.system
	local latest_installed_anywhere = false
	if latest then
		local latest_ver  = parse_version(latest)
		latest_installed_anywhere =
			(user_best   and not version_gt(latest_ver, user_best.version))
			or (system_best and not version_gt(latest_ver, system_best.version))
			or false
		Logger.debug(LOG, "Install probe — latest=%s, user_best=%s, system_best=%s, latest_installed=%s.",
			latest, user_best and user_best.name or "none",
			system_best and system_best.name or "none",
			tostring(latest_installed_anywhere))

		-- Keep an existing system copy visible. Installation and updates in that
		-- scope are unavailable until privileged launcher identity can be bound.
		local system_scope_label = i18n.get("menu.layout.scope_system")
		if not system_best or version_gt(latest_ver, system_best.version) then
			system_scope_label = system_scope_label .. " — " .. i18n.get("menu.layout.install_system_reason")
		end
		bundle_rows[#bundle_rows + 1] = build_install_item(
			system_scope_label, "🔐", system_best, latest, latest_ver,
			function()
				run_install_and_chain(
					function() return install_system(bundles_dir, latest) end,
					legacy_active, update_menu
				)
			end
		)
		bundle_rows[#bundle_rows + 1] = build_install_item(
			i18n.get("menu.layout.scope_user"), "📥", user_best, latest, latest_ver,
			function()
				run_install_and_chain(
					function() return install_user(bundles_dir, latest) end,
					legacy_active, update_menu
				)
			end
		)
		-- The user copy can be removed as it was installed; the system copy needs
		-- administrator rights this driver cannot bind yet (install_system_unlocked).
		if user_best then
			local removed_name, removed_version = user_best.name, version_str(user_best.version)
			user_remove_row = layout_declared_row("layout_bundle_remove", {
				layout_remove = function() run_remove_and_refresh(removed_name, update_menu) end,
			}, {
				layout_install_scope = function() return i18n.get("menu.layout.scope_user") end,
				layout_install_old = function() return removed_version end,
			})
		end
	else
		Logger.warn(LOG, "No Ergopti bundle found in %s.", bundles_dir)
	end

	-- Add / upgrade Ergopti in the macOS input-source list.
	--
	-- Five possible states:
	--   1. ALL variants active in list     → greyed-out success label
	--   2. older active, bundle installed  → in-place TIS swap (programmatic)
	--   3. older active, latest NOT installed → greyed: install latest first
	--   4. some/no variants present, latest installed → submenu (added ones greyed)
	--   5. absent, latest NOT installed    → greyed: install latest first
	local latest_ver = latest and parse_version(latest) or nil
	local latest_str = latest_ver and version_str(latest_ver)
	-- The layouts the installed bundle declares in its Info.plist (system scope
	-- first, like the input-source map): the bundle says what it installs.
	local installed_dir, installed_name
	if system_best then
		installed_dir  = SYSTEM_LAYOUTS_DIR
		installed_name = system_best.name
	elseif user_best then
		installed_dir  = USER_LAYOUTS_DIR
		installed_name = user_best.name
	end
	PhaseStats.stop("menu_keyboard_layout.bundles", stage_started)
	stage_started = PhaseStats.now()
	local bundle_full_path = (installed_dir and installed_name) and
		(NativePath.without_trailing_separators(installed_dir) .. "/" .. installed_name) or ""
	-- The same bundle (system scope first) the input-source map read above.
	local variants = installed_variants
		or (bundle_full_path ~= "" and install.bundle_variants(bundle_full_path)) or {}
	local all_variants_active = #variants > 0
	local active_variant_count = 0
	for _, var in ipairs(variants) do
		if active_id_set_pre[var.tis_id] then
			active_variant_count = active_variant_count + 1
		else
			all_variants_active = false
		end
	end
	-- Installed bundle version: system preferred, then user. Used for the label in state 1.
	-- We derive this from the filesystem, not from TIS, which is unreliable on Sequoia.
	local installed_ver = (system_best and system_best.version) or (user_best and user_best.version)
	PhaseStats.stop("menu_keyboard_layout.variants", stage_started)
	stage_started = PhaseStats.now()
	Logger.debug(LOG,
		"Active layout state — stable=%d/%d legacy=%d installed=%s latest_installed=%s.",
		active_variant_count, #variants, #legacy_active,
		installed_ver and version_str(installed_ver) or "none",
		tostring(latest_installed_anywhere))
	if all_variants_active and #legacy_active == 0 and installed_ver then
		-- 1. All variants already in list and up to date
		bundle_rows[#bundle_rows + 1] = layout_declared_row("layout_bundle_in_list", {}, {
			layout_bundle_version = function() return version_str(installed_ver) end,
		})
	elseif #legacy_active > 0 and latest ~= nil and not latest_installed_anywhere then
		-- 3. Legacy entry active but latest bundle missing — block the upgrade
		bundle_rows[#bundle_rows + 1] = layout_declared_row("layout_bundle_update_install_first", {}, {
			layout_bundle_version = function() return latest_str end,
		})
	elseif #legacy_active > 0 and installed_ver then
		-- 2. Legacy entry active and a bundle installed — programmatic swap via TIS
		-- onto the INSTALLED bundle, so its version is the target. The legacy
		-- version comes from its name or, for an unversioned name, from the
		-- Info.plist of the bundle that still ships it; when neither exists the
		-- label drops it instead of printing a placeholder.
		local legacy_ver = install.layout_version(legacy_active[1])
		local target_str = version_str(installed_ver)
		bundle_rows[#bundle_rows + 1] = layout_declared_row(legacy_ver and "layout_bundle_upgrade" or "layout_bundle_upgrade_to", {
			layout_upgrade_list = function()
				defer_tis_call(function()
					upgrade_active_list_async(legacy_active, function(ok)
						if ok then pcall(notifications.notify, i18n.get("menu.layout.update_list_ok"), nil, "success") end
						if not ok then pcall(notifications.notify, i18n.get("menu.layout.update_list_fail"), nil, "error") end
						schedule_menu_refresh(update_menu)
					end)
				end)
			end,
		}, {
			layout_bundle_old_version = function() return legacy_ver and version_str(legacy_ver) or "" end,
			layout_bundle_version = function() return target_str end,
		})
	elseif latest_installed_anywhere then
		-- 4. Some or no variants present, bundle installed — submenu listing each
		-- variant. Already-added variants are greyed individually with ✅.
		local active_id_set = active_id_set_pre

		local add_sub = {}
		for _, var in ipairs(variants) do
			local label         = variant_label(var.name)
			local already_added = active_id_set[var.tis_id] == true
			if already_added then
				add_sub[#add_sub + 1] = layout_declared_row("layout_bundle_variant_added", {}, {
					layout_variant_label = function() return label end,
					layout_bundle_version = function() return latest_str end,
				})
			else
				add_sub[#add_sub + 1] = layout_declared_row("layout_bundle_variant_add", {
					layout_enable_variant = function()
						defer_tis_call(function()
							enable_keylayout_source_async(var.keylayout, label,
								function(ok)
									if not ok then
										pcall(notifications.notify, i18n.get("menu.layout.add_fail"), nil, "error")
										schedule_menu_refresh(update_menu)
										return
									end
									-- The preference turns it on at once, but only a process started
									-- after the write sees it (probe v5): Hammerspoon's list is stale.
									input_sources.confirm_enabled_async(var.tis_id, {}, function(read, state)
										if read and state.enabled == true then
											-- macOS asks the user to allow a keyboard it has not seen before.
											pcall(notifications.notify, string.format(i18n.get("menu.layout.add_consent"), label), nil, "success")
										elseif read then
											Logger.warn(LOG, "Layout '%s' is listed but not turned on (reason=not_enabled:macos_requires_logout).", label)
											pcall(notifications.notify, string.format(i18n.get("menu.layout.add_pending_logout"), label), nil, "info")
										else
											pcall(notifications.notify, i18n.get("menu.layout.add_fail"), nil, "error")
										end
										schedule_menu_refresh(update_menu)
									end)
								end)
						end)
					end,
				}, {
					layout_variant_label = function() return label end,
					layout_bundle_version = function() return latest_str end,
				})
			end
		end
		if #add_sub ~= #variants then return nil end
		local function variant_provider() return add_sub end
		bundle_rows[#bundle_rows + 1] = layout_declared_row("layout_bundle_variant_parent", {}, {
			layout_bundle_version = function() return latest_str end,
		}, { layout_variant_choices = variant_provider })
	else
		-- 5. Absent and bundle missing — greyed
		bundle_rows[#bundle_rows + 1] = layout_declared_row("layout_bundle_install_first", {}, {})
	end

	if #bundle_rows ~= (latest and 3 or 1) then return nil end

	-- The separator that stood here is a `---` row in the manifest now.

	-- Active layouts list — one item per enabled keyboard layout, with a
	-- checkmark on the currently selected one. Clicking a row switches the
	-- active layout via TISSelectInputSource (the TIS bundle id is captured
	-- in each closure so we never have to round-trip through localised
	-- names, which can collide across languages). Ergopti entries get the
	-- bundle's actual installed version appended to their localised name
	-- so a stable-id row no longer shows up as a bare "Ergopti+".
	local resolved_ergopti_v = resolve_installed_ergopti_version(installed)
	local function display_for_record(r)
		local id = r.id or ""
		if id:lower():find("ergopti", 1, true) then
			local pretty = format_ergopti_display(id)
			if pretty and not pretty:find("v%d") and resolved_ergopti_v then
				pretty = pretty .. " v" .. version_str(resolved_ergopti_v)
			end
			if pretty then return pretty end
		end
		-- Non-Ergopti rows: prefer the localised name macOS published; fall
		-- back to a prefix-stripped id when it isn't available.
		if type(r.name) == "string" and r.name ~= "" and r.name ~= id then
			return r.name
		end
		return clean_layout_name(id)
	end

	-- The layouts macOS reports as active. A `list`, because the rows are
	-- whatever the system has installed and no static entry can enumerate
	-- them, and because what this returns is provider DATA — `label`,
	-- `checked`, `action` — which only the `list` branch of the renderer knows
	-- how to materialise. It was declared `dynamic` until 2026-08-07 and passed
	-- here as a list provider, so the renderer looked for a dynamic handler,
	-- found none, and skipped the row: this menu showed no layouts at all, with
	-- one warning in the log to say so.
	local function active_layout_rows()
		local rows = {}
	if #records == 0 then
		local ManifestMenu = require("menu.engine.manifest_menu")
		return ManifestMenu.template_rows("layout_active_source_empty_commands", {
			[require("settings.engine.keys").COMMAND.LAYOUT_OPEN_PREFERENCES] = function()
				local ok, started = pcall(function()
					return require("core.process.adapters.shell_runner").open(KEYBOARD_PREFS_URL)
				end)
				if not ok or started ~= true then
					Logger.error(LOG, "Keyboard settings could not be opened.")
					return false
				end
				return true
			end,
		}, {}, {}) or {}
	else
		for _, r in ipairs(records) do
			local row_label = display_for_record(r)
			-- Capture both the localised name (r.name, used by hs.keycodes.setLayout)
			-- and the raw KeyboardLayout Name (r.id, used to resolve the stable TIS ID
			-- for Ergopti variants). set_input_source_async tries them in order.
			local target_localised = r.name
			local target_kl_name   = r.id
			local row = layout_native_choice(row_label, r.selected, not r.selected, function()
					-- Defer the TIS call out of the menu-click frame so the
					-- input-source change notification doesn't re-enter HS.
					defer_tis_call(function()
						set_input_source_async(target_localised, target_kl_name, function()
							schedule_menu_refresh(update_menu)
						end)
					end)
				end)
			if not row then return nil end
			rows[#rows + 1] = row
		end
	end

		return rows
	end

	-- Pause / resume layout switching — two dropdowns that let the user pick which
	-- keyboard layout to activate automatically when the script is paused or resumed.
	-- Nil / "" means "do nothing" (default). Stored in state.layout_on_pause and
	-- state.layout_on_resume so they survive a reload via preferences.lua.
	local state      = ctx and ctx.state
	local save_prefs = ctx and ctx.save_prefs

	local function build_layout_switching_rows()
		if not state then return {} end
		local ManifestMenu = require("menu.engine.manifest_menu")
		local feature_on = state.layout_pause_switch_enabled and true or false
		local cur_pause, cur_resume = state.layout_on_pause, state.layout_on_resume
		local function target_label(current)
			local id = PauseSwitchPolicy.target_id(current)
			return id
				and display_for_record({ id = id, name = id:gsub("_", " "):gsub("%s+v%d.*$", "") })
				or i18n.get("menu.layout.layout_auto")
		end
		local getters = {
			layout_switch_checked = function() return feature_on end,
			-- A pause does not grey it: a pause stops typing, not configuration (EDD-1).
			layout_switch_ready = function() return feature_on end,
			layout_pause_caption = function() return target_label(cur_pause) end,
			layout_resume_caption = function() return target_label(cur_resume) end,
		}
		local function toggle_switch()
			state.layout_pause_switch_enabled = not feature_on
			if save_prefs and save_prefs() ~= true then return false end
			if update_menu then update_menu() end
		end
		local pause_rows, resume_rows = {}, {}
		local function pause_provider() return pause_rows end
		local function resume_provider() return resume_rows end
		-- Empty child providers admit the complete declared parents before native choices.
		local admission = ManifestMenu.template_rows("layout_switching_frame", {
			layout_switch_toggle = toggle_switch,
		}, getters, { layout_pause_picker = pause_provider, layout_resume_picker = resume_provider })
		if type(admission) ~= "table" or #admission ~= 3 then return nil end

		local function picker(current_id, on_pick)
			local native_rows = {}
			local picker_getters = {
				layout_picker_auto_checked = function()
					return PauseSwitchPolicy.target_id(current_id) == nil
				end,
				layout_picker_has_choices = function() return #records > 0 end,
			}
			local function choose_auto() return on_pick(nil) end
			local function choices_provider() return native_rows end
			local function declared_rows()
				return ManifestMenu.template_rows("layout_switch_picker_frame", {
					layout_picker_auto = choose_auto,
				}, picker_getters, { layout_picker_choices = choices_provider })
			end
			local admitted = declared_rows()
			if type(admitted) ~= "table" or #admitted ~= 1 + (#records > 0 and 1 or 0) then return nil end
			for _, record in ipairs(records) do
				local id = record.id
				local row = layout_native_choice(display_for_record(record), current_id == id, true, function()
						local retained = declared_rows()
						if type(retained) ~= "table" or #retained ~= #native_rows + 2 then return false end
						return on_pick(id)
					end)
				if not row then return nil end
				native_rows[#native_rows + 1] = row
			end
			local rows = declared_rows()
			if type(rows) ~= "table" or #rows ~= 1 + #records + (#records > 0 and 1 or 0) then return nil end
			return rows
		end
		local function parents_present()
			local rows = ManifestMenu.template_rows("layout_switching_frame", {
				layout_switch_toggle = toggle_switch,
			}, getters, { layout_pause_picker = pause_provider, layout_resume_picker = resume_provider })
			return type(rows) == "table" and #rows == 3
		end
		pause_rows = picker(cur_pause, function(id)
			if not parents_present() then return false end
			state.layout_on_pause = id
			if save_prefs and save_prefs() ~= true then return false end
			if update_menu then update_menu() end
		end)
		resume_rows = picker(cur_resume, function(id)
			if not parents_present() then return false end
			state.layout_on_resume = id
			if save_prefs and save_prefs() ~= true then return false end
			if update_menu then update_menu() end
		end)
		if not pause_rows or not resume_rows then return nil end
		local rows = ManifestMenu.template_rows("layout_switching_frame", {
			layout_switch_toggle = toggle_switch,
		}, getters, { layout_pause_picker = pause_provider, layout_resume_picker = resume_provider })
		if type(rows) ~= "table" or #rows ~= 3 then return nil end
		return rows
	end
	switching_rows = build_layout_switching_rows()
	if switching_rows == nil then
		Logger.error(LOG, "Declared layout switching frame refused.")
		return nil
	end

	-- Rendered LAST, once every provider list is filled. The providers are read
	-- when the renderer reaches their row, so a build issued before the
	-- pause/resume pickers were collected drew an empty `layout_switching`.
	local ok_mm, ManifestMenu = pcall(require, "menu.engine.manifest_menu")
	if not ok_mm or type(ManifestMenu.build) ~= "function" then
		-- Loud: the rows would simply be absent, and a layout list that
		-- silently disappears reads as "macOS has no layouts installed".
		Logger.error(LOG, "Manifest renderer unavailable — the layout list is not rendered.")
		return nil
	end
	-- Layout management and the menubar icon remain manifest commands; other
	-- commands of the context stay available to the renderer.
	local render_ctx = {}
	for key, value in pairs(type(ctx) == "table" and ctx or {}) do render_ctx[key] = value end
	render_ctx.commands = {}
	for key, value in pairs(type(ctx) == "table" and type(ctx.commands) == "table" and ctx.commands or {}) do
		render_ctx.commands[key] = value
	end
	render_ctx.state_getters = {}
	for key, value in pairs(type(ctx) == "table" and type(ctx.state_getters) == "table" and ctx.state_getters or {}) do
		render_ctx.state_getters[key] = value
	end
	render_ctx.state_getters[require("settings.engine.keys").KEY.UI_MENUBAR_ICON] = function() return state and state.menubar_icon end
	render_ctx.commands[require("settings.engine.keys").COMMAND.MENUBAR_ICON] = function(variant)
		if not state then return false end
		state.menubar_icon = variant
		if type(save_prefs) ~= "function" or save_prefs() ~= true then return false end
		Logger.info(LOG, "Menubar icon set to %s.", tostring(variant))
		-- refresh_icon comes from ui.menu.init through ctx: a require() round-trip
		-- could re-enter that module while it is still initialising.
		if type(refresh_icon) == "function" then pcall(refresh_icon) end
		if type(update_menu) == "function" then pcall(update_menu) end
		return true
	end
	render_ctx.state_getters[require("settings.engine.keys").KEY.LAYOUT_VIRTUAL_KEYBOARD] = function() return state and state.layout_virtual_keyboard end
	render_ctx.commands[require("settings.engine.keys").COMMAND.VIRTUAL_KEYBOARD] = function(choice)
		if not state then return false end
		local previous = state.layout_virtual_keyboard
		state.layout_virtual_keyboard = choice
		if type(save_prefs) ~= "function" or save_prefs() ~= true then
			state.layout_virtual_keyboard = previous
			return false
		end
		Logger.info(LOG, "Karabiner virtual keyboard set to %s.", tostring(choice))
		-- The deployed karabiner.json names its keys for this product, so it is
		-- regenerated now rather than at the next unrelated change.
		local karabiner = ctx and ctx.karabiner
		if type(karabiner) == "table" and type(karabiner.regenerate) == "function" then
			local called, accepted = pcall(karabiner.regenerate, function(ok, reason)
				if ok ~= true then
					Logger.warn(LOG, "The Karabiner virtual keyboard is not redeployed yet: %s.", tostring(reason))
				end
			end)
			if not called then
				Logger.error(LOG, "The Karabiner virtual keyboard redeploy raised: %s.", tostring(accepted))
			end
		end
		if type(update_menu) == "function" then pcall(update_menu) end
		return true
	end
	render_ctx.commands[require("settings.engine.keys").COMMAND.LAYOUT_MANAGER] = LayoutManagerWindow.menu_command()
	for command, mode in pairs({ scope_restore = "recommended", scope_clear = "clear" }) do
		render_ctx.commands[command] = function()
			-- A pause does not refuse it: a pause stops typing, not configuration (EDD-1).
			if type(ctx.apply_preference_scope) ~= "function" then return false end
			local applied = ctx.apply_preference_scope("keyboard_layout", mode)
			-- The scope holds the emulation's rows too: it types what was restored.
			require("layouts.engine.registry.emulation").reload_if_started()
			return applied
		end
	end
	-- Native-only status never acquires a preference or forced-input writer.
	render_ctx.commands[require("settings.engine.keys").COMMAND.NUMBER_ROW_MODE] = function() return false end
	render_ctx.commands[require("settings.engine.keys").COMMAND.NUMBER_ROW_EDGES] = function() return false end
	local function bundle_frame_rows()
		local function system_provider() return latest and {bundle_rows[1]} or {} end
		local function user_provider() return latest and {bundle_rows[2], user_remove_row} or {} end
		local function status_provider() return {bundle_rows[#bundle_rows]} end
		local rows = ManifestMenu.template_rows("layout_bundle_frame", {}, {}, {
			layout_bundle_system = system_provider,
			layout_bundle_user = user_provider,
			layout_bundle_status = status_provider,
		})
		if type(rows) ~= "table" or #rows ~= #bundle_rows + (user_remove_row and 1 or 0) then return nil end
		if latest then return rows end
		-- The optional inert status may be withdrawn independently of the admitted
		-- bundle frame. Refusal never replaces it with a native caption or action.
		local missing = type(ManifestMenu.status_rows) == "function"
			and ManifestMenu.status_rows("layout_menu", "layout_bundle", "no_bundle") or nil
		if type(missing) ~= "table" or #missing ~= 1 then return rows end
		for _, row in ipairs(rows) do missing[#missing + 1] = row end
		return missing
	end
	local declared_bundle_rows = bundle_frame_rows()
	if declared_bundle_rows == nil then return nil end
	local active_rows = active_layout_rows()
	if active_rows == nil then return nil end
	-- The layout emulation (layouts/engine/registry/emulation.lua): the layout it
	-- types over the selected input source, its two layers and its four rows. A
	-- change is stored, then the emulation reloads it at once.
	local EmulationRows = require("layouts.engine.emulation.menu")
	local function emulation_changed(committed)
		if not committed then pcall(notifications.notify, i18n.get("menu.layout.emulation_not_saved"), nil, "error") end
		local reloaded = require("layouts.engine.registry.emulation").reload_if_started()
		if committed and reloaded == false then
			pcall(notifications.notify, i18n.get("menu.layout.emulation_failed"), nil, "error")
		end
		schedule_menu_refresh(update_menu)
	end
	local function emulation_switch(path, label_key)
		local Preferences = require("layouts.engine.registry.emulation_preferences")
		return EmulationRows.switch_row({
			t = i18n.get, label_key = label_key, checked = Preferences.switch(state, path),
			toggle = function(value) emulation_changed(Preferences.set_switch(state, save_prefs, path, value)) end,
		})
	end
	render_ctx.feature_rows = {}
	for path, row in pairs(type(ctx) == "table" and type(ctx.feature_rows) == "table" and ctx.feature_rows or {}) do
		render_ctx.feature_rows[path] = row
	end
	for _, row in ipairs({ "number_row", "top_row", "home_row", "bottom_row" }) do
		local path = "layout.emulate_" .. row
		render_ctx.feature_rows[path] = function() return emulation_switch(path, "menu.layout.emulate_" .. row) end
	end
	-- « Rangées émulées »: the four layout.emulate_<row> switches of the
	-- manifest's layout_emulated_rows_group, as Windows builds them. The
	-- renderer hands back finished menu rows while `items` takes row data, so
	-- they convert back first: passed as is, every row lacked a label and the
	-- submenu opened onto nothing.
	local group_builders = {
		layout_emulated_rows = function()
			local rendered = ManifestMenu.build("layout_emulated_rows_group", "Layout", nil, nil, render_ctx, {})
			local child_rows = ManifestMenu.native_child_rows(rendered)
			if child_rows == nil then
				Logger.error(LOG, "The emulated rows could not be converted — their submenu is left out.")
				return nil
			end
			return { items = child_rows }
		end,
	}
	-- One write for the radio rows and the picker window: saved, then applied live.
	local function choose_emulation(choice)
		local committed = require("layouts.engine.registry.emulation_preferences").choose(state, save_prefs, choice)
		emulation_changed(committed)
		return committed
	end
	local submenu = ManifestMenu.build("layout_menu", "Layout", nil, group_builders, render_ctx, {
		["layout_emulation"] = function()
			local Preferences = require("layouts.engine.registry.emulation_preferences")
			return EmulationRows.choice_rows({
				t = i18n.get,
				settings = Preferences.settings(state),
				status = require("layouts.engine.registry.emulation").status(),
				snapshot = require("layouts.engine.registry.registry").snapshot(),
				fold = require("core.text.engine.fold_collation").load(require("core.fs.adapters.file_system").read,
					require("core.fs.engine.paths").shared),
				choose = choose_emulation,
				-- « Others… »: every layout, searchable, in the shared picker window.
				open_picker = require("layouts.ui.emulation_picker").open,
				others_rows = function(open)
					return ManifestMenu.template_rows("layout_emulation_others_commands",
						{ [require("settings.engine.keys").COMMAND.LAYOUT_EMULATION_OTHERS] = open }, {}, {})
				end,
			})
		end,
		["layout_features_base"] = function()
			return { emulation_switch(require("settings.engine.keys").KEY.LAYOUT_ERGOPTI_BASE, "layout.ergoptibase") }
		end,
		["layout_features_altgr"] = function()
			return { emulation_switch(require("settings.engine.keys").KEY.LAYOUT_ERGOPTI_ALT_GR, "layout.ergoptialtgr") }
		end,
		["number_row_policy"] = function() return number_row_rows(state, save_prefs, update_menu, render_ctx) end,
		-- « Touches de jeu »: the global choice and the front application's own.
		["layout_game_keys"] = function()
			local Preferences = require("layouts.engine.registry.emulation_preferences")
			local GameKeys = require("layouts.engine.emulation.game_keys")
			local settings = Preferences.game_keys(state)
			local front = require("platform.focus.window_info").frontmost_application()
			local app = front and front.bundle_id or nil
			local own, overridden = GameKeys.choice_for(settings, "macos", app)
			local mode = require("layouts.engine.registry.emulation").status().active and GameKeys.MODE_EMULATION
				or GameKeys.MODE_INSTALLED
			local GameChat = require("layouts.engine.emulation.game_chat")
			local GameChatMode = require("hotstrings.engine.expander.game_chat_mode")
			local app_name = front and require("platform.focus.window_info").frontmost_application_name() or nil
			local chat = Preferences.game_chat(state)
			-- A game listed or unlisted: game chat mode reads it at once, and the
			-- Karabiner tap-holds skip the new list from the next deploy.
			local function games_changed(committed)
				emulation_changed(committed)
				if not committed then return end
				GameChatMode.reload_if_started()
				local karabiner = ctx and ctx.karabiner
				if type(karabiner) == "table" and type(karabiner.regenerate) == "function" then
					local called, accepted = pcall(karabiner.regenerate, function(ok, reason)
						if ok ~= true then Logger.warn(LOG, "The tap-holds of the games are not redeployed yet: %s.", tostring(reason)) end
					end)
					if not called then Logger.error(LOG, "The tap-holds of the games could not be redeployed: %s.", tostring(accepted)) end
				end
			end
			-- « Touches du chat : … »: typed in a prompt, checked, saved, applied at once.
			local function edit_chat_keys()
				local dialog = require("core.ui.engine.dialog_util")
				local title = i18n.get("menu.layout.game_chat_keys")
				local prompt = i18n.get("menu.layout.game_chat_prompt")
					:gsub("{1}", function() return app_name or app end)
					:gsub("{2}", function() return GameChat.format(chat.default_keys) end)
				local own_keys, own = GameChat.keys_for(chat, "macos", app)
				local initial = own and GameChat.format(own_keys) or ""
				while true do
					local prompted, button, text = pcall(dialog.text_prompt, title, prompt, initial,
						i18n.get("button.ok"), i18n.get("button.cancel"))
					if not prompted then
						Logger.error(LOG, "The chat-key prompt failed: %s.", tostring(button))
						return
					end
					if button ~= i18n.get("button.ok") or type(text) ~= "string" then return end
					local codes, bad = nil, nil
					if text:match("^%s*$") == nil then codes, bad = GameChat.parse(text) end
					if codes ~= nil or text:match("^%s*$") ~= nil then
						local committed = Preferences.set_game_chat_keys(state, save_prefs, app, codes)
						if committed then
							Logger.info(LOG, "Chat keys of %s: %s.", tostring(app), codes and GameChat.format(codes) or "default")
							GameChatMode.reload_if_started()
						else
							pcall(notifications.notify, i18n.get("menu.layout.emulation_not_saved"), nil, "error")
						end
						schedule_menu_refresh(update_menu)
						return
					end
					initial = text
					dialog.block_alert(title, (i18n.get("menu.layout.game_chat_invalid"):gsub("{1}", function() return bad end)),
						i18n.get("button.retry"))
				end
			end
			local KeyNames = require("platform.input.keycodes.key_names")
			-- « Détecter son chat à l'écran… »: the game's chat reference, captured,
			-- saved and read by game chat mode at once.
			local GameChatCapture = require("hotstrings.engine.expander.game_chat_capture")
			local vision = Preferences.game_chat_vision(state)
			local function vision_saved(committed)
				if committed then
					GameChatMode.reload_if_started()
				else
					pcall(notifications.notify, i18n.get("menu.layout.emulation_not_saved"), nil, "error")
				end
				schedule_menu_refresh(update_menu)
			end
			local function capture_chat()
				local ports = require("platform.system.game_chat_ports").capture_ports(function(ref)
					return Preferences.set_game_chat_vision(state, save_prefs, app, ref)
				end)
				GameChatCapture.run(ports, app, function(ok, reason)
					if ok then return vision_saved(true) end
					if reason == "cancelled" then return end
					pcall(notifications.notify, i18n.get(GameChatCapture.reason_key(reason)), nil, "error")
				end)
			end
			local function remove_chat()
				local ref = require("layouts.engine.emulation.game_chat_vision").ref_for(vision, "macos", app)
				local committed = Preferences.set_game_chat_vision(state, save_prefs, app, nil)
				if committed and ref ~= nil then
					require("core.fs.adapters.file_system").remove_exact(
						require("platform.system.game_chat_ports").vision_ports().reference_path(ref.image))
				end
				vision_saved(committed)
			end
			local GameChatVision = require("layouts.engine.emulation.game_chat_vision")
			local refusal = GameChatMode.vision_refusal(app)
			return EmulationRows.game_keys_rows({
				t = i18n.get, settings = settings, app = app, app_name = app_name,
				app_choice = overridden and own or nil,
				route = function(choice, game) return GameKeys.route("macos", mode, choice, { game = game }) end,
				choose = function(choice) emulation_changed(Preferences.set_game_keys(state, save_prefs, nil, choice)) end,
				choose_app = function(choice) games_changed(Preferences.set_game_keys(state, save_prefs, app, choice)) end,
				chat = {
					keys = (GameChat.keys_for(chat, "macos", app)),
					edit = edit_chat_keys,
					resync_label = KeyNames.label("right_option", "macos", i18n.get) .. " + " .. GameChat.label(chat.resync_key),
					reason_key = GameChatMode.qwerty_missing() and "platform_reason.game_chat_no_qwerty_layout" or nil,
					-- « Détecter son chat à l'écran… »: the game's chat reference.
					vision = overridden and {
						has_ref = GameChatVision.ref_for(vision, "macos", app) ~= nil,
						refused_key = refusal and GameChatVision.reason_key(refusal) or nil,
						can_capture = true,
						capture = capture_chat,
						remove = remove_chat,
					} or nil,
				},
			})
		end,
		["active_layouts"]   = function() return active_rows end,
		["layout_bundle"] = function() return declared_bundle_rows end,
		["layout_switching"] = function() return switching_rows end,
	})

	-- `submenu`, not `items`: these rows are already materialised. The tray
	-- renders `items` as provider data, where every `title`/`fn` row is dropped,
	-- which left this submenu empty on the real menu bar.
	PhaseStats.stop("menu_keyboard_layout.rows", stage_started)
	if type(submenu) ~= "table" or type(ManifestMenu.group_row) ~= "function" then return nil end
	return ManifestMenu.group_row("layout_native_parent", "layout_parent_content", submenu, {})
end

-- Late-bound test hooks: the helpers below are defined after section 2, so we
-- expose them here to keep section 2 self-contained.
M._version_str             = version_str
M._clean_layout_name       = clean_layout_name
M._extract_ergopti_version = extract_ergopti_version
M._format_ergopti_display  = format_ergopti_display
M._is_legacy_ergopti_id    = is_legacy_ergopti_id
M._migrate_legacy_id       = migrate_legacy_id

-- Latency / cache test hooks — let the suite assert the menu-open path stays
-- subprocess-free and that the async probe still parses HIToolbox output.
M._parse_active_layouts         = parse_active_layouts
M._compute_active_layouts_fast  = compute_active_layouts_fast
M._list_active_keyboard_layouts = list_active_keyboard_layouts
M._refresh_active_layouts_async = refresh_active_layouts_async
M._set_active_layouts_cache     = input_sources.set_active_layouts_cache

--- Starts the asynchronous active-layout refresh after boot settles.
function M.prime()
	refresh_active_layouts_async(nil)
end

--- Switches the active keyboard layout given a raw KeyboardLayout Name (as stored
--- in state.layout_on_pause / state.layout_on_resume). Resolves the localised name
--- from the live HIToolbox list so hs.keycodes.setLayout receives the correct form.
--- Falls back to the asynchronous TIS osascript path when setLayout fails.
--- @param kl_name string Raw KeyboardLayout Name from HIToolbox, e.g. "Ergopti_v2_2_2_plus".
--- @param on_done function|nil fn(ok, output, reason).
--- @return boolean accepted True for an immediate switch or committed fallback child.
function M.set_layout_by_kl_name_async(kl_name, on_done)
	if type(kl_name) ~= "string" or kl_name == "" then
		if type(on_done) == "function" then pcall(on_done, false, nil, "invalid_name") end
		return false
	end
	-- Resolve the localised display name from the live record list so
	-- hs.keycodes.setLayout gets the correct form (e.g. "French", "Ergopti+").
	local localised = kl_name
	local records   = list_active_keyboard_layouts()
	for _, r in ipairs(records) do
		if r.id == kl_name then
			localised = (type(r.name) == "string" and r.name ~= "") and r.name or kl_name
			break
		end
	end
	return set_input_source_async(localised, kl_name, on_done)
end

--- The layout an event switches to, or nil when switching is off or set to
--- « no change ». Pause, resume and quit all read it here, through the policy
--- the Windows and Linux drivers share (_shared/layouts/engine/layout/pause_switch_policy.lua).
--- @param state table|nil Menu state (layout_pause_switch_enabled, layout_on_pause, layout_on_resume).
--- @param event string "pause", "resume" or "quit".
--- @return string|nil kl_name
local function switch_target(state, event)
	if type(state) ~= "table" then return nil end
	return PauseSwitchPolicy.target({
		enabled = state.layout_pause_switch_enabled,
		on_pause = state.layout_on_pause,
		on_resume = state.layout_on_resume,
	}, event)
end

--- Switches to the pause layout before ErgoptiPlus quits: quitting leaves the
--- keyboard on the input source a pause selects, and has no setting of its own.
--- @param state table|nil Menu state.
--- @param on_done function|nil fn(ok, output, reason), called exactly once when a
---   switch was started (set_input_source_async answers on every path).
--- @return string "none" when nothing is configured, "pending" once on_done is owed.
function M.apply_quit_layout(state, on_done)
	local target = switch_target(state, "quit")
	if target == nil then return "none" end
	Logger.info(LOG, "Quit: applying the pause keyboard layout.")
	-- Looked up on M at call time so a test stub on the module is honoured.
	M.set_layout_by_kl_name_async(target, on_done)
	return "pending"
end

local pending_switches = {}

--- Reports automatic input-source transitions without terminal acknowledgement.
--- @return boolean pending True until every scheduled/native transition settles.
function M.scope_pending() return next(pending_switches) ~= nil end

--- Captures the exact future automatic-switching policy.
--- @param state table Live menu state.
--- @return table|nil snapshot Detached policy, absent while native work is pending.
function M.capture_scope(state, source)
	if M.scope_pending() then return nil end
	-- The new read-only number-row status does not acquire a future or malformed
	-- personal leaf during a whole scope restoration. Observe only this leaf
	-- from the transaction's exact admitted source, before backup/publication.
	if source ~= nil then
		if type(source) ~= "table" or (source.status ~= "ok" and source.status ~= "absent") then return nil end
		if source.status == "ok" then
			if type(source.content) ~= "string" then return nil end
			local decoded, document = pcall(require("core.text.engine.toml.codec").decode, source.content)
			if not decoded or type(document) ~= "table" then return nil end
			local layout = document.layout
			if layout ~= nil and type(layout) ~= "table" then return nil end
			local value
			if type(layout) == "table" then value = layout.direct_access_digits end
			if value ~= nil and NumberRowPolicy.mode(value) == nil then return nil end
		end
	end
	local result = {}
	local Preferences = require("settings.engine.preferences.preferences")
	for _, row in ipairs(Manifest.scope_operations("keyboard_layout", "clear")) do
		local key = assert(Preferences.flat_key_for(row.section .. "." .. row.key), "layout preference owner missing")
		result[#result + 1] = { key = key, value = state[key] }
	end
	return result
end

--- Applies a planned layout policy without changing the current manual selection.
--- @param state table Live menu state.
--- @param rows table Canonical scope operations.
--- @return boolean applied Terminal policy acknowledgement.
function M.apply_scope(state, rows)
	if M.scope_pending() then return false end
	local Preferences, values = require("settings.engine.preferences.preferences"), {}
	local allowed = {}
	for _, row in ipairs(Manifest.scope_operations("keyboard_layout", "clear")) do
		allowed[row.section .. "." .. row.key] = true
	end
	for _, row in ipairs(rows) do
		local path = row.section .. "." .. row.key
		assert(allowed[path], "unexpected layout scope field: " .. path)
		local key = assert(Preferences.flat_key_for(path), "layout preference owner missing")
		local value = row.value
		if row.delete then value = Manifest.default_for(path) end
		values[#values + 1] = { key = key, value = value }
	end
	for _, item in ipairs(values) do state[item.key] = item.value end
	return true
end

--- Restores a captured policy after a refused publication.
--- @param state table Live menu state.
--- @param snapshot table Exact policy snapshot.
--- @return boolean restored Terminal policy acknowledgement.
function M.restore_scope(state, snapshot)
	if M.scope_pending() then return false end
	for _, item in ipairs(snapshot) do state[item.key] = item.value end
	return true
end

--- Schedules the pause / resume keyboard-layout switch on a DEFERRED run-loop
--- cycle instead of running it inline.
---
--- This remains deferred so synchronous hs.keycodes attempts cannot re-enter the
--- script-control eventtap. The subprocess fallback itself is asynchronous and
--- deadline-bounded; deferral only separates the in-process TIS notification.
--- @param is_paused boolean Current pause state (true just entered pause).
--- @param state table Menu state exposing layout_pause_switch_enabled / layout_on_pause / layout_on_resume.
--- @param schedule function|nil Injectable scheduler(fn) for tests.
--- @return string|nil The target layout that was scheduled, or nil when no switch is needed.
function M.schedule_pause_layout_switch(is_paused, state, schedule)
	local target = switch_target(state, is_paused and "pause" or "resume")
	if target == nil then return nil end
	-- Resolve hs.timer lazily so the module stays loadable in the cross-platform
	-- test harness where hs is absent and the scheduler is injected.
	if type(schedule) ~= "function" then
		schedule = function(fn)
			return DeferredWork.after(0, fn, "menu_keyboard_layout.pause_switch")
		end
	end
	local token = { scheduling = true }
	pending_switches[token] = true
	local function dispatch()
		if not pending_switches[token] or token.dispatched then return end
		if token.scheduling then token.fired = true; return end
		token.dispatched = true
		local called, accepted = pcall(M.set_layout_by_kl_name_async, target, function(ok)
			if type(ok) == "boolean" then pending_switches[token] = nil end
		end)
		if not called or accepted ~= true then
			Logger.error(LOG, "Pause layout dispatch refused; terminal acknowledgement is required.")
		end
	end
	local called, scheduled = pcall(schedule, dispatch)
	token.scheduling = false
	if not called or scheduled ~= true then
		pending_switches[token] = nil
		Logger.error(LOG, "Pause layout switch could not be scheduled.")
		return nil
	end
	if token.fired then dispatch() end
	return target
end

return M
