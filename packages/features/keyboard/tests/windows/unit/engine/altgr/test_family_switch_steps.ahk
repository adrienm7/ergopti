; tests/unit/keyboard/engine/altgr/test_family_switch_steps.ahk

; ==============================================================================
; MODULE: The AltGr Family, One Switch At A Time
; DESCRIPTION:
; What decides the family of a layout, what holds a switch back and for how
; long, and what each switch leaves in the log. The fixture layouts and their
; probes are test_family_follows_layout.ahk's; the keyboard, the timer and the
; logger are answered by the test, so no key is read and no timer runs.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Deciding one layout =======
; ======================================
; ======================================

_AFSS_On(Hkl, Override, Body) {
	Saved := _AFFL_Begin(Hkl, Override)
	try return Body.Call()
	finally _AFFL_End(Saved)
}

_AFSS_NoWindowIsTheStandardFamily() {
	Probe := AltGrFamilyDecide(0)
	Text := ""
	for Name in ["hkl", "rmenu_sc", "altgr_vk", "valid", "kana", "altgr_level", "source"]
		Text .= Name . "=" . Probe[Name] . " "
	AssertEqual("hkl=0 rmenu_sc=0 altgr_vk=0 valid=0 kana=0 altgr_level=0 source=unresolved ", Text)
	AssertEqual("plain", AltGrFamilyName(Probe), "no window in front: right Alt is a plain Alt")
}
Test("altgr family: no window in front is recorded as an unread standard layout",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_NoWindowIsTheStandardFamily))

_AFSS_NamesEachFamily() {
	AssertEqual("altgr", AltGrFamilyName(AltGrFamilyDecide(_AFFL_AZERTY)), "AZERTY types with AltGr")
	AssertEqual("plain", AltGrFamilyName(AltGrFamilyDecide(_AFFL_QWERTY)), "QWERTY has a plain right Alt")
	AssertEqual("kana", AltGrFamilyName(AltGrFamilyDecide(_AFFL_KANA)), "the Kana-style layout moves AltGr")
}
Test("altgr family: each layout is named after what its AltGr key is",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_NamesEachFamily))
; [the user's choice, layout, family taken, what decided, whether it goes against the layout]
_AFSS_Choices() => [
	["auto", _AFFL_KANA, "kana", "probe", false],
	["true", _AFFL_KANA, "kana", "override", false],
	["true", _AFFL_AZERTY, "kana", "override", true],
	["false", _AFFL_KANA, "altgr", "override", true],
	["false", _AFFL_AZERTY, "altgr", "override", false],
	["auto", _AFFL_AZERTY, "altgr", "probe", false],
]

; A layout that knows no AltGr key says nothing a choice could go against.
_AFSS_ChoiceAgainstTheLayout() {
	global ScriptInformation
	for Row in _AFSS_Choices() {
		ScriptInformation["AltGrIsKanaRemap"] := Row[1]
		Probe := AltGrFamilyDecide(Row[2]), Where := "choice " . Row[1] . " on " . _AFFL_Name(Row[2])
		AssertEqual(Row[3] == "kana", Probe["kana"], Where)
		AssertEqual(Row[4], Probe["source"], Where)
		AssertEqual(Row[5], AltGrFamilyOverrideContradictsProbe(Probe), Where . ": against the layout?")
	}
	AltGrFamilyResetProbes((Layout) => Map("hkl", Layout, "rmenu_sc", 0, "altgr_vk", 0,
		"valid", false, "kana", false, "altgr_level", false))
	AssertEqual("unresolved", AltGrFamilyDecide(_AFFL_AZERTY)["source"], "a layout without an AltGr key decides nothing")
	ScriptInformation["AltGrIsKanaRemap"] := "true"
	AssertFalse(AltGrFamilyOverrideContradictsProbe(AltGrFamilyDecide(_AFFL_AZERTY)))
}
Test("altgr family: the user's choice wins, and is told when it goes against the layout",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_ChoiceAgainstTheLayout))

; Before any probe was named, Windows itself is asked, once per layout.
_AFSS_WindowsIsTheDefaultProbe() {
	global _AltGrFamilyProbeCache, _AltGrFamilyProbeFn
	_AltGrFamilyProbeCache := Map(), _AltGrFamilyProbeFn := 0
	Asked := []
	Kana := Map("hkl", _AFFL_KANA, "valid", true, "kana", true)
	_HUI_With([[KS_ProbeAltGrLayout, (Hkl) => (Asked.Push(Hkl), Kana)]], () => (
		AssertEqual("kana", AltGrFamilyName(AltGrFamilyDecide(_AFFL_KANA))),
		AssertEqual("kana", AltGrFamilyName(AltGrFamilyDecide(_AFFL_KANA)))))
	AssertEqual(String(_AFFL_KANA), _HUI_Join(Asked), "one question to Windows for one layout")
}
Test("altgr family: with no probe named, the layout is asked of Windows once",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_WindowsIsTheDefaultProbe))





; =======================================
; =======================================
; ======= 2/ Waiting for the keys =======
; =======================================
; =======================================

