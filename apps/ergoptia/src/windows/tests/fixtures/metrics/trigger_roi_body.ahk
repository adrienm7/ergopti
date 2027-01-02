; tests/fixtures/metrics/trigger_roi_body.ahk

; ==============================================================================
; MODULE: Trigger ROI Child
; DESCRIPTION:
; Runs the savings, the candidate words and the half-life check of the driver in a
; process of its own: the test process records their calls through functions of
; the same names. The rows, the focus and the capture gate are recorded doubles;
; the counting, the prune, the text widths and the timer group are the driver's.
; Writes one line per case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../core/logger/engine/tick_count.ahk
#Include ../../../core/text/engine/utils.ahk
#Include ../../../metrics/engine/walker/walker_core.ahk
#Include ../../../metrics/engine/system/shutdown.ahk
#Include ../../../metrics/engine/privacy/roi_prune.ahk
#Include ../../../metrics/engine/privacy/trigger_roi.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Keystats {
	static initialized := true
	static session_app := "editor.exe"
}

class MetricsFocusCache {
	static state := {valid: true, hwnd: 1, process_name: "editor.exe", title: "Letter"}
}

class RoiChild {
	static rows := []
	static errors := []
	static slow := []
	static held := false
	static criticals := []
}

KL_AppendLog(Row, *) {
	RoiChild.rows.Push(Row)
	RoiChild.criticals.Push(A_IsCritical)
	return true
}

KL_CaptureHeld() => RoiChild.held
KL_MetricsPurgeGeneration() => 0
LoggerError(Tag, Message, Values*) => RoiChild.errors.Push(Format(Message, Values*))
HotPath_Now() => 77
HotPath_LogIfSlow(Label, Started, Detail := "") => RoiChild.slow.Push(Label . " " . Started . " " . Detail)

global _TriggerSet := Map()

RoiChild_Reset() {
	global _TriggerSet := Map()
	RoiChild.rows := [], RoiChild.errors := [], RoiChild.slow := [], RoiChild.held := false, RoiChild.criticals := []
	Keystats.initialized := true
	MetricsFocusCache.state := {valid: true, hwnd: 1, process_name: "editor.exe", title: "Letter"}
	KLRoi.session_saved_chars := 0, KLRoi.session_fired_count := 0, KLRoi.trigger_last_use := Map()
	KLRoi.word_counts := Map(), KLRoi.word_counts_generation := 0
	KLRoi.current_word := "", KLRoi.word_context := false, KLRoi.word_overflowed := false
}

Same(Expected, Actual, Message := "values differ") {
	if Expected !== Actual
		throw Error(Message . ": expected <" . Expected . ">, actual <" . Actual . ">")
}

; The counted words in their order: "word:count".
Words() {
	Text := ""
	for Word, Count in KLRoi.word_counts
		Text .= (A_Index > 1 ? " " : "") . Word . ":" . Count
	return Text
}

; One recorded row, its fields in their order.
Row(Index) {
	Text := ""
	for Name, Value in RoiChild.rows[Index]
		Text .= (A_Index > 1 ? " " : "") . Name . "=" . Value
	return Text
}

; Runs Body with Critical on, then off: it must come back as it was each time.
KeepsCritical(Body) {
	for Mode in ["On", "Off"] {
		Critical(Mode)
		Before := A_IsCritical
		Body.Call()
		After := A_IsCritical
		Critical("Off")
		Same(Before, After, "Critical " . Mode)
	}
}





; ==========================
; ==========================
; ======= 2/ Savings =======
; ==========================
; ==========================

Case_Savings() {
	KL_Roi_OnHotstring("Abc", 7)
	KL_Roi_OnHotstring("secret", -3, true)
	Same("7 2 1", KLRoi.session_saved_chars . " " . KLRoi.session_fired_count . " " . KLRoi.trigger_last_use.Count)
	Same(true, Abs(A_TickCount - KLRoi.trigger_last_use["abc"]) < 1000, "a trigger is remembered in lowercase, now")
	loop 7
		KL_Roi_OnHotstring("abc", 1)
	Same(0, RoiChild.rows.Length, "nine fires make no row")
	KeepsCritical(() => KL_Roi_OnHotstring("abc", 1))
	Same(1, RoiChild.rows.Length)
	Same("app=editor.exe session_fired=10 session_saved=15 type=roi_snapshot", Row(1))
	loop 9
		KL_Roi_OnHotstring("abc", 0)
	Same("app=editor.exe session_fired=20 session_saved=16 type=roi_snapshot", Row(2))
	Same(2, RoiChild.rows.Length)
	Same(0, RoiChild.criticals[2], "the row is written outside Critical")
}

