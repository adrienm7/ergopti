; tests/unit/hotstrings/engine/matching/test_engine_rules.ahk

; ==============================================================================
; MODULE: Waits, Layout and Refusals of the Engine
; DESCRIPTION:
; How long the engine waits for the clipboard, which layout it starts from, how a
; wrong request names the call that made it, and what a chain leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Waits =======
; ========================
; ========================

; This suite records what is sent, so the engine is read alone, as the driver loads it.
_EGR_Hookless() {
	global _DriverDir
	Stem := A_Temp . "\hotstring_engine_alone_" . A_ScriptHwnd . "_" . A_TickCount
	try {
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n#Include " . _DriverDir . "\hotstrings\engine\matcher\engine.ahk`n"
			. "FileAppend(String(_HotstringRegistrar) . String(_SendHook), A_Args[1])`n", Stem . ".ahk", "UTF-8")
		RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Stem . '.ahk" "' . Stem . '.txt"', , "Hide")
		AssertExact("00", FileRead(Stem . ".txt"), "the driver sends and registers by itself")
	} finally {
		try FileDelete(Stem . ".*")
	}
}
Test("engine rules: nothing stands between the engine and the keyboard (engine-rules)", _EGR_Hookless)

_EGR_Waits() {
	AssertContains(_HTX_Run(_HTX_Desk(), "text"), " / timer -200 / ", "the clipboard is given back a fifth of a second after the paste")
	After(Elapsed) => InStr(_HUI_With([[TickElapsed, (Started) => Elapsed]], () => _HSC_Turn(_HSC_Desk(), 0)), " waiting") > 0
	AssertTrue(After(499), "a copy may take half a second")
	AssertFalse(After(500), "and no more")
}
Test("engine rules: how long the clipboard is kept and waited for (engine-rules)", _EGR_Waits)





; =========================
; =========================
; ======= 2/ Layout =======
; =========================
; =========================

_EGR_WindowPort() {
	Window := Gui(, "Own window")
	Window.Show("w100 h60 NA")
	try {
		Port := _ForegroundLayoutPort(), Thread := DllCall("GetCurrentThreadId", "UInt")
		AssertEqual(Thread, Port["thread_of"].Call(Window.Hwnd), "a window of this thread")
		AssertEqual(0, Port["thread_of"].Call(0), "no window has no thread")
		AssertEqual(DllCall("GetKeyboardLayout", "UInt", 0, "Ptr"), Port["layout_of"].Call(Thread), "the layout of this thread")
		AssertEqual(DllCall("GetForegroundWindow", "Ptr"), Port["foreground"].Call())
	} finally Window.Destroy()
	AssertEqual(0x0409, _HUI_With([[_ForegroundLayoutPort, () => _FKL_Port(0)]], () => GetForegroundKeyboardLayout()), "asked for nothing else, the desktop is read")
}
Test("engine rules: the layout is read from the desktop (engine-rules)", _EGR_WindowPort)

_EGR_Boot() {
	global _AFFL_QWERTY, _ALTGR_LAYOUT_PROBE
	Saved := _AFFL_Begin(_AFFL_QWERTY)
	Probed := []
	Probe(Hkl) {
		Probed.Push(Hkl)
		return Map("hkl", Hkl, "rmenu_sc", 0, "altgr_vk", 0xDF, "valid", true, "kana", true, "altgr_level", true)
	}
	try {
		_HUI_With([[KS_ResolveKeyboardLayout, () => 1234], [KS_ProbeAltGrLayout, Probe]], () => HotstringEngineInit())
		AssertExact("1234", _HUI_Join(Probed), "the layout in use is probed, once")
		AssertExact("1234|probe|1", _HUI_Join([_ALTGR_LAYOUT_PROBE["hkl"], _ALTGR_LAYOUT_PROBE["source"], _ALTGR_LAYOUT_PROBE["kana"]]))
	} finally _AFFL_End(Saved)
}
Test("engine rules: the driver starts on the layout in use (engine-rules)", _EGR_Boot)





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

; The call an error names, and whether it points at this file.
_EGR_Blamed(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . " " . Err.What . " " . (Err.File == A_LineFile ? "here" : Err.File)
	return "accepted"
}

