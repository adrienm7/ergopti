; tests/unit/metrics/engine/ergonomics/test_typing_strain.ahk

; ==============================================================================
; MODULE: Typing Strain Event Tests
; DESCRIPTION:
; Hesitations, long typing blocks, flow, correction bursts and overloaded little
; fingers: which keystroke writes one, on both sides of each limit, and how long
; and how fast the event says it was.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/../metrics/engine/ergonomics.ahk

; Runs Body over a user who has not typed yet, with the recording journal.
_KTS_Run(Body, Home) {
	global _Stub_AppendLogRows
	SavedRows := _Stub_AppendLogRows, Saved := Map()
	for Name in KLErgo.OwnProps()
		if KLErgo.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
			Saved[Name] := KLErgo.%Name%
	try {
		for Name, Value in Saved
			KLErgo.%Name% := InStr(Name, "_app") ? "" : 0
		Keystats.session_app := "editor.exe"
		_Stub_AppendLogRows := []
		Body.Call()
	} finally {
		_Stub_AppendLogRows := SavedRows
		for Name, Value in Saved
			KLErgo.%Name% := Value
	}
}

; The events written since the last call: exactly these kinds and fields.
_KTS_Wrote(Message, Expected*) {
	global _Stub_AppendLogRows
	Rows := _Stub_AppendLogRows, _Stub_AppendLogRows := []
	AssertEqual(Expected.Length, Rows.Length, Message)
	for Index, Fields in Expected {
		AssertEqual("ergo_event", Rows[Index]["type"])
		AssertEqual(Fields.Count + 1, Rows[Index].Count, Message . " says no more")
		for Name, Value in Fields
			AssertEqual(Value, Rows[Index][Name], Message . ": " . Name)
	}
}

_KTS_Hesitations() {
	Said := (Delay) => Map("kind", "hesitation", "app", "a.exe", "delay_ms", Delay)
	KL_Ergo_CheckHesitation(1999, 50000, "a.exe")
	_KTS_Wrote("a short pause")
	KL_Ergo_CheckHesitation(300000, 50000, "a.exe")
	_KTS_Wrote("the user was away")
	KL_Ergo_CheckHesitation(2000, 50000, "a.exe")
	_KTS_Wrote("a pause", Said.Call(2000))
	KL_Ergo_CheckHesitation(299999, 59999, "a.exe")
	_KTS_Wrote("one just after another")
	KL_Ergo_CheckHesitation(299999, 60000, "a.exe")
	_KTS_Wrote("a later one", Said.Call(299999))
}
Test("Typing strain: a hesitation is a pause of some seconds, not an absence (typing-strain)",
	JournalHome_Run.Bind(_KTS_Run.Bind(_KTS_Hesitations)))

_KTS_LongBlock() {
	KL_Ergo_UpdateBlock(500, 1000, "a.exe", false)
	KLErgo.block_chars := 300
	KL_Ergo_UpdateBlock(100, 1000 + 1199999, "b.exe", false)
	_KTS_Wrote("not twenty minutes yet")
	KL_Ergo_UpdateBlock(100, 1000 + 1200000, "b.exe", true)
	_KTS_Wrote("twenty minutes", Map("kind", "continuous_typing_block", "app", "a.exe", "duration_ms", 1200000,
		"chars", 301, "wpm", 3.0))
	KL_Ergo_UpdateBlock(100, 1000 + 1300000, "b.exe", false)
	_KTS_Wrote("one warning a block")
	KL_Ergo_UpdateBlock(9999, 1000 + 1400000, "b.exe", false)
	_KTS_Wrote("a pause within the block")
	AssertEqual(1000, KLErgo.block_start)
	KL_Ergo_UpdateBlock(10000, 1000 + 1500000, "b.exe", false)
	_KTS_Wrote("a break ends it", Map("kind", "continuous_typing_block_end", "app", "a.exe",
		"duration_ms", 1490000, "chars", 303))
	AssertEqual(1501000, KLErgo.block_start, "the next block starts with this key")
	AssertEqual("b.exe", KLErgo.block_app)
	AssertEqual(1, KLErgo.block_chars)
	AssertFalse(KLErgo.block_warned)
	KL_Ergo_UpdateBlock(20000, 1600000, "c.exe", true)
	_KTS_Wrote("a short block ends silently")
	AssertEqual("c.exe", KLErgo.block_app)
	AssertEqual(0, KLErgo.block_chars, "a correction is no character")
}
Test("Typing strain: a long block is told once and closed with its length (typing-strain)",
	JournalHome_Run.Bind(_KTS_Run.Bind(_KTS_LongBlock)))

