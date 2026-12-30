; tests/unit/hotstrings/engine/dynamic/typography/test_typography_pause.ahk

; ==============================================================================
; MODULE: Typography After a Pause and a Correction
; DESCRIPTION:
; Replays the shared typography_pause.cases.json through the watcher's real
; callbacks, over the real hotstring engine and typography layer. Only the
; device the bursts go to is a double.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Shared table =======
; ===============================
; ===============================

; A bare Backspace, as the watcher follows it.
_TPC_Backspace(Screen) {
	global HSE_Undoable
	_PrefixApplyIdleReset(A_TickCount)
	Screen.Text := SubStr(Screen.Text, 1, -1), HSE_Undoable := ""
	_PrefixCommitBackspace()
}

; Presses one character of a case's keys. The table's `_comment` names the commands.
_TPC_Press(Screen, Char) {
	switch Char {
		case "⏸": Screen.Pause()
		case "⌫": _TPC_Backspace(Screen)
		case "⌖": _OnMouseClickReset()
		case "←": _OnPrefixKeyDown(0, 0x25, 0x14B)
		case "⧉": _PrefixEnsureInputContext(2)
		case "⌘":
			_PrefixApplyIdleReset(A_TickCount)
			HS_ApplyEventWordReset(ConfigLeaf.SHORTCUT_RESETS_WORD, "Shortcut")
		default: Screen.Type(Char)
	}
}

; What the application shows once the keys of a case are typed.
_TPC_Screen(Vector) {
	global HSE_ArrowResetsWord
	Saved := HSE_ArrowResetsWord, Shown := ""
	Body(Screen) {
		for Entry in Vector.Get("hotstrings", [])
			CreateHotstring("*?", Entry["trigger"], Entry["replacement"])
		loop parse Vector["keys"]
			_TPC_Press(Screen, A_LoopField)
		Shown := Screen.Text
	}
	try {
		if Vector.Has("arrow_resets_word")
			HSE_ArrowResetsWord := Vector["arrow_resets_word"]
		_TypographyWith(Body)
	} finally HSE_ArrowResetsWord := Saved
	return Shown
}

_TPC_Replays(Vector) => AssertExact(Vector["screen"], _TPC_Screen(Vector), Vector["keys"])

for _TPC_Vector in _TypographyJson("\tests\corpus\hotstrings\typography_pause.cases.json")["cases"]
	Test("typography after a pause: " . _TPC_Vector["id"], _TPC_Replays.Bind(_TPC_Vector))





; ============================
; ============================
; ======= 2/ New lines =======
; ============================
; ============================

; Enter drops the watcher's text and its field, which the next key finds again.
_TPC_Enter() {
	Held := ""
	Body(Screen) {
		global _TypographyLayer
		Screen.Type("un mot")
		_OnPrefixKeyDown(0, 0x0D, 0x1C)
		_PrefixEnsureInputContext(1)
		Held := _TypographyLayer.Engine.Held
	}
	_TypographyWith(Body)
	AssertExact("un mot", Held, "Enter goes on in the same text")
}
Test("typography after a pause: the line before Enter is still known", _TPC_Enter)
