; tests/fixtures/platform_child_key_state.ahk

; ==============================================================================
; MODULE: Key State Fixture
; DESCRIPTION:
; Loads the key-state adapter as the driver does, and answers what it holds
; before anything was recorded, and how it reports a press ledger that fails:
; the report is made once per process, which the suite has long spent.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk

global _ALTGR_KANA_FIXUP := false
; A #HotIf criterion asks while the driver's globals do not exist yet.
Out("before: " . KS_AltGrAddsFakeLCtrl() . " " . KS_LayoutHasAltGr())
_ALTGR_KANA_FIXUP := true
Out("before, Kana: " . KS_AltGrAddsFakeLCtrl() . " " . KS_LayoutHasAltGr())

LoggerError(Module, Message, Args*) => Out("error " . Module . ": " . Format(Message, Args*))

Fresh() {
	Text := ""
	for Name in ["hkl", "rmenu_sc", "altgr_vk", "valid", "kana", "altgr_level", "source"]
		Text .= " " . Name . "=" . _ALTGR_LAYOUT_PROBE[Name]
	Out("probe:" . Text)
	Out("intent: " . KS_GetPhysicalInputGeneration() . " " . _KS_LastPhysicalKeyVk . " " . _KS_LastPhysicalKeySc
		. " " . _KS_LastPhysicalKeyEpoch . " " . _KS_LastPhysicalKeySources.Count)
	Out("ledger: <" . KS_NativeKeyPressPort() . "> <" . KS_LedgerFailure() . ">")
}

FailingLedger() {
	Fails(*) {
		throw Error("no ledger")
	}
	KS_NativeKeyPressPort(Fails)
	Out("press: <" . _KS_NativeKeyPress("SC01E") . ">")
	Out("press: <" . _KS_NativeKeyPress("SC01E") . ">")
}

#Include %A_LineFile%\..\..\..\platform\input\key_state.ahk

ChildMain(Map("fresh", Fresh, "failing", FailingLedger))
