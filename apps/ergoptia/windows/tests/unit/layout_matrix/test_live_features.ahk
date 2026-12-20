; tests/unit/layout_matrix/test_live_features.ahk

; ==============================================================================
; MODULE: OS keyboard layout matrix: live driver features
; DESCRIPTION:
; The driver features beyond AltGr, each on a private foreground Edit running
; every class's real layout (layout_matrix_support.ahk): sustained modifiers
; and chords through TextPressKey, the Left-Ctrl tap-hold, a layer hold, the
; navigation layer, accented-key shortcuts, CapsWord, hotstrings (plain,
; dead-key and AltGr-typed triggers) and the magic repeat key. What reaches the
; Edit is read from Windows, and every case ends with no modifier down.
; ==============================================================================

#Requires AutoHotkey v2.0

; ahk-parallel: session-exclusive the cases activate keyboard layouts, install the keyboard hook and send real keys to a foreground window.





; ==========================================
; ==========================================
; ======= 1/ Modifiers and tap-holds =======
; ==========================================
; ==========================================

; Sustained modifier edges through the driver's key funnel: a RAlt held with
; TextPressKey and the AltGr sample typed under it, then plain chords. On an
; AltGr-family layout (the only one where RAlt is AltGr and not a plain Alt
; that would enter menu mode) the RAlt Up sent with SendInput left the fake
; LCtrl down (0c75d1cd02); afterwards Ctrl+A and Shift+Home act as chords.
_LMF_TextPressKeyModifiers(Class) {
	LM_Live(Class, _LMF_TextPressKeyBody, "abc")
}
_LMF_TextPressKeyBody(Probe) {
	Class := Probe.Class
	Sample := LM_Win(Class, "altgr_sample")
	Typed := "abc"
	if (Class["family"] == "altgr") {
		AssertTrue(TextPressKey("RAlt", "Down"), "the funnel presses RAlt")
		try {
			Sleep(20)
			if IsObject(Sample)
				LM_RawKey(Sample[1], false), LM_RawKey(Sample[1], true)
		} finally
			AssertTrue(TextPressKey("RAlt", "Up"), "the funnel releases RAlt")
		Sleep(30)
		AssertFalse(GetKeyState("LCtrl"), Class["label"] . ": no LCtrl survives the RAlt Up")
		Typed .= Sample[2]
		AssertEqual(Typed, LM_EditSettles(Probe.Edit, Typed), Class["label"] . ": RAlt held through the funnel")
	}
	AssertTrue(TextPressKey("a", ["Ctrl"]), "the funnel sends Ctrl+A")
	SendInput("{Text}xy")
	AssertEqual("xy", LM_EditSettles(Probe.Edit, "xy"), Class["label"] . ": Ctrl+A selects all")
	AssertTrue(TextPressKey("Home", ["Shift"]), "the funnel sends Shift+Home")
	SendInput("{Text}w")
	AssertEqual("w", LM_EditSettles(Probe.Edit, "w"), Class["label"] . ": Shift+Home selects")
}
LM_Register("modifier combos", "TextPressKey sustained RAlt and chords leave no modifier", _LMF_TextPressKeyModifiers)

; The Left-Ctrl tap-hold (hold = Ctrl): held, a key under it is a Ctrl chord;
; tapped, its tap action (Backspace) is a plain key, never Ctrl+Backspace.
_LMF_LeftCtrlTapHold(Class) {
	LM_Live(Class, _LMF_LeftCtrlBody, "abc def")
}
_LMF_LeftCtrlBody(Probe) {
	global TapHold
	TapHold := Map("keys", Map("left_ctrl", Map("enabled", true, "tap_action", "backspace",
		"hold_modifier", "ctrl", "hold_layer", "", "time_activation_seconds", 0.2)), "layers", Map())
	Label := Probe.Class["label"]
	ModKey := ResolveHoldModifierKey("ctrl", "left_ctrl")
	Clock := 1000
	; Pressed alone a modifier taps up to the lone tap window, so the chord is
	; what makes this press a hold: production reads it from the key history.
	Hold := TapHoldOwnImmediateModifier("left_ctrl", "SC01D", ModKey, 0.2,
		(*) => (SendEvent("{Blind}{End}{Left}"), true), (*) => false, (*) => (Clock += 400), , ,
		(*) => "other key")
	AssertFalse(Hold["tap"], "a press with a chord under it is a hold")
	SendInput("{Text}|")
	AssertEqual("abc |def", LM_EditSettles(Probe.Edit, "abc |def"), Label . ": Left under the Ctrl hold moves by word")
	Tap := TapHoldOwnImmediateModifier("left_ctrl", "SC01D", ModKey, 0.2,
		(*) => true, (*) => false, (*) => (Clock += 100), , , (*) => "")
	AssertTrue(Tap["tap"], "a 100 ms press is a tap")
	TapHoldEmitKeyTap("BackSpace")
	AssertEqual("abc def", LM_EditSettles(Probe.Edit, "abc def"), Label . ": the tap is one plain Backspace")
}
LM_Register("tap-hold ctrl", "the Left-Ctrl tap-hold holds Ctrl and taps a plain key", _LMF_LeftCtrlTapHold)

