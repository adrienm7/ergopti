; tests/unit/layout_matrix/test_live_matrix.ahk

; ==============================================================================
; MODULE: OS keyboard layout matrix: live features
; DESCRIPTION:
; The driver's real owners, output paths and trackers on a private foreground
; Edit running each class's real layout (layout_matrix_support.ahk). What
; reaches the Edit and the keyboard state afterwards are read from Windows,
; and every case ends with no modifier down. The AZERTY cells reproduce issue
; #109 and the AltGr Tab tap of 0c75d1cd02 with the real fake LCtrl Windows
; adds; the Kana and QWERTY cells prove nothing of it leaks where it has none.
; ==============================================================================

#Requires AutoHotkey v2.0

; ahk-parallel: session-exclusive the cases activate keyboard layouts, install the keyboard hook and send real keys to a foreground window.

; The tap-hold configuration of the reported gesture: LAlt tapped as
; Backspace, held as AltGr.
_LML_LAltAltGrTapHold() {
	global TapHold
	TapHold := Map("keys", Map("left_alt", Map("enabled", true, "tap_action", "backspace",
		"hold_modifier", "alt_gr", "hold_layer", "", "time_activation_seconds", 0.2)), "layers", Map())
}

; Issue #109 on the real layout: a 100 ms LAlt press through the real owner
; holding the layout's AltGr, then the real LAlt Backspace tap.
_LML_LAltTapIsOneBackspace(Class) {
	LM_Live(Class, _LML_LAltTapBody, "abc def")
}
_LML_LAltTapBody(Probe) {
	_LML_LAltAltGrTapHold()
	Clock := 900
	Result := TapHoldOwnImmediateModifier("left_alt", "SC038", ResolveHoldModifierKey("alt_gr", "left_alt"), 0.2,
		(*) => true, (*) => false, (*) => (Clock += 100), , , (*) => "")
	AssertTrue(Result["tap"], "a 100 ms LAlt press is a tap")
	AssertTrue(Result["released"], "the AltGr hold must be released")
	_LAltBackspaceTap()
	AssertEqual("abc de", LM_EditSettles(Probe.Edit, "abc de"),
		Probe.Class["label"] . ": the tap is one plain Backspace, never Ctrl+Backspace")
}
LM_Register("tap-hold altgr", "LAlt tapped as Backspace and held as AltGr types one Backspace", _LML_LAltTapIsOneBackspace)

; A synthetic AltGr hold: the layout's AltGr level types under it, the fake
; LCtrl appears exactly where the class says, and its release leaves nothing.
; The release goes through the owners' masked path: on QWERTY right Alt is a
; plain Alt, and a lone unmasked Alt release puts the window in menu mode.
_LML_SyntheticAltGrHold(Class) {
	LM_Live(Class, _LML_SyntheticAltGrBody)
}
_LML_SyntheticAltGrBody(Probe) {
	Class := Probe.Class
	Owner := TapHoldNewOwner()
	AltGr := KS_AltGrKeyName()
	Sample := ""
	AssertTrue(TapHoldSyntheticKeyDown(AltGr, Owner), "the owner presses the layout's AltGr")
	try {
		Sleep(30)
		AssertEqual(Class["family"] == "altgr", !!GetKeyState("LCtrl"),
			Class["label"] . ": Windows adds a fake LCtrl to AltGr exactly on an AltGr-family layout")
		Sample := LM_Win(Class, "altgr_sample")
		if IsObject(Sample)
			SendEvent(Format("{Blind}{sc{:03X}}", Sample[1]))
	} finally
		AssertTrue(_TapHoldReleaseOwnedModifier(AltGr, Owner), "the owner releases its AltGr")
	Expected := IsObject(Sample) ? Sample[2] : ""
	AssertEqual(Expected, LM_EditSettles(Probe.Edit, Expected), Class["label"] . ": what the AltGr level types")
}
LM_Register("tap-hold altgr", "a synthetic AltGr hold types the AltGr level and leaves no modifier", _LML_SyntheticAltGrHold)

