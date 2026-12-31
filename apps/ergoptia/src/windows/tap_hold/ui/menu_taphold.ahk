; tap_hold/ui/menu_taphold.ahk

; ==============================================================================
; MODULE: Tray Menu / Tap-Hold Submenu
; DESCRIPTION:
; Builds the Tap-Hold category: per-key tap and hold pickers, reset/disable-all actions and the closure factory classes that bind a key id to a menu callback.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================

#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\core\text\engine\number.ahk
#Include %A_LineFile%\..\..\..\core\lifecycle\engine\value_check.ahk




; Build the TapHolds submenu — one entry per physical key, each with a
; tap row and a hold row that both open the shared action picker (the same
; window as the gesture and shortcut pickers), as on macOS and Linux.
;
; Render shape:
;
;   ☰ Tap-Hold
;     ↳ ✓ Activer les tap-holds        [the TapHolds master gate]
;     ↳ ---
;     ↳ ↺ Restaurer les valeurs conseillées
;     ↳ ✕ Tout effacer (comportement du système)
;     ↳ ---
;     ↳ — Main gauche — Tap / Hold —   [manifest header]
;     ↳ Tab  :  Alt-Tab / Alt          [checkmark when configured]
;       ↳ Rien (désactiver)
;       ↳ ---
;       ↳ Tap  → "Alt-Tab"             [opens modal action picker GUI]
;       ↳ Hold → "Alt"                 [opens the action picker on the hold options]
;     ↳ …                              [down to Space]
;     ↳ ---
;     ↳ — Main droite — Tap / Hold —   [manifest header]
;     ↳ AltGr  :  Tab / AltGr
;     ↳ Ctrl droite, then Copilot and Menu (their place on the keyboard), …
;       ↳ (Copilot only) why a keyboard that releases the key at once only taps
;
; Which key goes under which hand is the shared key catalogue's
; ([tap_hold.catalog], read by TapHoldKeyDefs); the headers and the separator
; between the hands are the manifest's.
;
; Tap picker: full GESTURE_ACTIONS list in the searchable modal GUI (ShowActionPicker).
; Hold picker: the same window on the hold options of _TH_HoldOptions (the
; modifiers, their combinations and the nav layer; its « none » row clears it).
; Both pickers persist immediately via WriteTapHoldTap / TapHoldSetHold and
; follow the change live and rebuild the menu; a refused hold keeps its picker open.
_BuildTapHoldsSubmenu(TargetMenu := unset) {
	Commands := _TH_ScopeCommands()
	Getters := Map("tapholds_enabled", () => IsCategoryGated("TapHolds"))
	ListProviders := Map(
		"tap_hold_global_delay", (*) => _TH_GlobalDelayRows(),
		"tap_hold_one_shot_delay", (*) => _TH_OneShotDelayRows(),
		"tap_hold_lone_tap", (*) => _TH_LoneTapRows(),
		"tap_hold_keys_left", (*) => _TH_KeyRows("left"),
		"tap_hold_keys_right", (*) => _TH_KeyRows("right"))
	return MenuRenderer_Build("tap_holds_menu", "TapHolds", "", "", ListProviders, Commands, Getters,
		IsSet(TargetMenu) ? TargetMenu : unset)
}

; The GLOBAL delay row: the delay of every key that has none of its own. The label
; carries the current value; the click asks for a new one in milliseconds.
_TH_GlobalDelayRows() {
	global TapHold
	GlobalMs := Round(TapHoldGlobalDuration(MasterGateDesiredTapHold(TapHold)) * 1000)
	Label := StrReplace(t("menu.tapholds.tap_hold_title"), "%s", GlobalMs . " ms")
	return [Map("label", Label, "action", _TH_MakeGlobalDelayFn())]
}

; The one-shot Shift timeout row (tap_holds.sticky_timeout_ms, macOS's sticky
; delay): the label carries the value in force; the click asks for a new one.
; @returns {Array} One row.
_TH_OneShotDelayRows() {
	CurrentMs := TapHoldOneShotTimeoutMs()
	Label := StrReplace(t("menu.tapholds.sticky_title"), "%s",
		CurrentMs == 0 ? t("menu.tapholds.sticky_no_limit") : CurrentMs . " ms")
	return [Map("label", Label, "action", (*) => _TH_PromptOneShotDelay())]
}

/**
 * Asks for the one-shot Shift timeout in milliseconds, then commits it.
 * @param {Func} PromptFn Replaces the input box in tests.
 * @param {String} Path The config.toml to write; ConfigurationFile by default.
 * @param {Func} ReloadFn Replaces the reload in tests.
 * @returns {Boolean} False when nothing was committed.
 */
_TH_PromptOneShotDelay(PromptFn := 0, Path := "", ReloadFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_PromptOneShotDelay(PromptFn, Path, ReloadFn)
		finally Critical(InheritedCritical)
	}
	CurrentMs := TapHoldOneShotTimeoutMs()
	Prompt := t("menu.tapholds.sticky_dialog_prompt")
	Title := t("menu.tapholds.sticky_dialog_title")
	try {
		Answer := HasMethod(PromptFn, "Call") ? PromptFn.Call(Prompt, Title, "w340 h160", CurrentMs)
			: Ui_InputBox(Prompt, Title, "w340 h160", CurrentMs)
		if !(Answer is Object) || Answer.Result != "OK" || !(Answer.Value is String)
			return false
		; The shared value check names the accepted range in its refusal.
		; A blank answer resets the setting to its default (PCK-13).
		Typed := ValueCheckParseEntry(ValueCheckEntryFor(ConfigKey.TAP_HOLDS_STICKY_TIMEOUT_MS), Answer.Value,
			ManifestDefaultFor(ConfigKey.TAP_HOLDS_STICKY_TIMEOUT_MS))
		if !Typed["ok"] {
			ValueCheckShowRefusal(ConfigKey.TAP_HOLDS_STICKY_TIMEOUT_MS, Typed, Answer.Value)
			return false
		}
		Ms := Typed["value"]
	} catch as Err {
		try LoggerError("TapHoldMenu", "The one-shot Shift timeout prompt was refused: {1}.", Err.Message)
		return false
	}
	return _TH_CommitOneShotTimeoutMs(Ms, Path, ReloadFn)
}

