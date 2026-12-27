; tests/unit/core/ui/windows/steps/test_folder_picker_reentry.ahk

; ==============================================================================
; MODULE: Folder Picker Reentry Tests
; DESCRIPTION:
; The folder dialog calls back whenever a native call lets it: from inside
; another callback, or once it has answered. The first failure is the one told,
; and nothing is claimed for a dialog that is over. The native boundary is the
; one of test_folder_picker_receipts.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_FPE_FirstFailure() {
	Port := _FPR_Port(), State := _FPR_State(Port)
	Port.DefineProp("SetCaption", { Call: (*) => _Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr + 1) })
	AssertEqual(0, _Ui_FolderCallback(State, 77, 1, 0, State.Cookie.Ptr))
	AssertEqual("The native folder callback does not own this invocation", State.Failure.Message,
		"the refusal of the caption that follows does not replace it")
}
Test("folder picker: the first failure of a dialog is the one told (folder-picker-reentry)", _FPE_FirstFailure)

_FPE_RootThatRaises() {
	Port := _FPR_Port()
	Port.DefineProp("ParseRoot", { Call: (*) => _FPE_Raise("no such root") })
	AssertEqual("no such root", _FPR_Refusal(_Ui_FolderSelect.Bind("C:\r", 0, "Body", "Caption", 0, Port)))
	AssertEqual("com+|com-", Port.Text(), "a root that never came is not freed")
}
_FPE_Raise(Text) {
	throw Error(Text)
}
Test("folder picker: a root lookup that raises frees nothing (folder-picker-reentry)", _FPE_RootThatRaises)

_FPE_LateCallback() {
	Port := _FPR_Port(), Callback := 0, Answer := ""
	Port.DefineProp("MakeCallback", { Call: (This, Function) => (Callback := Function, 303) })
	Port.DefineProp("PathFromPidl", { Call: (This, Pidl) =>
		(Answer := Callback.Call(77, 1, 0, This.Info["cookie"]), "C:\picked") })
	AssertEqual("C:\picked", _Ui_FolderSelect("", 0, "Body", "Caption", 0, Port))
	AssertEqual(0, Answer)
	AssertEqual("com+|browse|free 202|callback- 303|com-", Port.Text(), "no window is claimed any more")
}
Test("folder picker: a dialog that has answered claims no window (folder-picker-reentry)", _FPE_LateCallback)
