--- shortcuts/engine/init.lua

--- ==============================================================================
--- MODULE: Shortcuts Core
--- DESCRIPTION:
--- Orchestrates the entire shortcuts subsystem by grouping standard text/system 
--- utilities and the script lifecycle controls (pause, reload).
---
--- FEATURES & RATIONALE:
--- 1. Subsystem Delegation: Isolates standard utility shortcuts from panic buttons.
--- 2. Single API Surface: Exposes a unified set of controls to the UI Menu.
--- ==============================================================================

local hs = hs

local Bindings          = require("shortcuts.engine.bindings")
local LayerWheel        = require("shortcuts.engine.layer_wheel")
local ScriptControl     = require("shortcuts.engine.script_control")
require("shortcuts.engine.timed_pause_owner").install(ScriptControl)
local KeyboardShortcuts = require("shortcuts.engine.keyboard_shortcuts")
local GestureActions    = require("gestures.engine.actions")
local HotkeyRegistrar   = require("platform.input.hotkey_registrar")
local StartupTransaction = require("core.lifecycle.engine.startup_transaction")
local Logger             = require("core.logger.engine.logger")
local Manifest           = require("menu.engine.manifest_reader")
local ChordCatalogue     = require("keyboard.engine.layers.script_chord_catalogue")
local ConfigKeys = require("settings._generated.keys")

local M = {}

local LOG = "shortcuts"
local SHORTCUT_ACTION_PARENT = "shortcut_bindings"
local DEFAULT_BINDING_PAUSE_CLAIM = "feature_toggle"
local REBIND_RECOVERY_CLAIM = "layout_rebind_recovery"
local binding_pause_claims = {}
local binding_lifecycle_epoch = 0
-- The user switched the layer ON during a ScriptControl pause: resume starts it.
local binding_resume_intent = false
local binding_start_attempt = nil

--- Invalidates every in-flight aggregate start/resume transaction.
local function invalidate_binding_lifecycle()
	binding_lifecycle_epoch = binding_lifecycle_epoch + 1
end

--- Tells the sequences that the Shortcuts switch, and not a pause, was turned.
--- @param claim string Stable claim identity.
--- @param on boolean
local function tell_feature_switch(claim, on)
	local sequences = claim == DEFAULT_BINDING_PAUSE_CLAIM and package.loaded["shortcuts.engine.sequences"]
	if sequences then sequences.set_feature(on) end
end

--- Publishes one admission-authoritative pause claim.
--- @param claim string Stable claim identity.
local function add_binding_pause_claim(claim)
	binding_pause_claims[claim] = true
	tell_feature_switch(claim, false)
	invalidate_binding_lifecycle()
end

--- Normalizes one parent lifecycle claim.
--- @param parent string|nil Stable pause parent.
--- @return string claim
local function binding_pause_claim(parent)
	return type(parent) == "string" and parent ~= ""
		and parent or DEFAULT_BINDING_PAUSE_CLAIM
end

--- @return boolean claimed
local function binding_pause_claimed()
	return next(binding_pause_claims) ~= nil
end

local function binding_external_pause_claimed()
	for claim in pairs(binding_pause_claims) do
		if claim ~= REBIND_RECOVERY_CLAIM then return true end
	end
	return false
end

local function release_rebind_recovery_claim()
	if binding_pause_claims[REBIND_RECOVERY_CLAIM] == true then
		binding_pause_claims[REBIND_RECOVERY_CLAIM] = nil
		invalidate_binding_lifecycle()
		return true
	end
	return false
end

--- Opens the action scope shared by static and configurable shortcuts.
--- @return boolean committed
local function resume_shortcut_actions()
	return GestureActions.resume_after_cleanup(SHORTCUT_ACTION_PARENT)
end

--- Fences and joins only shortcut-origin gesture-catalogue actions.
--- @return boolean settled
local function pause_shortcut_actions()
	return GestureActions.force_cleanup(SHORTCUT_ACTION_PARENT)
end

-- One live fence covers every adapter-owned native hotkey, including UI
-- shortcuts that are intentionally kept registered while the bindings layer is
-- stopped. The callback resolves ScriptControl at delivery time, so a pause or
-- resume takes effect without a fragile rebind sweep.
HotkeyRegistrar.set_delivery_guard(function()
	return ScriptControl.is_paused() ~= true
end)





