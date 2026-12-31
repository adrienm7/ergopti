; tests/unit/settings/engine/test_rare_settings_answers.ahk

; ==============================================================================
; MODULE: Rare Settings Answers Tests
; DESCRIPTION:
; What the settings answer when a neighbor they ask gives an answer it almost
; never gives: a read that raises, a feature that is no table, a retired table
; that is absent, a window that will not hide.
; ==============================================================================

#Requires AutoHotkey v2.0

_RSA_With(Function, Answer, Body) {
	Seams := _TXM_Seams()
	try {
		Seams.Stub(Function, Answer)
		Body.Call()
	} finally Seams.Restore()
}

_RSA_WriteStart() {
	Outcome := Map()
	Raise(*) {
		throw OSError(5)
	}
	_RSA_With(FSReadWithStatus, Raise, () => Outcome["snapshot"] := _ConfigDurableWriteStart(Outcome, "C:\locked.toml"))
	AssertEqual(0, Outcome["snapshot"], "a file that cannot be read has no earlier text to compare")
	AssertEqual("unknown", Outcome["status"])
}
Test("settings rare answers: a write whose file cannot be read first starts without a snapshot", _RSA_WriteStart)

_RSA_FeatureNode() {
	Answer := 0
	_RSA_With(FeatureDesiredLocateV2, (*) => Map("v2_node", "text", "key", "x", "is_alpha", false),
		() => Answer := ReadFeatureStateV2("layout.ergopti_base"))
	AssertTrue(Answer is Map)
	AssertEqual(0, Answer.Count, "a feature that is no table has no state")
}
Test("settings rare answers: a feature that is no table reads as empty", _RSA_FeatureNode)

_RSA_RetiredRoot() {
	Path := A_Temp . "\ergopti_rsa_root_" . A_ScriptHwnd . "_" . A_TickCount . ".toml", Answer := 0
	FileAppend("[layout]`nx = 1`n", Path, "UTF-8-RAW")
	try _RSA_With(_ConfigUnusedKeysNeedsRetiredRoot, (*) => true, () => Answer := ConfigUnusedKeysFind(Path))
	finally FileDelete(Path)
	AssertEqual("unsupported", Answer["status"], "a file without the retired table offers no preview of it")
	AssertEqual(0, Answer["keys"].Length)
}
Test("settings rare answers: a retired table that is absent is not offered for cleanup", _RSA_RetiredRoot)

_RSA_CleanupWindow() {
	Raise(*) {
		throw Error("the handle is gone")
	}
	Page := { Building: true, Cancelled: false, Session: { Close: (*) => 0 }, Gui: { Hide: Raise } }
	Log := _TIFW_Logged(() => ConfigCleanupWindow.Prototype.GetOwnPropDesc("Close").Call.Call(Page))
	AssertTrue(Page.Cancelled, "the window is closed for its page")
	AssertContains(Log, "The closing cleanup window could not be hidden: the handle is gone.")
}
Test("settings rare answers: a cleanup window that will not hide is told in the log", _RSA_CleanupWindow)
