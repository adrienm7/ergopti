; tests/unit/modules/keymap/test_layout_emulation_hotkeys.ahk

; The built-in emulation's hotkeys exist whatever its switch and are turned on
; or off together (modules/keymap/layout/layout_emulation_hotkeys.ahk). Before,
; they were registered at start only when the switch was on, and the switch and
; the Layout category reloaded the driver (tray-live-emulation-2026-12-12).

#Requires AutoHotkey v2.0




; ========================================
; ========================================
; ======= 1/ Fixtures =================
; ========================================
; ========================================

; Runs Body against a sealed owner holding two variants (a global one and a
; criterion one) and one letter, the emulation off, then restores every state
; the owner and the switch hold.
_LEH_WithOwner(Body) {
	global Features, RemappedList
	State := _LayoutEmulationState()
	Saved := State.Clone()
	SavedFeatures := Features
	SavedList := RemappedList
	Criterion := (*) => true
	try {
		State["stage"] := "ready"
		State["on"] := false
		State["criterion"] := 0
		State["variants"] := [Map("name", "*SC010", "criterion", 0), Map("name", "~SC011", "criterion", Criterion)]
		State["remapped"] := Map("a", "SC010")
		Features := Map("layout", Map(ConfigLeaf.ERGOPTI_BASE, false))
		RemappedList := Map()
		Body.Call(State, Criterion)
	} finally {
		State.Clear()
		for Key, Value in Saved
			State[Key] := Value
		Features := SavedFeatures
		RemappedList := SavedList
	}
}

; Ports that record every native call and every follower.
_LEH_Ports(Calls, ThrowOn := "") {
	Hot(Name, Action) {
		if (Name . "=" . Action) == ThrowOn
			throw Error("refused")
		Calls.Push(Name . "=" . Action)
	}
	Select(Criterion := 0) {
		Calls.Push(Criterion ? "hotif:criterion" : "hotif:global")
	}
	return Map("hotkey", Hot, "hotif", Select,
		"slots", () => (Calls.Push("slots"), true),
		"broker", () => (Calls.Push("broker"), true))
}

_LEH_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (Text == "" ? "" : " ") . Item
	return Text
}





; ========================================
; ========================================
; ======= 2/ The switch flips live =======
; ========================================
; ========================================

_LEH_SwitchFlipsEveryVariant() {
	_LEH_WithOwner(_LEH_SwitchFlipsEveryVariantBody)
}

_LEH_SwitchFlipsEveryVariantBody(State, Criterion) {
	global Features, RemappedList
	Calls := []
	Features["layout"][ConfigLeaf.ERGOPTI_BASE] := true
	AssertTrue(LayoutEmulationFollow(_LEH_Ports(Calls)), "the switch on is followed live")
	AssertEqual("hotif:global *SC010=On hotif:criterion ~SC011=On hotif:global slots broker", _LEH_Join(Calls),
		"every variant is turned on under its own criterion, then the slots and the Win broker follow")
	AssertTrue(LayoutEmulationIsOn(), "the emulation's hotkeys are on")
	AssertEqual("SC010", RemappedList.Get("a", ""), "the emulation's letters are published")
	Calls.Length := 0
	AssertTrue(LayoutEmulationFollow(_LEH_Ports(Calls)), "an unchanged switch is settled")
	AssertEqual("", _LEH_Join(Calls), "nothing is flipped twice")
	Features["layout"][ConfigLeaf.ERGOPTI_BASE] := false
	AssertTrue(LayoutEmulationFollow(_LEH_Ports(Calls)), "the switch off is followed live")
	AssertEqual("hotif:global *SC010=Off hotif:criterion ~SC011=Off hotif:global slots broker", _LEH_Join(Calls))
	AssertFalse(LayoutEmulationIsOn())
	AssertEqual(0, RemappedList.Count, "no letter is published while the emulation is off")
	AssertEqual("SC010", LayoutEmulationRemapped().Get("a", ""), "the owner keeps the emulation's letters")
}
Test("layout emulation: the switch turns every emulation hotkey on or off live (tray-live-emulation-2026-12-12)",
	_LEH_SwitchFlipsEveryVariant)