; A layer hold (LAlt held as the navigation layer): the real ActivateLayer and
; DisableLayer, the layer's Home sent under it, and nothing held afterwards.
_LMF_LayerHold(Class) {
	LM_Live(Class, _LMF_LayerHoldBody, "abc")
}
_LMF_LayerHoldBody(Probe) {
	global LayerEnabled
	SavedLayer := LayerEnabled
	try {
		LayerEnabled := false
		Clock := 1000
		Result := TapHoldOwnImmediateLayer("left_alt", "SC038", 0.2,
			(*) => (AssertTrue(LayerEnabled, "the layer is on under the hold"), ActionLayer("{Home}"), true),
			(*) => false, (*) => (Clock += 400))
		AssertTrue(Result["activated"], "the hold activates the layer")
		AssertFalse(Result["tap"], "a 400 ms press is a hold")
		AssertFalse(LayerEnabled, "the release disables the layer")
	} finally LayerEnabled := SavedLayer
	SendInput("{Text}x")
	AssertEqual("xabc", LM_EditSettles(Probe.Edit, "xabc"), Probe.Class["label"] . ": the layer's Home moved the caret")
}
LM_Register("tap-hold layer", "a layer hold sends its layer action and leaves no modifier", _LMF_LayerHold)

; The navigation layer's actions, alone and under a held Shift (the layer
; hotkeys carry *, so Shift+Left selects).
_LMF_NavLayer(Class) {
	LM_Live(Class, _LMF_NavLayerBody, "abcd")
}
_LMF_NavLayerBody(Probe) {
	Label := Probe.Class["label"]
	ActionLayer("{Left}")
	SendInput("{Text}|")
	AssertEqual("abc|d", LM_EditSettles(Probe.Edit, "abc|d"), Label . ": the layer's Left")
	Owner := TapHoldNewOwner()
	AssertTrue(TapHoldSyntheticKeyDown("LShift", Owner), "the owner holds Shift")
	try ActionLayer("{Home}")
	finally AssertTrue(TapHoldSyntheticKeyUp("LShift", Owner), "the owner releases Shift")
	SendInput("{Text}z")
	AssertEqual("zd", LM_EditSettles(Probe.Edit, "zd"), Label . ": Shift held and the layer's Home select")
}
LM_Register("navigation layer", "layer actions move and select, with and without Shift", _LMF_NavLayer)





; =========================================
; =========================================
; ======= 2/ Shortcuts and CapsWord =======
; =========================================
; =========================================

; Ctrl on a key that types an accented letter directly moves the chord to the
; configured letter (Ctrl+é is Ctrl+A here), read from the class's real DLL.
_LMF_AccentedShortcut(Class) {
	LM_Live(Class, _LMF_AccentedShortcutBody, "abc")
}
_LMF_AccentedShortcutBody(Probe) {
	global Features, _AccentedShortcutLayoutCache
	Label := Probe.Class["label"]
	SavedShortcuts := Features.Has("shortcuts") ? Features["shortcuts"] : ""
	SavedLayout := Features.Has("layout") ? Features["layout"] : ""
	SavedCache := _AccentedShortcutLayoutCache
	try {
		Config := Map()
		for Id, _ in ACCENTED_SHORTCUT_LETTERS
			Config[Id] := Map("enabled", true, "letter", "a")
		Features["shortcuts"] := Config
		Features["layout"] := Map("direct_access_digits", "native")
		_AccentedShortcutLayoutCache := Map()
		Keys := AccentedShortcutKeysForLayout(Probe.Hkl)
		if (Keys.Count == 0)
			TestNotExecuted(Label . " types no accented letter directly")
		for Sc, _ in Keys {
			SendEvent("{LCtrl down}")
			try _AccentedShortcutEmit(Format("^SC{:03X}", Sc))
			finally SendEvent("{LCtrl up}")
			break
		}
	} finally {
		_AccentedShortcutLayoutCache := SavedCache
		for Name, Saved in Map("shortcuts", SavedShortcuts, "layout", SavedLayout) {
			if (Saved == "")
				Features.Delete(Name)
			else
				Features[Name] := Saved
		}
	}
	SendInput("{Text}x")
	AssertEqual("x", LM_EditSettles(Probe.Edit, "x"), Label . ": Ctrl on the accented key is Ctrl+A")
}
LM_Register("accented shortcuts", "Ctrl on a directly typed accented letter is the configured chord", _LMF_AccentedShortcut)

