; tests/unit/gestures/engine/test_gesture_menu_doors.ahk

; ==============================================================================
; MODULE: What the Gestures Menu Rows Reach
; DESCRIPTION:
; The rows of the Gestures menu hand their click to the picker, the writers,
; the raw touchpad reader and the tray. Here the menu file runs in its own
; process, with doubles for those owners, so each default path is observed
; without a window, a registry write or a raw input registration.
; ==============================================================================

#Requires AutoHotkey v2.0

; The report of one child run of the menu file, without carriage returns.
_GMND_Run(Script) {
	return StrReplace(_GMNU_RunChild("gestures\ui\menu\gestures.ahk", Script), "`r")
}

_GMND_BuildScript() {
	return [
		'global Features := Map("gestures", Map("enabled", true))',
		'global Commands := Map()',
		'BuildGesturesMenu()',
		'Commands[MenuCommand.SCOPE_CLEAR].Call()',
		'; doubles',
		'MenuRenderer_Build(Key, Category, Dynamic, Groups, Providers, Given, Getters) {',
		'	global Commands := Given',
		'	return 0',
		'}',
		'MenuStartupUiCommand(Callback, ReadyFn) => Callback',
		'MenuStartupDiagnosticsReady() => true',
		'TouchpadRegistryRestore(*) => "restored"',
		'TouchpadRegistryClearFromScope(Options) {',
		'	Note("restore port=" . Options["touchpad_restore"].Name)',
		'	return "restored"',
		'}',
		'GestureScopeResetOperations(*) => []',
		'ConfigScopeManifestOperations(*) => []',
		'ConfigScopeActionParameterPaths(*) => []',
		'ConfigScopeCommitLive(Id, Mode, Operations, State, Options) {',
		'	Note("commit " . Id . " " . Mode)',
		'	return Map("status", "refused")',
		'}',
		'LoggerStart(*) => 0',
		'LoggerSuccess(*) => 0',
		'LoggerError(Tag, Text, *) => Note("error " . Tag . ": " . Text)',
		'LoggerInfo(Tag, Text, Args*) => Note("info " . Tag . ": " . Format(Text, Args*))',
		't(Key, *) => Key']
}

_GMND_Build() {
	AssertEqual("restore port=TouchpadRegistryRestore`ncommit gestures clear`n", _GMND_Run(_GMND_BuildScript()),
		"the tray menu clears the real touchpad, and a refused clear is not announced")
}
Test("gestures menu: the tray clear restores the real touchpad", _GMND_Build)

_GMND_PickerScript() {
	return [
		'global GestureAssignments := Map("tap_3", "copy")',
		'global Accept := true, Rebuilt := 1',
		'Note("opened=" . GestureSlotOpenPicker("tap_3"))',
		'Note("opened=" . GestureSlotOpenPicker("tap_4"))',
		'global Accept := false',
		'Note("refused=" . SetGestureSlotAction("tap_3", "paste"))',
		'global Accept := true',
		'for Answer in [0, 2, "1"] {',
		'	global Rebuilt := Answer',
		'	Note("broken=" . SetGestureSlotAction("tap_4", "cut"))',
		'}',
		'Note("own=" . SetGestureSlotAction("tap_4", "cut", () => 1))',
		'; doubles',
		'ShowActionPicker(Title, Current, OnConfirm, ShowNative, BindingId) {',
		'	Note("picker " . Title . "|" . Current . "|native=" . ShowNative . "|" . BindingId)',
		'	Note("picked=" . OnConfirm.Call("paste"))',
		'	return "picker window"',
		'}',
		'GestureBindingId(Scope, Slot) => Scope . "/" . Slot',
		'GestureAssignConfiguredAction(&Target, Scope, Section, Slot, Action) {',
		'	global Accept',
		'	Note("assign " . Scope . " " . Section . " " . Slot . " " . Action)',
		'	return Accept',
		'}',
		'RebuildTrayMenu() {',
		'	global Rebuilt',
		'	Note("rebuild")',
		'	return Rebuilt',
		'}',
		'LoggerStart(*) => 0',
		'LoggerSuccess(*) => 0',
		'LoggerError(Tag, Text, *) => Note("error " . Tag . ": " . Text)',
		'LoggerInfo(Tag, Text, Args*) => Note("info " . Tag . ": " . Format(Text, Args*))',
		't(Key, *) => Key']
}

_GMND_Picker() {
	Report := _GMND_Run(_GMND_PickerScript())
	AssertContains(Report, "picker gesture.slots.tap_3|copy|native=0|gesture/tap_3`n"
		. "assign gesture gestures tap_3 paste`n"
		. "info Gestures: Gesture slot 'tap_3' runs 'paste' from now on, without a reload.`nrebuild`npicked=1`n"
		. "opened=picker window`n", "the picker opens on the assignment and stores the pick")
	AssertContains(Report, "picker gesture.slots.tap_4|none|native=0|gesture/tap_4`n",
		"an unassigned slot opens on none")
	AssertContains(Report, "assign gesture gestures tap_3 paste`nrefused=0`n", "a refused pick rebuilds nothing")
	Broken := "info Gestures: Gesture slot 'tap_4' runs 'cut' from now on, without a reload.`nrebuild`n"
		. "error Gestures: The gesture slot changed live, but the tray rebuild was refused; "
		. "the menu shows it at its next rebuild.`nbroken=1`n"
	StrReplace(Report, Broken,,, &Refused)
	AssertEqual(3, Refused, "anything but the integer 1 is a refused rebuild: " . Report)
	AssertContains(Report, "assign gesture gestures tap_4 cut`n"
		. "info Gestures: Gesture slot 'tap_4' runs 'cut' from now on, without a reload.`nown=1`n",
		"an accepted rebuild logs no error")
}
Test("gestures menu: a slot picker stores its choice and rebuilds the tray", _GMND_Picker)

