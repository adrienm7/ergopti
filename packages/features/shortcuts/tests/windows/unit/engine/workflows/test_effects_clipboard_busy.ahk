; tests/unit/shortcuts/engine/workflows/test_effects_clipboard_busy.ahk

; ==============================================================================
; MODULE: Workflow Clipboard Step Behind A Held Clipboard
; DESCRIPTION:
; A clipboard step that cannot write says it failed, so the workflow stops there
; instead of pasting what an earlier copy left. Another window really holds the
; clipboard while the step runs.
; ==============================================================================

#Requires AutoHotkey v2.0



; ============================================
; ============================================
; ======= 1/ A refused write ================
; ============================================
; ============================================

_WECB_HeldClipboard() {
	Answers := []
	Holder := Gui(, "workflow clipboard holder")
	Saved := A_Clipboard
	try {
		A_Clipboard := "before the step"
		AssertTrue(DllCall("User32\OpenClipboard", "Ptr", Holder.Hwnd, "Int"), "the other window must hold the clipboard")
		try _WorkflowClipboardSet("never copied", (Values*) => Answers.Push(Values))
		finally DllCall("User32\CloseClipboard", "Int")
		AssertEqual(1, Answers.Length, "the step answers once")
		AssertEqual(false, Answers[1][1], "a copy the clipboard refused is a failed step")
		AssertEqual("before the step", A_Clipboard, "and the clipboard keeps what it held")
	} finally {
		A_Clipboard := Saved
		Holder.Destroy()
	}
}
Test("workflow ports: a copy the clipboard refuses fails its step (workflow-clipboard-busy)", _WECB_HeldClipboard)
