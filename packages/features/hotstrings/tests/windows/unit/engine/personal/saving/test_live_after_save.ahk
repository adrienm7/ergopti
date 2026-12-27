; tests/unit/hotstrings/engine/personal/saving/test_live_after_save.ahk

; ==============================================================================
; MODULE: Personal Hotstrings Right After A Save
; DESCRIPTION:
; What the driver types right after the editor saved is what it types after a
; restart: same triggers, same texts, same ranks, same delays.
;
; ROOT CAUSE ENCODED:
; The save registered the editor's model with its own copy of the loader's
; rules. The rank of a section, the magic key inside a text, a word the user
; turned off and a deleted section were each missing from that copy.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Same rules =======
; =============================
; =============================

; Every personal hotstring now registered: « section trigger>text rank delay final ».
_PLS_Registered() {
	global HSE_RegistryByGroup
	Seen := Map(), Seen.CaseSense := "On", Text := ""
	for Group, Specs in HSE_RegistryByGroup
		if (SubStr(Group, 1, 9) == "personal.")
			for Spec in Specs
				Seen[SubStr(Group, 10) . " " . Spec.Trigger . ">" . Spec.Repl . " " . Spec.Priority . " " . Round(Spec.TimeActivationSeconds, 2)
					. (Spec.FinalResult ? " final" : "")] := true
	for Line in Seen
		Text .= (Text == "" ? "" : " | ") . Line
	return Text
}

; Runs Body(Path, Logged) on a personal file of its own whose sections in Enabled
; are switched on, with no other hotstring registered and « j » as magic key.
_PLS_WithFile(Text, Enabled, Body) {
	Saved := _HotstringRegistryScope()
	Run(Path, Logged) {
		global Features, ScriptInformation
		SavedFeatures := Features
		Sections := Map()
		for Name, On in Enabled
			Sections[Name] := Map("enabled", On)
		try {
			ScriptInformation["MagicKey"] := "j"
			Features := Map("hotstrings", Map("personal", Sections))
			HSE_RegistryClear(), HotstringsResolveBumpGen()
			return Body.Call(Path, Logged)
		} finally {
			Features := SavedFeatures
			HotstringsResolveBumpGen()
		}
	}
	try return _PRS_WithFile(Text, Run)
	finally _HotstringRegistryScope(Saved)
}

_PLS_Boot() {
	global Features
	HSE_RegistryClear()
	for Name, Config in Features["hotstrings"]["personal"]
		if Config["enabled"]
			LoadHotstringsSection("personal", Name, Config)
	return _PLS_Registered()
}

_PLS_SameAsBoot() {
	Source := "[_meta.sections.a]`npriority = 42`ndelay = 1.5`n[[a]]`n" . _PSV_Line("x★", "y") . "`n" . _PSV_Line("w", "z★", ", priority = 7") . "`n" . _PSV_Line("off", "no")
		. "`n" . _PSV_Line("late", "no", ", enabled = false") . "`n[[b]]`n" . _PSV_Line("t", "u") . "`n[[c]]`n" . _PSV_Line("v", "v2") . "`n"
	Body(Path, Logged) {
		Boot := _PLS_Boot()
		AssertTrue(InStr(Boot, "a xj>y 42 1.50") && InStr(Boot, "a w>zj 7 1.50") && InStr(Boot, "b t>u 50 ") && !InStr(Boot, "off") && !InStr(Boot, "late") && !InStr(Boot, "c v"), Boot)
		Data := ReadPersonalToml(true)
		AssertTrue(PersonalTomlCommitAndReload(Data) == PERSONAL_TOML_COMMIT_OK, _PRS_Take(Logged))
		AssertTrue(_PLS_Registered() == Boot, _PLS_Registered())
		_PSV_Drop("c", Data), _PSV_Drop("b", Data)
		Data["sections"]["a"]["entries"].RemoveAt(1)
		AssertTrue(PersonalTomlCommitAndReload(Data) == PERSONAL_TOML_COMMIT_OK, _PRS_Take(Logged))
		Now := _PLS_Registered()
		AssertTrue(InStr(Now, "a w>zj 7 1.50") && !InStr(Now, "b t>u") && !InStr(Now, "xj>"), "what was deleted is no longer typed: " . Now)
		AssertTrue(Now == _PLS_Boot(), Now)
		AssertEqual("", _PRS_Take(Logged))
	}
	_HUI_With([[LanguageConflicts_IsDisabled, (Category, Section, Trigger) => Trigger == "off"]],
		() => _PLS_WithFile(Source, Map("a", true, "b", true, "c", false), Body))
}
Test("personal save: right after it, the driver types what it types after a restart (personal-live-same-as-boot)", _PLS_SameAsBoot)

_PLS_AfterAnotherFile() {
	global HotstringGroupConfig
	HotstringGroupConfig["personal"] := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Sections: Map() }
	_PLS_SameAsBoot()
}
Test("personal save: the settings of another personal file read before change nothing (personal-live-other-file)", _PLS_AfterAnotherFile)

_PLS_Order() {
	Row(Text) => _PSV_Line("t", Text, "") . "`n"
	Typed() {
		HSE_HardReset()
		Match := HSE_FeedChar("t")
		return IsObject(Match) ? Match.Repl : ""
	}
	Body(Path, Logged) {
		HotstringsLoadPersonalSections()
		AssertEqual("first", Typed(), "the user's first section, as on macOS and Linux")
		Data := ReadPersonalToml(true)
		Data["sections_order"] := ["a", "z"]
		AssertTrue(PersonalTomlCommitAndReload(Data) == PERSONAL_TOML_COMMIT_OK, _PRS_Take(Logged))
		AssertEqual("second", Typed(), "once the user moved the sections")
	}
	_PLS_WithFile(StrReplace('[_meta]`nsections_order = ["z", "a"]`n[[a]]`n' . Row("second") . "[[z]]`n" . Row("first"), "auto_expand = false", "auto_expand = true"),
		Map("a", true, "z", true), Body)
}
Test("personal sections: of two with the same trigger, the user's first one wins (personal-section-order)", _PLS_Order)