; CapsWord on: the real CapsLock toggle capitalizes the class's sample key
; typed as a keyboard would; off, the same key is lowercase and CapsLock ends
; off.
_LMF_CapsWord(Class) {
	LM_Live(Class, _LMF_CapsWordBody)
}
_LMF_CapsWordBody(Probe) {
	global CapsWordEnabled, _HardwareCapsLockOn
	Label := Probe.Class["label"]
	Sample := LM_Win(Probe.Class, "sample")
	Ports := Map("arm", (*) => 0, "disarm", (*) => 0, "nav_indicator", (*) => 0)
	SavedCaps := CapsWordEnabled, SavedHardware := _HardwareCapsLockOn
	try {
		CapsWordEnabled := false, _HardwareCapsLockOn := false
		SetCapsLockState("Off")
		CapsWordActivationToggle(Ports)
		AssertTrue(GetKeyState("CapsLock", "T"), Label . ": CapsWord turns the CapsLock toggle on")
		LM_RawKey(Sample[1], false), LM_RawKey(Sample[1], true)
		Upper := StrUpper(Sample[2])
		AssertEqual(Upper, LM_EditSettles(Probe.Edit, Upper), Label . ": CapsWord capitalizes the letter")
		CapsWordDeactivate(Ports)
		AssertFalse(GetKeyState("CapsLock", "T"), Label . ": CapsWord off turns CapsLock off")
		LM_RawKey(Sample[1], false), LM_RawKey(Sample[1], true)
		AssertEqual(Upper . Sample[2], LM_EditSettles(Probe.Edit, Upper . Sample[2]), Label . ": lowercase again")
	} finally {
		CapsWordEnabled := SavedCaps, _HardwareCapsLockOn := SavedHardware
		SetCapsLockState("Off")
	}
}
LM_Register("capsword", "CapsWord capitalizes through the real CapsLock toggle and ends off", _LMF_CapsWord)





; =============================
; =============================
; ======= 3/ Hotstrings =======
; =============================
; =============================

; Runs Fire() inside the hotstring suite's isolation with the real send path
; (no recording hook), so the expansion's Backspaces and text reach the Edit.
_LMF_Hotstring(Fire) {
	_AHK04_RunIsolated(_LMF_HotstringReal.Bind(Fire))
}
_LMF_HotstringReal(Fire) {
	global _SendHook
	_SendHook := 0
	Fire.Call()
}

; Dispatches a hotstring whose trigger is already on screen: the Edit's text
; ends with Trigger, the buffer holds it, and the expansion must replace it.
_LMF_Expand(Trigger, Replacement) {
	global HSE_Buffer, HSE_StartIsWordBoundary
	HSE_Buffer := Trigger
	HSE_StartIsWordBoundary := true
	Spec := {Trigger: Trigger, Length: StrLen(Trigger), Replacement: Replacement, OnlyText: true,
		FinalResult: false, Category: "autocorrection", Section: "common", IsPrivate: false}
	AssertTrue(HSE_DispatchMatch(Spec, ""), "the hotstring fires")
}

