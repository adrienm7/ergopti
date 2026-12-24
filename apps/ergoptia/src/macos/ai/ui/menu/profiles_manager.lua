--- ai/ui/menu/profiles_manager.lua

--- ==============================================================================
--- MODULE: LLM Profiles Manager
--- DESCRIPTION:
--- Logic for handling prompt strategies. Manages built-in and user-defined 
--- profiles, handles compatibility warnings for reasoning models, and 
--- integrates with the Prompt Editor UI for CRUD operations.
--- ==============================================================================

local M = {}

local notifications = require("core.ui.engine.notifications")
local llm_mod       = require("ai.engine")
local shortcut_ui   = require("shortcuts.ui.menu.utils")
local Logger        = require("core.logger.engine.logger")
local i18n          = require("core.i18n.engine.i18n")
local dialog        = require("core.ui.engine.dialog_util")
local ProfileLabel  = require("ai.ui.menu.profile_label")
local ManifestMenu  = require("menu.engine.manifest_menu")
local RowEntries = require("menu.engine.rows.row_entries")
local AppProfileOverrides = require("ai.engine.policy.app_profile_overrides")
local PreferencesTransaction = require("settings.ui.menu.preferences_transaction")
local TimerScheduler = require("core.events.timer_scheduler")
local ConfigKeys = require("settings.engine.keys")

local LOG = "menu_llm.profiles"

local ok_pe, prompt_editor = pcall(require, "ai.ui.prompt_editor")
if not ok_pe then prompt_editor = nil end

-- Monotone counter to make profile ids unique even when two clones are
-- created within the same second (os.time() resolution = 1s).
local _profile_seq = 0
local editor_tasks = {}

--- Pins deferred editor openings until both callback and native timer settle.
--- @param callback function Existing editor-opening owner.
--- @return table|nil handle Exact scheduler handle.
--- @return boolean accepted Opening was acquired without a synchronous callback.
local function schedule_editor(callback)
	local task = { acquiring = true, authorized = true, callback_done = false }
	editor_tasks[task] = true
	local acquired, handle, accepted = Logger.callback(LOG, "Deferred profile editor acquisition", TimerScheduler.after, 0.1, function()
		if task.acquiring then task.early_callback = true; return end
		if task.authorized then Logger.callback(LOG, "Deferred profile editor", callback) end
		task.callback_done = true
		if task.native_settled then editor_tasks[task] = nil end
	end)
	task.acquiring, task.handle = false, handle
	if acquired and type(handle) == "table" then
		local observed_ok, observed = Logger.callback(LOG, "Profile editor timer observation", TimerScheduler.onSettled, handle, function()
			task.native_settled = true
			if task.callback_done or not task.authorized then editor_tasks[task] = nil end
		end)
		if observed_ok ~= true or observed ~= true then accepted = false end
	else accepted = false end
	if accepted ~= true or task.early_callback then
		task.authorized = false
		if type(handle) ~= "table" or handle.timer == nil or TimerScheduler.cancel(handle) == true then editor_tasks[task] = nil end
		return handle, false
	end
	return handle, true
end

--- Keeps an editor draft retryable until its exact profile mutation commits.
--- Reentrant Save messages never share an in-flight registry transaction, while
--- a refused transaction leaves the same native draft eligible for recovery.
--- @param callback function Existing strict profile save transaction.
--- @return function save Receives one editor payload and returns a literal receipt.
local function retryable_editor_save(callback)
	local saving, committed = false, false
	return function(value)
		if saving or committed then return false end
		saving = true
		local ok, accepted = Logger.callback(LOG, "Profile editor save transaction", callback, value)
		saving = false
		if ok == true and accepted == true then
			committed = true
			return true
		end
		return false
	end
end






-- ================================
-- ================================
-- ======= 1/ Profile Logic =======
-- ================================
-- ================================

--- Synchronizes the internal state of the LLM module with current preferences.
--- @param state table Shared menu state.
--- @return boolean settled
local function sync_profiles(state)
	if type(state) ~= "table" then return false end
	local profiles = type(state.llm_user_profiles) == "table" and state.llm_user_profiles or {}
	local profiles_ok, profiles_result = xpcall(
		llm_mod.set_user_profiles,
		debug.traceback,
		profiles
	)
	if not profiles_ok or profiles_result ~= true then
		Logger.error(LOG, "User-profile runtime synchronization refused: %s.",
			tostring(profiles_result))
		return false
	end
	state.llm_user_profiles = profiles
	local active_ok, active_result = xpcall(
		llm_mod.set_active_profile,
		debug.traceback,
		state.llm_active_profile or "basic"
	)
	if not active_ok or active_result ~= true then
		Logger.error(LOG, "Active-profile runtime synchronization refused: %s.",
			tostring(active_result))
		return false
	end
	return true
end

--- Settles a retained Delete rollback before a sibling profile mutation.
--- @param deps table Global dependencies.
--- @return boolean settled
local function settle_profile_delete_recovery(deps)
	local callback = type(deps) == "table" and deps.settle_profile_delete_recovery or nil
	if callback == nil then return true end
	if type(callback) ~= "function" then
		Logger.error(LOG, "Profile mutation refused because its Delete recovery gate is invalid.")
		return false
	end
	local ok, result = xpcall(callback, debug.traceback)
	if not ok or result ~= true then
		Logger.error(LOG, "Profile mutation refused while Delete rollback remains unsettled: %s.",
			tostring(result))
		return false
	end
	return true
end

--- Settles retained ModelSwitcher compensation before direct profile CRUD that
--- bypasses its setter. This callback must not point back through ProfilesManager.
--- @param deps table Global dependencies.
--- @param switcher_recovery_capability table|nil Opaque settlement-only capability.
--- @return boolean settled
local function settle_profile_switcher_recovery(deps, switcher_recovery_capability)
	local callback = type(deps) == "table" and deps.settle_llm_switcher_recovery or nil
	if callback == nil then return true end
	if type(callback) ~= "function" then
		Logger.error(LOG, "Profile mutation refused because its switcher recovery gate is invalid.")
		return false
	end
	local ok, result = xpcall(
		callback,
		debug.traceback,
		switcher_recovery_capability)
	if not ok or result ~= true then
		Logger.error(LOG, "Profile mutation refused while switcher rollback remains unsettled: %s.",
			tostring(result))
		return false
	end
	return true
end

