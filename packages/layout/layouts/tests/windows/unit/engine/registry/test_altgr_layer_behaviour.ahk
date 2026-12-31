; tests/unit/layouts/engine/registry/test_altgr_layer_behaviour.ahk

; ==============================================================================
; MODULE: AltGr Layer Behavior Tests
; DESCRIPTION:
; layouts/engine/registry/altgr.ahk as its callers see it: which presses are
; AltGr's, which tables it accepts, what each group of hotkeys asks before it
; takes a key, and what a press types. No real hotkey is created.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

_ALB_Wizard() {
	global _OB_ALTGR_PASSTHROUGH
	Had := IsSet(_OB_ALTGR_PASSTHROUGH), Saved := Had ? _OB_ALTGR_PASSTHROUGH : 0
	Family := _TestSetAltGrFamily(false, true)
	try {
		_OB_ALTGR_PASSTHROUGH := false
		AssertTrue(IsRealAltGrPress((Name) => true), "control: AltGr held is AltGr")
		AssertTrue(IsCtrlAltNotAltGr(), "control: with AltGr up, Ctrl+Alt is the user's")
		_OB_ALTGR_PASSTHROUGH := true
		AssertFalse(IsRealAltGrPress((Name) => true), "AltGr stays the Windows layout's under the wizard")
		AssertFalse(IsCtrlAltNotAltGr(), "and so does every Ctrl+Alt chord")
	} finally {
		_OB_ALTGR_PASSTHROUGH := Had ? Saved : unset
		_TestRestoreAltGrFamily(Family)
	}
}
Test("altgr layer behavior: the first-run wizard keeps AltGr and Ctrl+Alt for the Windows layout", _ALB_Wizard)

_ALB_BadQuery() {
	Err := _EKT_Thrown(() => IsRealAltGrPress("RAlt"))
	AssertEqual("TypeError AltGr eligibility requires a physical-state query.", Type(Err) . " " . Err.Message)
}
Test("altgr layer behavior: a physical-state query that cannot be asked is refused", _ALB_BadQuery)

_ALB_PriorKey() {
	global _ALTGR_PRIOR_KEY_QUERY
	Prior := A_PriorKey
	AssertEqual(Prior, _ALTGR_PRIOR_KEY_QUERY.Call(), "the shipped query answers AutoHotkey's key history")
}
Test("altgr layer behavior: the key before a script chord is read from the key history", _ALB_PriorKey)





; =========================
; =========================
; ======= 2/ Tables =======
; =========================
; =========================

_ALB_HalfTable() {
	Tables := Map("Circumflex", Map())
	Table := _AltGrTableFromSpec(Map("SC010", Map("text", "e")), Map("SC010", Map("none", true)), Tables)
	AssertTrue(HasMethod(Table["SC010"].Plain, "Call") && HasMethod(Table["SC010"].Shifted, "Call"), "control: both levels act")
	Err := _EKT_Thrown(() => _AltGrTableFromSpec(Map("SC010", Map("text", "e")), Map(), Tables))
	AssertEqual("An AltGr key has no Shift+AltGr entry. | SC010", Err.Message . " | " . Err.Extra)
}
Test("altgr layer behavior: a key without its Shift level is refused by name", _ALB_HalfTable)

_ALB_ChordPlan() {
	Refusal(Slots, ScanCodes) {
		Err := _EKT_Thrown(() => ScriptAltGrChordPlan(Slots, ScanCodes))
		return Err.Message . " | " . Err.Extra
	}
	AssertEqual(3, ScriptAltGrChordPlan(["pause"], Map("pause", "SC01C")).Length, "control: one slot, its three hotkeys")
	AssertEqual("A script chord slot has no scan code. | reload", Refusal(["reload"], Map("pause", "SC01C")))
	for Sc in ["Enter", "SC1C", "sc01c", "SC01G", "SC01CC"]
		AssertEqual("A script chord scan code is malformed. | " . Sc, Refusal(["pause"], Map("pause", Sc)))
}
Test("altgr layer behavior: a script chord without a usable key is refused by name", _ALB_ChordPlan)





; ===============================
; ===============================
; ======= 3/ Registration =======
; ===============================
; ===============================

; Registers the layer on recording ports: "groups" lists, in order, each
; criterion with the hotkeys created under it.
_ALB_Registered(RealAltGr) {
	Groups := []
	HotIfFn := (Criterion := 0) => Groups.Push({ asks: Criterion, names: Map() })
	HotkeyFn := (Name, Callback, Options) => Groups[Groups.Length].names[Name] := { run: Callback, options: Options }
	RegisterAltGrLayer(HotkeyFn, HotIfFn, (*) => 0, RealAltGr)
	return Groups
}