-- ================================
-- ================================
-- ======= 1/ Default State =======
-- ================================
-- ================================

-- The script chords of an empty configuration: every slot on its preset and
-- the switch on (keyboard/engine/layers/script_chord_catalogue.lua).
local _script_chord_defaults, _script_chords_on = ChordCatalogue.defaults()

M.DEFAULT_STATE = {
	shortcuts                = Manifest.default_for(ConfigKeys.KEY.SHORTCUTS_ENABLED),
	script_control_enabled   = _script_chords_on,
	script_control_shortcuts = _script_chord_defaults,
	chatgpt_url              = Bindings.DEFAULT_CHATGPT_URL,
}





-- ========================================
-- ========================================
-- ======= 2/ Base API & Forwarding =======
-- ========================================
-- ========================================

-- Proxy Bindings Methods
M.DEFAULT_CHATGPT_URL    = Bindings.DEFAULT_CHATGPT_URL
M.list_shortcuts         = Bindings.list_shortcuts
M.enable                 = Bindings.enable
M.disable                = Bindings.disable
M.is_enabled             = Bindings.is_enabled
M.is_bound               = Bindings.is_bound
M.set_wrap_pairs_getter  = Bindings.set_wrap_pairs_getter
M.set_chatgpt_url        = Bindings.set_chatgpt_url
M.get_chatgpt_url        = Bindings.get_chatgpt_url

-- The navigation layer's wheel is no shortcut: the Shortcuts switch
-- (pause_bindings) leaves it bound, ScriptControl pauses it as its own step.
M.pause_layer_wheel      = LayerWheel.pause
M.resume_layer_wheel     = LayerWheel.resume
M.is_layer_wheel_bound   = LayerWheel.is_bound

-- Proxy Script Control Methods
M.ACTIONS               = ScriptControl.ACTIONS
M.ACTION_LABELS         = ScriptControl.ACTION_LABELS
M.start_script_control  = ScriptControl.start
M.stop_script_control   = ScriptControl.stop
M.is_paused             = ScriptControl.is_paused
M.is_pause_wanted       = ScriptControl.is_pause_wanted
M.pause_all             = ScriptControl.pause_all
M.pause_chords_text     = ScriptControl.pause_chords_text
M.hold_pause_chords     = ScriptControl.hold_pause_chords
M.release_pause_chords  = ScriptControl.release_pause_chords
M.is_pause_transition_pending = ScriptControl.is_pause_transition_pending
M.get_pause_epoch       = ScriptControl.get_pause_epoch
M.register_pause_owner  = ScriptControl.register_pause_owner
M.PAUSE_OWNER_IDS       = ScriptControl.PAUSE_OWNER_IDS
M.set_shortcut_action   = ScriptControl.set_shortcut_action
M.get_shortcut_actions  = ScriptControl.get_shortcut_actions
M.set_script_chords_enabled = ScriptControl.set_chords_enabled
M.script_chords_enabled = ScriptControl.chords_enabled
M.script_chord_slots    = ScriptControl.slots
M.script_chord_runs     = ScriptControl.slot_runs
M.script_chord_hint_slot = ScriptControl.hint_slot
M.script_chord_holder   = ScriptControl.chord_holder
M.karabiner_script_chords = ScriptControl.karabiner_chords
M.SCRIPT_BINDING_PREFIX = ScriptControl.BINDING_PREFIX
M.set_on_pause_change   = ScriptControl.set_on_pause_change
M.set_extras            = ScriptControl.set_extras
M.toggle_script_control = ScriptControl.toggle