; Persists the one-shot Shift timeout and puts it in force, without a reload. The registry default is
; written as an absent leaf, as macOS does.
; @param Ms {Integer} 0 (no time limit) or a positive whole number of milliseconds.
; @param Path {String} The config.toml to write; ConfigurationFile by default.
; @param ReloadFn {Func} Replaces the live follow-up (_TH_FollowTapHoldMenu) in tests.
; @returns {Boolean} False when nothing was committed.
_TH_CommitOneShotTimeoutMs(Ms, Path := "", ReloadFn := 0) {
	global ConfigurationFile
	try TapHoldValidOneShotTimeoutMs(Ms)
	catch as Err {
		try LoggerError("TapHoldMenu", "The one-shot Shift timeout is refused: {1}.", Err.Message)
		return false
	}
	IsDefault := Ms == TimingsGet("tap_hold", "one_shot_shift_timeout_ms")
	Rows := [ManifestConfigRow(ConfigKey.TAP_HOLDS_STICKY_TIMEOUT_MS, Ms, IsDefault)]
	if !ConfigCommitUpdates(Path != "" ? Path : ConfigurationFile, Rows, "the one-shot Shift timeout")
		return false
	; The next one-shot wait reads the timeout in force (TapHoldOneShotHookTimeoutOption).
	TapHoldSetOneShotTimeoutMs(Ms)
	try LoggerInfo("TapHoldMenu", "One-shot Shift timeout set to {1} ms (pid={2}).", Ms, DriverPid)
	return HasMethod(ReloadFn, "Call") ? ReloadFn.Call() : _TH_FollowTapHoldMenu("one_shot_timeout")
}

; The lone tap window's choices in milliseconds, in menu order; 0 is off (the
; strict tap-hold). They are the feature's preset_values in the manifest, the
; one list the macOS and Linux menus read too.
; @returns {Array}
_TH_LoneTapChoicesMs() {
	Feature := ManifestFindEntryByPath(ConfigKey.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS)
	Choices := (Feature is Map) ? Feature.Get("preset_values", 0) : 0
	if !(Choices is Array) || Choices.Length < 2
		throw ValueError("tap_holds.lone_modifier_tap_max_ms declares no preset_values in the manifest.")
	for _, Ms in Choices
		TapHoldValidLoneTapMaxMs(Ms)
	return Choices
}

; How the lone tap window reads in the menu: « off (strict tap-hold) » for 0,
; « up to 1000 ms » otherwise.
; @param Ms {Integer} The window in milliseconds.
; @returns {String}
_TH_LoneTapCaption(Ms) {
	return Ms == 0 ? t("menu.tapholds.lone_tap_off")
		: StrReplace(t("menu.tapholds.lone_tap_up_to"), "%s", Ms . " ms")
}

; The lone tap window row (tap_holds.lone_modifier_tap_max_ms): its caption
; carries the window in force and it opens the choices, the current one checked.
; A window set by hand outside the choices is shown in the caption, unchecked.
; @param CurrentMs {Integer} The window shown; the one in force by default.
; @returns {Array} One row.
_TH_LoneTapRows(CurrentMs := unset) {
	Current := IsSet(CurrentMs) ? CurrentMs : TapHoldLoneTapMaxMs()
	Choices := []
	for _, Ms in _TH_LoneTapChoicesMs() {
		Choices.Push(Map(
			"label", Ms == 0 ? t("menu.tapholds.lone_tap_off") : Ms . " ms",
			"checked", Ms == Current,
			; The fat arrow drops the native menu arguments, which would otherwise
			; fill the commit's Path and ReloadFn seams.
			"action", ((Value, *) => _TH_CommitLoneTapMaxMs(Value)).Bind(Ms)))
	}
	Label := StrReplace(t("menu.tapholds.lone_tap_title"), "%s", _TH_LoneTapCaption(Current))
	return [Map("label", Label, "items", Choices)]
}

; Persists the lone tap window chosen in the menu and puts it in force, without a reload.
; @param Ms {Integer} 0 (strict) or a positive whole number of milliseconds.
; @param Path {String} The config.toml to write; ConfigurationFile by default.
; @param ReloadFn {Func} Replaces the live follow-up (_TH_FollowTapHoldMenu) in tests.
; @returns {Boolean} False when nothing was committed.
_TH_CommitLoneTapMaxMs(Ms, Path := "", ReloadFn := 0) {
	global ConfigurationFile
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_CommitLoneTapMaxMs(Ms, Path, ReloadFn)
		finally Critical(InheritedCritical)
	}
	try TapHoldValidLoneTapMaxMs(Ms)
	catch as Err {
		try LoggerError("TapHoldMenu", "The lone modifier tap window is refused: {1}.", Err.Message)
		return false
	}
	Rows := [ManifestSparseOperation(ConfigKey.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS, Ms)]
	if !ConfigCommitUpdates(Path != "" ? Path : ConfigurationFile, Rows, "the lone modifier tap window")
		return false
	; The next press reads the window in force (TapHoldTapMaxMs).
	TapHoldSetLoneTapMaxMs(Ms)
	try LoggerInfo("TapHoldMenu", "Lone modifier tap window set to {1} ms (pid={2}).", Ms, DriverPid)
	return HasMethod(ReloadFn, "Call") ? ReloadFn.Call() : _TH_FollowTapHoldMenu("lone_tap_window")
}