_ALB_Criteria() {
	global Features, ALTGR_PLUS_OVERRIDES, ALTGR_NUMBER_ROW, ALTGR_BASE_ROWS, CTRL_ALT_NUMPAD, _OB_ALTGR_PASSTHROUGH
	_TestEnsureErgoptiLayout()
	Saved := [ALTGR_PLUS_OVERRIDES, ALTGR_NUMBER_ROW, ALTGR_BASE_ROWS, CTRL_ALT_NUMPAD, Features]
	Had := IsSet(_OB_ALTGR_PASSTHROUGH), Wizard := Had ? _OB_ALTGR_PASSTHROUGH : 0
	Held := true
	try {
		_OB_ALTGR_PASSTHROUGH := false
		Groups := _ALB_Registered(() => Held)
		AssertEqual(5, Groups.Length, "four groups, then no criterion")
		AssertEqual(0, Groups[5].asks, "the criterion is cleared for the hotkeys registered after")
		Set(Variant, AltGr, NumberRow := true, TopRow := true) {
			global Features := Map("layout", Map("ergopti_variant", Variant, "emulated_layout", "", "ergopti_base", true,
				"ergopti_alt_gr", AltGr, "emulate_number_row", NumberRow, "emulate_top_row", TopRow,
				"emulate_home_row", true, "emulate_bottom_row", true))
		}
		; Which groups take their key now: the Plus variant, number row, Ctrl+Alt, other rows.
		Taken() {
			Out := ""
			for Name in ["SC138 & SC012", "SC138 & SC003", "^!SC003", "SC138 & SC012"] {
				AssertTrue(Groups[A_Index].names.Has(Name), "group " . A_Index . " registers " . Name)
				Out .= Groups[A_Index].asks.Call(Name) ? "1" : "0"
			}
			return Out
		}
		Set(_ETR_PlusId(), true)
		AssertEqual("1111", Taken(), "The Plus variant with its AltGr layer on")
		Set("ergopti", true)
		AssertEqual("0111", Taken(), "Ergopti lacks the keys of the Plus variant")
		Set("ergopti", false)
		AssertEqual("0000", Taken(), "the AltGr layer off")
		Set(_ETR_PlusId(), true, false)
		AssertEqual("1001", Taken(), "the number row off leaves its keys to Windows")
		Set(_ETR_PlusId(), true, true, false)
		AssertEqual("0110", Taken(), "the top row off leaves its keys to Windows")
		Held := false
		Set(_ETR_PlusId(), true)
		AssertEqual("0010", Taken(), "with AltGr up only the real Ctrl+Alt chords are taken")
	} finally {
		ALTGR_PLUS_OVERRIDES := Saved[1], ALTGR_NUMBER_ROW := Saved[2], ALTGR_BASE_ROWS := Saved[3]
		CTRL_ALT_NUMPAD := Saved[4], Features := Saved[5]
		_OB_ALTGR_PASSTHROUGH := Had ? Wizard : unset
	}
}
Test("altgr layer behavior: each group of hotkeys takes a key only under its own settings", _ALB_Criteria)

_ALB_BadPorts() {
	Good := (*) => 0
	for Ports in [[1, Good, Good, Good], [Good, 1, Good, Good], [Good, Good, 1, Good], [Good, Good, Good, 1]] {
		Err := _EKT_Thrown(RegisterAltGrLayer.Bind(Ports*))
		AssertEqual("TypeError AltGr registration requires callable native registration and dispatch ports.",
			Type(Err) . " " . Err.Message, "port " . A_Index)
	}
}
Test("altgr layer behavior: a registration that could not run is refused before it starts", _ALB_BadPorts)





; ========================
; ========================
; ======= 4/ Press =======
; ========================
; ========================

_ALB_DispatchSource() {
	global _DriverDir
	return "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
		. _LEB_Owner("AltGrShiftDispatch")
		. _LEB_Include(_DriverDir . "\tests\fixtures\layouts\altgr_dispatch_body.ahk")
}
Test("altgr layer behavior: a press types its level while AltGr is held, and nothing otherwise",
	_LRPS_LevelCustody.Bind(0, false, _ALB_DispatchSource, [], "PASS altgr-dispatch"))