_GMND_ToggleScript() {
	return [
		'global Features := Map("gestures", Map("enabled", false))',
		'global _RawTouchpadOwner := "", _GestureRawTouchpad := "unset", WriteOk := true',
		'Note("on=" . ToggleGesturesEnabled())',
		'Note("state=" . _GestureRawTouchpad)',
		'Note("off=" . ToggleGesturesEnabled())',
		'Note("state=" . _GestureRawTouchpad)',
		'global _RawTouchpadOwner := Map()',
		'ToggleGesturesEnabled()',
		'global WriteOk := false',
		'Note("refused=" . ToggleGesturesEnabled())',
		'; doubles',
		'WriteFeatureV2(Tree, Path, Value) {',
		'	global WriteOk',
		'	Note("write " . Path . "=" . Value)',
		'	if WriteOk',
		'		Tree["gestures"]["enabled"] := Value',
		'	return WriteOk',
		'}',
		'ConfigReportPersistenceFailure(Context) {',
		'	Note("not saved: " . Context)',
		'	return false',
		'}',
		'NotifyFeature(Label, Enabled) => Note("notify " . Label . " " . Enabled)',
		'MenuFollowLiveChange(Source, RebuildFn := 0) {',
		'	Note("follow menu " . Source)',
		'	return true',
		'}',
		'RawTouchpadStart() {',
		'	Note("reader start")',
		'	return "started"',
		'}',
		'RawTouchpadStop() => Note("reader stop")',
		'LoggerStart(*) => 0',
		'LoggerSuccess(*) => 0',
		'LoggerError(Tag, Text, *) => Note("error " . Tag . ": " . Text)',
		'LoggerInfo(Tag, Text, Args*) => Note("info " . Tag . ": " . Format(Text, Args*))',
		't(Key, *) => Key']
}

_GMND_Toggle() {
	Switched(On) => "write gestures.enabled=" . On . "`nnotify menu.gestures.notify_title " . On . "`n"
	Followed(Word) => "info Gestures: Gestures switched " . Word . " live, without a reload.`nfollow menu Gestures`n"
	AssertEqual(Switched(1) . "reader start`n" . Followed("on") . "on=1`nstate=started`n"
		. Switched(0) . "reader stop`n" . Followed("off") . "off=1`nstate=0`n"
		. Switched(1) . Followed("on")
		. "write gestures.enabled=0`nnot saved: the gestures enable toggle`nrefused=0`n",
		_GMND_Run(_GMND_ToggleScript()), "the reader follows the switch and is never started twice")
}
Test("gestures menu: the master switch starts and stops the touchpad reader", _GMND_Toggle)

_GMND_HeadlessScript() {
	return [
		'global Features := Map("gestures", Map("enabled", false))',
		'global _RawTouchpadOwner := "", _AHK_DRY_RUN := false',
		'ToggleGesturesEnabled()',
		'ToggleGesturesEnabled()',
		'; doubles',
		'WriteFeatureV2(Tree, Path, Value) {',
		'	Tree["gestures"]["enabled"] := Value',
		'	return true',
		'}',
		'NotifyFeature(*) => 0',
		'MenuFollowLiveChange(*) => true',
		'RawTouchpadStart() {',
		'	Note("reader start")',
		'	return "started"',
		'}',
		'RawTouchpadStop() => Note("reader stop")',
		'LoggerStart(*) => 0',
		'LoggerSuccess(*) => 0',
		'LoggerError(Tag, Text, *) => Note("error " . Tag . ": " . Text)',
		'LoggerInfo(Tag, Text, Args*) => Note("info " . Tag . ": " . Format(Text, Args*))',
		't(Key, *) => Key']
}

_GMND_Headless() {
	Report := _GMND_Run(_GMND_HeadlessScript())
	AssertContains(Report, "switched on live")
	AssertContains(Report, "switched off live")
	AssertFalse(InStr(Report, "reader "), "the headless runner never owns raw input: " . Report)
}
Test("gestures menu: the headless runner never touches the touchpad reader", _GMND_Headless)

_GMND_ScopeScript() {
	return [
		'global Features := Map("gestures", Map("enabled", false))',
		'global _RawTouchpadOwner := "", GestureAssignments := Map(), GestureActionParameters := Map()',
		'Swap := _GES_ScopeState(0, 0, [])',
		'Note("swapped=" . Swap.Call())',
		'; doubles',
		'ConfigScopeFeaturePatches(*) => []',
		'ConfigScopeLiveParameters(*) => Map()',
		'ConfigScopeApplyFeaturePatches(*) {',
		'	global Features',
		'	Features["gestures"]["enabled"] := true',
		'}',
		'RawTouchpadStart() {',
		'	Note("reader start")',
		'	return "started"',
		'}',
		'RawTouchpadStop() => Note("reader stop")',
		'LoggerStart(*) => 0',
		'LoggerSuccess(*) => 0',
		'LoggerError(Tag, Text, *) => Note("error " . Tag . ": " . Text)',
		'LoggerInfo(Tag, Text, Args*) => Note("info " . Tag . ": " . Format(Text, Args*))',
		't(Key, *) => Key']
}

_GMND_Scope() {
	AssertEqual("reader start`nswapped=1`n", _GMND_Run(_GMND_ScopeScript()),
		"a scope that switches gestures on starts the reader")
}
Test("gestures menu: a scope that flips the switch moves the touchpad reader", _GMND_Scope)
