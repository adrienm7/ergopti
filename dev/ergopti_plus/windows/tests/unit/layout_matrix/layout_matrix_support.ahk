; tests/unit/layout_matrix/layout_matrix_support.ahk

; ==============================================================================
; MODULE: OS keyboard layout matrix (support)
; DESCRIPTION:
; Every driver feature is tested under every class of OS keyboard layout
; (maintainer decision of 2026-12-14): a tester on AZERTY had LAlt held as AltGr
; leave Ctrl stuck while the maintainer's Kana layout hid it. The classes come
; from _shared/tests/fixtures/os_layout_classes.json; each test
; file registers one case per class and feature, named
; "layout matrix [<class>] <feature>: ...", which the CI summary reads.
;
; The live cases run the driver's real owners on a private foreground Edit
; whose thread has the class's real layout activated (ActivateKeyboardLayout),
; with the real SendInput/SendEvent, AutoHotkey's real keyboard hook and the
; real OS keyboard state. Only the physical press is a port: AutoHotkey counts
; injected input as artificial (hook.cpp KeybdEventIsPhysical), and neither a
; KEY_PHYS_IGNORE event (ignored by hotkeys) nor a later hook editing the
; KBDLLHOOKSTRUCT (each hook gets its own copy) makes it physical. So the
; matrix proves what the OS and AutoHotkey do with the driver's output on each
; layout; the press itself comes from the owners' test ports.
; ==============================================================================

#Requires AutoHotkey v2.0

; Modifiers that must all be up once a scenario ends.
global LM_MODIFIERS := ["LCtrl", "RCtrl", "LShift", "RShift", "LAlt", "RAlt", "LWin", "RWin"]





; ======================================
; ======================================
; ======= 1/ Classes and layouts =======
; ======================================
; ======================================

; The layout classes of the shared data file, parsed once.
; @return {Array} One Map per class.
LM_Classes() {
	global _SharedDir
	static Classes := 0
	if IsObject(Classes)
		return Classes
	Path := _SharedDir . "\tests\fixtures\os_layout_classes.json"
	Classes := JsonParse(FileRead(Path, "UTF-8"))["classes"]
	if !(Classes is Array) || Classes.Length == 0
		throw Error("The layout matrix lists no class: " . Path)
	return Classes
}

; Whether this host may drive real keys: the CI runner, or a desktop whose
; owner asked for it (no other keyboard hook may see the keys).
LM_LiveAllowed() => EnvGet("GITHUB_ACTIONS") = "true" || EnvGet("ERGOPTI_LAYOUT_MATRIX_LIVE") == "1"

; The value of a class's Windows field, "" when JSON null or absent.
LM_Win(Class, Field) {
	global JSON_NULL
	Windows := Class["windows"]
	if !Windows.Has(Field)
		return ""
	Value := Windows[Field]
	return (IsObject(Value) && Value == JSON_NULL) ? "" : Value
}

; The KLID of a class: its own, or the one CI recorded after installing a
; repository-built layout. A required class missing on CI fails; elsewhere it
; is a case not executed.
LM_Klid(Class) {
	Klid := LM_Win(Class, "klid")
	if (Klid == "") {
		Variable := LM_Win(Class, "klid_env")
		Klid := EnvGet(Variable)
		if (Klid == "") {
			if EnvGet("GITHUB_ACTIONS") = "true" && Class["required_on_ci"]
				throw Error("CI must install the " . Class["label"] . " layout and set " . Variable)
			TestNotExecuted(Class["label"] . " is not installed here (" . Variable . " is unset)")
		}
	}
	return Klid
}

; The HKL of a class, loaded without activating it (KLF_NOTELLSHELL). Loaded
; layouts this call added are unloaded by LM_ReleaseLayout.
; @return {Object} {Hkl, Added}.
LM_LoadLayout(Class) {
	Klid := LM_Klid(Class)
	Before := KS_InstalledKeyboardLayouts()
	Hkl := DllCall("LoadKeyboardLayoutW", "Str", Klid, "UInt", 0x80, "Ptr")
	if (Hkl == 0) {
		if EnvGet("GITHUB_ACTIONS") = "true" && Class["required_on_ci"]
			throw Error("the CI runner could not load " . Class["label"] . " (" . Klid . ")")
		TestNotExecuted(Class["label"] . " (" . Klid . ") cannot be loaded here")
	}
	Added := true
	for _, Known in Before
		Added := Added && Known != Hkl
	return {Hkl: Hkl, Added: Added}
}