; A plain trigger typed by the class's sample key.
_LMF_HotstringPlain(Class) {
	LM_Live(Class, _LMF_HotstringPlainBody)
}
_LMF_HotstringPlainBody(Probe) {
	Sample := LM_Win(Probe.Class, "sample")
	LM_RawKey(Sample[1], false), LM_RawKey(Sample[1], true)
	LM_RawKey(Sample[1], false), LM_RawKey(Sample[1], true)
	Trigger := Sample[2] . Sample[2]
	AssertEqual(Trigger, LM_EditSettles(Probe.Edit, Trigger), "the trigger is typed")
	_LMF_Hotstring((*) => _LMF_Expand(Trigger, "Zé€"))
	AssertEqual("Zé€", LM_EditSettles(Probe.Edit, "Zé€"), Probe.Class["label"] . ": the expansion replaces the trigger")
}
LM_Register("hotstrings", "a typed trigger expands into accented text", _LMF_HotstringPlain)

; A trigger ending in the character the layout's dead key composes: one
; character on screen, so the expansion erases exactly one for it.
_LMF_HotstringDeadKey(Class) {
	if !IsObject(LM_Win(Class, "dead_key"))
		TestNotExecuted(Class["label"] . " records no dead key")
	LM_Live(Class, _LMF_HotstringDeadKeyBody, "a")
}
_LMF_HotstringDeadKeyBody(Probe) {
	Dead := LM_Win(Probe.Class, "dead_key")
	for _, Sc in [Dead[1], Dead[2]]
		LM_RawKey(Sc, false), LM_RawKey(Sc, true)
	Trigger := "a" . Dead[3]
	AssertEqual(Trigger, LM_EditSettles(Probe.Edit, Trigger), "the dead key composes the trigger")
	_LMF_Hotstring((*) => _LMF_Expand(Trigger, "OK"))
	AssertEqual("OK", LM_EditSettles(Probe.Edit, "OK"), Probe.Class["label"] . ": a dead-key trigger expands exactly")
}
LM_Register("hotstrings", "a dead-key-composed trigger expands exactly", _LMF_HotstringDeadKey)

; A trigger ending in the AltGr sample typed with the real AltGr key: the
; expansion's Backspaces after it must be plain (no fake LCtrl left down).
_LMF_HotstringAltGr(Class) {
	if !IsObject(LM_Win(Class, "altgr_sample"))
		TestNotExecuted(Class["label"] . " has no AltGr level")
	LM_Live(Class, _LMF_HotstringAltGrBody, "word a")
}
_LMF_HotstringAltGrBody(Probe) {
	Sample := LM_Win(Probe.Class, "altgr_sample")
	LM_RawKey(0x138, false)
	LM_RawKey(Sample[1], false), LM_RawKey(Sample[1], true)
	LM_RawKey(0x138, true)
	Trigger := "a" . Sample[2]
	AssertEqual("word " . Trigger, LM_EditSettles(Probe.Edit, "word " . Trigger), "AltGr types the trigger's end")
	_LMF_Hotstring((*) => _LMF_Expand(Trigger, "OK"))
	AssertEqual("word OK", LM_EditSettles(Probe.Edit, "word OK"),
		Probe.Class["label"] . ": an AltGr-typed trigger expands with plain Backspaces")
}
LM_Register("hotstrings", "an AltGr-typed trigger expands with plain Backspaces", _LMF_HotstringAltGr)

; The magic key repeats the previous letter: "po★" on screen becomes "poo".
_LMF_MagicRepeat(Class) {
	LM_Live(Class, _LMF_MagicRepeatBody, "po★")
}
_LMF_MagicRepeatBody(Probe) {
	_LMF_Hotstring(_LMF_MagicRepeatFire)
	AssertEqual("poo", LM_EditSettles(Probe.Edit, "poo"), Probe.Class["label"] . ": the magic key repeats the letter")
}
_LMF_MagicRepeatFire() {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_RepeatEnabled, LastSentCharacterKeyTime, LastSentCharacterKeyComplex
	SavedRepeat := HSE_RepeatEnabled
	try {
		HSE_RepeatEnabled := true
		HSE_Buffer := "po★"
		HSE_StartIsWordBoundary := true
		Spec := HSE_TryRepeatKey("★")
		AssertTrue(IsObject(Spec), "po★ is a repeat")
		; The letter was typed just now, inside the magic key's window (the
		; isolation restores both maps afterwards).
		LastSentCharacterKeyComplex := Map()
		LastSentCharacterKeyTime := Map(Spec.PrevCharKey, A_TickCount)
		AssertTrue(HSE_DispatchMatch(Spec, ""), "the repeat fires")
	} finally HSE_RepeatEnabled := SavedRepeat
}
LM_Register("magic key", "the magic key repeats the previous letter", _LMF_MagicRepeat)