; List provider: one row per configurable key of one hand.
;
; Row DATA since 2026-08-07. The tree is two levels — the key, then its
; disable / tap / hold / delay rows, the tap and the hold opening the shared
; action picker — and none of it mutates a live menu: every action writes the
; user's tap_hold.toml and puts what the boot then reads in force, without a reload.
; @param Hand {String} "left" or "right".
_TH_KeyRows(Hand) {
	global TapHold
	Rows := []
	for _, KeyDef in TapHoldKeyDefsOfHand(Hand) {
		KeyId    := KeyDef["id"]
		KeyLabel := t(KeyDef["i18n"])
		TapLbl   := TapHoldCurrentTapLabel(KeyId)
		HoldLbl  := TapHoldCurrentHoldLabel(KeyId)

		IsConfigured := IsSet(TapHold) and TapHoldIsConfigured(MasterGateDesiredTapHold(TapHold), KeyId)

		NoneLabel  := t("tap_hold.tap.none")
		NoneHold   := t("tap_hold.hold.none")
		ComboLabel := (TapLbl == NoneLabel and HoldLbl == NoneHold)
			? "—"
			: (TapLbl . "  /  " . HoldLbl)
		ParentLabel := KeyLabel . "  :  " . ComboLabel

		; « global (200 ms) » while the key follows the global delay, its own delay
		; once it has one; « Use global delay (200 ms) » removes that override.
		Desired := MasterGateDesiredTapHold(TapHold)
		GlobalCaption := Round(TapHoldGlobalDuration(Desired) * 1000) . " ms"
		HasOwnDelay := TapHoldHasOwnDuration(Desired, KeyId)
		DelayCaption := HasOwnDelay
			? Round(TapHoldDuration(Desired, KeyId) * 1000) . " ms"
			: StrReplace(t("menu.tapholds.key_tap_delay_inherited"), "%s", GlobalCaption)
		KeyRows := MenuRenderer_TemplateRows("tap_hold_key_rows",
			Map(MenuCommand.TAP_HOLD_KEY_NATIVE, _TH_MakeDisableFn(KeyId),
				MenuCommand.TAP_HOLD_KEY_TAP, _TH_MakeTapPickerFn(KeyId, KeyLabel, TapLbl),
				MenuCommand.TAP_HOLD_KEY_HOLD_ACTION, _TH_MakeHoldPickerFn(KeyId, KeyLabel),
				MenuCommand.TAP_HOLD_KEY_DELAY, _TH_MakeDelayPickerFn(KeyId),
				MenuCommand.TAP_HOLD_KEY_DELAY_USE_GLOBAL, _TH_MakeDelayResetFn(KeyId)),
			Map("tap_hold_key_configured", ((Value) => Value).Bind(IsConfigured),
				"tap_hold_key_tap_caption", ((Value) => Value).Bind(TapLbl),
				"tap_hold_key_hold_caption", ((Value) => Value).Bind(HoldLbl),
				"tap_hold_key_delay_caption", ((Value) => Value).Bind(DelayCaption),
				"tap_hold_key_global_delay_caption", ((Value) => Value).Bind(GlobalCaption),
				"tap_hold_key_delay_is_global", ((Value) => Value).Bind(!HasOwnDelay),
				"tap_hold_key_delay_has_override", ((Value) => Value).Bind(HasOwnDelay),
				"tap_hold_key_takes_dance", ((Value) => Value).Bind(TapDanceSupports(KeyId)),
				"tap_hold_key_lacks_dance", ((Value) => Value).Bind(!TapDanceSupports(KeyId)),
				"tap_hold_key_dance_is_risky", ((Value) => Value).Bind(TapDanceIsRisky(KeyId))),
			Map("tap_hold_key_dance_slots", _TH_DanceSlotRows.Bind(KeyId, KeyLabel)))
		if !(KeyRows is Array)
			continue
		; The Copilot key's submenu ends with why its hold may not be read: some
		; keyboards release the key at once (tap_hold_copilot_key_tail).
		if (KeyId == "copilot") {
			Tail := MenuRenderer_TemplateRows("tap_hold_copilot_key_tail", Map(), Map(), Map())
			if !(Tail is Array)
				throw Error("The Copilot key's tail rows are not declared.")
			for _, Row in Tail
				KeyRows.Push(Row)
		}
		Rows.Push(Map(
			"label",   ParentLabel,
			"checked", IsConfigured,
			"items",   KeyRows))
	}
	return Rows
}

; Tells the user that a change of tap_hold.toml was not saved, with the message a
; refused write of config.toml shows (ConfigCommitUpdates): the menu keeps the
; former value, and without a word the click seemed to do nothing.
; @param Change {String} What was asked, a short code for the log.
; @param KeyId {String} The key it was asked for, none for a change of them all.
; @returns {Boolean} False, the refused command's answer.
_TH_Unsaved(Change, KeyId := "") => ConfigReportPersistenceFailure("tap_hold." . Change . (KeyId == "" ? "" : ":" . KeyId))

; ---- Global tap-hold actions --------------------------------------------------

; Reset all configured keys back to factory defaults by deleting the user
; tap_hold.toml (what the loader then reads is put in force at once).
_TH_ResetAllToDefaults(*) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_ResetTapHoldConfig()
		finally Critical(InheritedCritical)
	}
	return _TH_ResetTapHoldConfig()
}

