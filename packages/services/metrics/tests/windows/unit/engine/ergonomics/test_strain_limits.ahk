; tests/unit/metrics/engine/ergonomics/test_strain_limits.ahk

; ==============================================================================
; MODULE: Typing Strain Limit Tests
; DESCRIPTION:
; Hesitations, blocks and flow at the first instants after the computer started,
; and the speeds of very fast blocks, where each figure of the sum shows.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; What the module holds before any key.
_KSLI_Fields() {
	Text := ""
	for Name in ["block_start", "block_chars", "block_warned", "block_app", "bs_run", "bs_burst_app", "pinky_run", "pinky_vk", "flow_start",
		"flow_active", "flow_app", "last_hesitation"]
		Text .= "<" . KLErgo.%Name% . ">"
	return Text
}
global _KSLI_AtLoad := _KSLI_Fields()

Test("Typing strain: nothing is counted before the first key (typing-strain-start)",
	() => AssertEqual("<0><0><0><><0><><0><0><0><0><><0>", _KSLI_AtLoad))

; Runs Body over a user who has not typed yet, with the recording journal.
_KSLI_Run(Body, Home) {
	global _Stub_AppendLogRows
	SavedRows := _Stub_AppendLogRows, Saved := Map()
	for Name in KLErgo.OwnProps()
		if KLErgo.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
			Saved[Name] := KLErgo.%Name%
	try {
		for Name, Value in Saved
			KLErgo.%Name% := InStr(Name, "_app") ? "" : 0
		_Stub_AppendLogRows := []
		Body.Call()
	} finally {
		_Stub_AppendLogRows := SavedRows
		for Name, Value in Saved
			KLErgo.%Name% := Value
	}
}

; The events since the last look, "kind field=value".
_KSLI_Wrote() {
	global _Stub_AppendLogRows
	Text := ""
	for Row in _Stub_AppendLogRows {
		Text .= (A_Index > 1 ? ", " : "") . Row["kind"]
		for Name, Value in Row
			Text .= Name == "kind" || Name == "type" || Name == "app" ? "" : " " . Name . "=" . Value
	}
	_Stub_AppendLogRows := []
	return Text
}

_KSLI_FirstInstants() {
	KL_Ergo_CheckHesitation(2000, 5000, "a.exe")
	AssertEqual("hesitation delay_ms=2000", _KSLI_Wrote(), "the first one, whatever the time since the start")
	KLErgo.last_hesitation := 1
	KL_Ergo_CheckHesitation(2000, 10000, "a.exe")
	AssertEqual("", _KSLI_Wrote())
	KL_Ergo_CheckHesitation(2000, 10001, "a.exe")
	AssertEqual("hesitation delay_ms=2000", _KSLI_Wrote())
	KL_Ergo_UpdateBlock(0, 1, "a.exe", false)
	KL_Ergo_UpdateBlock(100, 101, "b.exe", false)
	AssertEqual("1 2 a.exe", KLErgo.block_start . " " . KLErgo.block_chars . " " . KLErgo.block_app)
	KL_Ergo_UpdateBlock(10000, 10101, "b.exe", false)
	AssertEqual("10101 1 b.exe", KLErgo.block_start . " " . KLErgo.block_chars . " " . KLErgo.block_app, "a break ends that block too")
}
Test("Typing strain: the first instants count like the others (typing-strain-start)",
	JournalHome_Run.Bind(_KSLI_Run.Bind(_KSLI_FirstInstants)))

; At six thousand words a minute one more millisecond in a minute shows.
_KSLI_Speeds() {
	KL_Ergo_UpdateBlock(0, 1000, "a.exe", false)
	KLErgo.block_chars := 599999
	KL_Ergo_UpdateBlock(100, 1201000, "a.exe", false)
	AssertEqual("continuous_typing_block chars=600000 duration_ms=1200000 wpm=6000.0, flow_window_start wpm=6000.0", _KSLI_Wrote())
	KL_Ergo_UpdateBlock(10000, 1211000, "a.exe", false)
	AssertEqual("continuous_typing_block_end chars=600000 duration_ms=1200000, flow_window_end duration_ms=0 wpm=6000.0", _KSLI_Wrote())
	AssertEqual("0 0", KLErgo.flow_active . " " . KLErgo.block_warned)
}
Test("Typing strain: a speed is five characters a word over whole minutes (typing-strain-speed)",
	JournalHome_Run.Bind(_KSLI_Run.Bind(_KSLI_Speeds)))

; A flow and a block that lasted no time have no speed, and the key is still counted.
_KSLI_NoTime() {
	KLErgo.block_start := 5000, KLErgo.flow_start := 5000, KLErgo.flow_active := true, KLErgo.block_chars := 9
	KL_Ergo_UpdateBlock(10000, 15000, "a.exe", false)
	AssertEqual("flow_window_end duration_ms=0 wpm=0", _KSLI_Wrote())
	AssertEqual("15000 1", KLErgo.block_start . " " . KLErgo.block_chars)
}
Test("Typing strain: a block that lasted no time has no speed (typing-strain-start)",
	JournalHome_Run.Bind(_KSLI_Run.Bind(_KSLI_NoTime)))
