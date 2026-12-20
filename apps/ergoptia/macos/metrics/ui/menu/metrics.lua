--- metrics/ui/menu/metrics.lua

--- ==============================================================================
--- MODULE: Keystats Menu UI
--- DESCRIPTION:
--- This module constructs and manages the "Metrics & Keystats" submenu within
--- the global Hammerspoon menubar. It acts as the primary user interface for
--- toggling privacy settings, encryption, and real-time visualization widgets.
---
--- FEATURES & RATIONALE:
--- 1. Manifest-Driven: Structure (order, separators, sections) is read from
---    ``_shared/menu/data/menu_manifest.json`` via ``infra/manifest_menu``.
---    Native getters and commands supply state and effects; only the app
---    exclusion count needs a computed provider label.
--- 2. Orchestration: Bridges the isolated UI components (menubar, widget) and
---    starts/stops them cleanly upon user toggling.
--- 3. Standalone App Link: Provides a direct link to open the GUI of the Encryptor.
--- 4. Asynchronous GUI: Employs local native Lua loops for real-time UI tracking
---    during mass encryption routines handled by the core module.
--- ==============================================================================

local M = {}
local hs = hs
local fs = require("hs.fs")
local text_utils = require("core.text.engine.utils")
local MetricsState = require("metrics.engine.state_keys")

local AppPickerLib  = require("apps.engine.picker")
local dialog        = require("core.ui.engine.dialog_util")
local kl_mod        = require("metrics.engine")
local i18n          = require("core.i18n.engine.i18n")
local ManifestMenu  = require("menu.engine.manifest_menu")
local Manifest      = require("menu.engine.manifest_reader")
local Logger        = require("core.logger.engine.logger")
local ParentSource = require("menu.engine.frames.parent_source")

local LOG = "menu_metrics"
local exclusion_transactions = setmetatable({}, { __mode = "k" })
-- Token of the Metrics start waiting for the hardware UUID read; a later toggle
-- replaces or clears it so a stale read cannot start the engine.
local _pending_activation = nil





-- ================================
-- ================================
-- ======= 1/ Default State =======
-- ================================
-- ================================

M.DEFAULT_STATE = {
	keystats_enabled                = kl_mod.DEFAULT_STATE.keystats_enabled,
	keystats_disabled_apps          = kl_mod.DEFAULT_STATE.keystats_disabled_apps,
	keystats_encrypt                = kl_mod.DEFAULT_STATE.keystats_encrypt,
	keystats_menubar_wpm            = kl_mod.DEFAULT_STATE.keystats_menubar_wpm,
	keystats_menubar_colors         = kl_mod.DEFAULT_STATE.keystats_menubar_colors,
	keystats_float_wpm              = kl_mod.DEFAULT_STATE.keystats_float_wpm,
	keystats_float_graph            = kl_mod.DEFAULT_STATE.keystats_float_graph,
	keystats_float_colors           = kl_mod.DEFAULT_STATE.keystats_float_colors,
	keystats_private_filter_enabled     = kl_mod.DEFAULT_STATE.keystats_private_filter_enabled,
	keystats_secure_filter_enabled      = kl_mod.DEFAULT_STATE.keystats_secure_filter_enabled,
	keystats_system_auth_filter_enabled = kl_mod.DEFAULT_STATE.keystats_system_auth_filter_enabled,
}





-- ==================================
-- ==================================
-- ======= 2/ Local Utilities =======
-- ==================================
-- ==================================





-- ==============================
-- ==============================
-- ======= 3/ Factory API =======
-- ==============================
-- ==============================

--- Delegates the raw dense-array check to the shared section admission.
--- @param value table Source array.
--- @param records boolean Whether its values must be plain records.
--- @return boolean
local function metrics_dense(value, records)
	return ParentSource.dense(value, records)
end

--- Delegates the actual Metrics source admission to the shared section admission.
--- @param renderer table|nil Actual manifest renderer.
--- @param platform string Native platform token.
--- @return table|nil root, table|nil top, table|nil children, table|nil parent, table|nil fields
local function metrics_source(renderer, platform)
	return ParentSource.read(renderer, platform, "metrics")
end

--- Delegates the direct parent recheck to the shared section admission.
--- @param parent table Actual direct source row.
--- @param fields table Captured raw field references and scalar values.
--- @return boolean
local function metrics_parent_unchanged(parent, fields)
	return ParentSource.unchanged(parent, fields)