-- Proxy Keyboard Shortcuts Methods
M.start_keyboard_shortcuts = KeyboardShortcuts.start
M.stop_keyboard_shortcuts  = KeyboardShortcuts.stop
M.set_keyboard_action      = KeyboardShortcuts.set_action
M.get_keyboard_action      = KeyboardShortcuts.get_action
M.get_keyboard_slot_label  = KeyboardShortcuts.get_slot_label
M.get_keyboard_slot_chord  = KeyboardShortcuts.get_slot_chord
M.get_keyboard_assignments = KeyboardShortcuts.get_assignments
M.get_keyboard_slot_groups = function() return KeyboardShortcuts.SLOT_GROUPS end
M.get_keyboard_group_label = KeyboardShortcuts.get_keyboard_group_label
M.get_keyboard_group_modifiers_label = KeyboardShortcuts.get_keyboard_group_modifiers_label
M.available_keyboard_slots = KeyboardShortcuts.available_slots
M.assigned_keyboard_slots  = KeyboardShortcuts.assigned_slots
M.keyboard_binding_id      = KeyboardShortcuts.binding_id
M.configure_star_slot      = KeyboardShortcuts.configure_star_slot

--- Stops independent shortcut children without letting one refusal hide its sibling.
--- @param steps table[] Ordered `{name, stop}` descriptors.
--- @return boolean settled True only when every child returned exact true.
local function stop_children(steps)
	local settled = true
	for _, step in ipairs(steps) do
		local ok, result_or_err = xpcall(step.stop, debug.traceback)
		if not ok or result_or_err ~= true then
			settled = false
			Logger.error(LOG, "Shortcut child '%s' stop did not settle: %s.",
				step.name, tostring(result_or_err))
		end
	end
	return settled
end

--- Starts all user-facing shortcut children while guarding every native
--- boundary with one exact transaction identity and claim epoch. A hotkey
--- factory may synchronously re-enter pause_bindings(); its claim must fence the
--- outer transaction before another child can be published.
--- @param steps table[] Ordered StartupTransaction descriptors.
--- @return boolean committed
local function run_binding_start_transaction(steps)
	if binding_pause_claimed() or binding_start_attempt ~= nil then return false end
	local attempt = { epoch = binding_lifecycle_epoch }
	binding_start_attempt = attempt

	local function attempt_is_current()
		return binding_start_attempt == attempt
			and binding_lifecycle_epoch == attempt.epoch
			and not binding_pause_claimed()
	end

	local guarded = {}
	for _, step in ipairs(steps) do
		local descriptor = step
		guarded[#guarded + 1] = {
			name = descriptor.name,
			stop = descriptor.stop,
			start = function()
				if not attempt_is_current() then return false end
				local result = descriptor.start(attempt_is_current)
				if result ~= true then return result end
				if not attempt_is_current() then return false end
				return true
			end,
		}
	end

	local committed = StartupTransaction.run(guarded)
	local still_current = attempt_is_current()
	if binding_start_attempt == attempt then binding_start_attempt = nil end
	if committed == true and still_current then return true end

	-- StartupTransaction already compensates every ordinary refusal, including
	-- the faulting child. This branch protects the final publication boundary if
	-- a future transaction implementation returns true after losing our epoch.
	if committed == true then
		for index = #steps, 1, -1 do
			local ok, result_or_err = xpcall(steps[index].stop, debug.traceback)
			if not ok or result_or_err ~= true then
				Logger.error(LOG, "Shortcut final-boundary rollback for '%s' did not settle: %s.",
					steps[index].name, tostring(result_or_err))
			end
		end
	end
	return false
end

--- Opens a child-local pause fence only inside the aggregate attempt identity.
--- @param child table
--- @param attempt_is_current function
--- @return boolean committed
local function start_after_aggregate_shutdown(child, attempt_is_current)
	if not attempt_is_current() then return false end
	if type(child.release_pause_admission) == "function"
		and child.release_pause_admission() ~= true then
		return false
	end
	if not attempt_is_current() then return false end
	return child.start()
end

--- Retries a failed layout replacement without touching action scopes or
--- subsystem-level state such as keep-awake.
local function recover_layout_rebind()
	if binding_external_pause_claimed() then return false end
	local owned_recovery = release_rebind_recovery_claim()
	local committed = run_binding_start_transaction({
		{
			name = "bindings_rebind_recovery",
			start = Bindings.resume_hotkeys_after_pause or Bindings.resume_after_pause,
			stop = Bindings.pause_hotkeys_only or Bindings.pause or Bindings.stop,
		},
		{
			name = "keyboard_shortcuts_rebind_recovery",
			-- The transaction hands every start its attempt guard. Passed straight
			-- through, that function reached resume_after_pause() as its config
			-- candidate, which start() refuses as malformed: every recovery after a
			-- refused rebind failed and left every shortcut dead (2026-10-28).
			start = function()
				return (KeyboardShortcuts.resume_after_pause or KeyboardShortcuts.start)()
			end,
			stop = KeyboardShortcuts.pause or KeyboardShortcuts.stop,
		},
	})
	if committed ~= true and owned_recovery then
		add_binding_pause_claim(REBIND_RECOVERY_CLAIM)
	end
	return committed