LM_ReleaseLayout(Layout) {
	if Layout.Added
		DllCall("UnloadKeyboardLayout", "Ptr", Layout.Hkl)
}

; What one physical key types on a layout, read from the DLL without sending it.
; A dead key comes back as "dead:<char>" and its state is cleared.
LM_Typed(Hkl, Sc, ModifierVks) {
	State := Buffer(256, 0)
	for _, Vk in ModifierVks
		NumPut("UChar", 0x80, State, Vk)
	Vk := DllCall("MapVirtualKeyExW", "UInt", Sc, "UInt", 3, "Ptr", Hkl, "UInt")
	Chars := Buffer(32, 0)
	Count := DllCall("ToUnicodeEx", "UInt", Vk, "UInt", Sc, "Ptr", State, "Ptr", Chars, "Int", 16, "UInt", 4, "Ptr", Hkl, "Int")
	if (Count < 0) {
		Text := StrGet(Chars, 1, "UTF-16")
		DllCall("ToUnicodeEx", "UInt", Vk, "UInt", Sc, "Ptr", State, "Ptr", Chars, "Int", 16, "UInt", 4, "Ptr", Hkl, "Int")
		return "dead:" . Text
	}
	return Count > 0 ? StrGet(Chars, Count, "UTF-16") : ""
}

; Run Body(Hkl) with the class's real probe published as the driver's AltGr
; family (the decision AltGrFamilyFollow makes when this layout comes to the
; foreground), then restore the family and the probe cache.
LM_WithRealFamily(Hkl, Body) {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE, _AltGrFamilyProbeCache, _AltGrFamilyProbeFn
	Saved := {Kana: _ALTGR_KANA_FIXUP, Probe: _ALTGR_LAYOUT_PROBE, Cache: _AltGrFamilyProbeCache, Fn: _AltGrFamilyProbeFn}
	try {
		AltGrFamilyResetProbes()
		AltGrFamilyPublish(AltGrFamilyDecide(Hkl))
		return Body.Call(Hkl)
	} finally {
		_ALTGR_KANA_FIXUP := Saved.Kana
		_ALTGR_LAYOUT_PROBE := Saved.Probe
		_AltGrFamilyProbeCache := Saved.Cache
		_AltGrFamilyProbeFn := Saved.Fn
	}
}





; ===================================
; ===================================
; ======= 2/ The live surface =======
; ===================================
; ===================================