; Delete the exact admitted target, then release its owner before the live follow-up
; to acquire the process-wide terminal transition. Optional adapters make every
; refusal and path race deterministic in the behavioural suite.
_TH_ResetTapHoldConfig(DeleteFn := 0, AuthorizeFn := 0, ReloadFn := 0) {
	global TapHold
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_ResetTapHoldConfig(DeleteFn, AuthorizeFn, ReloadFn)
		finally Critical(InheritedCritical)
	}
	for Adapter in [DeleteFn, AuthorizeFn, ReloadFn] {
		if !((Adapter is Integer) && Adapter == 0)
				&& !HasMethod(Adapter, "Call") {
			try LoggerError("TapHoldMenu", "Refusing reset with an invalid transaction adapter.")
			return false
		}
	}
	if !(TapHold is Map) {
		try LoggerError("TapHoldMenu", "Cannot reset tap-holds before live state is initialized.")
		return false
	}
	BoundPath := _TH_TapHoldConfigPath()
	if !(BoundPath is String) || BoundPath == "" {
		try LoggerError("TapHoldMenu", "Cannot reset tap-holds before the target path is initialized.")
		return false
	}
	OwnerToken := _ConfigWriteLeaseTryAcquire(BoundPath, "tap-hold-reset")
	if !(OwnerToken is Object) {
		try LoggerError("TapHoldMenu",
			"Cannot reset tap-holds: another configuration transaction is in progress.")
		return _TH_Unsaved("reset")
	}
	try LoggerInfo("TapHoldMenu",
		"Resetting all tap-hold overrides from defaults (script='{1}', pid={2}).",
		A_ScriptName, DriverPid)
	StartState := TapHold
	Authorized := false
	AuthorizeError := ""
	Deleted := false
	DeleteError := ""
	Released := false
	try {
		PreviousCritical := Critical("On")
		try {
			try Authorized := _TH_AuthorizeTapHoldCommit(OwnerToken,
				BoundPath, StartState, AuthorizeFn)
			catch as Err {
				Authorized := false
				AuthorizeError := Err.Message
			}
			Authorized := (Authorized is Integer) && Authorized == 1
		} finally Critical(PreviousCritical)
		if Authorized {
			try Deleted := HasMethod(DeleteFn, "Call")
				? DeleteFn.Call(BoundPath) : FSDeleteStrict(BoundPath)
			catch as Err {
				Deleted := false
				DeleteError := Err.Message
			}
			Deleted := (Deleted is Integer) && Deleted == 1
		}
	} finally {
		Released := _ConfigWriteLeaseRelease(OwnerToken)
	}
	if !(Released is Integer) || Released != 1 {
		try LoggerError("TapHoldMenu",
			"The tap-hold reset owner could not be released; Reload was not requested.")
		return false
	}
	if !Authorized {
		if (AuthorizeError != "") {
			try LoggerError("TapHoldMenu",
				"Authorization before deleting '{1}' failed: {2}. Reset was not applied.",
				BoundPath, AuthorizeError)
		} else {
			try LoggerError("TapHoldMenu",
				"Authorization before deleting '{1}' was refused. Reset was not applied.",
				BoundPath)
		}
		return _TH_Unsaved("reset")
	}
	if !Deleted {
		if (DeleteError != "") {
			try LoggerError("TapHoldMenu",
				"Could not delete '{1}': {2}. Reload was not requested.",
				BoundPath, DeleteError)
		} else {
			try LoggerError("TapHoldMenu",
				"Could not delete '{1}': the delete adapter refused it. Reload was not requested.",
				BoundPath)
		}
		return _TH_Unsaved("reset")
	}
	Reloaded := false
	ReloadError := ""
	try Reloaded := HasMethod(ReloadFn, "Call")
		? ReloadFn.Call("reset_defaults", "")
		: _TH_FollowTapHoldReset(BoundPath)
	catch as Err {
		Reloaded := false
		ReloadError := Err.Message
	}
	if !(Reloaded is Integer) || Reloaded != 1 {
		if (ReloadError != "") {
			try LoggerError("TapHoldMenu",
				"Tap-hold defaults were reset, but Reload failed: {1}.",
				ReloadError)
		} else {
			try LoggerError("TapHoldMenu",
				"Tap-hold defaults were reset, but Reload was refused.")
		}
		return false
	}
	return 1
}

; Clear every configured key so all physical keys revert to their native OS
; behaviour (no tap remapping, no hold remapping).
_TH_DisableAll(*) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_DisableAll()
		finally Critical(InheritedCritical)
	}
	try LoggerInfo("TapHoldMenu", "Disabling all tap-hold mappings (script='{1}', pid={2}).", A_ScriptName, DriverPid)
	if !_TH_WriteTapHoldDisabled()
		return _TH_Unsaved("clear")
	return _TH_FollowTapHoldMenu("disable_all", "")
}

; ---- Callback classes ---------------------------------------------------------
; AHK v2 fat-arrow closures cannot contain multiple statements. These classes
; capture (KeyId, HoldOpt) by value and expose a Call() method bound via
; ObjBindMethod so AHK's Menu.Add() receives a valid callable.

class _TH_DisableFnObj {
	KeyId := ""
	Call(Args*) {
		InheritedCritical := A_IsCritical
		if InheritedCritical {
			Critical("Off")
			try return this.Call(Args*)
			finally Critical(InheritedCritical)
		}
		try LoggerInfo("TapHoldMenu", "Menu disable action requested for key '{1}' (pid={2}).", this.KeyId, DriverPid)
		if !WriteTapHoldNative(this.KeyId)
			return _TH_Unsaved("clear", this.KeyId)
		return _TH_FollowTapHoldMenu("key_disable", this.KeyId)
	}
}

class _TH_TapPickerFnObj {
	KeyId     := ""
	KeyLabel  := ""
	Call(*) {
		global TapHold
		; Current tap action at call time (not at menu-build time).
		; "" means native (unconfigured) — pass as-is; ShowNative:=true adds the entry.
		Current := IsSet(TapHold) ? TapHoldConfiguredTapAction(TapHold, this.KeyId) : ""
		try LoggerDebug("TapHoldMenu", "Opening tap picker for '{1}' (current='{2}').", this.KeyId, (Current == "" ? "<native>" : Current))
		Title := t("tap_hold.picker.title_prefix") . this.KeyLabel
		_KeyId := this.KeyId
		ShowActionPicker(Title, Current, (Id) => _TH_ApplyTap(_KeyId, Id), true,
			GestureBindingId("tap_hold", _KeyId))
	}
}

class _TH_DancePickerFnObj {
	KeyId := ""
	KeyLabel := ""
	Field := ""
	Call(*) {
		global TapHold
		Entry := (IsSet(TapHold) && TapHold["keys"].Has(this.KeyId)) ? TapHold["keys"][this.KeyId] : Map()
		Current := (Entry.Has(this.Field) && Entry[this.Field] is String) ? Entry[this.Field] : ""
		Title := t("tap_hold.picker.title_prefix") . this.KeyLabel
		_KeyId := this.KeyId, _Field := this.Field
		; A hold slot also takes a hold-picker id, typed in the shared file; the
		; picker offers the actions, and « none » empties the slot.
		ShowActionPicker(Title, Current, (Id) => _TH_ApplyDanceSlot(_KeyId, _Field, Id), true,
			GestureBindingId("tap_hold", _KeyId))
	}
}