; A synthetic AltGr hold with output under it: the tap-hold owner lifts it
; around the output (TapHoldSendWithOwnedKeyUp), so a hotstring or a tap sent
; meanwhile is never Ctrl+Alt+x nor Alt+x.
_LML_OutputUnderAltGr(Class) {
	LM_Live(Class, _LML_OutputUnderAltGrBody)
}
_LML_OutputUnderAltGrBody(Probe) {
	Owner := TapHoldNewOwner()
	AltGr := KS_AltGrKeyName()
	AssertTrue(TapHoldSyntheticKeyDown(AltGr, Owner))
	try {
		Sleep(20)
		TapHoldSendWithOwnedKeyUp(AltGr, (*) => TapHoldEmitKeyTap("BackSpace"))
		TapHoldSendWithOwnedKeyUp(AltGr, (*) => SendInput("{Text}xy"))
	} finally
		AssertTrue(_TapHoldReleaseOwnedModifier(AltGr, Owner))
	AssertEqual("xy", LM_EditSettles(Probe.Edit, "xy"), Probe.Class["label"] . ": output under a held AltGr is plain")
}
LM_Register("tap-hold altgr", "output sent during a synthetic AltGr hold is unmodified", _LML_OutputUnderAltGr)

; The AltGr key tapped on the real layout: the tracker, fed by the events
; Windows generates for it (a fake LCtrl first on an AltGr layout), must keep
; the tap (the AltGr key tapped as Tab typed nothing on AZERTY).
_LML_AltGrTapKeepsItsTap(Class) {
	if (Class["family"] == "plain")
		TestNotExecuted(Class["label"] . " has no AltGr key: its right Alt is a plain Alt, whose lone tap opens a menu")
	LM_Live(Class, _LML_AltGrTapBody)
}
_LML_AltGrTapBody(Probe) {
	Events := []
	Hook := InputHook("V L0")
	Hook.KeyOpt("{All}", "N")
	Hook.OnKeyDown := (Ih, Vk, Sc) => (Events.Push(Format("{:X}d", Vk)), TapHoldTrackKeyDownByScancode(Vk, Sc),
		TapHoldTrackOtherKeyActivityByScancode(Vk, Sc), TapHoldTrackAltGrLCtrl(Vk, Sc))
	Hook.OnKeyUp := (Ih, Vk, Sc) => (Events.Push(Format("{:X}u", Vk)), TapHoldTrackKeyUpByScancode(Vk, Sc),
		TapHoldTrackOtherKeyActivityByScancode(Vk, Sc))
	Hook.Start()
	try {
		LM_RawKey(0x138, false)
		Sleep(40)
		LM_RawKey(0x138, true)
		Sleep(150)
	} finally Hook.Stop()
	Wire := ""
	for _, Event in Events
		Wire .= (Wire == "" ? "" : " ") . Event
	SawFakeLCtrl := InStr(" " . Wire, " A2d") > 0
	AssertEqual(Probe.Class["family"] == "altgr", SawFakeLCtrl,
		Probe.Class["label"] . ": Windows adds a fake LCtrl to the AltGr key exactly on an AltGr layout: " . Wire)
	AssertTrue(_TH_TapHoldTrackState.Has("alt_gr"), "the tracker saw the AltGr key: " . Wire)
	AssertFalse(_TH_TapHoldTrackState["alt_gr"]["canceled_by_activity"],
		Probe.Class["label"] . ": AltGr's own events must not cancel its tap: " . Wire)
}
LM_Register("tap-hold altgr", "the AltGr key's own real events keep its tap", _LML_AltGrTapKeepsItsTap)

