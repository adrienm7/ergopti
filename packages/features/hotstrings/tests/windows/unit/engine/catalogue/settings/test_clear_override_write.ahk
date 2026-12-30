; tests/unit/hotstrings/engine/catalogue/settings/test_clear_override_write.ahk

; ==============================================================================
; MODULE: Writing a Cleared Hotstring Setting
; DESCRIPTION:
; Clearing a setting writes the file the way changing one does: a held copy takes
; the file's place in one step. When Windows refuses that step, the user is told
; the setting was not cleared, and the file and the setting in use both stay.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Refused writes =======
; =================================
; =================================

_COW_Refused() {
	Text := "[rolls]`ncolor = " . Chr(34) . "#123456" . Chr(34) . "`npriority = 3`n"
	Body(Path, Logged) {
		Targets := []
		Publish(This, Target, Content, Suffix, &Detail, StageFn, Preflight, Admission, Replaces, &Publication) {
			Targets.Push(Target)
			Detail := "no luck", Publication := { renamed: false, durable: false }
			return 0
		}
		_EXP_WithPorts(Map(FSWriteReplaceOwned, Publish),
			() => AssertTrue(HotstringsClearOverride("rolls", "", "color") == false, "a clear that was not written is not reported as done"))
		AssertExact(Path, _HUI_Join(Targets), "the held copy is asked for once")
		AssertContains(_PRS_Take(Logged), "ERROR HotstringsConfig: Owned override publication was refused: no luck. No target was replaced.")
		AssertExact(Text, FSReadUtf8Exact(Path), "the file is as it was")
		AssertExact("#123456", _HotstringsOverrides["rolls"].Color, "and so is the setting in use")
		AssertTrue(HotstringsClearOverride("rolls", "", "color") == true, "it is cleared once Windows allows it")
		AssertExact("", _HotstringsOverrides["rolls"].Color)
		AssertFalse(InStr(FSReadUtf8Exact(Path), "color"))
	}
	_ORL_With(Text, Body)
}
Test("clear override write: a refused write keeps the setting and says so (clear-override-write)", _COW_Refused)