end

--- Starts the double-tap and chord-sequence shortcuts (ADR 013). A
--- configuration that cannot be read is logged and leaves them unbound; the
--- other shortcuts go on, so the transaction still commits.
--- @return boolean started Always true: the child owns no native resource.
local function start_sequences()
	local Sequences = require("shortcuts.engine.sequences")
	Sequences.stop()
	local started, refusal = pcall(Sequences.start, {
		execute = function(action, binding) return require("gestures.engine.actions").execute_single(action, binding) end,
		press = function(key, modifiers) return require("platform.input.text_sender").pressKey(key, modifiers) end,
		notify = function(title, message) return require("core.ui.engine.notifications").notify(title, message) end,
		app = function()
			local front = require("platform.focus.running_application").frontmost()
			return front and front:bundleID() or nil
		end,
		active = function() return Bindings.is_started() end,
		action_label = function(action) return require("gestures.engine.actions").get_label(action) end,
	})
	if not started then
		require("core.logger.engine.logger").error(LOG, "Shortcut sequences not started: %s", tostring(refusal))
	end
	return true
end

--- Stops the double-tap and chord-sequence shortcuts.
--- @return boolean settled
function M.stop_sequences()
	require("shortcuts.engine.sequences").stop()
	return true
end

--- Starts the user-facing shortcut layer: the static Bindings AND the
--- configurable keyboard shortcuts. Symmetric with stop() and resume_bindings()
--- — both manage KeyboardShortcuts, so the initial start must too (otherwise the
--- configurable Cmd/Ctrl/Option shortcuts stay dead until the first pause/resume).
--- ScriptControl has its own dedicated start/stop (start_script_control) so its
--- pause/quit/reload tap survives a bindings toggle. The navigation layer's
--- wheel starts here too, but no Shortcuts switch pauses it afterwards.
--- @return boolean committed True only when every child start committed.
function M.start()
	if binding_external_pause_claimed() then return false end
	local recovering_rebind = release_rebind_recovery_claim()
	local committed = run_binding_start_transaction({
		{name = "shortcut_action_scope", start = resume_shortcut_actions,
			stop = pause_shortcut_actions},
		{name = "bindings", start = function(attempt_is_current)
			return start_after_aggregate_shutdown(Bindings, attempt_is_current)
		end, stop = Bindings.stop},
		{name = "keyboard_shortcuts", start = function(attempt_is_current)
			return start_after_aggregate_shutdown(KeyboardShortcuts, attempt_is_current)
		end, stop = KeyboardShortcuts.stop},
		{name = "layer_wheel", start = function() return LayerWheel.start() end,
			stop = LayerWheel.stop},
		{name = "shortcut_sequences", start = start_sequences,
			stop = M.stop_sequences},
	})
	if committed ~= true and recovering_rebind then
		add_binding_pause_claim(REBIND_RECOVERY_CLAIM)
	end
	return committed
end

--- Stops every shortcut child, including the independent script-control tap.
--- @return boolean settled True only when every child cleanup committed.
function M.stop()
	invalidate_binding_lifecycle()
	local settled = stop_children({
		{name = "shortcut_action_scope", stop = pause_shortcut_actions},
		{name = "bindings", stop = Bindings.stop},
		{name = "script_control", stop = ScriptControl.stop},
		{name = "keyboard_shortcuts", stop = KeyboardShortcuts.stop},
		{name = "layer_wheel", stop = LayerWheel.stop},
		{name = "shortcut_sequences", stop = M.stop_sequences},
	})
	return settled
end