_LEH_RefusedFlipTurnsBack() {
	_LEH_WithOwner(_LEH_RefusedFlipTurnsBackBody)
}

_LEH_RefusedFlipTurnsBackBody(State, Criterion) {
	global Features, RemappedList
	Calls := []
	Features["layout"][ConfigLeaf.ERGOPTI_BASE] := true
	Published := RemappedList
	AssertFalse(LayoutEmulationFollow(_LEH_Ports(Calls, "~SC011=On")), "a refused flip reports a reload")
	AssertEqual("hotif:global *SC010=On hotif:criterion hotif:global *SC010=Off hotif:global", _LEH_Join(Calls),
		"the variant already flipped is turned back and the followers never run")
	AssertFalse(LayoutEmulationIsOn(), "the owner keeps the state the hook keeps")
	AssertTrue(RemappedList == Published, "the published letters are unchanged")
}
Test("layout emulation: a refused flip turns back the variants already flipped (tray-live-emulation-2026-12-12)",
	_LEH_RefusedFlipTurnsBack)

; An owner that never sealed cannot flip: the caller reloads.
_LEH_UnsealedOwnerRefuses() {
	State := _LayoutEmulationState()
	Saved := State["stage"]
	try {
		State["stage"] := "idle"
		AssertFalse(LayoutEmulationFollow(_LEH_Ports([])), "an unsealed owner refuses")
	} finally State["stage"] := Saved
}
Test("layout emulation: an owner that never sealed refuses the live switch (tray-live-emulation-2026-12-12)",
	_LEH_UnsealedOwnerRefuses)

; The accented chords outrank the emulation's global chords, so they stand down
; while its hotkeys are on.
_LEH_AccentedChordsStandDown() {
	_LEH_WithOwner(_LEH_AccentedChordsStandDownBody)
}

_LEH_AccentedChordsStandDownBody(State, Criterion) {
	State["on"] := true
	for Prefix in ACCENTED_SHORTCUT_PREFIXES
		for Sc in ["SC003", "SC008", "SC00A", "SC012"]
			AssertFalse(_AccentedShortcutIsActive(Prefix . Sc), Prefix . Sc . " stands down under the emulation")
}
Test("layout emulation: the accented chords stand down while the emulation is on (tray-live-emulation-2026-12-12)",
	_LEH_AccentedChordsStandDown)

; The boot registers the block whatever the switch, through the owner.
_LEH_BootRegistersWhateverTheSwitch() {
	; The boot block is top-level code: read the file that owns RemapKey, wherever it lives.
	Owner := _DriverProductionFileForSymbol("RemapKey", _DriverDir)
	AssertTrue(Owner != "", "the layout boot owner must exist")
	Source := FileRead(Owner, "UTF-8")
	Begin := InStr(Source, "LayoutEmulationHotkeysBegin(")
	Seal := InStr(Source, "LayoutEmulationHotkeysSeal(RemappedList)")
	Accented := InStr(Source, "`nAccentedShortcuts_Register()")
	AssertTrue(Begin > 0 && Seal > Begin && Accented > Seal, "the block is recorded, sealed, then the accented chords follow")
	Block := SubStr(Source, Begin, Seal - Begin)
	AssertEqual(0, InStr(Block, "`nif "), "no switch decides at boot whether a variant exists")
	AssertTrue(InStr(Block, "RegisterLayoutRowPassthrough(LayoutEmulationHotkey, LayoutEmulationHotIf)") > 0,
		"the row passthrough registers through the owner")
	AssertTrue(InStr(Block, ", LayoutEmulationHotkey)") > 0, "RemapKey registers through the owner")
	AssertTrue(InStr(Block, "LayoutEmulationHotkey(DeadSc,") > 0, "the dead keys register through the owner")
	Win := _DriverFuncBody("_RemapWinCriterion")
	AssertTrue(Win != "" && InStr(Win, "LayoutEmulationIsOn()") > 0, "the Win fallback stands down with the emulation off")
}
Test("layout emulation: the boot registers the block whatever the switch (tray-live-emulation-2026-12-12)",
	_LEH_BootRegistersWhateverTheSwitch)





