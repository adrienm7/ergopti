; tests/unit/hotstrings/engine/engine/test_collision_priority.ahk

; ==============================================================================
; MODULE: Hotstring masks and collision priority (hotstring-collision-priority)
; DESCRIPTION:
; Replays the shared collision_priority_vectors.json corpus through the real
; engine and dispatcher with a virtual screen: an identity rule masks every lower
; rule, typed or in a cascade, and priority comes before trigger length. The
; same corpus runs on macOS and Linux (test_collision_priority.lua).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Headless harness =======
; ===================================
; ===================================

global _HCP_Screen := ""

; Applies one injected burst to the virtual screen: {BackSpace N}, {Text}...
_HCP_SendInput(Keys) {
	global _HCP_Screen
	Pos := 1
	while (Pos <= StrLen(Keys)) {
		if RegExMatch(Keys, "^\{BackSpace (\d+)\}", &Backspace, Pos) {
			loop Integer(Backspace[1])
				_HCP_Screen := SubStr(_HCP_Screen, 1, StrLen(_HCP_Screen) - _TextTailCodeUnits(_HCP_Screen, 1))
			Pos += StrLen(Backspace[0])
		} else if (SubStr(Keys, Pos, 6) == "{Text}") {
			_HCP_Screen .= SubStr(Keys, Pos + 6)
			break
		} else {
			_HCP_Screen .= SubStr(Keys, Pos)
			break
		}
	}
	return 1
}

; Registers one corpus rule through the loaders' own entry point.
_HCP_Register(Rule) {
	CaseSensitive := Rule.Has("case_sensitive") and Rule["case_sensitive"]
	Flags := (Rule["auto"] ? "*" : "") . (Rule["word_start"] ? "" : "?") . (CaseSensitive ? "C" : "")
	Final := Rule.Has("final_result") and Rule["final_result"]
	HSE_RegisterFromTomlFlags(CaseSensitive, Flags, Rule["trigger"], Rule["replacement"],
		Map("TimeActivationSeconds", 0, "FinalResult", Final, "Priority", Rule["priority"]))
}

; Types Text into a clean engine holding Rules; returns what the screen shows.
; StartUnknown leaves the buffer start off a known word boundary.
_HCP_Replay(Rules, Text, MaxArrows, StartUnknown := false) {
	global HSE_CascadeMaxArrows, _AHK_SendInput, _SendHook, _HotstringRegistrar, _HCP_Screen
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	SavedInput := _AHK_SendInput
	SavedHook := _SendHook
	SavedRegistrar := _HotstringRegistrar
	SavedArrows := HSE_CascadeMaxArrows
	SavedTerminators := HSE_WORD_TERMINATORS
	SavedConsumed := HSE_CONSUMED_DELIMITERS
	_HCP_Screen := ""
	_SendHook := 0
	_HotstringRegistrar := 0
	_AHK_SendInput := _HCP_SendInput
	HSE_CascadeMaxArrows := MaxArrows
	HSE_WORD_TERMINATORS := " `t`n"
	HSE_CONSUMED_DELIMITERS := ""
	HSE_RegistryClear()
	HSE_HardReset()
	HSE_FeedReset(!StartUnknown)
	try {
		for Rule in Rules
			_HCP_Register(Rule)
		for Char in StrSplit(Text) {
			_HCP_Screen .= Char
			AppState_TouchLastSentKey(Char)
			Match := HSE_FeedChar(Char, true)
			if IsObject(Match) {
				Effect := 0
				HSE_DispatchMatch(Match, HSE_LastEndChar, &Effect)
			}
		}
		return _HCP_Screen
	} finally {
		_AHK_SendInput := SavedInput
		_SendHook := SavedHook
		_HotstringRegistrar := SavedRegistrar
		HSE_CascadeMaxArrows := SavedArrows
		HSE_WORD_TERMINATORS := SavedTerminators
		HSE_CONSUMED_DELIMITERS := SavedConsumed
		HSE_RegistryClear()
		HSE_HardReset()
	}
}

_HCP_Corpus() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\hotstrings\collision_priority_vectors.json"
	if !FileExist(Path)
		throw Error("shared corpus not found at '" . Path . "'")
	return JsonParse(FileRead(Path, "UTF-8"))
}





; ============================================
; ============================================
; ======= 2/ Corpus replays ==================
; ============================================
; ============================================

_HCP_VectorsBody() {
	Vectors := _HCP_Corpus()["vectors"]
	AssertTrue(Vectors.Length >= 10, "collision_priority_vectors.json must hold its vectors")
	Failures := ""
	for Vector in Vectors {
		StartUnknown := Vector.Has("start_unknown") and Vector["start_unknown"]
		Screen := _HCP_Replay(Vector["rules"], Vector["typed"], Vector["max_arrows"], StartUnknown)
		if !(Screen == Vector["expect_screen"])
			Failures .= "`n" . Vector["id"] . ": [" . Screen . "] instead of [" . Vector["expect_screen"] . "]"
	}
	AssertEqual("", Failures, "collision vectors")
}

Test("collision priority: the shared masks and priority vectors (hotstring-collision-priority)",
	(*) => _AHK04_RunIsolated(_HCP_VectorsBody))