--- Settles an uncommitted Clone/Create registry candidate before a sibling mutation.
--- @param deps table Global dependencies.
--- @param switcher_recovery_capability table|nil Opaque settlement-only capability.
--- @return boolean settled
local function settle_profile_candidate_recovery(deps, switcher_recovery_capability)
	local callback = type(deps) == "table" and deps.settle_profile_candidate_recovery or nil
	if callback == nil then return true end
	if type(callback) ~= "function" then
		Logger.error(LOG, "Profile mutation refused because its candidate recovery gate is invalid.")
		return false
	end
	local ok, result = xpcall(
		callback,
		debug.traceback,
		switcher_recovery_capability)
	if not ok or result ~= true then
		Logger.error(LOG, "Profile mutation refused while candidate rollback remains unsettled: %s.",
			tostring(result))
		return false
	end
	return true
end

--- Settles an uncommitted edit registry before a sibling mutation.
--- @param deps table Global dependencies.
--- @return boolean settled
local function settle_profile_edit_recovery(deps)
	local callback = type(deps) == "table" and deps.settle_profile_edit_recovery or nil
	if callback == nil then return true end
	if type(callback) ~= "function" then
		Logger.error(LOG, "Profile mutation refused because its edit recovery gate is invalid.")
		return false
	end
	local ok, result = xpcall(callback, debug.traceback)
	if not ok or result ~= true then
		Logger.error(LOG, "Profile mutation refused while edit rollback remains unsettled: %s.",
			tostring(result))
		return false
	end
	return true
end

--- Settles every owner that may still reference the profile registry.
--- @param deps table Global dependencies.
--- @param opts table|nil Optional internal skip controls.
--- @return boolean settled
local function settle_profile_mutation_recovery(deps, opts)
	opts = type(opts) == "table" and opts or {}
	if opts.skip_delete_recovery ~= true
		and not settle_profile_delete_recovery(deps) then
		return false
	end
	if opts.skip_candidate_recovery ~= true
		and not settle_profile_candidate_recovery(deps) then
		return false
	end
	if opts.skip_edit_recovery ~= true
		and not settle_profile_edit_recovery(deps) then
		return false
	end
	return settle_profile_switcher_recovery(deps)
end

--- Activates a profile by id: prefers the injected deps.set_llm_profile path,
--- otherwise mutates state, syncs the engine, persists and rebuilds the menu.
--- Single source of truth for "select this profile" so the built-in rows
--- (single click) and the user-profile submenu share identical behaviour.
--- @param deps table Global dependencies.
--- @param state table Shared menu state.
--- @param pid string Profile id to activate.
--- @param opts table|nil Optional parent-transaction controls.
--- @return boolean committed
--- @return table|nil intent_lease Deferred intent lease from the real owner.
--- @return table|nil recovery_status Exact failed-transition ownership status.
local function select_profile(deps, state, pid, opts)
	opts = type(opts) == "table" and opts or {}
	if not settle_profile_mutation_recovery(deps, opts) then
		return false
	end
	if type(deps.set_llm_profile) ~= "function" then
		Logger.error(LOG, "Profile selection refused because its exact transaction is unavailable.")
		return false, nil, nil
	end
	local ok, result, intent_lease, recovery_status = xpcall(
		deps.set_llm_profile,
		debug.traceback,
		pid,
		opts
	)
	if not ok or result ~= true then
		Logger.error(LOG, "Profile selection refused for '%s': %s.", pid, tostring(result))
		return false, nil, recovery_status
	end
	return true, intent_lease
end

--- A profile the user picks by hand: as on Windows and Linux, it turns the
--- automatic profile off, or the next model change would replace the choice.
--- @param deps table Global dependencies.
--- @param state table Mutable menu state.
--- @param pid string Profile id.
--- @return boolean committed
local function select_manual_profile(deps, state, pid)
	local committed = select_profile(deps, state, pid)
	if committed ~= true or state.llm_auto_profile_for_model ~= true then return committed end
	state.llm_auto_profile_for_model = false
	local saved_ok, saved = xpcall(deps.save_prefs, debug.traceback)
	if not saved_ok or saved ~= true then
		state.llm_auto_profile_for_model = true
		Logger.error(LOG, "The automatic profile could not be switched off after a manual choice: %s.", tostring(saved))
		return false
	end
	Logger.info(LOG, "Automatic profile switched off by the manual choice of '%s'.", pid)
	return true
end

