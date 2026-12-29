; tests/unit/hotstrings/engine/matching/test_quiet_typing.ahk

; ==============================================================================
; MODULE: Quiet Typing (« leave my text alone »)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/quiet_typing_vectors.json through
; hotstrings/engine/matcher/quiet_typing.ahk (macOS and Linux replay it against
; the shared module), then the switch itself and the real matcher: while it is on
; only what the magic key ends expands. The corrections, the typography, the sums
; and the reminder are tested beside their own suites.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the switch off, and restores it and the magic key.
_QT_With(Body) {
	global HSE_QuietTyping, ScriptInformation
	Saved := [HSE_QuietTyping, ScriptInformation["MagicKey"]]
	HSE_QuietTyping := false
	try Body.Call()
	finally {
		HSE_QuietTyping := Saved[1]
		ScriptInformation["MagicKey"] := Saved[2]
	}
}

TestQuietTyping_Vectors() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\quiet_typing_vectors.json", "UTF-8"))
	Replayed := 0
	Check() {
		global HSE_QuietTyping, ScriptInformation
		for Vec in Corpus["triggers"] {
			ScriptInformation["MagicKey"] := Vec["magic_key"]
			Spec := { Trigger: Vec["trigger"] }
			HSE_QuietTyping := false
			AssertFalse(QuietTyping_Silences(Spec), Vec["name"] . ": off")
			HSE_QuietTyping := true
			AssertEqual(Vec["silenced"] ? 1 : 0, QuietTyping_Silences(Spec) ? 1 : 0, Vec["name"])
			Replayed += 1
		}
	}
	_QT_With(Check)
	AssertEqual(Corpus["triggers"].Length, Replayed, "every shared vector is replayed")
}
Test("quiet typing: the shared vectors (leave-text-alone)", TestQuietTyping_Vectors)

TestQuietTyping_Toggle() {
	Told := [], Rebuilt := 0
	Tell(Text) => Told.Push(Text)
	Rebuild() => Rebuilt += 1
	Check() {
		global HSE_RuntimeDecisionGeneration
		Generation := HSE_RuntimeDecisionGeneration
		AssertTrue(QuietTyping_Toggle(Tell, Rebuild), "on")
		AssertTrue(QuietTyping_IsOn())
		AssertTrue(HSE_RuntimeDecisionGeneration != Generation, "the previews on offer are retired")
		AssertFalse(QuietTyping_Toggle(Tell, Rebuild), "and off again")
		AssertFalse(QuietTyping_IsOn())
	}
	_QT_With(Check)
	AssertEqual(2, Told.Length)
	AssertEqual(t("notify.leave_text_alone_on"), Told[1])
	AssertEqual(t("notify.leave_text_alone_off"), Told[2])
	AssertEqual(2, Rebuilt, "the menu follows each change")
}
Test("quiet typing: each change is told and drawn (leave-text-alone)", TestQuietTyping_Toggle)

TestQuietTyping_Matcher() {
	global ScriptInformation, HSE_WORD_TERMINATORS, _HotstringRegistrar
	Saved := [HSE_WORD_TERMINATORS, _HotstringRegistrar]
	_HotstringRegistrar := 0, HSE_WORD_TERMINATORS := " `t`n"
	Typed(Text) {
		HSE_FeedReset(true)
		Match := ""
		for Char in StrSplit(Text)
			Match := HSE_FeedChar(Char, true)
		return IsObject(Match) ? Match.Replacement : ""
	}
	Check() {
		Magic := ScriptInformation["MagicKey"]
		CreateHotstring("*", "yt!", "YouTube", Map("Category", "personal"))
		CreateHotstring("*", "fb" . Magic, "Facebook", Map("Category", "rolls"))
		AssertEqual("YouTube", Typed("yt!"), "both expand")
		AssertEqual("Facebook", Typed("fb" . Magic))
		QuietTyping_Toggle((*) => 0, (*) => 0)
		AssertEqual("", Typed("yt!"), "even the user's own stays out")
		AssertEqual("Facebook", Typed("fb" . Magic), "the magic key asks for it")
		QuietTyping_Toggle((*) => 0, (*) => 0)
		AssertEqual("YouTube", Typed("yt!"), "and everything comes back")
	}
	HSE_RegistryClear()
	HSE_HardReset()
	try _QT_With(Check)
	finally {
		HSE_WORD_TERMINATORS := Saved[1], _HotstringRegistrar := Saved[2]
		HSE_RegistryClear()
		HSE_HardReset()
	}
}
Test("quiet typing: only the magic key expands (leave-text-alone)", TestQuietTyping_Matcher)