end


--- Builds the Keystats menu item and defines callbacks.
--- @param ctx table Context containing state, updateMenu, save_prefs, etc.
--- @return table The menu definition table.
function M.build(ctx)
	-- Capture without returning: WPM cleanup/reconciliation remains mandatory.
	local root, top, section, parent, fields = metrics_source(ManifestMenu, "hs")
	local state          = ctx.state
	local save_prefs     = ctx.save_prefs
	local updateMenu     = ctx.updateMenu
	local script_control = ctx.script_control

	-- Sync widget visibility on every build so a reload restores the saved state.
	-- Keystats start/stop is handled by sync_state_to_modules in ../../../menu/ui/init.lua.
	-- Gate the WPM UIs on pause too: pause_all() never tears them down, but the
	-- pause-change listener calls updateMenu() (this build), so honouring the pause
	-- state HERE is what stops the widget's 0.2 s timer + mouse eventtap and the
	-- menubar's 0.5 s timer while « tout est éteint », and restarts them on resume.
	-- Without it the WPM timers kept polling get_live_stats() and re-rendering the
	-- canvas under pause.
	-- Live pause state for the interactive toggle handlers below. They run at CLICK
	-- time (later than this build), so re-derive pause then — toggling a WPM feature
	-- ON while paused must record the preference but NOT arm the 0.2s render timer +
	-- global mouse eventtap until resume (« pause = tout éteint », F-L10).
	local pause_warning_logged = false
	local function paused_now()
		local ok, value = false, nil
		if type(script_control) == "table" and type(script_control.is_paused) == "function" then
			ok, value = pcall(script_control.is_paused)
		end
		if not ok or type(value) ~= "boolean" then
			if not pause_warning_logged then
				pause_warning_logged = true
				Logger.warn(LOG, "Pause state is unavailable; WPM surfaces remain stopped.")
			end
			return true
		end
		return value
	end
	local paused = paused_now()

	--- Persists one WPM state transition without letting a menu callback throw.
	--- @param label string Diagnostic operation label.
	--- @return boolean committed True only when persistence returned exact true.
	local function save_wpm_preferences(label)
		local ok, result = xpcall(save_prefs, debug.traceback)
		if ok and result == true then return true end
		Logger.error(LOG, "%s preference persistence failed: %s.", label,
			tostring(ok and result or result))
		return false
	end

	--- Invokes one WPM lifecycle method through its exact boolean contract.
	--- @param label string Diagnostic component label.
	--- @param module table WPM component module.
	--- @param method string `start` or `stop`.
	--- @param ... any Lifecycle arguments.
	--- @return boolean committed True only when the method returned exact true.
	local function call_wpm_lifecycle(label, module, method, ...)
		if type(module) ~= "table" or type(module[method]) ~= "function" then
			Logger.error(LOG, "%s %s is unavailable.", label, method)
			return false
		end
		local args = table.pack(...)
		local ok, result = xpcall(function()
			return module[method](table.unpack(args, 1, args.n))
		end, debug.traceback)
		if ok and result == true then return true end
		Logger.error(LOG, "%s %s did not commit: %s.", label, method,
			tostring(ok and result or result))
		return false
	end

	--- Removes a visibility preference after its runtime activation was rejected.
	--- @param state_key string Visibility preference key.
	--- @param label string Diagnostic component label.
	--- @return boolean Always false, for direct propagation to the caller.
	local function compensate_rejected_wpm_start(state_key, label)
		state[state_key] = false
		local persisted = save_wpm_preferences(label .. " activation rollback")
		Logger.error(LOG, "%s remains disabled after rejected activation; rollback persisted=%s.",
			label, tostring(persisted))
		return false
	end

	--- Reconciles a saved WPM visibility preference with the current pause state.
	--- A failed start is compensated immediately so the menu cannot advertise an
	--- active feature whose recurring producer was never committed.
	--- @param state_key string Visibility preference key.
	--- @param label string Diagnostic component label.
	--- @param module table WPM component module.
	--- @param ... any Start arguments.
	--- @return boolean settled Runtime commitment/cleanup result.
	local function sync_wpm_visibility(state_key, label, module, ...)
		if state[state_key] and not paused then
			if not call_wpm_lifecycle(label, module, "start", ...) then
				return compensate_rejected_wpm_start(state_key, label)
			end
			return true
		end
		return call_wpm_lifecycle(label, module, "stop")
	end

	--- Applies an interactive WPM visibility toggle transactionally.
	--- @param state_key string Visibility preference key.
	--- @param label string Diagnostic component label.
	--- @param module table WPM component module.
	--- @param ... any Start arguments.
	--- @return boolean committed True only when persistence and lifecycle settle.
	local function toggle_wpm_visibility(state_key, label, module, ...)
		local previous = state[state_key] == true
		local desired = not previous
		state[state_key] = desired
		if not save_wpm_preferences(label .. " toggle") then
			state[state_key] = previous
			updateMenu()
			return false
		end

		local settled
		if desired and not paused_now() then
			settled = call_wpm_lifecycle(label, module, "start", ...)
			if not settled then compensate_rejected_wpm_start(state_key, label) end
		else
			-- OFF and paused-ON both require a quiescent runtime. A refused native
			-- stop remains owned and fenced by the module, so retaining OFF is the
			-- truthful user-visible state while later builds retry the exact debt.
			settled = call_wpm_lifecycle(label, module, "stop")
		end
		updateMenu()
		return settled
	end

	--- Applies one metrics privacy-filter toggle across runtime, memory, and disk.
	--- Runtime changes first so an unavailable filter can never be persisted as
	--- active. Every later failure compensates the exact prior runtime value.
	--- @param state_key string Menu-state field.
	--- @param setter_name string Keystats runtime setter.
	--- @param label string Diagnostic filter label.
	--- @return boolean committed True only when runtime and persistence agree.
	local function toggle_metrics_filter(state_key, setter_name, label)
		local previous = state[state_key] == true
		local desired = not previous
		local setter = kl_mod[setter_name]
		if type(setter) ~= "function" then
			Logger.error(LOG, "%s runtime setter is unavailable; state remains unchanged.", label)
			xpcall(updateMenu, debug.traceback)
			return false
		end

		local runtime_ok, runtime_detail = xpcall(setter, debug.traceback, desired)
		if not runtime_ok then
			local rollback_ok, rollback_detail = xpcall(setter, debug.traceback, previous)
			state[state_key] = previous
			Logger.error(LOG, "%s runtime update failed: %s; rollback committed=%s (%s).",
				label, tostring(runtime_detail), tostring(rollback_ok), tostring(rollback_detail))
			xpcall(updateMenu, debug.traceback)
			return false
		end

		state[state_key] = desired
		local save_ok, saved = xpcall(save_prefs, debug.traceback)
		if not save_ok or saved ~= true then
			state[state_key] = previous
			local rollback_ok, rollback_detail = xpcall(setter, debug.traceback, previous)
			Logger.error(LOG, "%s preference persistence failed: %s; runtime rollback committed=%s (%s).",
				label, tostring(saved), tostring(rollback_ok), tostring(rollback_detail))
			xpcall(updateMenu, debug.traceback)
			return false
		end

		local menu_ok, menu_detail = xpcall(updateMenu, debug.traceback)
		if not menu_ok then
			Logger.error(LOG, "%s menu refresh failed after a committed toggle: %s.",
				label, tostring(menu_detail))
		end
		return true
	end

	if state.keystats_enabled then
		local WpmMenubar = require("metrics.ui.wpm.menubar")
		if type(WpmMenubar.set_use_source_colors) == "function" then
			WpmMenubar.set_use_source_colors(state.keystats_menubar_colors)
		end
		sync_wpm_visibility(MetricsState.MENUBAR_WPM, "WPM menubar", WpmMenubar)

		local WpmWidget = require("metrics.ui.wpm.widget")
		if type(WpmWidget.set_use_source_colors) == "function" then
			WpmWidget.set_use_source_colors(state.keystats_float_colors)
		end
		sync_wpm_visibility(MetricsState.FLOAT_WPM, "WPM widget", WpmWidget,
			state.keystats_float_graph)
	end


	-- =====================================================
	-- ===== 3.1) Native Commands for Manifest Items =====
	-- =====================================================

	-- Canonical state-key getters for the disabled_when AND checked_when resolvers
	-- — the manifest's driver-neutral keys mapped to the concrete Lua state reads
	-- they proxy. Shared by every dynamic handler below so the dependency graph
	-- (which item greys out on which toggle) lives once in menu_manifest.json
	-- instead of being re-derived per handler.
	-- The three filter getters were missing until 2026-08-04: the manifest declared
	-- checked_when on those rows, macOS read `state.…` inline instead, and the two
	-- declarations were free to drift apart with nothing comparing them. Linux
	-- resolved the same three through the manifest, so the drivers already
	-- disagreed about where the truth lived.
	local STATE_GETTERS = {
		keystats_enabled      = function() return state.keystats_enabled end,
		wpm_widget_visible     = function() return state.keystats_float_wpm end,
		metrics_widget_colors  = function() return state.keystats_float_colors end,
		metrics_widget_graph   = function() return state.keystats_float_graph end,
		-- The edit is the running widget's own runtime state, never a preference.
		wpm_widget_editing     = function()
			local WpmWidget = require("metrics.ui.wpm.widget")
			return type(WpmWidget.is_editing) == "function" and WpmWidget.is_editing() == true
		end,
		wpm_menubar_visible    = function() return state.keystats_menubar_wpm end,
		metrics_filter_private = function() return state.keystats_private_filter_enabled end,
		metrics_filter_secure  = function() return state.keystats_secure_filter_enabled end,
		metrics_filter_sysauth = function() return state.keystats_system_auth_filter_enabled end,
		-- The two menubar rows became `check` on 2026-08-07: the renderer reads
		-- the tick through these instead of the handler setting it.
		metrics_menubar_wpm    = function() return state.keystats_menubar_wpm end,
		metrics_menubar_colors = function() return state.keystats_menubar_colors end,
		metrics_encrypt_enabled = function() return require("metrics.engine.privacy.text_cipher").is_enabled() == true end,
		-- The user's pause is a runtime state of the keystats module, never a stored
		-- preference: the tick reads the module itself.
		metrics_suspended = function() return kl_mod.is_collection_suspended() end,
	}

	-- `command` rows since 2026-08-07: the label and the greying are the
	-- manifest's, so these supply only the click.
	local function cmd_show_typing()
		local Keystats = require("metrics.engine")
		Keystats.show_metrics()
	end

	--- Pauses or resumes metrics collection. The pause is not persisted, so the
	--- click changes the running module and repaints the tick.
	local function cmd_metrics_suspend()
		if kl_mod.is_collection_suspended() then kl_mod.resume_collection() else kl_mod.suspend_collection() end
		updateMenu()
		return true
	end

	--- Ends the typing session and restarts the live figures; stored data is kept.
	local function cmd_metrics_reset_session()
		return kl_mod.reset_session() ~= false
	end

	local function cmd_show_apps()
		local ok, at = pcall(require, "metrics.ui.metrics_apps")
		if ok and type(at.show) == "function" then
		pcall(at.show)
		end
	end

	--- Flips the private filter. The ROW is built by the shared renderer from
	--- the manifest (`type = "check"`); this is only what the row DOES.
	local function cmd_filter_private()
		return toggle_metrics_filter(MetricsState.PRIVATE_FILTER_ENABLED,
			"set_private_filter_enabled", "Private filter")
	end

	--- Flips the secure filter. The ROW is built by the shared renderer from
	--- the manifest (`type = "check"`); this is only what the row DOES.
	local function cmd_filter_secure()
		return toggle_metrics_filter(MetricsState.SECURE_FILTER_ENABLED,
			"set_secure_field_filter_enabled", "Secure-field filter")
	end

	--- Flips the sysauth filter. The ROW is built by the shared renderer from
	--- the manifest (`type = "check"`); this is only what the row DOES.
	local function cmd_filter_sysauth()
		return toggle_metrics_filter(MetricsState.SYSTEM_AUTH_FILTER_ENABLED,
			"set_system_auth_filter_enabled", "System-auth filter")
	end

	local function rows_exclude_apps(_ctx)
		local captured_apps = state.keystats_disabled_apps
		local disabled_count = #(type(state.keystats_disabled_apps) == "table" and state.keystats_disabled_apps or {})
		local label = disabled_count > 0
			and string.format(i18n.get("menu.metrics.disabled_in_label"), disabled_count, disabled_count > 1 and "s" or "")
			or i18n.get("menu.metrics.exclude_apps")
		local exclusion_menu = AppPickerLib.build_menu(
			state.keystats_disabled_apps,
			function(new_list)
				if exclusion_transactions[state] then return false end
				exclusion_transactions[state] = true
				local completed, committed = xpcall(function()
					if state.keystats_disabled_apps ~= captured_apps then return false end
					local Keystats = require("metrics.engine")
					local setter = Keystats.set_disabled_apps
					if type(setter) ~= "function" then
						Logger.error(LOG, "Excluded-app runtime setter is unavailable.")
						return false
					end
					local applied, result = pcall(setter, new_list)
					if not applied or result == false then
						local restored = pcall(setter, captured_apps or {})
						Logger.error(LOG, "Excluded-app runtime update failed; rollback called=%s.", tostring(restored))
						return false
					end
					state.keystats_disabled_apps = new_list
					local saved, receipt = pcall(save_prefs)
					if not saved or receipt ~= true then
						state.keystats_disabled_apps = captured_apps
						local restored = pcall(setter, captured_apps or {})
						Logger.error(LOG, "Excluded-app preferences were refused; runtime rollback called=%s.", tostring(restored))
						return false
					end
					pcall(updateMenu)
					return true
				end, debug.traceback)
				exclusion_transactions[state] = nil
				if not completed then
					Logger.error(LOG, "Excluded-app update raised; changes were not acknowledged.")
					return false
				end
				return committed == true
			end,
			i18n.get("menu.metrics.exclude_apps")
		)
		return {{
			label    = label,
			disabled = ManifestMenu.resolve_disabled_when("metrics_menu", "exclude_apps", STATE_GETTERS),
			-- AppPickerLib's rows, which the renderer materialises like any other.
			items    = exclusion_menu,
		}}
	end

	-- `check` rows since 2026-08-07: the label, the tick and the greying are the
	-- manifest's, so these supply only what the click does.
	local function cmd_wpm_menubar()
		local WpmMenubar = require("metrics.ui.wpm.menubar")
		if type(WpmMenubar.set_use_source_colors) == "function" then
			WpmMenubar.set_use_source_colors(state.keystats_menubar_colors)
		end
		return toggle_wpm_visibility(MetricsState.MENUBAR_WPM, "WPM menubar", WpmMenubar)
	end

	local function cmd_menubar_colors()
		state.keystats_menubar_colors = not state.keystats_menubar_colors
		if save_prefs() ~= true then return false end
		local WpmMenubar = require("metrics.ui.wpm.menubar")
		if type(WpmMenubar.set_use_source_colors) == "function" then
			WpmMenubar.set_use_source_colors(state.keystats_menubar_colors)
		end
		-- Only restart when the readout is actually shown: colouring a menubar
		-- item that is not there would start it as a side effect.
		if state.keystats_menubar_wpm and not paused_now()
			and not call_wpm_lifecycle("WPM menubar", WpmMenubar, "start") then
			compensate_rejected_wpm_start(MetricsState.MENUBAR_WPM, "WPM menubar")
		end
		updateMenu()
	end

	local function cmd_wpm_widget()
		local WpmWidget = require("metrics.ui.wpm.widget")
		if type(WpmWidget.set_use_source_colors) == "function" then
			WpmWidget.set_use_source_colors(state.keystats_float_colors)
		end
		return toggle_wpm_visibility(MetricsState.FLOAT_WPM, "WPM widget", WpmWidget,
			state.keystats_float_graph)
	end

	local function cmd_widget_colors()
		state.keystats_float_colors = not state.keystats_float_colors
		if save_prefs() ~= true then return false end
		local WpmWidget = require("metrics.ui.wpm.widget")
		if type(WpmWidget.set_use_source_colors) == "function" then
			WpmWidget.set_use_source_colors(state.keystats_float_colors)
		end
		if state.keystats_float_wpm and not paused_now()
			and not call_wpm_lifecycle("WPM widget", WpmWidget, "start",
				state.keystats_float_graph) then
			compensate_rejected_wpm_start(MetricsState.FLOAT_WPM, "WPM widget")
		end
		updateMenu()
	end

	local function cmd_include_realtime()
		state.keystats_float_graph = not state.keystats_float_graph
		if save_prefs() ~= true then return false end
		local WpmWidget = require("metrics.ui.wpm.widget")
		if type(WpmWidget.set_use_source_colors) == "function" then
			WpmWidget.set_use_source_colors(state.keystats_float_colors)
		end
		if state.keystats_float_wpm and not paused_now()
			and not call_wpm_lifecycle("WPM widget", WpmWidget, "start",
				state.keystats_float_graph) then
			compensate_rejected_wpm_start(MetricsState.FLOAT_WPM, "WPM widget")
		end
		updateMenu()
	end

	local function cmd_reset_wpm_position()
		local WpmWidget = require("metrics.ui.wpm.widget")
		if type(WpmWidget.reset_position) == "function" then WpmWidget.reset_position() end
	end

	-- The same row starts and ends placing the widget by hand; the widget's own
	-- done button ends it too, and the tick reads the widget at the next open.
	local function cmd_edit_wpm_widget()
		local WpmWidget = require("metrics.ui.wpm.widget")
		local committed = WpmWidget.set_editing(not WpmWidget.is_editing())
		updateMenu()
		return committed
	end

	local function cmd_encryption()
		-- This entry used to call two empty stubs: it ticked its box, persisted
		-- the setting, and encrypted nothing, while docs/security told users to
		-- enable it. It also collected *.log.gz files — a storage format retired
		-- when persistence moved to SQLite. It is now a plain toggle over the
		-- real backend, and it refuses to tick when no key can be derived.
		local TextCipher = require("metrics.engine.privacy.text_cipher")
		local want = not state.keystats_encrypt
		if want and TextCipher.prepare_roi_encryption() ~= true then
			dialog.block_alert(i18n.get("dialog.metrics.encrypt_confirm_title"),
				i18n.get("dialog.metrics.encryption_pending_write"), i18n.get("button.ok"))
			return false
		end
		if want and not TextCipher.is_available() then
			TextCipher.abandon_roi_encryption(state.keystats_encrypt)
			dialog.block_alert(
				i18n.get("dialog.metrics.encryptor_error_title"),
				i18n.get("dialog.metrics.encryption_unavailable"),
				i18n.get("button.ok"))
			return false
		end
		if TextCipher.set_enabled(want) ~= true then
			dialog.block_alert(i18n.get("dialog.metrics.encrypt_confirm_title"),
				i18n.get("dialog.metrics.encryption_pending_write"), i18n.get("button.ok"))
			return false
		end
		state.keystats_encrypt = want
		if save_prefs() ~= true then return false end
		local Keystats = require("metrics.engine")
		if type(Keystats.set_options) == "function" then
			if Keystats.set_options({ encrypt = want }) ~= true then return false end
		end
		-- The rows already stored predate this click, and the setting is
		-- worthless to a user with a year of logs unless they are converted
		-- too. The cipher is flipped FIRST: encrypt() returns the plaintext
		-- untouched while the toggle is off, so a pass started before it
		-- would convert nothing and report success.
		require("metrics.engine.privacy.text_migration").start_for_posture(want)
		updateMenu()
		return true
	end


	-- =============================================
	-- ===== 3.2) Manifest-Driven Menu Assembly =====
	-- =============================================

	-- Static rows are declared; only the exclusion count needs a provider.
	local dyn_handlers = {}

	local list_providers = {
		exclude_apps = rows_exclude_apps,
	}

	--- Starts the keystats engine and the WPM producers once Metrics is ON,
	--- compensating the published preference when the engine refuses.
	--- @param Keystats table The keystats module.
	--- @param WpmMenubar table|nil The WPM menubar module.
	--- @param WpmWidget table|nil The WPM widget module.
	--- @return boolean committed
	local function activate_runtime(Keystats, WpmMenubar, WpmWidget)
		local start_ok, started = pcall(Keystats.start, script_control)
		if not start_ok or started ~= true then
			-- The preference was published before runtime activation. Compensate
			-- transactionally so the checkmark cannot claim Metrics is active while
			-- its security-context watcher (and therefore the engine) is absent.
			state.keystats_enabled = false
			local rollback_saved = save_prefs() == true
			state.keystats_enabled = false
			Logger.error(LOG, "Metrics activation was rejected; disabled rollback persisted=%s.",
				tostring(rollback_saved))
			if WpmMenubar then
				call_wpm_lifecycle("WPM menubar", WpmMenubar, "stop")
			end
			if WpmWidget then call_wpm_lifecycle("WPM widget", WpmWidget, "stop") end
			updateMenu()
			return false
		end
		if WpmMenubar and type(WpmMenubar.set_use_source_colors) == "function" then
			pcall(WpmMenubar.set_use_source_colors, state.keystats_menubar_colors)
		end
		if WpmWidget and type(WpmWidget.set_use_source_colors) == "function" then
			pcall(WpmWidget.set_use_source_colors, state.keystats_float_colors)
		end
		-- Gate on pause exactly like the 5 sibling per-feature toggles above
		-- (dyn_wpm_menubar, dyn_menubar_colors, dyn_wpm_widget, dyn_widget_colors,
		-- dyn_include_realtime): re-enabling the master switch while paused must
		-- record the preference but NOT arm the widget's 0.2s render timer +
		-- global mouse eventtap or the menubar's 0.5s timer until resume
		-- (« pause = tout éteint », F-L10) — this call site was the one place
		-- that still started both unconditionally on re-enable (F-LOW-13).
		local wpm_committed = true
		if state.keystats_menubar_wpm and not paused_now() then
			if not call_wpm_lifecycle("WPM menubar", WpmMenubar, "start") then
				compensate_rejected_wpm_start(MetricsState.MENUBAR_WPM, "WPM menubar")
				wpm_committed = false
			end
		end
		if state.keystats_float_wpm and not paused_now() then
			if not call_wpm_lifecycle("WPM widget", WpmWidget, "start",
				state.keystats_float_graph) then
				compensate_rejected_wpm_start(MetricsState.FLOAT_WPM, "WPM widget")
				wpm_committed = false
			end
		end
		if not wpm_committed then
			updateMenu()
			return false
		end
		updateMenu()
		return true
	end

	--- The category switch: the metrics submenu's first row (the manifest's
	--- metrics_toggle). It used to be the parent row's action, which AppKit never
	--- sends for an item that opens a submenu, so Metrics could not be switched on
	--- from the menu bar at all.
	--- @return boolean|nil committed
	local function toggle_metrics()
		if not state.keystats_enabled then
			local res = dialog.block_alert(
				i18n.get("dialog.metrics.security_warning_title"),
				i18n.get("dialog.metrics.security_warning_body"),
				i18n.get("button.activate"), i18n.get("button.cancel"), "warning")
			if res ~= i18n.get("button.activate") then return end
		end

		local desired_enabled = not state.keystats_enabled
		local ok_kl, Keystats = pcall(require, "metrics.engine")
		if not ok_kl then Keystats = nil end
		local lifecycle_method = desired_enabled and "start" or "stop"
		if type(Keystats) ~= "table" or type(Keystats[lifecycle_method]) ~= "function" then
			-- Validate the security lifecycle capability before publishing either
			-- memory or disk. In particular, OFF without a stop boundary would leave
			-- key capture active behind an unchecked menu item.
			Logger.error(LOG, "Metrics %s is unavailable; state remains unchanged.",
				lifecycle_method)
			updateMenu()
			return false
		end

		state.keystats_enabled = desired_enabled
		if save_prefs() ~= true then return false end

		local ok_wm, WpmMenubar = pcall(require, "metrics.ui.wpm.menubar")
		if not ok_wm then WpmMenubar = nil end
		local ok_ww, WpmWidget = pcall(require, "metrics.ui.wpm.widget")
		if not ok_ww then WpmWidget = nil end

		if state.keystats_enabled then
			if Keystats and type(Keystats.set_options) == "function" then
				pcall(Keystats.set_options, { encrypt = state.keystats_encrypt })
			end
			if Keystats and type(Keystats.set_disabled_apps) == "function" then
				pcall(Keystats.set_disabled_apps, state.keystats_disabled_apps or {})
			end
			-- The first start needs the hardware UUID. Read on the main thread it
			-- holds the run loop about 150 ms (field report 2026-11-03), so a toggle
			-- with no boot prefetch reads it in an ioreg child and starts once the
			-- read settles. A failed read resumes too: the start then reads it
			-- synchronously, as the boot path does.
			if type(Keystats.prepare_start) == "function" then
				local token = {}
				_pending_activation = token
				local prepared, ready = pcall(Keystats.prepare_start, function()
					if _pending_activation ~= token then return end
					_pending_activation = nil
					if not state.keystats_enabled then return end
					activate_runtime(Keystats, WpmMenubar, WpmWidget)
				end)
				if prepared and ready == false then
					Logger.info(LOG, "Metrics start waits for the hardware UUID read.")
					updateMenu()
					return true
				end
				_pending_activation = nil
				if not prepared then
					Logger.warn(LOG, "Metrics start preparation raised (%s); starting now.", tostring(ready))
				end
			end
			return activate_runtime(Keystats, WpmMenubar, WpmWidget)
		else
			_pending_activation = nil
			local runtime_settled = true
			local stop_ok, stopped = pcall(Keystats.stop)
			if not stop_ok or stopped ~= true then
				Logger.error(LOG, "Metrics is disabled, but native keystats cleanup remains pending.")
				runtime_settled = false
			end
			if not call_wpm_lifecycle("WPM menubar", WpmMenubar, "stop") then
				runtime_settled = false
			end
			if not call_wpm_lifecycle("WPM widget", WpmWidget, "stop") then
				runtime_settled = false
			end
			if not runtime_settled then
				updateMenu()
				return false
			end
		end

		updateMenu()
		return true
	end

	-- The declarative rows read their state and their behaviour off the
	-- context. A copy, so the caller's ctx is untouched.
	local render_ctx = {}
	for key, value in pairs(ctx) do render_ctx[key] = value end
	render_ctx.state_getters = STATE_GETTERS
	render_ctx.commands = {
		[require("settings.engine.keys").COMMAND.METRICS_TOGGLE] = toggle_metrics,
		[require("settings.engine.keys").COMMAND.WPM_WIDGET] = cmd_wpm_widget,
		[require("settings.engine.keys").COMMAND.WIDGET_COLORS] = cmd_widget_colors,
		[require("settings.engine.keys").COMMAND.INCLUDE_REALTIME] = cmd_include_realtime,
		[require("settings.engine.keys").COMMAND.FILTER_PRIVATE] = cmd_filter_private,
		[require("settings.engine.keys").COMMAND.FILTER_SECURE]  = cmd_filter_secure,
		[require("settings.engine.keys").COMMAND.FILTER_SYSAUTH] = cmd_filter_sysauth,
		["encryption"]     = cmd_encryption,
		[require("settings.engine.keys").COMMAND.RESET_WPM_POSITION] = cmd_reset_wpm_position,
		[require("settings.engine.keys").COMMAND.EDIT_WPM_WIDGET] = cmd_edit_wpm_widget,
		[require("settings.engine.keys").COMMAND.SHOW_TYPING]    = cmd_show_typing,
		[require("settings.engine.keys").COMMAND.SHOW_APPS]      = cmd_show_apps,
		[require("settings.engine.keys").COMMAND.METRICS_SUSPEND] = cmd_metrics_suspend,
		[require("settings.engine.keys").COMMAND.METRICS_RESET_SESSION] = cmd_metrics_reset_session,
		[require("settings.engine.keys").COMMAND.WPM_MENUBAR]    = cmd_wpm_menubar,
		[require("settings.engine.keys").COMMAND.MENUBAR_COLORS] = cmd_menubar_colors,
	}
	-- The restore alone: the maintainer retired the Metrics clear on 2026-09-30.
	-- The Configuration clear still composes the metrics scope owner.
	-- A pause does not refuse it: a pause stops typing, not configuration (EDD-1).
	render_ctx.commands[require("settings.engine.keys").COMMAND.SCOPE_RESTORE] = function()
		if type(ctx.apply_preference_scope) ~= "function" then return false end
		return ctx.apply_preference_scope("metrics", "recommended")
	end

	local menu = ManifestMenu.build("metrics_menu", "Metrics", dyn_handlers, nil, render_ctx, list_providers)

	-- The tick mirrors the switch; the parent has no action, since a row that
	-- opens a submenu is never clicked.
	if root == nil or not metrics_dense(menu, true) then return nil end
	local current_root, current_top, current_section, current_parent = metrics_source(ManifestMenu, "hs")
	if not rawequal(root, current_root) or not rawequal(top, current_top)
		or not rawequal(section, current_section) or not rawequal(parent, current_parent)
		or not metrics_parent_unchanged(parent, fields) then return nil end
	local projected = ManifestMenu.group_row("top_level", "metrics", menu, STATE_GETTERS)
	current_root, current_top, current_section, current_parent = metrics_source(ManifestMenu, "hs")
	if not rawequal(root, current_root) or not rawequal(top, current_top)
		or not rawequal(section, current_section) or not rawequal(parent, current_parent)
		or not metrics_parent_unchanged(parent, fields) then return nil end
	return projected
end

return M
