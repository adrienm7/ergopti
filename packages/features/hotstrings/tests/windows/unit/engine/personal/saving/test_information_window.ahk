; tests/unit/hotstrings/engine/personal/saving/test_information_window.ahk

; ==============================================================================
; MODULE: The Information Window And The File It Showed
; DESCRIPTION:
; The window of the personal information keeps the identity it showed and the
; receipt of the file it came from. It may save only while each part of both is
; whole and still true. One part is changed at a time, so none hides another.
; ==============================================================================

#Requires AutoHotkey v2.0

; Its page answers for the window: loaded here, since these tests may run without its own.
#Include %A_ScriptDir%/../hotstrings/ui/personal_info_editor/init.ahk





; =============================
; =============================
; ======= 1/ The window =======
; =============================
; =============================

; Runs Body(Owner, Path, Current) with a window opened on a file that was read; Current
; tells whether it may still save.
_IWC_With(Body) {
	Opened(Path, Logged) {
		ReadPersonalInfoToml(Path)
		Owner := _PersonalInfoCaptureEditorSource(Path)
		Current := () => _PersonalInfoEditorSourceCurrent(Owner, Path)
		AssertExact(1, Current(), "the window as it opened")
		return Body.Call(Owner, Path, Current)
	}
	_PIF_With("[info]`ncity = 'Lyon'", Opened)
}

; Checks that Current refuses each value of a part, and its absence, then accepts it again.
_IWC_Refuses(Holder, Name, Values, Current) {
	Kept := Holder[Name]
	for Value in Values {
		Holder[Name] := Value
		AssertExact(0, Current(), Name . ", value " . A_Index)
	}
	Holder.Delete(Name)
	AssertExact(0, Current(), "without " . Name)
	Holder[Name] := Kept
	AssertExact(1, Current(), Name . " is back")
}

_IWC_Parts() {
	Body(Owner, Path, Current) {
		Generation := Owner["generation"]
		for Row in [["kind", ["other", ""]], ["active", [0, 2, "1"]], ["path", ["", 3, Path . "x"]], ["information", [0, Map("city", "Rome")]], ["letters", [0, Map()]],
			["resident_info", [0, Map()]], ["resident_letters", [0, Map()]], ["generation", [String(Generation), Generation + 1]], ["source", [0, Map()]],
			["web_epoch", ["0", ""]], ["configured_key", ["", 3, "other"]]]
			_IWC_Refuses(Owner, Row[1], Row[2], Current)
	}
	_IWC_With(Body)
}
Test("information window: it may save only while each thing it holds is whole (information-window)", _IWC_Parts)

_IWC_OtherFile() {
	Body(Owner, Path, Current) {
		AssertExact(0, _PersonalInfoEditorSourceCurrent(Owner, Path . "x"), "another file than its own")
		ScriptInformation["PersonalInfoTomlPath"] := Path . "x"
		AssertExact(0, Current(), "the user chose another file")
		ScriptInformation["PersonalInfoTomlPath"] := Path
		AssertExact(1, Current())
		AssertExact(0, _PersonalInfoEditorSourceCurrent(0, Path), "no window")
	}
	_IWC_With(Body)
}
Test("information window: it saves only the file it was opened on (information-window)", _IWC_OtherFile)

; A window made of a page is current only if its page says so.
_IWC_Page() {
	Body(Owner, Path, Current) {
		Asked := []
		Answers(Answer) => (Epoch, Given) => (Asked.Push(Epoch . (Given == Owner)), Answer)
		Page(Answer) => _HUI_With([[_PiEdWeb_EditorSourceCurrent, Answers(Answer)]], Current)
		AssertExact(1, Page(0), "a window without a page has nobody to ask")
		AssertExact(0, Asked.Length)
		Owner["web_epoch"] := 5
		AssertExact(0, Page(0), "its page is closed or shows something else")
		AssertExact(1, Page(1))
		AssertExact("51 51", _JoinParts(Asked), "asked about this window")
	}
	_IWC_With(Body)
}
Test("information window: its page answers for it (information-window)", _IWC_Page)





; ==========================================
; ==========================================
; ======= 2/ The receipt of the file =======
; ==========================================
; ==========================================

_IWC_Receipt() {
	Body(Owner, Path, Current) {
		for Row in [["admitted", [0, 2, "1"]], ["present", [2, -1, "1"]], ["bytes", [0, ""]], ["target_key", ["", 3, "other"]], ["configured_key", ["", 3, "other"]]]
			_IWC_Refuses(Owner["source"], Row[1], Row[2], Current)
	}
	_IWC_With(Body)
}
Test("information window: the receipt of its file must be whole and of that file (information-window)", _IWC_Receipt)

; The receipt of a file that did not exist yet: it holds no text.
_IWC_NoFile() {
	Valid(Present, Size) => _PersonalInfoEditorReceiptValid(Map("admitted", 1, "present", Present, "bytes", Buffer(Size), "target_key", "a", "configured_key", "a"))
	AssertExact("1 0 1 1", _JoinParts([Valid(0, 0), Valid(0, 1), Valid(1, 0), Valid(1, 1)]))
	AssertExact(0, _PersonalInfoEditorReceiptValid(0))
}
Test("information window: a file that did not exist has an empty receipt (information-window)", _IWC_NoFile)

; A save that shows no window looks for the receipt of the last reading.
_IWC_Adapter() {
	Body(Path, Logged) {
		global _ReadPersonalInfoTomlCache
		AssertExact(0, _PersonalInfoEditorAdapterSource(Path), "nothing was read yet")
		_ReadPersonalInfoTomlCache := Map("info", Map(), "letters", Map())
		AssertExact(0, _PersonalInfoEditorAdapterSource(Path), "a reading without a receipt")
		_ReadPersonalInfoTomlCache := false
		ReadPersonalInfoToml(Path)
		AssertExact(1, _PersonalInfoEditorSourceCurrent(_PersonalInfoEditorAdapterSource(Path), Path))
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("information window: a save without a window uses the last reading, if any (information-window)", _IWC_Adapter)
