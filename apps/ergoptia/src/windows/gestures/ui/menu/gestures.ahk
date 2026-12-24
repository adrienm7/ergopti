; gestures/ui/menu/gestures.ahk

; ==============================================================================
; MODULE: Tray Menu / Gestures Submenu
; DESCRIPTION:
; Builds the Gestures category submenu, its per-slot action pickers and the master gestures enable/disable toggle.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================

#Include ../conflicts.ahk
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk



/**
 * Builds the Gestures submenu from the manifest's gestures_menu array.
 * @param {Map} Options Scope owner options, injected by the scope tests only;
 *     the tray passes none, so its rows act on the real configuration.
 * @returns {Menu} The rendered submenu.
 */
BuildGesturesMenu(Options := unset) {
	; The tray's clear restores the real touchpad; injected options carry a fake.
	ScopeOptions := IsSet(Options) ? Options : Map("touchpad_restore", TouchpadRegistryRestore)
	; The scope's restore and clear are `command` rows of the first group since
	; 2026-09-30 (switch, restore, clear, separator): the renderer builds each row
	; and its label from the declaration, and this driver registers only what the
	; click does. The two buttons below became `command` rows on 2026-08-07: each
	; handler's whole body was one row with a static label.
	Commands := _GES_MenuCommands(ScopeOptions)
	Getters := Map("gestures_enabled", _GES_IsEnabled)
	; There is no status provider: the slot rows below carry the availability
	; themselves, and « Infos… » explains it in a dialog.
	ListProviders := Map("gesture_slots_ahk", (*) => _GES_SlotRows())
	Built := MenuRenderer_Build("gestures_menu", "Gestures", Map(), "", ListProviders, Commands, Getters)
	if Built is Menu
		GestureSystemWatchMenu(Built)
	return Built
}

/**
 * What each Gestures row does when clicked.
 * The category switch is the manifest's `gestures_toggle` row. Its command is
 * the dedicated writer (gestures.enabled + reload) rather than the generic
 * CategoryEnabled flip the master-gated menus register.
 * « Infos… » only opens a dialog, so it is a startup UI command: a click
 * right after a (re)load opens it at once instead of waiting about five
 * seconds for input initialization like a command that changes state.
 * @param {Map} ScopeOptions Options of the scope restore and clear.
 * @returns {Map} Command id => callback.
 */
_GES_MenuCommands(ScopeOptions) {
	; The « Infos… » dialog offers the two setup rows as buttons: the same
	; callbacks, so a button runs exactly what its menu row runs.
	AutoConfigure := (*) => GestureAutoConfigureAction()
	ManualTutorial := (*) => GestureShowManualTutorialDialog()
	return Map(
		MenuCommand.GESTURES_TOGGLE, (*) => ToggleGesturesEnabled(),
		MenuCommand.SCOPE_RESTORE, (*) => _GES_ApplyScope("recommended", ScopeOptions),
		MenuCommand.SCOPE_CLEAR, (*) => _GES_ApplyScope("clear", ScopeOptions),
		MenuCommand.AUTO_CONFIGURE, AutoConfigure,
		MenuCommand.MANUAL_TUTORIAL, ManualTutorial,
		MenuCommand.GESTURE_RECOMMENDED_INFO,
			MenuStartupUiCommand((*) => GestureShowRecommendedInfo(AutoConfigure, ManualTutorial, ChoiceQuestion_AskAmong),
				MenuStartupDiagnosticsReady),
	)
}

