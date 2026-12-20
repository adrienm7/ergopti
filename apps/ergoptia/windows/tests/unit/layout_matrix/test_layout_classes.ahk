; tests/unit/layout_matrix/test_layout_classes.ahk

; ==============================================================================
; MODULE: OS keyboard layout matrix: the classes themselves
; DESCRIPTION:
; Each class of os_layout_classes.json is read from its real layout DLL: the
; characters its keys type, its dead key, its AltGr level, and the AltGr
; family the driver decides when it comes to the foreground. A class whose
; recorded properties drift from the DLL fails here before any feature case
; runs on a wrong premise. No key is sent and nothing is activated.
; ==============================================================================

#Requires AutoHotkey v2.0

_LMC_Typing(Class) {
	Layout := LM_LoadLayout(Class)
	try {
		Hkl := Layout.Hkl
		Sample := LM_Win(Class, "sample")
		AssertEqual(Sample[2], LM_Typed(Hkl, Sample[1], []), Class["label"] . ": the bare sample key")
		AltGr := LM_Win(Class, "altgr_sample")
		AltGrVks := Class["family"] == "kana" ? [0xDF] : [0x11, 0x12, 0xA2, 0xA5]
		if IsObject(AltGr)
			AssertEqual(AltGr[2], LM_Typed(Hkl, AltGr[1], AltGrVks), Class["label"] . ": the AltGr sample key")
		Dead := LM_Win(Class, "dead_key")
		if IsObject(Dead) {
			AssertTrue(SubStr(LM_Typed(Hkl, Dead[1], []), 1, 5) == "dead:", Class["label"] . ": the dead key is dead")
			State := Buffer(256, 0), Chars := Buffer(32, 0)
			for _, Sc in [Dead[1], Dead[2]] {
				Vk := DllCall("MapVirtualKeyExW", "UInt", Sc, "UInt", 3, "Ptr", Hkl, "UInt")
				Count := DllCall("ToUnicodeEx", "UInt", Vk, "UInt", Sc, "Ptr", State, "Ptr", Chars, "Int", 16, "UInt", 0, "Ptr", Hkl, "Int")
			}
			AssertEqual(Dead[3], Count > 0 ? StrGet(Chars, Count, "UTF-16") : "", Class["label"] . ": dead key then key compose")
		}
	} finally LM_ReleaseLayout(Layout)
}
LM_Register("layout", "the real DLL types what the class records", _LMC_Typing)

_LMC_Family(Class) {
	Layout := LM_LoadLayout(Class)
	try {
		Probe := KS_ProbeAltGrLayout(Layout.Hkl)
		AssertTrue(Probe["valid"], Class["label"] . ": the probe must read the AltGr key")
		Family := Class["family"]
		AssertEqual(Family == "kana", Probe["kana"], Class["label"] . ": Kana family")
		AssertEqual(Family == "altgr", Probe["altgr_level"] && !Probe["kana"], Class["label"] . ": AltGr level")
		Seen := LM_WithRealFamily(Layout.Hkl, (*) => [AltGrFamilyName(_ALTGR_LAYOUT_PROBE), KS_AltGrAddsFakeLCtrl(),
			KS_LayoutHasAltGr(), KS_AltGrKeyName()])
		AssertEqual(Family, Seen[1], Class["label"] . ": the family the driver decides")
		AssertEqual(Family == "altgr", !!Seen[2], Class["label"] . ": whether its AltGr adds a fake LCtrl")
		AssertEqual(Family != "plain", !!Seen[3], Class["label"] . ": whether the layout has an AltGr")
		AssertEqual(Family == "kana" ? "SC138" : "RAlt", Seen[4], Class["label"] . ": the AltGr key name")
	} finally LM_ReleaseLayout(Layout)
}
LM_Register("altgr family", "the driver decides the class's family from its real DLL", _LMC_Family)

; The shared data file keeps one entry per class, with the fields every driver
; plan reads (adding a layout is adding one entry).
_LMC_DataFileShape() {
	Seen := Map()
	for _, Class in LM_Classes() {
		for _, Field in ["id", "label", "family", "required_on_ci", "windows", "macos", "linux"]
			AssertTrue(Class.Has(Field), "every layout class names " . Field)
		AssertFalse(Seen.Has(Class["id"]), "layout class ids are unique: " . Class["id"])
		Seen[Class["id"]] := true
		AssertTrue(RegExMatch(Class["family"], "^(altgr|plain|kana)$"), Class["id"] . ": known family")
		AssertTrue(IsObject(LM_Win(Class, "sample")), Class["id"] . ": a bare sample key")
		AssertTrue(LM_Win(Class, "klid") != "" || LM_Win(Class, "klid_env") != "", Class["id"] . ": a KLID or its variable")
	}
}
Test("layout matrix: the shared class list keeps one well-formed entry per class (layout-matrix)", _LMC_DataFileShape)