; Writes one tap-dance slot and follows it live.
_TH_ApplyDanceSlot(KeyId, Field, ActionId) {
	if !WriteTapDanceSlot(KeyId, Field, ActionId == "none" ? "" : ActionId)
		return _TH_Unsaved("tap_dance", KeyId)
	return _TH_FollowTapHoldMenu("tap_set", KeyId)
}

class _TH_DelayPickerFnObj {
	KeyId := ""
	PromptFn := 0
	SetterFn := 0
	ReloadFn := 0
	Call(*) {
		return _TH_PromptKeyDelay(this.KeyId, this.PromptFn, this.SetterFn, this.ReloadFn)
	}
}

class _TH_GlobalDelayFnObj {
	PromptFn := 0
	SetterFn := 0
	ReloadFn := 0
	Call(*) {
		return _TH_PromptGlobalDelay(this.PromptFn, this.SetterFn, this.ReloadFn)
	}
}

class _TH_DelayResetFnObj {
	KeyId := ""
	SetterFn := 0
	ReloadFn := 0
	Call(*) {
		return _TH_ResetKeyDelay(this.KeyId, this.SetterFn, this.ReloadFn)
	}
}

class _TH_HoldPickerFnObj {
	KeyId    := ""
	KeyLabel := ""
	Call(*) {
		return _TH_OpenHoldPicker(this.KeyId, this.KeyLabel)
	}
}

; Open the shared action picker on a key's hold: the hold options, the current
; one marked, the window titled « Hold action — <key> ». A pick is written
; while the picker is open; the change is followed live once it has closed.
; @param KeyId {String} The key.
; @param KeyLabel {String} Its translated name, for the title.
; @param OpenFn {Func} Replaces ShowActionPicker in tests.
; @param SetHoldFn {Func} Replaces TapHoldSetHold in tests.
; @param ReloadFn {Func} Replaces the live follow-up (_TH_FollowTapHoldMenu) in tests.
; @returns {Any} What the picker returns.
_TH_OpenHoldPicker(KeyId, KeyLabel, OpenFn := 0, SetHoldFn := 0, ReloadFn := 0) {
	Current := TapHoldCurrentHoldPickId(KeyId)
	try LoggerDebug("TapHoldMenu", "Opening hold picker for '{1}' (current='{2}').", KeyId, Current)
	Slot := Map("items", TapHoldHoldPickerItems(),
		"after_close", _TH_AfterHoldPick.Bind(KeyId, ReloadFn))
	Open := HasMethod(OpenFn, "Call") ? OpenFn : ShowActionPicker
	return Open.Call(t("tap_hold.picker.hold_title_prefix") . KeyLabel, Current,
		_TH_CommitHoldPick.Bind(KeyId, SetHoldFn), false, "", Slot)
}

; Write a hold picked in the picker. The write goes through the owner that
; brings the navigation layer along with a key that enters it: the
; configuration folder is handed over here, by the tray alone.
; @param KeyId {String} The key.
; @param SetHoldFn {Func} Replaces TapHoldSetHold in tests; 0 in production.
; @param PickId {String} The picked id ("none" clears the hold).
; @returns {Integer|Boolean} 1 when written, false to keep the picker open.
_TH_CommitHoldPick(KeyId, SetHoldFn, PickId) {
	global _ConfigDir
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_CommitHoldPick(KeyId, SetHoldFn, PickId)
		finally Critical(InheritedCritical)
	}
	HoldOpt := TapHoldHoldOptionForPick(PickId)
	if !(HoldOpt is Map) {
		try LoggerError("TapHoldMenu", "The hold of '{1}' does not offer the picked action '{2}'.",
			KeyId, (PickId is String) ? PickId : Type(PickId))
		return false
	}
	try LoggerInfo("TapHoldMenu", "Hold picker selection for '{1}': kind='{2}', id='{3}' (pid={4}).",
		KeyId, HoldOpt["kind"], HoldOpt["id"], DriverPid)
	Written := HasMethod(SetHoldFn, "Call") ? SetHoldFn.Call(KeyId, HoldOpt, _ConfigDir)
		: TapHoldSetHold(KeyId, HoldOpt, _ConfigDir)
	return ((Written is Integer) && Written == 1) ? 1 : _TH_Unsaved("hold", KeyId)
}

; Follow live once the hold picker has closed on a written hold.
_TH_AfterHoldPick(KeyId, ReloadFn, *) {
	return HasMethod(ReloadFn, "Call") ? ReloadFn.Call("hold_set", KeyId)
		: _TH_FollowTapHoldMenu("hold_set", KeyId)
}

; Build a bound callback that clears both tap and hold for a key.
_TH_MakeDisableFn(KeyId) {
	obj := _TH_DisableFnObj()
	obj.KeyId := KeyId
	return ObjBindMethod(obj, "Call")
}

; Build a bound callback that opens the action picker modal for the tap slot.
_TH_MakeTapPickerFn(KeyId, KeyLabel, TapLbl) {
	obj := _TH_TapPickerFnObj()
	obj.KeyId    := KeyId
	obj.KeyLabel := KeyLabel
	return ObjBindMethod(obj, "Call")
}

; The tap-dance rows of a key: one per number of taps, then one per number of
; taps before a hold, as many as TapDanceMaxCount() allows
; (tap_hold_dance_slot_rows in menu.toml).
; @returns {Array} Native rows.
_TH_DanceSlotRows(KeyId, KeyLabel) {
	Rows := []
	for Index, Field in TapDanceTapFields()
		Rows.Push(_TH_DanceSlotRow(KeyId, KeyLabel, MenuCommand.TAP_HOLD_DANCE_TAP, Field, false, Index + 1))
	for Index, Field in TapDanceHoldFields()
		Rows.Push(_TH_DanceSlotRow(KeyId, KeyLabel, MenuCommand.TAP_HOLD_DANCE_HOLD, Field, true, Index))
	return Rows
}