Case_SavingsRefused() {
	Suspend(true)
	try KL_Roi_OnHotstring("abc", 7)
	finally Suspend(false)
	Same(0, RoiChild.errors.Length, "a pause is no error")
	Keystats.initialized := false
	KL_Roi_OnHotstring("abc", 7)
	Same("0 0 0", KLRoi.session_saved_chars . " " . KLRoi.session_fired_count . " " . KLRoi.trigger_last_use.Count)
	Same("'KL_Roi_OnHotstring' called before KL_Init() — keystats not initialized.", RoiChild.errors[1])
	Same(false, KL_Roi_RequireInit("x"))
	Keystats.initialized := true
	Same(true, KL_Roi_RequireInit("x"))
	Same(2, RoiChild.errors.Length)
}





; ========================
; ========================
; ======= 3/ Words =======
; ========================
; ========================

Case_Boundaries() {
	for Mark in [" ", "`t", "`n", "`r", ".", ",", "!", "?"]
		KL_Roi_OnChar("word" . Mark)
	Same("word:8", Words(), "each mark ends a word")
	KL_Roi_OnChar("one-two;three' ")
	Same("one-two;three':1 word:8", Words(), "no other mark does")
	KL_Roi_OnChar("abc ")
	KL_Roi_OnChar("  ")
	Same(2, KLRoi.word_counts.Count, "three letters are no candidate")
	KL_Roi_OnChar("abcd ")
	Same(3, KLRoi.word_counts.Count, "four are")
	KL_Roi_OnChar("left")
	Same("left", KLRoi.current_word)
	KeepsCritical(() => KL_Roi_OnChar("x"))
	Same("leftxx", KLRoi.current_word)
	KeepsCritical(() => KL_Roi_OnChar(" "))
	Same("", KLRoi.current_word)
}

Case_Length() {
	Longest := Format("{:064}", 0)
	KL_Roi_OnChar(Longest . " ")
	Same(1, KLRoi.word_counts.Get(Longest, 0), "a word of 64 characters is one")
	KL_Roi_OnChar(Longest . "0")
	Same("1", String(KLRoi.word_overflowed) . KLRoi.current_word, "a longer one is not kept in memory")
	KL_Roi_OnChar("tail")
	Same("", KLRoi.current_word)
	KL_Roi_OnChar(" ")
	Same("0 1", KLRoi.word_overflowed . " " . KLRoi.word_counts.Count, "nor is its end taken for a word")
	KL_Roi_OnChar("next ")
	Same(1, KLRoi.word_counts.Get("next", 0))
	Face := Chr(0x1F600)
	KL_Roi_OnChar(SubStr(Longest, 2) . Face . " ")
	Same(2, KLRoi.word_counts.Count, "a character of two units is not cut in half")
	KL_Roi_OnChar(SubStr(Longest, 3) . Face . " ")
	Same(3, KLRoi.word_counts.Count)
}

Case_Keys() {
	KL_Roi_OnChar("worde")
	KL_Roi_OnKey(0x08)
	Same("word", KLRoi.current_word)
	KL_Roi_OnKey(0x0D)
	KL_Roi_OnChar("word")
	KL_Roi_OnKey(0x09)
	Same("word:2", Words(), "Enter and Tab end a word")
	for Key in [0x1B, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2E] {
		KL_Roi_OnChar("word")
		KL_Roi_OnKey(Key)
		Same("", KLRoi.current_word, "key " . Key . " leaves the word")
	}
	KL_Roi_OnChar("word")
	KL_Roi_OnKey(0x41)
	Same("word", KLRoi.current_word, "a letter key is no character")
	KeepsCritical(() => KL_Roi_OnKey(0x08))
	Same("wo", KLRoi.current_word)
	KLRoi.word_overflowed := true
	KL_Roi_OnKey(0x08)
	Same("wo", KLRoi.current_word)
}

