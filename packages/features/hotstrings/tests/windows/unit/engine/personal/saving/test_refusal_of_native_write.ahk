; tests/unit/hotstrings/engine/personal/saving/test_refusal_of_native_write.ahk

; ==============================================================================
; MODULE: A Refused Save Goes Through The Native Write
; DESCRIPTION:
; A save that names no writer of its own keeps its working file open until the
; last check, so nobody can change it in between. The log of a refusal says which
; write ran, and each way to save has to use that one.
; ==============================================================================

#Requires AutoHotkey v2.0

; Checks that Save was refused by the native write and left the file as it was.
_RNW_Refused(Path, Logged, Save, Why) {
	Before := FSReadUtf8Exact(Path)
	Answer := Save.Call()
	Said := _PRS_Take(Logged)
	AssertTrue(InStr(Said, "PersonalToml: Owned personal publication was refused: ", true) == 1, Why . ": " . Said)
	AssertTrue(FSReadUtf8Exact(Path) == Before, Why . ": the file is as it was")
	return Answer
}

_RNW_Patch() {
	Body(Path, Logged) {
		Answer := _RNW_Refused(Path, Logged, () => _PersonalTomlCommitPatch(Path, (Text) => Text . "+", , , , , () => 0), "a small change")
		AssertTrue(Answer == false)
	}
	_PRS_WithFile("old", Body)
}
Test("personal refusal: a small change uses the native write (personal-refusal)", _RNW_Patch)

_RNW_Identity() {
	Body(Path, Logged) {
		Save := () => WritePersonalInfoToml(Path, Map("city", "Nice"), Map(), , , , () => 0)
		AssertFalse(_RNW_Refused(Path, Logged, Save, "the personal information"))
	}
	_PIF_With("[info]`ncity = 'Lyon'`n", Body)
}
Test("personal refusal: the personal information uses the native write (personal-refusal)", _RNW_Identity)

_RNW_Editor() {
	Body(Path, Logged) {
		Save := () => PersonalTomlCommitAndReload(_PRS_Model(), , , , () => 0, (*) => 1)
		AssertEqual(PERSONAL_TOML_COMMIT_FAILED, _RNW_Refused(Path, Logged, Save, "the editor"))
	}
	_PRS_WithFile("[[a]]`n" . _PSV_Line("x") . "`n", Body)
}
Test("personal refusal: the editor's save uses the native write (personal-refusal)", _RNW_Editor)