--- Creates the exact registry owner shared by Clone and Create.
--- @param deps table Global dependencies.
--- @return function activate_candidate Candidate activation transaction.
--- @return function settle_recovery Retained candidate rollback gate.
local function make_profile_candidate_owner(deps)
	local state = deps.state
	local recovery_debt = nil

	--- Invokes one strict candidate boundary.
	--- @param label string Boundary label.
	--- @param callback function|nil Boundary callback.
	--- @param ... any Arguments forwarded to callback.
	--- @return boolean settled
	local function invoke_candidate_boundary(label, callback, ...)
		if type(callback) ~= "function" then
			Logger.error(LOG, "%s refused because its callback is unavailable.", label)
			return false
		end
		local ok, result = xpcall(callback, debug.traceback, ...)
		if not ok or result ~= true then
			Logger.error(LOG, "%s refused: %s.", label, tostring(result))
			return false
		end
		return true
	end

	--- Reasserts the exact pre-candidate registry after an external boundary.
	--- The global preference transaction restores state in place and may therefore
	--- mutate the published candidate table during either a failed save or its own
	--- runtime rollback. The detached pre-candidate table remains this owner's
	--- identity and is restored in place before being republished.
	--- @param debt table Mutable candidate rollback ledger.
	--- @param label string Boundary-specific diagnostic label.
	--- @return boolean settled
	local function reassert_candidate_registry(debt, label)
		local restored = PreferencesTransaction.restore_table(
			debt.old_profiles,
			debt.old_profiles_snapshot
		)
		if restored ~= true then
			Logger.error(LOG, "%s refused because the prior registry could not be restored in place.",
				tostring(label))
			return false
		end

		state.llm_user_profiles = debt.old_profiles
		local runtime_ok = invoke_candidate_boundary(
			label,
			llm_mod.set_user_profiles,
			debt.old_profiles
		)
		local post_restore = PreferencesTransaction.restore_table(
			debt.old_profiles,
			debt.old_profiles_snapshot
		)
		state.llm_user_profiles = debt.old_profiles
		if post_restore ~= true then
			Logger.error(LOG, "%s mutated the prior registry beyond in-place recovery.",
				tostring(label))
			return false
		end
		return runtime_ok == true
	end

	--- Restores the exact registry that preceded one uncommitted candidate.
	--- Runtime profile compensation settles first because it may still resolve the
	--- candidate. Every later external boundary is followed by an exact registry
	--- reassertion because PreferencesTransaction can mutate state and runtime in
	--- place while reporting a failed rollback.
	--- @param debt table Mutable candidate rollback ledger.
	--- @param switcher_recovery_capability table|nil Opaque settlement-only capability.
	--- @return boolean settled
	local function restore_candidate(debt, switcher_recovery_capability)
		recovery_debt = debt
		if debt.switcher_pending then
			if not settle_profile_switcher_recovery(
				deps,
				switcher_recovery_capability) then
				Logger.error(LOG,
					"Profile candidate '%s' remains owned by pending runtime compensation.",
					tostring(debt.candidate.id))
				return false
			end
			debt.switcher_pending = false
		end

		local failures = {}
		if not reassert_candidate_registry(debt,
			"Profile candidate registry rollback") then
			failures[#failures + 1] = "runtime registry"
		end

		if #failures == 0 and debt.persistence_pending then
			local saved = invoke_candidate_boundary(
				"Profile candidate preference rollback",
				deps.save_prefs
			)
			if saved then debt.persistence_pending = false end
			if not reassert_candidate_registry(debt,
				"Profile candidate post-preference registry reassertion") then
				failures[#failures + 1] = "post-preference runtime registry"
			end
			if not saved then failures[#failures + 1] = "preferences" end
		end

		if #failures == 0 and debt.menu_pending then
			local menu_ok, menu_result = xpcall(deps.update_menu, debug.traceback)
			if menu_ok and menu_result == true then
				debt.menu_pending = false
			else
				Logger.error(LOG, "Profile candidate menu rollback refused: %s.",
					tostring(menu_result))
				failures[#failures + 1] = "menu"
			end
			if not reassert_candidate_registry(debt,
				"Profile candidate post-menu registry reassertion") then
				failures[#failures + 1] = "post-menu runtime registry"
			end
		end

		if #failures == 0 and not reassert_candidate_registry(debt,
			"Profile candidate final registry reassertion") then
			failures[#failures + 1] = "final runtime registry"
		end
		if #failures > 0 then
			Logger.error(LOG, "Profile candidate rollback remains pending at: %s.",
				table.concat(failures, ", "))
			return false
		end

		debt.registry_pending = false
		recovery_debt = nil
		Logger.info(LOG, "Uncommitted profile candidate '%s' rolled back.",
			tostring(debt.candidate.id))
		return true
	end

	--- Retries retained candidate cleanup before a sibling profile mutation.
	--- @param switcher_recovery_capability table|nil Opaque settlement-only capability.
	--- @return boolean settled
	local function settle_recovery(switcher_recovery_capability)
		if not recovery_debt then return true end
		Logger.warn(LOG, "Retrying retained profile candidate rollback.")
		return restore_candidate(recovery_debt, switcher_recovery_capability)
	end

	--- Publishes and activates one candidate without losing rejected ownership.
	--- @param candidate table Newly constructed profile table.
	--- @return boolean committed
	local function activate_candidate(candidate)
		if type(candidate) ~= "table" or type(candidate.id) ~= "string"
			or candidate.id == "" then
			Logger.error(LOG, "Profile candidate activation refused because its identity is invalid.")
			return false
		end
		if not settle_profile_mutation_recovery(deps) then return false end
		if type(state) ~= "table" then
			Logger.error(LOG, "Profile candidate activation refused because shared state is invalid.")
			return false
		end

		local old_profiles = type(state.llm_user_profiles) == "table"
			and state.llm_user_profiles or {}
		local candidate_profiles = {}
		for _, profile in ipairs(old_profiles) do
			candidate_profiles[#candidate_profiles + 1] = profile
		end
		candidate_profiles[#candidate_profiles + 1] = candidate
		local debt = {
			candidate = candidate,
			candidate_profiles = candidate_profiles,
			menu_pending = false,
			old_profiles = old_profiles,
			old_profiles_snapshot = PreferencesTransaction.clone(old_profiles),
			persistence_pending = false,
			registry_pending = true,
			switcher_pending = false,
		}

		state.llm_user_profiles = candidate_profiles
		if not invoke_candidate_boundary("Profile candidate registry publication",
			llm_mod.set_user_profiles, candidate_profiles) then
			recovery_debt = debt
			restore_candidate(debt)
			return false
		end

		local committed, _, recovery_status = select_profile(
			deps,
			state,
			candidate.id,
			{skip_candidate_recovery = true}
		)
		if committed == true then
			recovery_debt = nil
			return true
		end

		if type(recovery_status) == "table" then
			debt.switcher_pending = recovery_status.recovery_pending == true
			debt.persistence_pending = recovery_status.persistence_touched == true
			debt.menu_pending = recovery_status.menu_touched == true
		end
		recovery_debt = debt
		if debt.switcher_pending then
			Logger.error(LOG,
				"Profile candidate '%s' retained until runtime compensation settles.",
				tostring(candidate.id))
			return false
		end
		restore_candidate(debt)
		return false
	end

	return activate_candidate, settle_recovery, function() return recovery_debt == nil end
end

--- Creates the exact owner for edits of an already-published user profile.
--- The candidate registry remains detached until both Core identities commit;
--- failed opaque setters, persistence, or menu publication retain one retryable
--- compensation debt and fence nested profile/model actions while on-stack.
--- @param deps table Global dependencies.
--- @return function replace_profile Exact edited-registry transaction.
--- @return function settle_recovery Retained edit rollback gate.
local function make_profile_edit_owner(deps)
	local state = deps.state
	local recovery_debt = nil
	local boundary_depth = 0

	local function invoke_edit_boundary(label, callback, ...)
		if type(callback) ~= "function" then
			Logger.error(LOG, "%s refused because its callback is unavailable.", label)
			return false
		end
		boundary_depth = boundary_depth + 1
		local ok, result = xpcall(callback, debug.traceback, ...)
		boundary_depth = math.max(0, boundary_depth - 1)
		if not ok or result ~= true then
			Logger.error(LOG, "%s refused: %s.", label, tostring(result))
			return false
		end
		return true
	end

	local function reassert_edit_predecessor(debt, label)
		local restored = PreferencesTransaction.restore_table(
			debt.old_profiles, debt.old_profiles_snapshot)
		if restored ~= true then
			Logger.error(LOG, "%s could not restore the prior registry in place.", label)
			return false
		end
		state.llm_user_profiles = debt.old_profiles
		state.llm_active_profile = debt.old_active
		local registry_ok = true
		if debt.registry_touched == true then
			registry_ok = invoke_edit_boundary(label .. " registry",
				llm_mod.set_user_profiles, debt.old_profiles)
		end
		local active_ok = true
		if debt.active_touched == true then
			active_ok = invoke_edit_boundary(label .. " active profile",
				llm_mod.set_active_profile, debt.old_active)
		end
		local post_restored = PreferencesTransaction.restore_table(
			debt.old_profiles, debt.old_profiles_snapshot)
		state.llm_user_profiles = debt.old_profiles
		state.llm_active_profile = debt.old_active
		return registry_ok == true and active_ok == true and post_restored == true
	end

	local function restore_edit(debt)
		recovery_debt = debt
		local failures = {}
		if not reassert_edit_predecessor(debt, "Profile edit rollback") then
			failures[#failures + 1] = "runtime identities"
		end
		if #failures == 0 and debt.persistence_touched == true then
			if invoke_edit_boundary("Profile edit preference rollback", deps.save_prefs) then
				debt.persistence_touched = false
			else
				failures[#failures + 1] = "preferences"
			end
			if not reassert_edit_predecessor(debt,
				"Profile edit post-preference rollback") then
				failures[#failures + 1] = "post-preference identities"
			end
		end
		if #failures == 0 and debt.menu_touched == true then
			if invoke_edit_boundary("Profile edit menu rollback", deps.update_menu) then
				debt.menu_touched = false
			else
				failures[#failures + 1] = "menu"
			end
			if not reassert_edit_predecessor(debt,
				"Profile edit post-menu rollback") then
				failures[#failures + 1] = "post-menu identities"
			end
		end
		if #failures > 0 then
			Logger.error(LOG, "Profile edit rollback remains pending at: %s.",
				table.concat(failures, ", "))
			return false
		end
		recovery_debt = nil
		return true
	end

	local function settle_recovery()
		if boundary_depth > 0 then
			Logger.warn(LOG, "Profile edit recovery refused inside an active boundary.")
			return false
		end
		if recovery_debt == nil then return true end
		Logger.warn(LOG, "Retrying retained profile edit rollback.")
		return restore_edit(recovery_debt)
	end

	local function replace_profile(original, updated)
		if boundary_depth > 0 then return false end
		if type(original) ~= "table" or type(updated) ~= "table"
			or type(original.id) ~= "string" or updated.id ~= original.id then
			Logger.error(LOG, "Profile edit refused because its identity changed.")
			return false
		end
		if not settle_recovery() then return false end
		boundary_depth = boundary_depth + 1
		local action_ok, action_result = xpcall(function()
			if not settle_profile_mutation_recovery(
				deps, {skip_edit_recovery = true}) then
				return false
			end
			local old_profiles = type(state.llm_user_profiles) == "table"
				and state.llm_user_profiles or nil
			if old_profiles == nil then return false end
			local candidate_profiles = {}
			local found = false
			for _, profile in ipairs(old_profiles) do
				if profile == original then
					candidate_profiles[#candidate_profiles + 1] = updated
					found = true
				else
					candidate_profiles[#candidate_profiles + 1] = profile
				end
			end
			if not found then return false end

			local debt = {
				old_profiles = old_profiles,
				old_profiles_snapshot = PreferencesTransaction.clone(old_profiles),
				old_active = state.llm_active_profile or "basic",
				registry_touched = true,
				active_touched = false,
				persistence_touched = false,
				menu_touched = false,
			}
			recovery_debt = debt
			if not invoke_edit_boundary("Profile edit registry publication",
				llm_mod.set_user_profiles, candidate_profiles) then
				restore_edit(debt)
				return false
			end
			debt.active_touched = true
			if not invoke_edit_boundary("Profile edit active-profile publication",
				llm_mod.set_active_profile, debt.old_active) then
				restore_edit(debt)
				return false
			end

			state.llm_user_profiles = candidate_profiles
			debt.persistence_touched = true
			if not invoke_edit_boundary("Profile edit preference publication",
				deps.save_prefs) then
				restore_edit(debt)
				return false
			end
			debt.menu_touched = true
			if not invoke_edit_boundary("Profile edit menu publication",
				deps.update_menu) then
				restore_edit(debt)
				return false
			end

			recovery_debt = nil
			return true
		end, debug.traceback)
		boundary_depth = math.max(0, boundary_depth - 1)
		if not action_ok then
			Logger.error(LOG, "Profile edit transaction raised: %s.",
				tostring(action_result))
			if recovery_debt ~= nil then restore_edit(recovery_debt) end
			return false
		end
		return action_result == true
	end

	return replace_profile, settle_recovery, function() return recovery_debt == nil and boundary_depth == 0 end
end

--- Clones a built-in profile into an editable user profile and opens the editor.
--- The built-in profiles in profiles.json ship with the driver and are read-only
--- by design (any local edit would be overwritten on the next update), so cloning
--- into a user profile is the supported way to customise their prompt. Mirrors the
--- AHK twin's LLM_Menu_CloneActiveBuiltinProfile helper.
--- @param deps table Global dependencies.
--- @param state table Shared menu state.
--- @param src table The built-in profile to clone.
--- @param activate_candidate function Exact candidate-registry transaction.
--- @param replace_profile function Exact profile replacement owner.
--- @param is_ready function The existing live native menu admission.
local function clone_builtin_profile(deps, state, src, activate_candidate, replace_profile, is_ready)
	if type(src) ~= "table" then return end
	if not is_ready() or not settle_profile_mutation_recovery(deps)
		or not is_ready() then return false end
	-- Unique id: seq suffix prevents collision when two profiles are cloned
	-- within the same second (os.time() resolution = 1s).
	_profile_seq = _profile_seq + 1
	local copy = {
		id                    = "user_" .. (src.id or "profile") .. "_" .. tostring(os.time()) .. "_" .. _profile_seq,
		label                 = (src.label or src.id) .. " " .. i18n.get("menu.profiles.copy_suffix"),
		system_single         = src.system_single or "",
		system_multi          = src.system_multi or "",
		system_multi_template = src.system_multi_template or "",
		batch                 = src.batch == true,
	}
	if type(activate_candidate) ~= "function" or activate_candidate(copy) ~= true then
		return false
	end
	-- Open the edit dialog immediately so the user lands in the prompt they can
	-- edit, not back in the menu.
	if prompt_editor and type(prompt_editor.open) == "function" then
		local timer_fired = false
		local function open_clone_editor()
			if timer_fired then return false end
			timer_fired = true
			if not is_ready() or not settle_profile_mutation_recovery(deps)
				or not is_ready() then return false end
			local editor_ok, editor_result = Logger.callback(LOG,
				"Cloned-profile editor",
				prompt_editor.open,
				copy,
				-- The page's save runs while paused: a pause stops typing, not
				-- configuration (EDD-1, maintainer decision 2026-11-12).
				retryable_editor_save(function(updated)
				if type(updated) ~= "table" then return false end
				if not settle_profile_mutation_recovery(deps) then return false end
				if type(replace_profile) ~= "function"
					or replace_profile(copy, updated) ~= true then
					return false
				end
				copy = updated
				return true
				end))
			return editor_ok == true and editor_result ~= false
		end
		local _, timer_committed = schedule_editor(open_clone_editor)
		if timer_committed ~= true then return false end
	end
	return true
end

--- Aggregates built-in and user-created profiles into a single list.
--- @param state table Shared menu state.
--- @return table List of all profile definitions.
local function get_all_profiles(state)
	local all = {}
	for _, p in ipairs(llm_mod.BUILTIN_PROFILES or {}) do table.insert(all, p) end
	local user_p = (type(state) == "table" and type(state.llm_user_profiles) == "table") and state.llm_user_profiles or {}
	for _, p in ipairs(user_p) do table.insert(all, p) end
	return all
end

--- Retrieves the human-readable label of the currently selected strategy.
--- @param state table Shared menu state.
--- @return string The display label dynamically formatted.
local function active_profile_label(state)
	local id = type(state) == "table" and state.llm_active_profile or "basic"
	local all = get_all_profiles(state)
	for _, p in ipairs(all) do
		if type(p) == "table" and p.id == id then 
			return ProfileLabel.format(p.label, state.llm_num_predictions) 
		end
	end
	return tostring(id)
end

--- Invokes one required profile-deletion boundary with exact settlement.
--- @param label string Boundary label.
--- @param callback function|nil Boundary callback.
--- @param ... any Arguments forwarded to callback.
--- @return boolean settled
local function invoke_delete_boundary(label, callback, ...)
	if type(callback) ~= "function" then
		Logger.error(LOG, "%s refused because its callback is unavailable.", label)
		return false
	end
	local ok, result = xpcall(callback, debug.traceback, ...)
	if not ok or result ~= true then
		Logger.error(LOG, "%s refused: %s.", label, tostring(result))
		return false
	end
	return true
end

--- Creates the exact multi-owner transaction used by confirmed profile Delete.
--- @param deps table Global dependencies.
--- @return function delete_profile Transaction callback.
local function make_profile_deleter(deps)
	local state = deps.state
	local recovery_debt = nil

	--- Restores a rejected deletion while the shortcut lease fences re-entrant
	--- preference rollback callbacks.
	--- @param debt table Mutable deletion ledger.
	--- @return boolean settled
	local function restore_deletion(debt)
		local failures = {}
		if debt.intent_pending then
			if invoke_delete_boundary("Profile deletion intent cancellation",
				debt.intent_lease and debt.intent_lease.cancel) then
				debt.intent_pending = false
			else
				failures[#failures + 1] = "profile intent"
			end
		end
		state.llm_user_profiles = debt.old_profiles
		if debt.registry_touched then
			if not invoke_delete_boundary("Profile registry runtime rollback",
				llm_mod.set_user_profiles, debt.old_profiles) then
				failures[#failures + 1] = "runtime registry"
			end
		end

		if not invoke_delete_boundary("Profile shortcut native rollback",
			debt.shortcut_lease.restore) then
			failures[#failures + 1] = "shortcut owner"
		end

		if debt.active_published and not select_profile(deps, state, debt.old_active, {
			persist = false,
			update_menu = false,
			record_intent = false,
			skip_delete_recovery = true,
		}) then
			failures[#failures + 1] = "active profile"
		end
		state.llm_active_profile = debt.old_active

		if debt.persistence_touched
			and not invoke_delete_boundary("Profile deletion preference rollback", deps.save_prefs) then
			failures[#failures + 1] = "preferences"
		end

		-- A failed outer preference rollback may restore the last committed deletion
		-- snapshot. Reassert every live boundary while the shortcut fence is held
		state.llm_user_profiles = debt.old_profiles
		if debt.registry_touched then
			if not invoke_delete_boundary("Profile registry rollback reassertion",
				llm_mod.set_user_profiles, debt.old_profiles) then
				failures[#failures + 1] = "runtime registry reassertion"
			end
		end
		if not invoke_delete_boundary("Profile shortcut rollback reassertion",
			debt.shortcut_lease.restore) then
			failures[#failures + 1] = "shortcut reassertion"
		end
		if debt.active_published and not select_profile(deps, state, debt.old_active, {
			persist = false,
			update_menu = false,
			record_intent = false,
			skip_delete_recovery = true,
		}) then
			failures[#failures + 1] = "active profile reassertion"
		end
		state.llm_active_profile = debt.old_active

		if debt.menu_touched then
			local menu_ok, menu_result = xpcall(deps.update_menu, debug.traceback)
			if not menu_ok or menu_result ~= true then
				failures[#failures + 1] = "menu"
			end
		end

		if #failures == 0 and invoke_delete_boundary(
			"Profile shortcut rollback fence release",
			debt.shortcut_lease.finish_rollback) then
			recovery_debt = nil
			return true
		end
		if #failures == 0 then failures[#failures + 1] = "shortcut fence" end
		recovery_debt = debt
		Logger.error(LOG, "Profile deletion rollback remains pending at: %s.",
			table.concat(failures, ", "))
		return false
	end

	--- Retries retained deletion compensation before another destructive action.
	--- @return boolean settled
	local function settle_recovery()
		if not recovery_debt then return true end
		Logger.warn(LOG, "Retrying retained profile deletion rollback.")
		return restore_deletion(recovery_debt)
	end

	--- Deletes one user profile only after every parent boundary commits.
	--- @param profile_id string User profile id.
	--- @return boolean committed
	local function delete_profile(profile_id)
		if not settle_recovery() then return false end
		if not settle_profile_candidate_recovery(deps) then return false end
		if not settle_profile_edit_recovery(deps) then return false end
		if not settle_profile_switcher_recovery(deps) then return false end
		if type(profile_id) ~= "string" or profile_id == "" then return false end
		if type(state.llm_user_profiles) ~= "table" then return false end

		local old_profiles = state.llm_user_profiles
		local kept = {}
		local found = false
		for _, profile in ipairs(old_profiles) do
			if type(profile) == "table" and profile.id == profile_id then
				found = true
			else
				kept[#kept + 1] = profile
			end
		end
		if not found then return false end

		local lease_ok, shortcut_lease = xpcall(
			deps.apply_llm_profile_shortcut,
			debug.traceback,
			profile_id,
			nil,
			nil,
			{defer = true}
		)
		if not lease_ok or type(shortcut_lease) ~= "table"
			or type(shortcut_lease.publish) ~= "function"
			or type(shortcut_lease.commit) ~= "function"
			or type(shortcut_lease.restore) ~= "function"
			or type(shortcut_lease.finish_rollback) ~= "function" then
			Logger.error(LOG, "Profile deletion could not acquire the exact shortcut lease: %s.",
				tostring(shortcut_lease))
			return false
		end

		local debt = {
			active_changed = state.llm_active_profile == profile_id,
			active_published = false,
			intent_lease = nil,
			intent_pending = false,
			menu_touched = false,
			old_active = state.llm_active_profile,
			old_profiles = old_profiles,
			persistence_touched = false,
			registry_touched = false,
			shortcut_lease = shortcut_lease,
		}
		--- Rejects the candidate deletion and runs every acquired compensation.
		--- @param boundary string Boundary that refused.
		--- @return boolean committed Always false.
		local function reject_deletion(boundary)
			Logger.error(LOG, "Profile deletion failed at '%s'; restoring exact prior owners.",
				boundary)
			recovery_debt = debt
			restore_deletion(debt)
			return false
		end

		if debt.active_changed then
			local fallback_ok, intent_lease = select_profile(deps, state, "basic", {
				persist = false,
				update_menu = false,
				defer_intent = true,
				skip_delete_recovery = true,
			})
			debt.active_published = fallback_ok == true
			if fallback_ok ~= true then
				return reject_deletion("active-profile fallback")
			end
			if type(intent_lease) ~= "table"
				or type(intent_lease.commit) ~= "function"
				or type(intent_lease.cancel) ~= "function" then
				return reject_deletion("active-profile intent lease")
			end
			debt.intent_lease = intent_lease
			debt.intent_pending = true
		end
		debt.registry_touched = true
		if not invoke_delete_boundary("Profile registry runtime publication",
			llm_mod.set_user_profiles, kept) then
			return reject_deletion("runtime registry")
		end
		state.llm_user_profiles = kept
		if not invoke_delete_boundary("Profile shortcut preference publication",
			shortcut_lease.publish) then
			return reject_deletion("shortcut preference")
		end
		debt.persistence_touched = true
		if not invoke_delete_boundary("Profile deletion preference commit", deps.save_prefs) then
			return reject_deletion("preferences")
		end
		debt.menu_touched = true
		local menu_ok, menu_result = xpcall(deps.update_menu, debug.traceback)
		if not menu_ok or menu_result ~= true then
			Logger.error(LOG, "Profile deletion menu publication refused: %s.",
				tostring(menu_result))
			return reject_deletion("menu")
		end
		if not invoke_delete_boundary("Profile shortcut native release",
			shortcut_lease.commit) then
			return reject_deletion("shortcut release")
		end
		if debt.intent_pending then
			-- The real model-switch owner issues a pure local lease: after the native
			-- release above there is no remaining operational boundary that can refuse.
			debt.intent_lease.commit()
			debt.intent_pending = false
		end

		recovery_debt = nil
		Logger.info(LOG, "User profile '%s' deleted transactionally.", profile_id)
		return true
	end

	return delete_profile, settle_recovery, function() return recovery_debt == nil end
end





-- ====================================
-- ====================================
-- ======= 2/ Menu Construction =======
-- ====================================
-- ====================================

--- Builds the strategy selection submenu with support for custom profiles.
--- @param deps table Global dependencies.
--- @param models_mgr table Manager reference to handle auto-detection heuristics.
--- @param delete_profile function Exact profile-deletion transaction.
--- @param activate_candidate function Exact profile-candidate transaction.
--- @return table The Hammerspoon menu structure.
local function build_profile_menu(
	deps, models_mgr, delete_profile, activate_candidate, replace_profile)
	local state  = deps.state
	-- A pause stops typing, not configuration (EDD-1): profiles are chosen,
	-- created, cloned, edited and deleted while paused. Only a profile shortcut
	-- waits for resume, because it binds a hotkey. An unreadable pause refuses.
	local function pause_state()
		if type(deps.script_control) ~= "table"
			or type(deps.script_control.is_paused) ~= "function" then return nil end
		local ok, current = pcall(deps.script_control.is_paused)
		if not ok or type(current) ~= "boolean" then return nil end
		return current
	end
	local function create_ready()
		return pause_state() ~= nil
	end


	--- Switches the automatic profile; switched on, the profile follows the
	--- current model at once, as the next model change would.
	local function toggle_auto_profile()
		if not create_ready() or not settle_profile_mutation_recovery(deps) then return false end
		local before = state.llm_auto_profile_for_model == true
		state.llm_auto_profile_for_model = not before
		local saved_ok, saved = xpcall(deps.save_prefs, debug.traceback)
		if not saved_ok or saved ~= true then
			state.llm_auto_profile_for_model = before
			Logger.error(LOG, "The automatic profile switch was not saved: %s.", tostring(saved))
			return false
		end
		if not before and type(deps.apply_recommended_prompt_profile) == "function"
			and deps.apply_recommended_prompt_profile({}) ~= true then
			Logger.warn(LOG, "The automatic profile is on; the recommended profile applies at the next model change.")
		end
		local menu_ok, menu_result = xpcall(deps.update_menu, debug.traceback)
		if not menu_ok then Logger.error(LOG, "Menu refresh after the automatic profile switch failed: %s.", tostring(menu_result)) end
		return true
	end

	local function builtin_rows()
		local rows = {}
		for _, profile in ipairs(llm_mod.BUILTIN_PROFILES or {}) do
			local pid = profile.id

			local info = models_mgr and models_mgr.get_model_info(state.llm_model) or {}
			local is_thinking = info.emojis and info.emojis:find("🧠💭")

			local extra = ""
			if (pid == "basic" or pid == "advanced") and is_thinking then
				extra = i18n.get("menu.profiles.not_recommended")
			end

			local display_label = ProfileLabel.format(profile.label, state.llm_num_predictions)

			-- A single click selects the profile directly — no nested "use this
			-- profile" sub-item. Mirrors the AHK tray where clicking a built-in row
			-- activates it (ui/menu/menu_llm/menu_profiles.ahk). Customising a built-in is
			-- still reachable via the "Clone active profile…" entry further down.
			table.insert(rows, RowEntries.mark({
				label    = display_label .. (profile.description and ("  —  " .. profile.description) or "") .. extra,
				checked  = (state.llm_active_profile == pid) or nil,
				action       = function() return select_manual_profile(deps, state, pid) end,
			}, pid))
		end
		return rows
	end

	local user_profiles
	local function custom_present()
		user_profiles = state.llm_user_profiles or {}
		return type(user_profiles) == "table" and #user_profiles > 0
	end
	local function custom_rows()
		local rows = {}
		for i, profile in ipairs(user_profiles) do
			local pid = profile.id
			local display_label = ProfileLabel.format(profile.label or (i18n.get("menu.profiles.custom_profile_label") .. " " .. i), state.llm_num_predictions)
			local profile_shortcut = type(state.llm_profile_shortcuts) == "table" and state.llm_profile_shortcuts[pid] or nil
			local item = {
				label    = display_label,
				checked  = (state.llm_active_profile == pid) or nil,
			}
			
			-- User profiles get a sub-menu for Editing/Deleting
			local child_commands = {
				[ConfigKeys.COMMAND.LLM_PROFILE_USE] = function() return select_manual_profile(deps, state, pid) end,
				[ConfigKeys.COMMAND.LLM_PROFILE_SHORTCUT] = function()
						-- A shortcut binds a hotkey: it waits for resume.
						if pause_state() ~= false then return false end
						if not settle_profile_mutation_recovery(deps) then return false end
						return shortcut_ui.prompt_shortcut({
							native_presentation_id = "profile_shortcut_dialog",
							message = i18n.get("menu.profiles.shortcut_prompt"),
							current_shortcut = type(state.llm_profile_shortcuts) == "table" and state.llm_profile_shortcuts[pid] or nil,
							default_mods = {"ctrl"},
							on_apply = function(mods, key)
								if not settle_profile_mutation_recovery(deps) then return false end
								if type(deps.apply_llm_profile_shortcut) == "function" then
									return deps.apply_llm_profile_shortcut(pid, mods, key)
								end
								return false
							end,
						})
					end,
				[ConfigKeys.COMMAND.LLM_PROFILE_EDIT] = function()
						if not settle_profile_mutation_recovery(deps) then return false end
						if not prompt_editor or type(prompt_editor.open) ~= "function" then return false end
						local timer_fired = false
						local function open_profile_editor()
							if timer_fired then return false end
							timer_fired = true
							if not settle_profile_mutation_recovery(deps) then return false end
							local editor_ok, editor_result = Logger.callback(LOG,
								"Custom-profile editor",
								prompt_editor.open,
								profile,
								retryable_editor_save(function(updated)
									if type(updated) ~= "table" then return false end
									if not settle_profile_mutation_recovery(deps) then return false end
									if type(replace_profile) ~= "function"
										or replace_profile(profile, updated) ~= true then
										return false
									end
									Logger.callback(LOG, "Custom-profile update notification",
										notifications.notify,
										i18n.get("profiles.updated_title"),
										ProfileLabel.format(updated.label, state.llm_num_predictions),
										"success")
									return true
								end))
							return editor_ok == true and editor_result ~= false
						end
						local _, timer_committed = schedule_editor(open_profile_editor)
						return timer_committed == true
					end,
				[ConfigKeys.COMMAND.LLM_PROFILE_DELETE] = function()
						if not settle_profile_mutation_recovery(deps) then return false end
						local ok_c, choice = pcall(dialog.block_alert,
							string.format(i18n.get("menu.profiles.delete_confirm_title"), display_label),
							i18n.get("menu.profiles.delete_confirm_body"),
							i18n.get("button.delete"), i18n.get("common.cancel"), "critical")

						if ok_c and choice == i18n.get("button.delete") then
							return delete_profile(pid)
						end
						return false
					end,
			}
			local function child_ready()
				if pause_state() == nil then return false end
				local count = 0
				for _, current_profile in ipairs(state.llm_user_profiles or {}) do
					if rawequal(current_profile, profile) then count = count + 1 end
				end
				return count == 1
			end
			item.items = ManifestMenu.template_rows("llm_custom_profile_controls", child_commands, {
				["llm_custom_profile_active"] = function() return state.llm_active_profile == pid end,
				["llm_custom_profile_ready"] = child_ready,
				["llm_custom_profile_shortcut_ready"] = function()
					return pause_state() == false and child_ready()
				end,
			}, {}) or {}
			-- Preserve the native disabled-construction contract: disabled leaves have no action.
			for _, row in ipairs(item.items) do
				if row.disabled then row.action = nil end
			end
			-- A damaged registry entry has no stable key: its row is drawn unmarked
			if type(pid) == "string" and pid ~= "" then RowEntries.mark(item, pid) end
			table.insert(rows, item)
		end
		return rows
	end

	local active_builtin
	local function clone_present()
		active_builtin = nil
		for _, p in ipairs(llm_mod.BUILTIN_PROFILES or {}) do
			if type(p) == "table" and p.id == state.llm_active_profile then
				active_builtin = p
				break
			end
		end
		return active_builtin ~= nil
	end

	local function create_profile()
		if not create_ready() or not settle_profile_mutation_recovery(deps)
			or not create_ready() then return false end
		if not prompt_editor or type(prompt_editor.open) ~= "function" then return false end
		local timer_fired = false
		local function open_create_editor()
			if timer_fired then return false end
			timer_fired = true
			if not create_ready() or not settle_profile_mutation_recovery(deps)
				or not create_ready() then return false end
			local editor_ok, editor_result = Logger.callback(LOG,
				"Profile creation editor",
				prompt_editor.open,
				nil,
				-- The page's save runs while paused (EDD-1).
				retryable_editor_save(function(new_profile)
					if type(new_profile) ~= "table" then return false end
					if not settle_profile_mutation_recovery(deps) then return false end
					if type(activate_candidate) ~= "function"
						or activate_candidate(new_profile) ~= true then
						return false
					end
					Logger.callback(LOG, "Profile creation notification",
						notifications.notify,
						i18n.get("profiles.created_title"),
						ProfileLabel.format(new_profile.label, state.llm_num_predictions),
						"success")
					Logger.info(LOG, string.format("Custom profile %s created.", new_profile.id))
					return true
				end))
			return editor_ok == true and editor_result ~= false
		end
		local _, timer_committed = schedule_editor(open_create_editor)
		if timer_committed ~= true then return false end
		return true
	end

	--- The per-application overrides: map the focused application to the profile in force,
	--- and one row per mapping that clears it. The same rows as Windows. Each change is
	--- one acknowledged setting transaction, like every other AI preference.
	local function app_override_rows()
		local overrides = AppProfileOverrides.decode(state.llm_app_profile_overrides)
		if overrides == nil then
			Logger.error(LOG, "The stored application profile overrides are unreadable; the rows are withheld.")
			return {}
		end
		local function commit(candidate)
			local payload = AppProfileOverrides.encode(candidate)
			if payload == nil or type(deps.apply_setting_transaction) ~= "function" then return false end
			if not settle_profile_mutation_recovery(deps) then return false end
			return deps.apply_setting_transaction({
				key = "llm_app_profile_overrides", value = payload,
				runtime_fn = "set_llm_app_profile_overrides", publish_setting = false,
			}) == true
		end
		local clear_rows = {}
		for _, entry in ipairs(AppProfileOverrides.rows(overrides)) do
			local profile = llm_mod.find_profile(entry.profile)
			clear_rows[#clear_rows + 1] = {
				label = entry.app .. "  →  " .. (profile
					and ProfileLabel.format(profile.label or entry.profile, state.llm_num_predictions) or entry.profile),
				action = function()
					return commit(AppProfileOverrides.without(overrides, entry.app))
				end,
			}
		end
		return ManifestMenu.template_rows("llm_profile_app_override_frame", {
			[ConfigKeys.COMMAND.LLM_PROFILE_OVERRIDE_ACTIVE_APP] = function()
				if not create_ready() then return false end
				-- Read at click time: the focus engine is not needed to draw the menu
				local focused = require("ai.engine.prediction.app_filter").focused_app_id()
				local candidate = AppProfileOverrides.with(overrides, focused, state.llm_active_profile)
				if candidate == nil then return false end
				return commit(candidate)
			end,
		}, {
			["llm_profile_overrides_present"] = function() return #clear_rows > 0 end,
		}, {
			["llm_profile_override_rows"] = function() return clear_rows end,
		}) or {}
	end

	local rows = ManifestMenu.template_rows("llm_profile_lua_frame", {
		[ConfigKeys.COMMAND.LLM_PROFILE_AUTO_DETECT] = toggle_auto_profile,
		[ConfigKeys.COMMAND.LLM_PROFILE_CLONE] = function()
			return clone_builtin_profile(
				deps, state, active_builtin, activate_candidate, replace_profile, create_ready)
		end,
		[ConfigKeys.COMMAND.LLM_PROFILE_CREATE] = create_profile,
	}, {
		["llm_profile_auto_detect_checked"] = function() return state.llm_auto_profile_for_model == true end,
		["llm_profile_custom_present"] = custom_present,
		["llm_profile_clone_present"] = clone_present,
		["llm_profile_create_ready"] = create_ready,
		["llm_profile_clone_ready"] = create_ready,
	}, {
		["llm_profile_builtin_rows"] = builtin_rows,
		["llm_profile_custom_rows"] = custom_rows,
	})
	if not rows then return {} end
	-- The per-application overrides end the submenu, as on Windows.
	local override_rows = ManifestMenu.template_rows("llm_profile_lua_app_overrides", {}, {}, {
		["llm_profile_app_overrides"] = app_override_rows,
	})
	if not override_rows then return {} end
	for _, row in ipairs(override_rows) do rows[#rows + 1] = row end
	return ManifestMenu.render_rows(rows, "llm_profile")
end





-- =============================
-- =============================
-- ======= 3/ Public API =======
-- =============================
-- =============================

--- Instantiates the profiles manager.
--- @param deps table Global dependencies.
--- @param models_mgr table Manager reference to handle auto-detection heuristics.
--- @return table The profiles manager instance.
function M.new(deps, models_mgr)
	if sync_profiles(deps.state) ~= true then
		Logger.error(LOG, "Initial user-profile runtime synchronization did not commit.")
		return nil
	end
	local obj = { deps = deps }
	local activate_candidate, settle_candidate_recovery, candidate_idle = make_profile_candidate_owner(deps)
	local replace_profile, settle_edit_recovery, edit_idle = make_profile_edit_owner(deps)
	local delete_profile, settle_delete_recovery, delete_idle = make_profile_deleter(deps)
	function obj.scope_idle()
		return next(editor_tasks) == nil and candidate_idle() and edit_idle() and delete_idle()
			and (prompt_editor == nil or prompt_editor.scope_idle() == true)
	end
	deps.settle_profile_candidate_recovery = settle_candidate_recovery
	deps.settle_profile_edit_recovery = settle_edit_recovery
	deps.settle_profile_delete_recovery = settle_delete_recovery

	--- Returns the main menu entry for Strategy selection.
	function obj.get_menu_item()
		local label = active_profile_label(deps.state)
		
		local info = models_mgr and models_mgr.get_model_info(deps.state.llm_model) or {}
		local is_thinking = info.emojis and info.emojis:find("🧠💭")
		local warning = (is_thinking and (deps.state.llm_active_profile == "basic" or deps.state.llm_active_profile == "advanced")) and "  ⚠️" or ""

		return {
			label = string.format(i18n.get("menu.profiles.profile_label_prefix"), label) .. warning,
			menu  = build_profile_menu(
				deps, models_mgr, delete_profile, activate_candidate, replace_profile)
		}
	end

	return obj
end

return M