Case_WordsRefused() {
	KL_Roi_OnChar("word")
	Keystats.initialized := false
	KL_Roi_OnChar(" ")
	KL_Roi_OnKey(0x0D)
	Same("word", KLRoi.current_word)
	Same("'KL_Roi_OnChar' called|'KL_Roi_OnKey' called", SubStr(RoiChild.errors[1], 1, 22) . "|" . SubStr(RoiChild.errors[2], 1, 21))
	Keystats.initialized := true
	RoiChild.held := true
	KL_Roi_OnKey(0x0D)
	KL_Roi_OnChar("s")
	Same("|0|0", KLRoi.current_word . "|" . KLRoi.word_context . "|" . KLRoi.word_counts.Count, "a held capture keeps nothing typed")
}

Case_Context() {
	Focus(Hwnd, Process, Title) => {valid: true, hwnd: Hwnd, process_name: Process, title: Title}
	Same(true, KL_Roi_AdmitWordContext())
	Same(true, KLRoi.word_context == MetricsFocusCache.state)
	for Other in [Focus(2, "editor.exe", "Letter"), Focus(1, "mail.exe", "Letter"), Focus(1, "editor.exe", "letter"),
		Focus(1, "Editor.exe", "Letter")] {
		KL_Roi_AdmitWordContext(Focus(1, "editor.exe", "Letter"))
		KLRoi.current_word := "left", KLRoi.word_overflowed := true
		Same(true, KL_Roi_AdmitWordContext(Focus(1, "editor.exe", "Letter")))
		Same("left1", KLRoi.current_word . KLRoi.word_overflowed, "the same window keeps the word")
		Same(true, KL_Roi_AdmitWordContext(Other))
		Same("0", KLRoi.current_word . KLRoi.word_overflowed, "another one ends it, case " . A_Index)
		Same(true, KLRoi.word_context == Other)
	}
	for Unknown in [0, {}, {valid: false, hwnd: 1, process_name: "editor.exe", title: "Letter"}] {
		KLRoi.current_word := "left", KLRoi.word_context := MetricsFocusCache.state
		Same(false, KL_Roi_AdmitWordContext(Unknown))
		Same("0", KLRoi.current_word . (IsObject(KLRoi.word_context) ? 1 : 0), "an unknown window keeps nothing, case " . A_Index)
	}
	KeepsCritical(() => KL_Roi_AdmitWordContext())
	KeepsCritical(() => KL_Roi_DiscardWord())
}

Case_Candidate() {
	global _TriggerSet
	loop 4
		KL_Roi_ProcessWord("Hello")
	Same(0, RoiChild.rows.Length)
	KeepsCritical(() => KL_Roi_ProcessWord("HELLO"))
	Same(1, RoiChild.rows.Length, "the fifth time only")
	Same("app=editor.exe occurrences=5 type=new_trigger_candidate word=HELLO", Row(1))
	Same("hello:6", Words())
	_TriggerSet := Map("world", true)
	KL_Roi_ProcessWord("World")
	Same("hello:6", Words(), "what is a trigger already is no candidate")
	_TriggerSet := unset
	KL_Roi_ProcessWord("World")
	Same("hello:6 world:1", Words())
	Same(0, RoiChild.slow.Length)
}





; ========================
; ========================
; ======= 4/ Prune =======
; ========================
; ========================

Case_Prune() {
	KLRoiConst.MAX_TRACKED_WORDS := 4, KLRoiConst.PRUNE_TARGET_WORDS := 2
	try {
		KLRoi.word_counts := Map("aaaa", 2, "bbbb", 3, "cccc", 4)
		KL_Roi_ProcessWord("dddd")
		Same(4, KLRoi.word_counts.Count, "the map may be full")
		KL_Roi_ProcessWord("eeee")
		Same("bbbb:3 cccc:4", Words(), "one more word prunes it")
		Same("KL.RoiPrune 77 5 entries, 13 bounded selection step(s), published", RoiChild.slow[1])
		Same(true, KL_Roi_PruneWordCounts())
		Same("KL.RoiPrune 77 2 entries, 0 bounded selection step(s), published", RoiChild.slow[2])
		Same("bbbb:3 cccc:4", Words())
		KLRoi.word_counts["ffff"] := 2
		Generation := KLRoi.word_counts_generation
		Same(true, KL_Roi_PruneWordCounts())
		Same(Generation + 1, KLRoi.word_counts_generation)
		Same("bbbb:3 cccc:4", Words())
	} finally KLRoiConst.MAX_TRACKED_WORDS := 500, KLRoiConst.PRUNE_TARGET_WORDS := 250
}