--- Stops only the user-facing bindings and keyboard shortcuts, leaving the
--- script-control eventtap alive so AltGr+Enter/Escape/Backspace can still
--- un-pause the script. Called by pause_all() in script_control.lua instead
--- of stop() which would also kill the script-control tap itself. The
--- navigation layer's wheel is no shortcut and stays bound: ScriptControl pauses
--- it through pause_layer_wheel().
--- @return boolean settled True only when both user-facing children stopped.
function M.pause_bindings(parent)
	add_binding_pause_claim(binding_pause_claim(parent))
	return stop_children({
		{name = "shortcut_action_scope", stop = pause_shortcut_actions},
		{name = "bindings", stop = Bindings.pause or Bindings.stop},
		{name = "keyboard_shortcuts",
			stop = KeyboardShortcuts.pause or KeyboardShortcuts.stop},
	})
end

--- Releases one lifecycle claim without starting any shortcut child.
--- ScriptControl uses this inverse when its PAUSE snapshot found the feature
--- already OFF: the global fence must still exist while paused, but releasing it
--- may not manufacture an ON intent that the user never had.
--- @param parent string|nil Stable pause parent.
--- @return boolean committed
function M.release_bindings_pause_claim(parent)
	local claim = binding_pause_claim(parent)
	if binding_pause_claims[claim] == true then
		binding_pause_claims[claim] = nil
		tell_feature_switch(claim, true)
		invalidate_binding_lifecycle()
	end
	return true
end