; A private foreground Edit on the class's real layout, the real send ports,
; AutoHotkey's keyboard hook, and the tap-hold ledgers swapped for empty ones.
; Body(Probe) runs with Probe.Edit, Probe.Hkl and Probe.Class; afterwards no
; modifier may be down (checked before any cleanup), and anything left down is
; released so the next case starts clean.
LM_Live(Class, Body, InitialText := "") {
	global _AHK_SendBatch, _AHK_SendEvent, _TapHoldKeyIsDown, _TapHoldModifierIsHeld, _TapHoldLCtrlPressIsReal, TapHold
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys
	global _TH_AltGrFoundLCtrlDown, _TH_TapHoldTrackState
	if !LM_LiveAllowed()
		TestNotExecuted("real key input needs the CI runner or ERGOPTI_LAYOUT_MATRIX_LIVE=1 on a desktop with no other keyboard hook")
	Layout := LM_LoadLayout(Class)
	InstallKeybdHook()
	Saved := {Send: _AHK_SendBatch, SendEvent: _AHK_SendEvent, KeyIsDown: _TapHoldKeyIsDown,
		Held: _TapHoldModifierIsHeld, Real: _TapHoldLCtrlPressIsReal, TapHold: TapHold,
		Synth: _TH_SyntheticHeldKeys, Pending: _TH_SyntheticReleasePendingKeys, User: _TH_SyntheticUserHeldKeys,
		Found: _TH_AltGrFoundLCtrlDown, Track: _TH_TapHoldTrackState, Level: A_SendLevel}
	Previous := DllCall("GetKeyboardLayout", "UInt", 0, "Ptr")
	; No system menu: a lone plain-Alt release (right Alt on QWERTY) would open
	; its modal menu loop on this very thread and hang the run.
	Window := Gui("-SysMenu")
	Receiver := Window.AddEdit("w400 h60", InitialText)
	PreviousCritical := Critical("Off")
	try {
		Window.Show()
		Receiver.Focus()
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000), "the private receiver must become foreground")
		AssertEqual(Window.Hwnd, DllCall("GetForegroundWindow", "Ptr"), "the private window must own the foreground")
		DllCall("ActivateKeyboardLayout", "Ptr", Layout.Hkl, "UInt", 0, "Ptr")
		AssertEqual(Layout.Hkl, DllCall("GetKeyboardLayout", "UInt", 0, "Ptr"),
			"the receiver's thread must run " . Class["label"])
		SendMessage(0x00B1, StrLen(InitialText), StrLen(InitialText), Receiver)
		_AHK_SendBatch := (Keys) => SendInput(Keys)
		_AHK_SendEvent := (Keys) => SendEvent(Keys)
		; Only the physical side is a port: nothing is physically pressed.
		_TapHoldKeyIsDown := (Name, Mode) => (Mode == "P") ? false : GetKeyState(Name)
		_TapHoldModifierIsHeld := (Name) => GetKeyState(Name)
		; No native press ledger runs in the suite, as when the driver's owner is off.
		_TapHoldLCtrlPressIsReal := () => -1
		_TH_SyntheticHeldKeys := Map(), _TH_SyntheticReleasePendingKeys := Map(), _TH_SyntheticUserHeldKeys := Map()
		_TH_AltGrFoundLCtrlDown := false, _TH_TapHoldTrackState := Map()
		Result := LM_WithRealFamily(Layout.Hkl, (*) => Body.Call({Edit: Receiver, Hkl: Layout.Hkl, Class: Class, Window: Window}))
		LM_AssertNoModifierDown(Class)
		return Result
	} finally {
		LM_ReleaseEveryModifier()
		_AHK_SendBatch := Saved.Send
		_AHK_SendEvent := Saved.SendEvent
		_TapHoldKeyIsDown := Saved.KeyIsDown
		_TapHoldModifierIsHeld := Saved.Held
		_TapHoldLCtrlPressIsReal := Saved.Real
		TapHold := Saved.TapHold
		_TH_SyntheticHeldKeys := Saved.Synth
		_TH_SyntheticReleasePendingKeys := Saved.Pending
		_TH_SyntheticUserHeldKeys := Saved.User
		_TH_AltGrFoundLCtrlDown := Saved.Found
		_TH_TapHoldTrackState := Saved.Track
		SendLevel(Saved.Level)
		DllCall("ActivateKeyboardLayout", "Ptr", Previous, "UInt", 0, "Ptr")
		Window.Destroy()
		LM_ReleaseLayout(Layout)
		Critical(PreviousCritical)
	}
}

; The invariant every live case ends on: no modifier is down, neither in
; AutoHotkey's logical state nor in the system's.
LM_AssertNoModifierDown(Class) {
	global LM_MODIFIERS
	Sleep(60)
	Down := ""
	for _, Name in LM_MODIFIERS {
		Vk := GetKeyVK(Name)
		if GetKeyState(Name) || (DllCall("GetAsyncKeyState", "Int", Vk, "Short") & 0x8000)
			Down .= (Down == "" ? "" : ", ") . Name
	}
	AssertEqual("", Down, Class["label"] . ": no modifier may stay down after the scenario")
}

LM_ReleaseEveryModifier() {
	global LM_MODIFIERS
	for _, Name in LM_MODIFIERS {
		if GetKeyState(Name) || (DllCall("GetAsyncKeyState", "Int", GetKeyVK(Name), "Short") & 0x8000)
			SendEvent("{Blind}{" . Name . " Up}")
	}
}

; Waits until the Edit holds Expected, for at most a second; returns its text.
LM_EditSettles(Receiver, Expected) {
	Started := A_TickCount
	while (Receiver.Value !== Expected) && (A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Sleep(10)
	return Receiver.Value
}

; One key edge as a keyboard would send it: a scan code the foreground layout
; maps to its virtual key, with no AutoHotkey marker.
LM_RawKey(Sc, Up) {
	Packet := Buffer(40, 0)
	NumPut("UInt", 1, Packet, 0)
	NumPut("UShort", Sc & 0xFF, Packet, 10)
	NumPut("UInt", 0x8 | ((Sc & 0x100) ? 0x1 : 0) | (Up ? 0x2 : 0), Packet, 12)
	AssertEqual(1, DllCall("SendInput", "UInt", 1, "Ptr", Packet, "Int", 40, "UInt"), "SendInput must take the key edge")
}

; Registers one case per layout class: "layout matrix [<id>] <Feature>: <What>".
; The test files of the matrix call it at their top level; this support file
; only defines it.
LM_Register(Feature, What, Fn) {
	for _, Class in LM_Classes() {
		CaseName := "layout matrix [" . Class["id"] . "] " . Feature . ": " . What . " (layout-matrix)"
		Test(CaseName, Fn.Bind(Class))
	}
}