_KTS_Flow() {
	KL_Ergo_UpdateBlock(0, 1000, "a.exe", false)
	KLErgo.block_chars := 1498
	KL_Ergo_UpdateBlock(100, 1000 + 299999, "b.exe", false)
	_KTS_Wrote("not five minutes yet")
	KLErgo.block_chars := 1497
	KL_Ergo_UpdateBlock(100, 1000 + 300000, "b.exe", false)
	_KTS_Wrote("a little slow: 59.9")
	KLErgo.block_chars := 1500
	KL_Ergo_CheckFlow(1000 + 300000, "b.exe")
	_KTS_Wrote("sixty words a minute", Map("kind", "flow_window_start", "app", "b.exe", "wpm", 60.0))
	KL_Ergo_CheckFlow(1000 + 300001, "c.exe")
	_KTS_Wrote("one start a window")
	KL_Ergo_CheckFlow(1000 + 400000, "c.exe")
	_KTS_Wrote("it slowed down", Map("kind", "flow_window_end", "app", "b.exe", "duration_ms", 100000, "wpm", 45.0))
	AssertFalse(KLErgo.flow_active)
	KL_Ergo_CheckFlow(1000 + 400001, "c.exe")
	_KTS_Wrote("one end a window")
	KLErgo.block_chars := 5000
	KL_Ergo_CheckFlow(1000 + 500000, "c.exe")
	_KTS_Wrote("fast again", Map("kind", "flow_window_start", "app", "c.exe", "wpm", 120.0))
	KL_Ergo_UpdateBlock(10000, 1000 + 610000, "d.exe", false)
	_KTS_Wrote("a break ends it", Map("kind", "flow_window_end", "app", "c.exe", "duration_ms", 100000, "wpm", 100.0))
	AssertFalse(KLErgo.flow_active)
}
Test("Typing strain: a fast stretch starts and ends once (typing-strain)",
	JournalHome_Run.Bind(_KTS_Run.Bind(_KTS_Flow)))

_KTS_LittleFingers() {
	Said := (Vk) => Map("kind", "pinky_overload", "app", "a.exe", "vk", Vk, "run_length", 4)
	for Vk in [0x51, 0x41, 0x5A, 0x31, 0x50, 0xBA, 0xBF, 0x30] {
		loop 3
			KL_Ergo_UpdatePinky(Vk, 0, 0, "a.exe")
		_KTS_Wrote("three presses of " . Vk)
		for Modifier in [0x10, 0x11, 0x12, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B, 0x5C]
			KL_Ergo_UpdatePinky(Modifier, 0, 0, "a.exe")
		KL_Ergo_UpdatePinky(0xE8, KS_AltGrScanCode(), 0, "a.exe")
		KL_Ergo_UpdatePinky(Vk, 0, 0, "a.exe")
		_KTS_Wrote("a fourth, whatever is held", Said.Call(Vk))
		KL_Ergo_UpdatePinky(Vk, 0, 0, "a.exe")
		_KTS_Wrote("a fifth")
	}
	for Other in [0x46, 0x41] {
		loop 3
			KL_Ergo_UpdatePinky(0x51, 0, 0, "a.exe")
		KL_Ergo_UpdatePinky(Other, 0, 0, "a.exe")
		KL_Ergo_UpdatePinky(0x51, 0, 0, "a.exe")
		_KTS_Wrote("another key between them")
		KL_Ergo_UpdatePinky(0x46, 0, 0, "a.exe")
	}
}
Test("Typing strain: four presses of one little-finger key are told once (typing-strain)",
	JournalHome_Run.Bind(_KTS_Run.Bind(_KTS_LittleFingers)))

_KTS_Corrections() {
	Keystats.initialized := false
	loop 5
		KL_Ergo_OnKeystroke(2500, 0x08, 0, true)
	KL_LogErgoEvent("hesitation", "a.exe")
	Keystats.initialized := true
	_KTS_Wrote("statistics are off")
	AssertEqual(0, KLErgo.bs_run + KLErgo.block_start)
	loop 4
		KL_Ergo_OnKeystroke(50, 0x08, 0, true)
	KL_Ergo_OnKeystroke(50, 0x46, 0)
	loop 4
		KL_Ergo_OnKeystroke(50, 0x08, 0, true)
	_KTS_Wrote("four at most in a row")
	AssertEqual(1, KLErgo.block_chars)
	KL_Ergo_OnKeystroke(50, 0x08, 0, true)
	_KTS_Wrote("a fifth", Map("kind", "backspace_burst", "app", "editor.exe", "run_length", 5))
	KL_Ergo_OnKeystroke(50, 0x08, 0, true)
	_KTS_Wrote("a sixth")
	KL_Ergo_OnKeystroke(2500, 0x46, 0)
	_KTS_Wrote("a pause", Map("kind", "hesitation", "app", "editor.exe", "delay_ms", 2500))
	loop 4
		KL_Ergo_OnKeystroke(50, 0x51, 0)
	_KTS_Wrote("a little finger", Map("kind", "pinky_overload", "app", "editor.exe", "vk", 0x51, "run_length", 4))
	KL_LogErgoEvent("bare", "a.exe")
	KL_LogErgoEvent("bare", "a.exe", "text")
	_KTS_Wrote("an event without details", Map("kind", "bare", "app", "a.exe"), Map("kind", "bare", "app", "a.exe"))
}
Test("Typing strain: five corrections in a row are told once (typing-strain)",
	JournalHome_Run.Bind(_KTS_Run.Bind(_KTS_Corrections)))