; One tap-dance row: Taps is the number its caption shows.
_TH_DanceSlotRow(KeyId, KeyLabel, Command, Field, IsHold, Taps) {
	Row := MenuRenderer_CommandRow("tap_hold_dance_slot_rows", Command,
		Map(Command, _TH_MakeDancePickerFn(KeyId, KeyLabel, Field, IsHold)),
		Map("tap_hold_dance_taps", ((Value) => Value).Bind(String(Taps)),
			"tap_hold_dance_slot_caption", ((Value) => Value).Bind(_TH_DanceSlotLabel(KeyId, Field))))
	if !(Row is Map)
		throw Error("The tap-dance slot rows are not declared.")
	return Row
}

; Build a bound callback that opens the action picker on one tap-dance slot.
; @param IsHold {Boolean} Whether Field is a hold slot; both kinds open the same picker.
_TH_MakeDancePickerFn(KeyId, KeyLabel, Field, IsHold) {
	obj := _TH_DancePickerFnObj()
	obj.KeyId := KeyId, obj.KeyLabel := KeyLabel, obj.Field := Field
	return ObjBindMethod(obj, "Call")
}

; What one tap-dance slot of KeyId does now, as its menu row shows it.
_TH_DanceSlotLabel(KeyId, Field) {
	global TapHold
	if !IsSet(TapHold) || !(TapHold is Map) || !TapHold["keys"].Has(KeyId)
		return "—"
	Entry := TapHold["keys"][KeyId]
	if !Entry.Has(Field) || !(Entry[Field] is String) || Trim(Entry[Field]) == ""
		return "—"
	Value := Trim(Entry[Field])
	return GESTURE_ACTIONS.Has(Value) ? GestureActionDisplayLabel(Value, GestureBindingId("tap_hold", KeyId)) : Value
}

; Build a bound callback that opens the action picker modal for the hold slot.
_TH_MakeHoldPickerFn(KeyId, KeyLabel) {
	obj := _TH_HoldPickerFnObj()
	obj.KeyId    := KeyId
	obj.KeyLabel := KeyLabel
	return ObjBindMethod(obj, "Call")
}

/**
 * Captures the physical key while discarding native menu callback arguments.
 * @param {String} KeyId Shared physical-key identifier.
 * @returns {BoundFunc} Per-key prompt command.
 */
_TH_MakeDelayPickerFn(KeyId, PromptFn := 0, SetterFn := 0, ReloadFn := 0) {
	obj := _TH_DelayPickerFnObj()
	obj.KeyId := KeyId
	obj.PromptFn := PromptFn
	obj.SetterFn := SetterFn
	obj.ReloadFn := ReloadFn
	return ObjBindMethod(obj, "Call")
}

; Build a bound callback that asks for the global delay.
_TH_MakeGlobalDelayFn(PromptFn := 0, SetterFn := 0, ReloadFn := 0) {
	obj := _TH_GlobalDelayFnObj()
	obj.PromptFn := PromptFn
	obj.SetterFn := SetterFn
	obj.ReloadFn := ReloadFn
	return ObjBindMethod(obj, "Call")
}

; Build a bound callback that returns a key to the global delay.
_TH_MakeDelayResetFn(KeyId, SetterFn := 0, ReloadFn := 0) {
	obj := _TH_DelayResetFnObj()
	obj.KeyId := KeyId
	obj.SetterFn := SetterFn
	obj.ReloadFn := ReloadFn
	return ObjBindMethod(obj, "Call")
}

/**
 * Asks for the GLOBAL delay in milliseconds, publishes it, then follows it live. A key
 * with a delay of its own is untouched; every other key follows the new value.
 * @returns {Integer|Boolean} Strict1 after publication and the live follow-up, otherwise false.
 */
_TH_PromptGlobalDelay(PromptFn := 0, SetterFn := 0, ReloadFn := 0) {
	global TapHold, TAPHOLD_DEFAULT_ACTIVATION_SECONDS
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_PromptGlobalDelay(PromptFn, SetterFn, ReloadFn)
		finally Critical(InheritedCritical)
	}
	for Adapter in [PromptFn, SetterFn, ReloadFn] {
		if !((Adapter is Integer) && Adapter == 0) && !HasMethod(Adapter, "Call")
			return false
	}
	if !(TapHold is Map)
		return false
	CurrentMs := Round(TapHoldGlobalDuration(MasterGateDesiredTapHold(TapHold)) * 1000)
	DefaultMs := Round(TAPHOLD_DEFAULT_ACTIVATION_SECONDS * 1000)
	Prompt := StrReplace(t("menu.tapholds.tap_hold_dialog_prompt"), "%d", DefaultMs)
	Title := t("menu.tapholds.tap_hold_dialog_title")
	try {
		Answer := HasMethod(PromptFn, "Call") ? PromptFn.Call(Prompt, Title, "w340 h160", CurrentMs)
			: Ui_InputBox(Prompt, Title, "w340 h160", CurrentMs)
		if !(Answer is Object) || Answer.Result != "OK" || !(Answer.Value is String)
			return false
		; The shared value schema owns the accepted range and its refusal text.
		; A blank answer resets the global delay to its default (PCK-13).
		Typed := ValueCheckParseEntry(ValueCheckEntryFor("tap_hold.time_activation_seconds"), Answer.Value,
			TAPHOLD_DEFAULT_ACTIVATION_SECONDS)
		if !Typed["ok"] {
			ValueCheckShowRefusal("tap_hold.time_activation_seconds", Typed, Answer.Value)
			return false
		}
		Seconds := Typed["value"]
	} catch as Err {
		try LoggerError("TapHoldMenu", "The global delay prompt was refused: {1}.", Err.Message)
		return false
	}
	try Published := HasMethod(SetterFn, "Call") ? SetterFn.Call(Seconds)
		: WriteTapHoldGlobalDuration(Seconds)
	catch as Err {
		try LoggerError("TapHoldMenu", "The global delay could not be saved: {1}.", Err.Message)
		Published := false
	}
	if !(Published is Integer) || Published != 1
		return _TH_Unsaved("global_delay")
	try Reloaded := HasMethod(ReloadFn, "Call") ? ReloadFn.Call("global_delay_set", "")
		: _TH_FollowTapHoldMenu("global_delay_set", "")
	catch as Err {
		try LoggerError("TapHoldMenu", "Reload after the global delay failed: {1}.", Err.Message)
		return false
	}
	return (Reloaded is Integer) && Reloaded == 1 ? 1 : false
}