/**
 * Shows why a gesture is offered or greyed out, behind the menu's « Infos… » row.
 * It reads no registry and rebuilds nothing: the text is static apart from
 * the cached availability, so the click path stays a single dialog.
 * The text is several sentences long, and AutoHotkey refuses a menu item name
 * over 260 UTF-16 units. On Windows the driver takes the system's own
 * assignment over itself, so the shared "remove the system assignment first"
 * note does not apply and only the Windows reason is shown.
 * The text tells to assign the shortcuts automatically or by hand, so the
 * dialog offers both beside OK, the default (Enter and Escape only close it).
 * A message box cannot label its buttons, hence the choice question.
 * @param {Func} AutoConfigure The auto-configure row's command.
 * @param {Func} ManualTutorial The manual setup tutorial row's command.
 * @param {Func} Ask (Title, Text, Labels, Done) shows the dialog: ChoiceQuestion_AskAmong.
 * @returns {Any} What Ask returns: the open dialog.
 */
GestureShowRecommendedInfo(AutoConfigure, ManualTutorial, Ask) {
	Auto := t("menu.gestures.auto_configure")
	Manual := t("menu.gestures.manual_tutorial")
	Actions := Map(Auto, AutoConfigure, Manual, ManualTutorial)
	return Ask(t("menu.gestures.info_title_windows"), GestureRecommendedInfoText(), [t("button.ok"), Auto, Manual],
		_GES_RecommendedInfoAnswer.Bind(Actions))
}

; Runs the row command of the clicked setup button through the menu dispatcher,
; which holds it until startup or a reload lets it run, as a click on its row;
; OK and Escape run nothing.
_GES_RecommendedInfoAnswer(Actions, Label) {
	if Actions.Has(Label)
		MenuCommandRun(Actions[Label], [])
}

/**
 * The « Infos… » text: the Windows reason, then the whole reason of every
 * greyed slot, whose row shows only its head (a Win32 menu row has no tooltip).
 * @returns {String}
 */
GestureRecommendedInfoText() {
	Text := t("menu.gestures.recommended_reason_windows")
	for Reason in GestureSystemUnavailableReasons()
		Text .= "`n`n" . Reason
	return Text
}

; True when the gestures feature is switched on in the loaded configuration.
_GES_IsEnabled() {
	global Features
	return Features.Has("gestures") and Features["gestures"].Has("enabled")
		and Features["gestures"]["enabled"] = true
}