; A key another program injects, as a remapper does when it turns the Copilot
; key (Win+Shift+F23) into Ctrl: AutoHotkey never sees it physically, so the
; release wait answered at once and a tap-hold's press was a zero-length bounce
; whose tap never ran. The wait must last as long as the system holds the key.
; F23 is the Copilot key's own code and no driver binds it.
_LML_InjectedPressIsTimed(Class) {
	LM_Live(Class, _LML_InjectedPressBody)
}
_LML_InjectedPressBody(Probe) {
	global _TH_SyntheticHeldKeys
	Release := () => LM_RawKey(0x6E, true)
	LM_RawKey(0x6E, false)
	; The driver's own synthetic hold of the key is no injected press: a
	; physical press released before its thread ran would wait for that hold.
	_TH_SyntheticHeldKeys := Map("F23", 1)
	AssertFalse(KS_ForeignPressHeld("SC06E"), Probe.Class["label"] . ": the driver's own hold is not foreign")
	_TH_SyntheticHeldKeys := Map()
	AssertTrue(KS_ForeignPressHeld("SC06E"), Probe.Class["label"] . ": the system holds the injected key")
	SetTimer(Release, -150)
	Started := A_TickCount
	try {
		AssertTrue(KS_WaitReleased("SC06E", 2), "the injected release ends the wait")
		Elapsed := A_TickCount - Started
		Assert(Elapsed >= 100, Probe.Class["label"] . ": an injected press lasts until its release, not 0 ms (" . Elapsed . " ms)")
		AssertFalse(KS_ForeignPressHeld("SC06E"), "a released key is not held")
	} finally {
		SetTimer(Release, 0)
		if (DllCall("GetAsyncKeyState", "Int", 0x86, "Short") & 0x8000)
			LM_RawKey(0x6E, true)
	}
}
LM_Register("tap-hold injected", "a key another program injects is held until its release", _LML_InjectedPressIsTimed)

; Text output through each send primitive reaches the Edit exactly on every
; layout, accented and non-Latin-1 characters included.
_LML_TextSending(Class) {
	LM_Live(Class, _LML_TextSendingBody)
}
_LML_TextSendingBody(Probe) {
	Text := "éàçœ€ÿÊ"
	SendInput("{Text}" . Text)
	Expected := Text
	AssertEqual(Expected, LM_EditSettles(Probe.Edit, Expected), Probe.Class["label"] . ": SendInput text")
	SendEvent("{Text}" . Text)
	Expected .= Text
	AssertEqual(Expected, LM_EditSettles(Probe.Edit, Expected), Probe.Class["label"] . ": SendEvent text")
	SendLevel(4)
	SendEvent("{Text}" . Text)
	SendLevel(0)
	Expected .= Text
	AssertEqual(Expected, LM_EditSettles(Probe.Edit, Expected), Probe.Class["label"] . ": SendEvent text at a send level")
	TapHoldEmitKeyTap("BackSpace")
	Expected := SubStr(Expected, 1, -1)
	AssertEqual(Expected, LM_EditSettles(Probe.Edit, Expected), Probe.Class["label"] . ": the driver's key tap")
}
LM_Register("text sending", "SendInput, SendEvent and send-level text reach the window exactly", _LML_TextSending)

; Modifier shortcuts the driver sends: Ctrl+A selects all, Shift+Home
; selects, on whatever letter the layout puts where.
_LML_Shortcuts(Class) {
	LM_Live(Class, _LML_ShortcutsBody, "abc")
}
_LML_ShortcutsBody(Probe) {
	SendEvent("^a")
	SendEvent("{Text}x")
	AssertEqual("x", LM_EditSettles(Probe.Edit, "x"), Probe.Class["label"] . ": Ctrl+A selects all")
	SendInput("{Text}yz")
	SendInput("+{Home}")
	SendInput("{Text}w")
	AssertEqual("w", LM_EditSettles(Probe.Edit, "w"), Probe.Class["label"] . ": Shift+Home selects")
}
LM_Register("shortcuts", "Ctrl and Shift chords act on the window and leave no modifier", _LML_Shortcuts)

; The layout's dead key composes in the window: the driver's keyboard hook
; does not eat or double the dead state.
_LML_DeadKey(Class) {
	if !IsObject(LM_Win(Class, "dead_key"))
		TestNotExecuted(Class["label"] . " records no dead key")
	LM_Live(Class, _LML_DeadKeyBody)
}
_LML_DeadKeyBody(Probe) {
	Dead := LM_Win(Probe.Class, "dead_key")
	SendEvent(Format("{sc{:03X}}{sc{:03X}}", Dead[1], Dead[2]))
	AssertEqual(Dead[3], LM_EditSettles(Probe.Edit, Dead[3]), Probe.Class["label"] . ": dead key composes")
}
LM_Register("dead keys", "the layout's dead key composes through the hook", _LML_DeadKey)