_EGR_Refusals() {
	AssertExact("TypeError HSE_ActionEntryFields here", _EGR_Blamed(() => HSE_ActionEntryFields("copy")))
	AssertExact("TypeError HSE_ActionEntryPlan here", _EGR_Blamed(() => HSE_ActionEntryPlan(Map())))
	AssertExact("TypeError HSE_ActionEntryDispatch here", _EGR_Blamed(() => HSE_ActionEntryDispatch(Map(), Map())))
	AssertEqual(0, HSE_ActionEntryFields(Map("action", 5)), "a caller that does not ask why is refused all the same")
	AssertFalse(HSE_ActionEntryDispatch(Map("action", "say"), Map("parameter_spec", (Name) => "text")))
}
Test("engine rules: a wrong action entry blames the call that gave it (engine-rules)", _EGR_Refusals)

_EGR_NoBreakSpace() {
	Asked := Map("output", "out", "path", "terminator", "trigger_len", 3, "event_len", 1, "event_on_screen", false, "terminator", ":", "nbsp_stripped", true)
	AssertEqual(4, HSE_ActionEntryPlan(Asked)["erase"], "the no-break space before the colon goes with the trigger")
	Asked["nbsp_stripped"] := false
	AssertEqual(3, HSE_ActionEntryPlan(Asked)["erase"])
}
Test("engine rules: an action entry takes back the no-break space of its end character (engine-rules)", _EGR_NoBreakSpace)

_EGR_UnknownSwitch() {
	global HSE_PreviewSwitches
	Saved := HSE_PreviewSwitches
	HSE_PreviewSwitches := Map()
	try {
		for Call in [HSE_PreviewSwitchCurrent.Bind("preview_nothing"), HSE_PreviewSwitchPublish.Bind("preview_nothing", true)]
			AssertExact("ValueError: Unknown preview switch: preview_nothing", _EXP_Answer(Call))
		AssertEqual(0, HSE_PreviewSwitches.Count, "nothing is published")
	} finally HSE_PreviewSwitches := Saved
}
Test("engine rules: a preview switch that does not exist is refused by its name (engine-rules)", _EGR_UnknownSwitch)





; =========================
; =========================
; ======= 4/ Chains =======
; =========================
; =========================

_EGR_ChainKeepsDelay() {
	_HCA_Run(2, Body)
	Body() {
		global HSE_Buffer, HSE_LastEndChar, HSE_TypoNbspStripped, HSE_RegistryByGroup
		_HCA_Register("*?", "cd", "ok", Map("TimeActivationSeconds", 1))
		HSE_Buffer := "xab", HSE_LastEndChar := "", HSE_TypoNbspStripped := false
		Plan := _HSE_PlanCascade({ Trigger: "ab", Length: 2, Replacement: "cd" }, { Replacement: "cd" }, "", 1000)
		AssertExact("ok", Plan.Replacement, "the chain wrote the letters, so they are not late")
		AssertEqual(1, HSE_RegistryByGroup["default"][1].TimeActivationSeconds, "typed by hand, it still has its delay")
	}
}
Test("engine rules: a hotstring reached by a chain keeps its own delay (engine-rules)", _EGR_ChainKeepsDelay)

_EGR_ChainThatFails() {
	_HCA_Run(2, Body)
	Body() {
		global HSE_Buffer, HSE_LastEndChar, HSE_TypoNbspStripped
		HSE_Buffer := "x ab ", HSE_LastEndChar := " ", HSE_TypoNbspStripped := false
		Plan() => _HSE_PlanCascade({ Trigger: "ab", Length: 2, Replacement: "cd" }, { Replacement: "cd" }, " ", 1000)
		AssertExact("Error: busy", _HUI_With([[HSE_FindMatchAtEnd, _HOR_Throw]], () => _EXP_Answer(Plan)))
		AssertExact("x ab / /0", HSE_Buffer . "/" . HSE_LastEndChar . "/" . HSE_TypoNbspStripped, "only what was typed is known")
	}
}
Test("engine rules: a chain that fails leaves the typed text as it was (engine-rules)", _EGR_ChainThatFails)