; Whole-scope actions use the manifest owner, including the master and parameters,
; and apply live: the commit publishes the state the scope leaves (the
; assignments, the Gestures settings and the action parameters), which
; GestureRunSlotAction reads at each gesture; the raw touchpad reader follows
; the switch. Before, the scope reloaded the driver (menu-live-apply-2026-12-09).
; The clear also puts the touchpad back to its system state (the registry
; backup, or the Windows factory defaults): « comportement du système » means
; Windows' own gestures again, not only an empty Ergopti configuration. It runs
; first because its touchpad restart asks for elevation, which must not hold
; up the configuration commit.
; @param Mode {String} "recommended" or "clear".
; @param Options {Map} Ports: "touchpad_restore", "touchpad_notify", the
;   ConfigScopeCommitLive ports, "touchpad" (the reader's follow) and "rebuild".
; @returns {Map} The scope receipt: committed once live, or refused.
_GES_ApplyScope(Mode, Options := unset) {
	Selected := IsSet(Options) ? Options.Clone() : Map()
	if !(Selected is Map) || Selected.Has("supplement")
		throw ValueError("Gesture scope requires its own persistence supplement.")
	Touchpad := Mode == "clear" ? TouchpadRegistryClearFromScope(Selected) : ""
	Selected["supplement"] := GestureScopeResetOperations
	Receipt := ConfigScopeCommitLive("gestures", Mode,
		ConfigScopeManifestOperations.Bind("gestures", Mode,
			Map("action_parameters", ConfigScopeActionParameterPaths), Selected),
		_GES_ScopeState.Bind(Selected.Get("touchpad", 0)), Selected)
	if (Touchpad != "")
		Receipt["touchpad"] := Touchpad
	if Receipt["status"] == "committed" {
		LoggerInfo("Gestures", "Gestures scope '{1}' applied live, without a reload.", Mode)
		MenuFollowLiveChange("Gestures", Selected.Get("rebuild", 0))
	}
	return Receipt
}

; The state a gesture scope leaves: the slot rows give the assignments (a
; deleted slot its manifest default, as the boot reads it), the other rows the
; Gestures settings, and the removed parameters leave the live ones.
; @param TouchpadFn {Func|Integer} Replaces the raw touchpad reader's follow in tests.
; @param Snapshot {Object} The rendered image, unused: the rows say it all.
; @param Updates {Array} The committed rows.
; @returns {Func} The memory swap.
_GES_ScopeState(TouchpadFn, Snapshot, Updates) {
	global GestureAssignments
	Assignments := GestureAssignments.Clone()
	ClaimGestureRow(Row) {
		if Row.Section != "gestures"
			return false
		if Row.Key == "auto_configure_on_next_start"
			return true ; a boot-only marker: only the next start consumes it
		if !Assignments.Has(Row.Key)
			return false
		Assignments[Row.Key] := (Row.HasOwnProp("Delete") && Row.Delete)
			? ManifestDefaultFor("gestures." . Row.Key) : Row.Value
		return true
	}
	Patches := ConfigScopeFeaturePatches(Updates, ClaimGestureRow)
	Parameters := ConfigScopeLiveParameters(Updates)
	Swap() {
		global GestureAssignments, GestureActionParameters
		WasOn := _GES_IsEnabled()
		ConfigScopeApplyFeaturePatches(Patches)
		GestureAssignments := Assignments
		GestureActionParameters := Parameters
		IsOn := _GES_IsEnabled()
		if (IsOn != WasOn) {
			if HasMethod(TouchpadFn, "Call")
				TouchpadFn.Call(IsOn)
			else
				_GES_FollowRawTouchpad(IsOn)
		}
		return true
	}
	return Swap
}

; List provider: the slots grouped by finger count, fewest fingers first, in
; GESTURE_SLOTS order within a group. Each group opens with its declared header
; (status row fingers_N) and two groups are parted by finger_group_boundary, so
; the headers are the ones macOS declares per group.
; Row DATA since 2026-08-07, as on Linux: each label is the slot plus the action
; currently bound to it, which no static declaration can carry.
; A slot the system does not map to Ergopti's shortcut is greyed out with its
; reason key: the renderer ends the label with the reason's head only
; (« not configured »), as every greyed row with a reason, so the menu stays
; narrow; « Infos… » gives the whole reason. The availability is re-read at
; every build.
; @param ReadFn {Func|0} Injectable registry reader (tests); the real one when omitted.
_GES_SlotRows(ReadFn := 0) {
	global GESTURE_SLOTS
	GestureSystemRefresh(ReadFn)
	Groups := Map()
	for _, Slot in GESTURE_SLOTS {
		if !RegExMatch(Slot, "^[a-z]+_(\d+)", &Fingers)
			throw ValueError("Gesture slot without a finger count: " . Slot)
		Count := Integer(Fingers[1])
		if !Groups.Has(Count)
			Groups[Count] := []
		Groups[Count].Push(Slot)
	}
	; Spelled out, not built from the count, so the manifest reader gate sees
	; each declared header read.
	HeaderStatus := Map(3, "fingers_3", 4, "fingers_4")
	; A Map enumerates integer keys in ascending order.
	Rows := []
	for Count, Slots in Groups {
		if Rows.Length > 0 && !_GES_PushStatusRows(Rows, "finger_group_boundary")
			return []
		if !HeaderStatus.Has(Count) || !_GES_PushStatusRows(Rows, HeaderStatus[Count])
			return []
		for Slot in Slots
			Rows.Push(_GES_SlotRow(Slot))
	}
	return Rows
}

; Appends one declared status template of the slot list; false when it is
; missing or refused, so the caller publishes no partial list.
_GES_PushStatusRows(Rows, Status) {
	Declared := MenuRenderer_StatusRows("gestures_menu", "gesture_slots_ahk", Status)
	if !(Declared is Array)
		return false
	for Row in Declared
		Rows.Push(Row)
	return true
}

; Opens the action picker of one gesture slot, on its assignment of now.
; @param Slot {String}
; @returns {Any} What the picker returns.
GestureSlotOpenPicker(Slot) {
	global GestureAssignments
	return ShowActionPicker(t("gesture.slots." . Slot),
		GestureAssignments.Has(Slot) ? GestureAssignments[Slot] : "none",
		(Id) => SetGestureSlotAction(Slot, Id), false, GestureBindingId("gesture", Slot))
}

; One slot row: the slot, the action bound to it, and its availability. A
; swipe slot with a mode opens the shared swipe template (change action, mode,
; step), as on macOS; a tap slot opens its action picker directly.
_GES_SlotRow(Slot) {
	global GestureAssignments, GESTURE_ACTIONS, Features
	GestEnabled := Features.Has("gestures") and Features["gestures"].Has("enabled")
		and Features["gestures"]["enabled"] = true
	SlotLabel     := t("gesture.slots." . Slot)
	CurrentAction := GestureAssignments.Has(Slot) ? GestureAssignments[Slot] : "none"
	CurrentLabel  := GESTURE_ACTIONS.Has(CurrentAction)
		? GestureActionDisplayLabel(CurrentAction, GestureBindingId("gesture", Slot))
		: t("dialog.action_picker.disabled")
	ReasonKey := GestureSystemUnavailableReasonKey(Slot)
	PickAction := (*) => GestureSlotOpenPicker(Slot)
	Row := Map(
		"label",    LabelValue(SlotLabel, CurrentLabel),
		"disabled", !GestEnabled || ReasonKey != "")
	if (ReasonKey != "")
		Row["disabled_reason_key"] := ReasonKey
	Items := GestureSlotMode(Slot) != "" ? _GES_SwipeSlotItems(Slot, PickAction, GestEnabled) : false
	if (Items is Array)
		Row["items"] := Items
	else
		Row["action"] := PickAction
	return Row
}

; The shared swipe template of one slot: its action picker, its mode (x1 or
; incremental) and its step in millimetres, which only an incremental slot
; uses (gestures/adapters/raw_touchpad.ahk follows the fingers for it).
; @param Slot {String} A swipe slot with a mode.
; @param PickAction {Func} Opens the slot's action picker.
; @param Ready {Boolean} Whether gestures are on.
; @returns {Array|Boolean} Provider rows, false when a template is refused.
_GES_SwipeSlotItems(Slot, PickAction, Ready) {
	global GESTURE_SENSITIVITY_OPTIONS
	Incremental := GestureSlotMode(Slot) == "incremental"
	Step := GestureSlotSensitivity(Slot)
	Commands := Map(
		MenuCommand.GESTURE_SLOT_CHANGE_ACTION, PickAction,
		MenuCommand.GESTURE_MODE_SINGLE, (*) => GestureSetSlotMode(Slot, "x1"),
		MenuCommand.GESTURE_MODE_INCREMENTAL, (*) => GestureSetSlotMode(Slot, "incremental"))
	ModeRows := MenuRenderer_TemplateRows("gesture_slot_mode_commands", Commands, Map(
		"gesture_mode_is_single", () => !Incremental,
		"gesture_mode_is_incremental", () => Incremental), Map())
	StepRows := MenuRenderer_TemplateRows("gesture_sensitivity_head", Map(), Map(), Map())
	if !(ModeRows is Array) || !(StepRows is Array)
		return false
	Default := ManifestDefaultFor(ConfigKey.GESTURES_SENSITIVITIES . "." . Slot)
	for Value in GESTURE_SENSITIVITY_OPTIONS {
		Label := Format("{:.1f}", Value)
		if (Value = Default)
			Label .= " " . t("menu.gestures.default_sensitivity")
		StepRows.Push(Map("label", Label, "checked", Step != "" && Step = Value ? 1 : 0,
			"action", ((_s, _v) => (*) => GestureSetSlotSensitivity(_s, _v))(Slot, Value)))
	}
	Getters := Map(
		"gesture_slot_choice_ready", () => Ready ? true : false,
		"gesture_mode_current_label", () => t(Incremental ? "menu.gestures.mode_incremental" : "menu.gestures.mode_single"),
		"gesture_sensitivity_current_label", () => Step != "" ? Format("{:.1f}", Step) : "-",
		"gesture_mode_incremental_ready", () => Incremental)
	return MenuRenderer_TemplateRows("gesture_swipe_slot_menu", Commands, Getters,
		Map("gesture_mode_options", ModeRows, "gesture_sensitivity_options", StepRows))
}

; Applies a new action to a gesture slot, live: the assignment owner publishes
; GestureAssignments with the durable write and GestureRunSlotAction reads it
; at each gesture, so nothing is registered again; only the menu follows.
; @param Slot {String} Gesture slot id.
; @param ActionName {String} A catalogue action id, or "none".
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Boolean} False when nothing was committed.
SetGestureSlotAction(Slot, ActionName, RebuildFn := 0) {
	global GestureAssignments
	if !GestureAssignConfiguredAction(&GestureAssignments,
			"gesture", "gestures", Slot, ActionName)
		return false
	LoggerInfo("Gestures", "Gesture slot '{1}' runs '{2}' from now on, without a reload.", Slot, ActionName)
	Rebuilt := HasMethod(RebuildFn, "Call") ? RebuildFn.Call() : RebuildTrayMenu()
	if !((Rebuilt is Integer) && Rebuilt == 1)
		LoggerError("Gestures", "The gesture slot changed live, but the tray rebuild was refused; the menu shows it at its next rebuild.")
	return true
}