/**
 * Removes a key's own delay so it follows the global delay again, live.
 * @param {String} KeyId Shared physical-key identifier.
 * @returns {Integer|Boolean} Strict1 after publication and the live follow-up, otherwise false.
 */
_TH_ResetKeyDelay(KeyId, SetterFn := 0, ReloadFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_ResetKeyDelay(KeyId, SetterFn, ReloadFn)
		finally Critical(InheritedCritical)
	}
	for Adapter in [SetterFn, ReloadFn] {
		if !((Adapter is Integer) && Adapter == 0) && !HasMethod(Adapter, "Call")
			return false
	}
	if !(KeyId is String) || !_TH_DurationKeyKnown(KeyId)
		return false
	try Published := HasMethod(SetterFn, "Call") ? SetterFn.Call(KeyId)
		: WriteTapHoldDurationReset(KeyId)
	catch as Err {
		try LoggerError("TapHoldMenu", "The per-key delay could not be reset: {1}.", Err.Message)
		Published := false
	}
	if !(Published is Integer) || Published != 1
		return _TH_Unsaved("delay_reset", KeyId)
	try Reloaded := HasMethod(ReloadFn, "Call") ? ReloadFn.Call("delay_reset", KeyId)
		: _TH_FollowTapHoldMenu("delay_reset", KeyId)
	catch as Err {
		try LoggerError("TapHoldMenu", "Reload after the per-key delay reset failed: {1}.", Err.Message)
		return false
	}
	return (Reloaded is Integer) && Reloaded == 1 ? 1 : false
}

/**
 * Prompts for milliseconds, publishes through the native owner, then follows it live.
 * @param {String} KeyId Shared physical-key identifier.
 * @returns {Integer|Boolean} Strict1 after publication and the live follow-up, otherwise false.
 */
_TH_PromptKeyDelay(KeyId, PromptFn := 0, SetterFn := 0, ReloadFn := 0, ResetFn := 0) {
	global TapHold
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_PromptKeyDelay(KeyId, PromptFn, SetterFn, ReloadFn, ResetFn)
		finally Critical(InheritedCritical)
	}
	for Adapter in [PromptFn, SetterFn, ReloadFn, ResetFn] {
		if !((Adapter is Integer) && Adapter == 0) && !HasMethod(Adapter, "Call")
			return false
	}
	if !(KeyId is String) || !(TapHold is Map)
		return false
	if !_TH_DurationKeyKnown(KeyId)
		return false
	StartState := TapHold
	StartPath := _TH_TapHoldConfigPath()
	if !(StartPath is String) || StartPath == ""
		return false
	SourceWitness := _TH_CaptureDurationContext(Map("path", StartPath), KeyId)
	PhysicalSource := _TH_CaptureDurationSource(StartPath)
	if !(SourceWitness is Map) || !(PhysicalSource is Map)
		return false
	SourceWitness["source_present"] := PhysicalSource["source_present"]
	SourceWitness["source_content"] := PhysicalSource["source_content"]
	if !_TH_DurationSourceMatches(SourceWitness, StartPath)
		return false
	CurrentMs := Round(TapHoldDuration(MasterGateDesiredTapHold(StartState), KeyId) * 1000)
	; The hint names the global delay a blank answer goes back to.
	Prompt := StrReplace(t("menu.tapholds.key_tap_delay_dialog_prompt"), "%d",
		Round(TapHoldGlobalDuration(MasterGateDesiredTapHold(StartState)) * 1000))
	Title := t("menu.tapholds.key_tap_delay_dialog_title")
	try {
		Answer := HasMethod(PromptFn, "Call") ? PromptFn.Call(Prompt, Title, "w340 h160", CurrentMs)
			: Ui_InputBox(Prompt, Title, "w340 h160", CurrentMs)
		if !(Answer is Object) || Answer.Result != "OK" || !(Answer.Value is String)
			return false
		; The shared value schema owns the accepted range and its refusal text. A
		; blank answer removes the key's own delay, so the global delay applies
		; again (maintainer decision of 22 November 2026, PCK-13 for overrides).
		Typed := ValueCheckParseEntry(ValueCheckEntryFor("tap_hold.keys.*.time_activation_seconds"), Answer.Value,
			ValueCheckInherit())
		if !Typed["ok"] {
			ValueCheckShowRefusal("tap_hold.keys.*.time_activation_seconds", Typed, Answer.Value)
			return false
		}
		if Typed.Has("inherit")
			return _TH_ResetKeyDelay(KeyId, ResetFn, ReloadFn)
		Seconds := Typed["value"]
	} catch as Err {
		try LoggerError("TapHoldMenu", "The per-key delay prompt was refused: {1}.", Err.Message)
		return false
	}
	if !_TH_DurationSourceMatches(SourceWitness, _TH_TapHoldConfigPath()) {
		try LoggerWarn("TapHoldMenu", "The per-key delay source changed while its prompt was open.")
		return _TH_Unsaved("delay", KeyId)
	}
	try Published := HasMethod(SetterFn, "Call") ? SetterFn.Call(KeyId, Seconds, SourceWitness)
		: WriteTapHoldDuration(KeyId, Seconds, 0, 0, 0, 0, SourceWitness)
	catch as Err {
		try LoggerError("TapHoldMenu", "The per-key delay could not be saved: {1}.", Err.Message)
		Published := false
	}
	if !(Published is Integer) || Published != 1
		return _TH_Unsaved("delay", KeyId)
	; A persistence callback cannot acknowledge a different key or parent and
	; then send Reload to that successor configuration.
	if !_TH_DurationReceiptMatches(SourceWitness, _TH_TapHoldConfigPath(), KeyId, Seconds)
		return false
	try Reloaded := HasMethod(ReloadFn, "Call") ? ReloadFn.Call("delay_set", KeyId)
		: _TH_FollowTapHoldMenu("delay_set", KeyId)
	catch as Err {
		try LoggerError("TapHoldMenu", "Reload after the per-key delay failed: {1}.", Err.Message)
		return false
	}
	return (Reloaded is Integer) && Reloaded == 1 ? 1 : false
}