; A word that arrives between the snapshot and the publication wins.
Case_PruneRace() {
	KLRoiConst.PRUNE_TARGET_WORDS := 1
	try {
		State := KLRoi.word_counts := Map("aaaa", 2, "bbbb", 3)
		State.DefineProp("Clone", {Call: (This) => (KLRoi.word_counts_generation += 1, Map("aaaa", 2, "bbbb", 3))})
		Same(false, KL_Roi_PruneWordCounts())
		Same("aaaa:2 bbbb:3", Words())
		Same(true, InStr(RoiChild.slow[1], "stale snapshot retained") > 0)
	} finally KLRoiConst.PRUNE_TARGET_WORDS := 250
}





; ================================================
; ================================================
; ======= 5/ Unused triggers and lifecycle =======
; ================================================
; ================================================

Case_Halflife() {
	; Every use is old once the delay is no day at all
	KLRoiConst.HALFLIFE_WARN_DAYS := 0
	try {
		KLRoi.trigger_last_use := Map("first", 0, "future", A_TickCount + 3600000, "negative", -1, "text", "x")
		KeepsCritical(() => KL_Roi_HalflifeTick())
		Same(2, RoiChild.rows.Length, "one trigger, asked twice")
		Same("days_since_use=" . Round(A_TickCount / 86400000, 1) . " trigger=first type=trigger_halflife",
			StrReplace(Row(1), "app=editor.exe "))
		Suspend(true)
		try KL_Roi_HalflifeTick()
		finally Suspend(false)
		Keystats.initialized := false
		KL_Roi_HalflifeTick()
		Same("2 1", RoiChild.rows.Length . " " . RoiChild.errors.Length)
	} finally KLRoiConst.HALFLIFE_WARN_DAYS := 30
	Keystats.initialized := true
	KLRoi.trigger_last_use := Map("recent", A_TickCount)
	KL_Roi_HalflifeTick()
	Same(2, RoiChild.rows.Length, "a trigger used today is not stale")
}

Case_Lifecycle() {
	Armed := []
	Timer(Callback, Period) => Armed.Push(Callback, Period)
	Same(true, KL_Roi_Start(Timer))
	Same("2 3600000", Armed.Length . " " . Armed[2])
	Same(true, KLRoi.HasOwnProp("halflife_fn"))
	Same(false, KL_Roi_Start(Timer), "it is started once")
	Same(true, KL_Roi_Stop(Timer))
	Same("4 0 1", Armed.Length . " " . Armed[4] . " " . (Armed[3] == Armed[1]))
	Same(false, KLRoi.HasOwnProp("halflife_fn"))
	Same(0, RoiChild.rows.Length, "a session without a hotstring saved nothing")
	KLRoi.session_fired_count := 1, KLRoi.session_saved_chars := 6
	Refuse(*) {
		throw Error("refused")
	}
	KL_Roi_Start(Timer)
	Same(false, KL_Roi_Stop(Refuse), "a timer that is still there is told")
	Same("app=editor.exe session_fired=1 session_saved=6 type=roi_snapshot", Row(1), "the savings are kept all the same")
	Same(true, KL_Roi_Stop(Timer))
}





; ======================
; ======================
; ======= 6/ Run =======
; ======================
; ======================

RoiChild_Main() {
	Report := ""
	for Body in [Case_Savings, Case_SavingsRefused, Case_Boundaries, Case_Length, Case_Keys, Case_WordsRefused, Case_Context,
		Case_Candidate, Case_Prune, Case_PruneRace, Case_Halflife, Case_Lifecycle] {
		RoiChild_Reset()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))
RoiChild_Main()
ExitApp(0)