; =================================================
; =================================================
; ======= 3/ The keyboard slots follow ==========
; =================================================
; =================================================

; A Ctrl slot on a letter the emulation remaps shares its layout variant while
; the emulation is on and takes its own hotkey while it is off.
_LEH_SlotsFollowTheEmulation() {
	global RemappedList, KeyboardShortcutAssignments, CategoryEnabled
	Slot := "primary_b"
	Bindings := _KeyboardShortcutBindings()
	Chords := _KeyboardShortcutLayoutChords()
	SavedBinding := Bindings.Get(Slot, 0)
	SavedList := RemappedList
	HadAssignments := IsSet(KeyboardShortcutAssignments)
	SavedAssignments := HadAssignments ? KeyboardShortcutAssignments : 0
	SavedCategories := CategoryEnabled.Clone()
	Calls := []
	Unbind(Handle) => (Calls.Push("unbind " . Handle), true)
	SetEnabled(Handle, Enabled) => (Calls.Push(Handle . "=" . (Enabled ? "on" : "off")), true)
	Bind(Chord, Callback) => (Calls.Push("bind " . Chord), "h-own")
	try {
		CategoryEnabled["Shortcuts"] := true
		KeyboardShortcutAssignments := Map(Slot, "tab_next")
		RemappedList := Map("b", "SC014")
		Chords["^SC014"] := Slot
		_KeyboardShortcutRecordBinding(Slot, "layout")
		; Off: the letter is the host layout's again.
		RemappedList := Map()
		AssertTrue(KeyboardShortcutsFollowLayout(Unbind, SetEnabled, Bind), "the emulation off is followed")
		AssertEqual(1, Calls.Length, "one hotkey of its own is bound")
		AssertEqual(1, InStr(Calls[1], "bind "), "it is bound by the boot's rules")
		AssertFalse(Chords.Has("^SC014"), "the layout variant no longer runs the slot")
		AssertEqual("handle", Bindings[Slot]["kind"])
		AssertEqual("h-own", Bindings[Slot]["handle"])
		; Unchanged: nothing moves.
		Calls.Length := 0
		AssertTrue(KeyboardShortcutsFollowLayout(Unbind, SetEnabled, Bind))
		AssertEqual(0, Calls.Length, "a slot already on its key is left alone")
		; On: the slot shares the layout's own variant again.
		RemappedList := Map("b", "SC014")
		AssertTrue(KeyboardShortcutsFollowLayout(Unbind, SetEnabled, Bind), "the emulation on is followed")
		AssertEqual("unbind h-own", _LEH_Join(Calls), "its own hotkey is released")
		AssertEqual(Slot, Chords.Get("^SC014", ""), "the layout variant runs the slot")
		AssertEqual("layout", Bindings[Slot]["kind"])
	} finally {
		if Chords.Has("^SC014")
			Chords.Delete("^SC014")
		RemappedList := SavedList
		KeyboardShortcutAssignments := HadAssignments ? SavedAssignments : unset
		CategoryEnabled := SavedCategories
		if (SavedBinding is Map)
			Bindings[Slot] := SavedBinding
		else if Bindings.Has(Slot)
			Bindings.Delete(Slot)
	}
}
Test("layout emulation: the keyboard slots follow the emulation live (tray-live-emulation-2026-12-12)",
	_LEH_SlotsFollowTheEmulation)