; Apply a tap action chosen from the modal picker.
; ActionId="" (from the "Natif" sentinel) clears the slot so the key passes through natively.
; ActionId="none" sets the absorb no-op action.
_TH_ApplyTap(KeyId, ActionId) {
	global TapHold
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_ApplyTap(KeyId, ActionId)
		finally Critical(InheritedCritical)
	}
	Current := IsSet(TapHold) ? TapHoldConfiguredTapAction(TapHold, KeyId) : "<not_ready>"
	try LoggerInfo("TapHoldMenu", "ApplyTap key='{1}' current='{2}' -> '{3}' (pid={4}).", KeyId,
		(Current == "" ? "<native>" : Current), (ActionId == "" ? "<native>" : ActionId), DriverPid)
	if !GestureEnsureActionParameter(GestureBindingId("tap_hold", KeyId), ActionId)
		return false
	if !WriteTapHoldTap(KeyId, ActionId)
		return _TH_Unsaved("tap", KeyId)
	return _TH_FollowTapHoldMenu("tap_set", KeyId)
}

; Registers the navigation layer a hold brought along. The boot registers it
; only from a layers.toml it finds (NavLayer_Init), so the file a hold or a
; restore just created from the recommended layer is registered now; a layer
; already registered or attempted keeps its table until the next start.
; @param InitFn {Func} Replaces NavLayer_Init in tests.
; @returns {Integer} The hotkeys registered now, 0 when none were due.
_TH_FollowNavLayer(InitFn := 0) {
	global _NavLayerRegistrationAttempted, _SharedDir, _ConfigDir
	if _NavLayerRegistrationAttempted
		return 0
	if !FileExist(KeymapLayers_UserFilePathFromVocabulary(_SharedDir, _ConfigDir))
		return 0
	return HasMethod(InitFn, "Call") ? InitFn.Call(_SharedDir, _ConfigDir) : NavLayer_Init(_SharedDir, _ConfigDir)
}

; Puts in force what the boot reads once the user's tap_hold.toml is deleted
; (LoadTapHoldToml of an absent file), then follows.
; The intent is kept whole and the runtime empties its keys while the TapHolds
; category is off, as _TH_PublishTapHoldCandidate does.
; @param Path {String} The deleted tap_hold.toml.
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Integer} 1 once live.
_TH_FollowTapHoldReset(Path, RebuildFn := 0) {
	global TapHold, _SharedDir
	Candidate := LoadTapHoldToml(Path, _SharedDir . "\tap_hold\data\defaults.toml")
	Runtime := _HSDeepCloneMap(Candidate)
	PreviousCritical := Critical("On")
	try {
		if MasterGateState()["initialized"] {
			if !IsCategoryGated("TapHolds")
				Runtime["keys"] := Map()
			MasterGateState()["tap_hold"] := Candidate
		}
		TapHold := Runtime
	} finally Critical(PreviousCritical)
	HomeRowLoad(Path)
	return _TH_FollowTapHoldMenu("reset_defaults", "", RebuildFn)
}

; Follows a committed tap-hold change without a reload. Every tap-hold hotkey is
; static and asks TapHold at each press (#HotIf TapHoldTapAction(TapHold, ...)),
; and the writer published TapHold with the durable write; the ★ broker probes
; its key through the tap-holds, so it is acquired again; the tray is rebuilt.
; A reload took ten seconds and read as a failed click (menu-live-apply-2026-12-09).
; Only a broker that cannot be acquired again still reloads.
; @param Reason {String} The change, for the log.
; @param KeyId {String} The key it concerns, "" for all.
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Integer} 1 once the change is live (or, failing that, reloading).
_TH_FollowTapHoldMenu(Reason, KeyId := "", RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _TH_FollowTapHoldMenu(Reason, KeyId, RebuildFn)
		finally Critical(InheritedCritical)
	}
	if !KeyboardShortcutsFollowBroker() {
		try LoggerError("TapHoldMenu", "Tap-hold change '{1}' on key '{2}': the Win broker could not follow it, reloading.",
			Reason, KeyId)
		Reloaded := false
		try Reloaded := ReloadPreservingSuspend()
		return (Reloaded is Integer) && Reloaded == 1 ? 1 : false
	}
	_TH_FollowNavLayer()
	try LoggerInfo("TapHoldMenu", "Tap-hold change '{1}' on key '{2}' applied live, without a reload (pid={3}).",
		Reason, KeyId, DriverPid)
	MenuFollowLiveChange("TapHoldMenu", RebuildFn)
	return 1
}

; The first group's restore and clear (the same scope_restore / scope_clear
; ids as every settings menu) reach one compensated two-file owner. The tray's
; restore also creates the configuration folder's layers.toml from the
; recommended layer when it has none; injected options name their own.
_TH_ScopeCommands(Options := unset) {
	global _ConfigDir
	OwnedOptions := IsSet(Options) ? Options : Map("layers_config_dir", _ConfigDir)
	return Map(
		MenuCommand.TAPHOLDS_TOGGLE, MenuRenderer_CategoryGateCommand("TapHolds"),
		MenuCommand.SCOPE_RESTORE, (*) => TapHoldScopeApply("recommended", OwnedOptions),
		MenuCommand.SCOPE_CLEAR, (*) => TapHoldScopeApply("clear", OwnedOptions),
		MenuCommand.EDIT_NAV_LAYER, LayoutEditorWindow_OpenOnNav,
		MenuCommand.HOME_ROW_OPEN, (*) => HomeRowWindow_Open())
}