; Runs Body while exactly the keys of Held are physically down.
_AFSS_Holding(Held, Body) => _HUI_With([[GetKeyState,
	(Key, Mode := "") => Mode == "P" && InStr(" " . Held . " ", " " . Key . " ") > 0]], Body)

_AFSS_HeldKeyIsBusy() {
	for Row in [["", false], ["SC138", true], ["RAlt", true], ["SC138 RAlt", true], ["LAlt", false]]
		AssertEqual(Row[2], _AFSS_Holding(Row[1], AltGrFamilyIsBusy), "held: <" . Row[1] . ">")
}
Test("altgr family: an AltGr key held under either name holds the switch back", _AFSS_HeldKeyIsBusy)

; The timer the family arms, as "name:period" lines.
_AFSS_WithTimer(Timers, Body) => _HUI_With([[SetTimer,
	(Fn, Period := 250, *) => Timers.Push([Fn, Period])]], Body)

_AFSS_RetriesUntilTheKeyIsUp() {
	global _AltGrFamilyRetryArmed
	AssertFalse(_AltGrFamilyRetryArmed, "nothing to try again while no switch was held back")
	Timers := []
	Follow(Held) => _AFSS_WithTimer(Timers, () => _AFSS_Holding(Held, () => AltGrFamilyFollow(_AFFL_KANA)))
	AssertFalse(Follow("RAlt"), "the switch waits for the key")
	AssertFalse(Follow("RAlt"), "and still waits")
	AssertEqual(1, Timers.Length, "one retry is pending at a time")
	AssertTrue(Timers[1][2] < 0 && Timers[1][2] >= -50, "it is tried again once, within 50 ms")
	Tick(Held) => _HUI_With([[GetForegroundKeyboardLayout, () => _AFFL_KANA]],
		() => _AFSS_WithTimer(Timers, () => _AFSS_Holding(Held, Timers[Timers.Length][1])))
	Tick("RAlt")
	AssertEqual(2, Timers.Length, "a retry that finds the key still down arms the next one")
	AssertEqual("RAlt", KS_AltGrKeyName(), "the family is still the one the key was pressed on")
	Tick("")
	AssertEqual(2, Timers.Length, "a retry that switches is the last one")
	AssertEqual("SC138", KS_AltGrKeyName(), "the family is the new layout's once the key is up")
	AssertFalse(_AltGrFamilyRetryArmed, "nothing is left to try again")
}
Test("altgr family: a switch held back by the AltGr key is tried again until it is up",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_RetriesUntilTheKeyIsUp))

; No hotkey may start between the look at the keys and the switch.
_AFSS_SwitchIsUninterrupted() {
	Before := Critical("Off")
	try {
		During := 0
		Idle() {
			During := A_IsCritical
			return false
		}
		AltGrFamilyFollow(_AFFL_KANA, Idle)
		AssertTrue(During > 0, "a hotkey pressed during the switch waits for its end")
		AssertEqual(0, A_IsCritical, "the caller can be interrupted again")
	} finally Critical(Before)
}
Test("altgr family: no key press starts in the middle of a switch",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_SwitchIsUninterrupted))





; ======================================
; ======================================
; ======= 3/ What a switch tells =======
; ======================================
; ======================================

; The log lines of a switch to Hkl, as "level kind of family was".
_AFSS_LogOf(Hkl) {
	Lines := []
	Note(Level) => (Source, Text, Args*) => Lines.Push(Level . " " . _HUI_Join(Args))
	_HUI_With([[LoggerError, Note("error")], [LoggerInfo, Note("info")], [LoggerDebug, Note("debug")]],
		() => AltGrFamilyFollow(Hkl, () => false))
	return _HUI_Join(Lines, "`n")
}

_AFSS_LogsEachSwitch() {
	AssertEqual(Format("info {}|kana|altgr|{}|0|{}|probe", _AFFL_KANA, _AFFL_AZERTY, 0xDF), _AFSS_LogOf(_AFFL_KANA),
		"another family: both families and both layouts are named")
	AssertEqual(Format("info {}|plain|kana|{}|{}|{}|probe", _AFFL_QWERTY, _AFFL_KANA, 0xE038, 0xA5),
		_AFSS_LogOf(_AFFL_QWERTY))
	British := 0x08090809
	AssertEqual(British . "|plain|probe", StrReplace(_AFSS_LogOf(British), "debug "),
		"the same family on another layout is a detail")
}
Test("altgr family: a switch says in the log which family it left and which one it took",
	_AFSS_On.Bind(_AFFL_AZERTY, "auto", _AFSS_LogsEachSwitch))

; The user forces the Kana family on a layout that gives the AltGr key no
; virtual key: nothing the driver sends for it can work.
_AFSS_KanaWithoutAKeyIsAnError() {
	Hkl := 0x04110411
	AltGrFamilyResetProbes((Layout) => Map("hkl", Layout, "rmenu_sc", 0, "altgr_vk", 0,
		"valid", false, "kana", false, "altgr_level", false))
	AssertEqual("error " . Hkl . "|override", _AFSS_LogOf(Hkl))
}
Test("altgr family: a forced Kana family the layout has no key for is an error in the log",
	_AFSS_On.Bind(_AFFL_AZERTY, "true", _AFSS_KanaWithoutAKeyIsAnError))