--- Records the feature switch while another owner (the ScriptControl pause)
--- fences the layer. A pause stops typing, not configuration (EDD-1): OFF
--- publishes the feature claim, ON drops it and records the intent that
--- resume_bindings_after_pause() starts the layer; nothing binds under the fence.
--- @param enabled boolean Requested feature posture.
--- @return boolean committed
function M.set_feature_intent_under_pause(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Shortcut switch under pause refused: the posture must be a boolean.")
		return false
	end
	local fenced = false
	for claim in pairs(binding_pause_claims) do
		if claim ~= REBIND_RECOVERY_CLAIM and claim ~= DEFAULT_BINDING_PAUSE_CLAIM then fenced = true end
	end
	if not fenced then
		Logger.error(LOG, "Shortcut switch under pause refused: no pause fences the layer.")
		return false
	end
	if enabled then
		binding_resume_intent = true
		return M.release_bindings_pause_claim(DEFAULT_BINDING_PAUSE_CLAIM)
	end
	binding_resume_intent = false
	return M.pause_bindings(DEFAULT_BINDING_PAUSE_CLAIM)
end

--- ScriptControl's resume inverse when its PAUSE snapshot found the layer OFF:
--- releases the parent's claim, and starts the layer only when the user
--- switched it ON during the pause and no feature claim came back since.
--- @param parent string|nil Stable pause parent.
--- @return boolean committed
function M.resume_bindings_after_pause(parent)
	local intent = binding_resume_intent
	binding_resume_intent = false
	if intent and binding_pause_claims[DEFAULT_BINDING_PAUSE_CLAIM] ~= true then
		return M.resume_bindings(parent)
	end
	return M.release_bindings_pause_claim(parent)
end

--- Restores user-facing bindings after a pause. Symmetric to pause_bindings().
--- @return boolean committed True only when both child starts committed.
function M.resume_bindings(parent, candidate, keyboard_claims)
	local claim = binding_pause_claim(parent)
	local owned_claim = binding_pause_claims[claim] == true
	M.release_bindings_pause_claim(claim)
	if binding_external_pause_claimed() then
		local settled = stop_children({
			{name = "shortcut_action_scope", stop = pause_shortcut_actions},
			{name = "bindings", stop = Bindings.pause or Bindings.stop},
			{name = "keyboard_shortcuts",
				stop = KeyboardShortcuts.pause or KeyboardShortcuts.stop},
		})
		if claim == DEFAULT_BINDING_PAUSE_CLAIM then
			-- A user-facing ON transition behind ScriptControl PAUSE must not
			-- publish success while every native child remains fenced. Preserve the
			-- feature claim so the menu transaction rolls its desired state back.
			add_binding_pause_claim(claim)
			return false
		end
		return settled
	end
	local recovering_rebind = release_rebind_recovery_claim()
	local committed
	committed = run_binding_start_transaction({
		{name = "shortcut_action_scope", start = resume_shortcut_actions,
			stop = pause_shortcut_actions},
		{
			name = "bindings",
			start = function(attempt_is_current)
				if recovering_rebind then
					if not attempt_is_current() then return false end
					local resume = Bindings.resume_rebind_after_pause
						or Bindings.resume_after_pause or Bindings.start
					local committed = resume()
					if committed ~= true or not attempt_is_current() then return false end
					return true
				end
				return (Bindings.resume_after_pause or Bindings.start)(candidate ~= nil)
			end,
			stop = Bindings.pause or Bindings.stop,
		},
		{
			name = "keyboard_shortcuts",
			start = function()
				return (KeyboardShortcuts.resume_after_pause or KeyboardShortcuts.start)(candidate, keyboard_claims)
			end,
			stop = KeyboardShortcuts.pause or KeyboardShortcuts.stop,
		},
	})
	if committed ~= true and owned_claim then add_binding_pause_claim(claim) end
	if committed ~= true and recovering_rebind then
		add_binding_pause_claim(REBIND_RECOVERY_CLAIM)
	end
	return committed
end

--- Re-arms the layout-dependent hotkeys after a keyboard-layout change, so they
--- track the new physical key positions (hs.hotkey.bind resolves key names to
--- scancodes at bind time).
--- Unlike the pause_bindings()/resume_bindings() pair, this NEVER changes whether
--- the layer is running: it is a no-op when the bindings are stopped. That pair is
--- a symmetric round-trip only when the layer was ON to begin with — used here it
--- silently re-enabled every shortcut the user had switched off from the menu on
--- each layout change, while the tray checkbox still displayed OFF. A caller that
--- merely wants to rebind must not be able to resurrect a layer the user turned
--- off, so the running/stopped decision stays exclusively with the menu and with
--- script_control (which snapshots the state before pausing).
--- @return boolean True when the layer was running and was actually re-armed.
function M.rebind_for_layout()
	if binding_external_pause_claimed() then return false end
	if binding_pause_claims[REBIND_RECOVERY_CLAIM] == true then
		return recover_layout_rebind()
	end
	if not Bindings.is_started() then return false end
	-- Break before make across BOTH children: every old-layout registration is
	-- released before the first new-layout one. A configurable chord still bound
	-- at its old physical key can hold the very keycode a static chord resolves
	-- to in the new layout: on 2026-10-28 Ctrl+. (Ergopti '.', keycode 5) was
	-- still registered when Ctrl+G resolved to keycode 5, and macOS refused it.
	local committed = run_binding_start_transaction({
		{
			name = "keyboard_shortcuts_release",
			start = function() return KeyboardShortcuts.stop() end,
			stop = KeyboardShortcuts.pause or KeyboardShortcuts.stop,
		},
		{
			name = "bindings_rebind",
			start = function() return Bindings.rebind() end,
			stop = Bindings.pause_hotkeys_only or Bindings.pause or Bindings.stop,
		},
		{
			name = "keyboard_shortcuts_rebind",
			start = function() return KeyboardShortcuts.start() end,
			stop = KeyboardShortcuts.pause or KeyboardShortcuts.stop,
		},
	})
	if committed ~= true
		and binding_pause_claims[REBIND_RECOVERY_CLAIM] ~= true then
		add_binding_pause_claim(REBIND_RECOVERY_CLAIM)
	end
	return committed
end

--- Returns true when the binding layer is active (started and not stopped).
--- @return boolean
function M.is_bindings_started()
	return Bindings.is_started()
		or (binding_pause_claims[REBIND_RECOVERY_CLAIM] == true
			and not binding_external_pause_claimed())
end

--- Reports child cleanup debt independently from the user-facing ON/OFF state.
--- @return boolean pending
function M.has_bindings_pause_debt()
	if binding_pause_claims[REBIND_RECOVERY_CLAIM] == true then return true end
	if type(Bindings.has_pause_debt) ~= "function" then return false end
	-- Preserve the exact child contract. ScriptControl must reject nil and catch
	-- throws as ambiguous ownership instead of normalizing them to "no debt".
	return Bindings.has_pause_debt()
end

return M