; Toggles the Gestures enabled state live. GestureRunSlotAction reads the switch
; at each gesture; only the raw touchpad reader, which the boot starts while
; gestures are on for the incremental swipes, follows it (menu-live-apply-2026-12-09).
; @param TouchpadFn {Func} Replaces the reader's start or stop in tests, given the new state.
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Boolean} False when nothing was committed.
ToggleGesturesEnabled(TouchpadFn := 0, RebuildFn := 0) {
	global Features
	NewVal := !_GES_IsEnabled()
	; v2-native write via the canonical manifest path — no v1->v2 translation.
	; WriteFeatureV2 derives the [gestures] section + the Features node from
	; the path and persists in lock-step (see settings/engine/preferences/feature_io.ahk).
	if !WriteFeatureV2(Features, ConfigKey.GESTURES_ENABLED, NewVal)
		return ConfigReportPersistenceFailure("the gestures enable toggle")
	NotifyFeature(t("menu.gestures.notify_title"), NewVal)
	if HasMethod(TouchpadFn, "Call")
		TouchpadFn.Call(NewVal)
	else
		_GES_FollowRawTouchpad(NewVal)
	LoggerInfo("Gestures", "Gestures switched {1} live, without a reload.", NewVal ? "on" : "off")
	return MenuFollowLiveChange("Gestures", RebuildFn)
}

; Starts or stops the raw touchpad reader with the switch, as the boot does:
; never in the headless test runner, which must not own raw input.
; @param Enabled {Boolean} The new state.
_GES_FollowRawTouchpad(Enabled) {
	global _RawTouchpadOwner, _GestureRawTouchpad, _AHK_DRY_RUN
	if IsSet(_AHK_DRY_RUN)
		return
	if !Enabled {
		RawTouchpadStop()
		_GestureRawTouchpad := false
		return
	}
	if !IsObject(_RawTouchpadOwner)
		_GestureRawTouchpad := RawTouchpadStart()
}





; ==================================
; ==================================
; ======= 1.X / Metrics menu =======
; ==================================
; ==================================
