; tests/fixtures/metrics/journal/capture_hook_body.ahk

; ==============================================================================
; MODULE: Capture Hook Cases
; DESCRIPTION:
; What the capture hook records of the keys it hears: each token with its delay and
; key codes, the two halves of a character that arrive apart, what a pause, a
; private window or another field ends, and what each keystroke is told to.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk
#Include ../recorded_rows.ahk

global HIGH := Chr(0xD83D), LOW := Chr(0xDE00), FACE := Chr(0x1F600)

; An open session with one physical key heard at 1000.
Ready() {
	global Source := {}
	KLWatch.is_session_active := true, KLWatch.session_started_at := 900, KLWatch.last_authorized_tick := 1000
	KLHook.last_tick := 1000, KLHook.last_hint_lifecycle := Keystats.lifecycle_generation
}
OtherHook() {
	global Source := {}
}
Char(Text, Tick) => KL_Hook_OnChar(Source, Text, , Tick)
Key(Vk, Tick, Sc := 1) => KL_Hook_OnKeyDown(Source, Vk, Sc, , Tick)
Up(Vk, Sc := 1) => KL_Hook_OnKeyUp(Source, Vk, Sc)

; What was recorded: "token delay{key=value…}" for each keystroke, then the text.
Shown() {
	Recorded := KeystatsRecordedRows()
	Same("", Recorded.Broken)
	Text := ""
	for Event in Recorded.Events {
		Text .= StrReplace(Event[1], FACE, "face") . " " . Event[2]
		for Name, Value in Event[3]
			Text .= " " . Name . Value
		Text .= ", "
	}
	return Text . "<" . StrReplace(StrReplace(StrReplace(Recorded.Text, FACE, "face"), "`n", "\n"), "`t", "\t") . ">"
}





; =============================
; =============================
; ======= 1/ Whole keys =======
; =============================
; =============================

Case_Characters() {
	Ready()
	Key(0x41, 1040, 0x1E), Char("a", 1041)
	Key(0x42, 1100, 0x30), Char("é", 1130)
	Same("a 41 kc65 sk30, é 89 kc66 sk48, <aé>", Shown(), "a delay runs from character to character")
	Same("ergo 41 65 30, ergo 89 66 48", Calls("ergo"))
	KLHook.last_vk := 0, KLHook.last_sc := 0
	Char("c", 1200)
	Same("a 41 kc65 sk30, é 89 kc66 sk48, c 70, <aéc>", Shown(), "an unknown key is left out")
	Key("x", 1210, "y"), Char("d", 1220)
	Same("a 41 kc65 sk30, é 89 kc66 sk48, c 70, d 20, <aécd>", Shown(), "a key code that is no number is ignored")
	Same(1220, KLHook.last_tick)
}

; The mask the driver taps before it releases a lone Alt or Win, or a laptop's Fn.
Case_NoKey() {
	Ready()
	Key(0x41, 1040, 0x1E), Char("a", 1041), Calls()
	Asked := 0
	KL_Hook_OnKeyDown(Source, 0xFF, 0, , 1060, (*) => (Asked += 1, "Alt+VKFF")), Up(0xFF, 0)
	Same("0 65 30 1041", Asked . " " . KLHook.last_vk . " " . KLHook.last_sc . " " . KLHook.last_tick, "it is no shortcut, no key and no activity")
	Same("", Calls(), "nobody is told")
	Char("b", 1080)
	Same("a 41 kc65 sk30, b 39 kc65 sk30, <ab>", Shown(), "the next character is not given its code")
	Key(0xFF, 1090, 0x7D), Up(0xFF, 0x7D)
	Same("255 125", KLHook.last_vk . " " . KLHook.last_sc, "a key of the user's own that has this code counts")
	Up(0x41, 0)
	Same("speed-up 125, speed-up 0", Calls("speed-up"), "its release too, and that of a key without a place")
}

Case_NamedKeys() {
	Ready()
	Char("a", 1010), Char("b", 1020)
	Calls()
	for Vk, Token in Map(0x1B, "[ESC]", 0x25, "[LEFT]", 0x26, "[UP]", 0x27, "[RIGHT]", 0x28, "[DOWN]", 0x2E, "[DELETE]", 0x24, "[HOME]",
		0x23, "[END]", 0x21, "[PAGEUP]", 0x22, "[PAGEDOWN]") {
		Keystats.buffer_events := [], Keystats.buffer_text := "", Keystats._retry_snapshots := []
		KLHook.last_tick := 1020
		Key(Vk, 1050, 7)
		Same(Token . " 30 kc" . Vk . " sk7, <>", Shown())
		Same("ergo 30 " . Vk . " 7 0, roi-key " . Vk, Calls("ergo") . ", " . "roi-key " . Vk)
	}
}

Case_Editing() {
	Ready()
	Char("a", 1010), Char("b", 1020), Calls()
	Key(0x08, 1040, 14)
	Same("a 10, b 10, [BS] 20 kc8 sk14, <a>", Shown())
	Same("speed-key 14 0 1040, ergo 20 8 14 1, roi-key 8", Calls())
	Key(0x0D, 1050, 28)
	Same("a 10, b 10, [BS] 20 kc8 sk14, [ENTER] 10 kc13 sk28, <a\n>", Shown())
	Char("c", 1055)
	Key(0x09, 1060, 15), Char("d", 1070)
	Same(2, Keystats._retry_snapshots.Length, "Enter and Tab close their row")
	Same("<a\nc\td>", SubStr(Shown(), InStr(Shown(), "<")))
	Key(0x10, 1080)
	Same("[TAB]d", Recorded(-1) . Recorded(0), "a key with no token leaves no event")
}
Recorded(From) => KeystatsRecordedRows().Events[From - 1 + (From > 0 ? 1 : 0)][1]

; The character Windows sends after Enter or Tab repeats the key already recorded.
Case_Echo() {
	Ready()
	for Row in [[0x0D, "`r"], [0x0D, "`n"], [0x09, "`t"]] {
		Keystats._retry_snapshots := []
		Key(Row[1], 1010), Char(Row[2], 1010)
		Same(1, KeystatsRecordedRows().Events.Length, "echo " . A_Index)
	}
	for Row in [[0x0D, "`t"], [0x09, "`n"], [0x0D, "x"], [0x41, "`n"]] {
		Keystats._retry_snapshots := [], Keystats.buffer_events := [], Keystats.buffer_text := ""
		Key(Row[1], 1020), Char(Row[2], 1020)
		Same(A_Index < 4 ? 2 : 1, KeystatsRecordedRows().Events.Length, "another character " . A_Index)
	}
	; Only the next character, of the same hook, before the key is released
	Breaks := [() => Char("x", 1030), () => Up(0x0D, 1), () => Key(0x41, 1030), () => (KLHook.capture_generation += 1),
		() => (Keystats.lifecycle_generation += 1), OtherHook]
	for Break_ in Breaks {
		Keystats._retry_snapshots := [], Keystats.buffer_events := [], Keystats.buffer_text := ""
		Key(0x0D, 1030)
		Break_.Call()
		Before := KeystatsRecordedRows().Events.Length
		Char("`n", 1030)
		Same(Before + 1, KeystatsRecordedRows().Events.Length, "a line break of its own " . A_Index)
	}
	for Release in [() => Up(0x0A, 1), () => Up(0x0D, 2), () => KL_Hook_OnKeyUp({}, 0x0D, 1), () => KL_Hook_OnKeyUp(0, 0x0D, 1)] {
		Keystats._retry_snapshots := [], Keystats.buffer_events := [], Keystats.buffer_text := ""
		Key(0x0D, 1030)
		Release.Call()
		Char("`n", 1030)
		Same(1, KeystatsRecordedRows().Events.Length, "another key's release " . A_Index)
	}
	Calls()
	Up(0x5B, 91)
	Same("speed-up 91", Calls())
}





; ===========================================
; ===========================================
; ======= 2/ Characters in two halves =======
; ===========================================
; ===========================================

Case_Halves() {
	Ready()
	Char(HIGH, 1100)
	Same("<>", Shown(), "a half is no character")
	Char(LOW, 1130)
	Same("face 100, <face>", Shown(), "the pair keeps the first half's delay")
	Same("roi-char " . FACE, Calls("roi-char"))
	Char("a", 1150)
	Same("face 100, a 20, <facea>", Shown(), "the second half's delay is not added later")
	Key(0xE7, 1160, 0), Char(HIGH, 1160), Key(0xE7, 1161, 0), Char(LOW, 1161)
	Same("face 100, a 20, face 10 kc231, <faceaface>", Shown(), "the packet key does not part them")
	Key(0x08, 1200)
	Same("<facea>", SubStr(Shown(), InStr(Shown(), "<")), "one Backspace takes the whole character")
}

; What parts two halves: neither is then recorded, and their time goes to the next key.
Case_Parted() {
	Breaks := Map("a key", () => Key(0x41, 1110), "a pasted text", () => KL_MarkSynthetic("hotstring"), "a synthetic end", _Case_Cleared,
		"another window", () => (Keystats.session_app := "mail.exe"), "another title", () => (Keystats.session_title := "Bill"),
		"another field", () => (KLPasswordCache.focus_generation += 1), "a new capture", () => KL_Hook_InvalidateCapture(),
		"another hook", OtherHook)
	for Name, Break_ in Breaks {
		Ready()
		Keystats.buffer_events := [], Keystats.buffer_text := "", Keystats.scalar_history := false, Keystats.scalar_fragment := false
		Keystats.synth_owners := [], Keystats.synth_active := 0, Keystats.synth_type := "none", KLHook.last_vk := 0, KLHook.last_sc := 0
		Keystats.session_app := "editor.exe", Keystats.session_title := "Letter"
		Char(HIGH, 1100)
		Same(true, IsObject(Keystats.scalar_fragment), Name)
		Break_.Call()
		Char(LOW, 1120)
		Same("<>", Shown(), Name)
	}
}
_Case_Cleared() {
	Owner := KL_MarkSynthetic("hotstring")
	KL_ClearSynthetic(Owner)
}

Case_LostHalves() {
	Ready()
	Char(HIGH, 1100), Char("a", 1110), Char(LOW, 1115), Char("b", 1125)
	Same("a 110, b 15, <ab>", Shown(), "their time goes to the next character")
	; Backspace meets them in the order they were typed
	Key(0x08, 1130), Key(0x08, 1140), Key(0x08, 1150), Key(0x08, 1160), Key(0x08, 1170)
	Same("a 110, b 15, [BS] 5 kc8 sk1, [BS] 10 erase0 kc8 sk1, [BS] 10 kc8 sk1, [BS] 10 erase0 kc8 sk1, [BS] 10 kc8 sk1, <>", Shown(),
		"a lost half takes a Backspace without taking a recorded character")
	Same("roi-key 8, roi-key 8, roi-key 8", Calls("roi-key"), "a word is not cut by what it never held")
}

Case_ManyLostHalves() {
	Ready()
	Char("a", 1010), Char(LOW . LOW . "b" . HIGH, 1020)
	Same("a 10, b 10, <ab>", Shown())
	Same("2 1", Keystats.scalar_history.gaps.Length . " " . Keystats.scalar_history.position)
	Same("0 2, 1 1", Gaps())
	Char(LOW, 1030)
	Same("a 10, b 10, face 0, <abface>", Shown(), "the last half still waits for its other one")
	Same("0 2", Gaps())
	Same(2, Keystats.scalar_history.position)
	Loop 3
		Key(0x08, 1040)
	Same("0 1", Gaps())
	Key(0x08, 1050)
	Same("", Gaps())
	Same(0, Keystats.scalar_history.position)
	Key(0x08, 1060)
	Same("<>", SubStr(Shown(), InStr(Shown(), "<")))
	Erased := ""
	for Event in Keystats.buffer_events
		Erased .= Event[1] == "[BS]" ? Event[3].Has("erase") : ""
	Same("00110", Erased)
}
; Two in a row are one run, whatever runs there were before.
Case_RunsOfLostHalves() {
	Ready()
	Char("a", 1010), Char(LOW . LOW . "b" . LOW . LOW, 1020)
	Same("0 2, 1 2", Gaps())
}
; The places of the lost halves: "position count" for each run.
Gaps() {
	Text := ""
	for Gap in Keystats.scalar_history.gaps
		Text .= (Text == "" ? "" : ", ") . Gap.position . " " . Gap.units
	return Text
}

; An Enter or a Tab is one more place after a lost half, and takes its time.
Case_LostThenKey() {
	Ready()
	Char(HIGH, 1100), Key(0x0D, 1110), Key(0x09, 1120), Key(0x25, 1130)
	Same("[ENTER] 110 kc13 sk1, [TAB] 10 kc9 sk1, [LEFT] 10 kc37 sk1, <\n\t>", Shown())
	Same(2, Keystats.scalar_history.position)
}

; What the places are told by: the field, the window and the hook they were typed in.
Case_History() {
	Changes := Map("app", () => (Keystats.session_app := "mail.exe"), "title", () => (Keystats.session_title := "Bill"),
		"capture", () => (KLHook.capture_generation += 1), "journal", () => (Keystats.lifecycle_generation += 1),
		"hook", OtherHook, "field", () => (KLPasswordCache.current_element_id := "two"))
	for Name, Change in Changes {
		Ready()
		Keystats.scalar_history := false, KLPasswordCache.current_element_id := "one"
		Char(LOW, 1100)
		Same("0 1", Gaps(), Name)
		Change.Call()
		Key(0x25, 1110)
		Same("", Gaps(), Name . " starts again")
		Same(KLPasswordCache.current_element_id, Keystats.scalar_history.field)
	}
	for Field in ["", "one"] {
		Ready()
		Keystats.scalar_history := false, KLPasswordCache.current_element_id := Field
		Char(LOW, 1100)
		KLPasswordCache.current_element_id := Field == "" ? "one" : ""
		Key(0x25, 1110)
		Same("0 1 one", Gaps() . " " . Keystats.scalar_history.field, "a field not named yet is the same one")
	}
}

Case_HistoryLimits() {
	static MOST := 0x7FFFFFFFFFFFFFFF
	Rows := [[{gaps: [{position: 0, units: MOST}]}, () => Char(LOW, 1100), "omitted-unit count exhausted the native integer range."],
		[{gaps: [{position: 0, units: 1}], position: MOST}, () => Char("a", 1100), "omitted-unit position exhausted the native integer range."],
		[{gaps: [{position: 5, units: 1}], position: 2}, () => Key(0x08, 1100), "omitted-unit position moved before its newest gap."],
		[{gaps: [{position: 0, units: 0}]}, () => Key(0x08, 1100), "omitted-unit history is out of order."],
		[{carry_delay: MOST - 99}, () => Char("a", 1100), "omitted-unit delay exhausted the native integer range."]]
	for Row in Rows {
		Ready()
		Keystats.scalar_history := false, Child.logs := []
		History := _KL_Hook_ScalarHistory({lifecycle: Keystats.lifecycle_generation, generation: KLHook.capture_generation,
			source_hook: Source})
		for Name, Value in Row[1].OwnProps()
			History.%Name% := Value
		Row[2].Call()
		Same(1, Logged("error keystats_hook Ordered physical input failed: Keystats " . Row[3]), "limit " . A_Index)
		Same("<>", Shown(), "limit " . A_Index)
		Same(false, KL_Hook_HasPendingInput(), "the next key is not held")
	}
	Ready()
	Keystats.scalar_history := false, KLHook.last_vk := 0, KLHook.last_sc := 0
	_KL_Hook_ScalarHistory({lifecycle: Keystats.lifecycle_generation, generation: KLHook.capture_generation,
		source_hook: Source}).carry_delay := MOST - 100
	Char("a", 1100)
	Same("a " . MOST . ", <a>", Shown(), "the last time that fits")
}





; =============================================
; =============================================
; ======= 3/ Private and generated text =======
; =============================================
; =============================================

Case_Private() {
	Ready()
	Char("a", 1010), Calls()
	MetricsFilters.disabled_apps := Map("bank.exe", true)
	Focus("bank.exe")
	Char(HIGH, 1020), Char("s", 1030), Key(0x0D, 1040)
	Same("a 10, <a>", Shown())
	Same("3 1040 1020 1", Keystats.health_privacy_hits . " " . KLHook.last_tick . " " . KLWatch.privacy_started_at . " "
		. KLWatch.privacy_interrupted)
	Same("roi-discard, roi-discard, speed-key 1 0 1040, roi-discard", Calls(), "a private key moves no counter")
	Focus("editor.exe", "Letter")
	Char("b", 1050)
	Same("a 10, b 10 kc13 sk1, <ab>", Shown(), "the clock ran on meanwhile")
	; A private key also forgets the half and the places before it
	Char(HIGH, 1060)
	Focus("bank.exe"), Char("s", 1070), Focus("editor.exe", "Letter")
	Same("0 0", Keystats.scalar_fragment . " " . Keystats.scalar_history)
}

Case_BrokenFilter() {
	Ready()
	Broken := (*) => Broken_()
	KL_Hook_OnChar(Source, "s", Broken, 1010)
	Same(1, Logged("warn keystats_hook Character privacy classification failed closed: no answer."))
	KL_Hook_OnKeyDown(Source, 0x0D, 1, Broken, 1020)
	Same(1, Logged("warn keystats_hook Key/Shortcut privacy classification failed closed: no answer."))
	Same("<> 2", Shown() . " " . Keystats.health_privacy_hits)
}
Broken_() {
	throw Error("no answer")
}

Case_Generated() {
	Ready()
	Char("a", 1010), Calls()
	Owner := KL_MarkSynthetic("hotstring")
	Char("b", 1020), Key(0x08, 1030)
	Same("a 10, b 10 s1 sthotstring, [BS] 0 kc8 s1 sk1 sthotstring, <a>", Shown())
	Same(0, KLHook.last_tick, "the next typed key starts a new measure")
	Same("roi-discard, roi-discard, roi-discard", Calls(), "no counter of the person's own typing moves")
	KL_ClearSynthetic(Owner)
	Owner := KL_MarkSynthetic("hotstring", true)
	Char("s", 1040), Key(0x0D, 1050)
	KL_ClearSynthetic(Owner)
	Same("* 0 kc8 s1 sk1 sthotstring, [ENTER] 0 kc13 s1 sk1 sthotstring, <a*\n>", SubStr(Shown(), InStr(Shown(), "* 0")),
		"private text is hidden, a named key is not")
}

Case_RecordedText() {
	for Row in [["a", 0, "a"], ["abc", 1, "***"], ["", 1, ""], ["[BS]", 1, "[BS]"], ["[", 1, "*"], ["[x", 1, "**"], ["x]", 1, "**"], ["[]", 1, "[]"]]
		Same(Row[3], KL_Hook_RecordedChar(Row[1], Row[2]), "text " . A_Index)
	Same(5, KL_Hook_RecordedChar(5, true), "no text at all")
	Same("a", KL_Hook_RecordedChar("a"))
	Keystats.synth_private := true
	Same("*", KL_Hook_RecordedChar("a"))
}

Case_Shortcuts() {
	Ready()
	Child.answers["down"] := Map("LControl", 1)
	Key(0x43, 1010, 46)
	Same("shortcut Ctrl+C editor.exe", Keystats._pending_entries[1]["type"] . " " . Keystats._pending_entries[1]["key"] . " "
		. Keystats._pending_entries[1]["app"])
	Same("<>", Shown())
	Same("speed-key 46 1 1010", Calls())
	Same(1010, KLHook.last_tick)
	Key(0x08, 1030, 14)
	Same("Ctrl+Backspace", Keystats._pending_entries[2]["key"])
	Same("[BS] 20 kc8 sk14, <>", Shown())
	KL_Hook_OnKeyDown(Source, 0x43, 46, , 1040, (Vk, Sc) => "named " . Vk . " " . Sc)
	Same("named 67 46", Keystats._pending_entries[3]["key"])
	KL_Hook_OnKeyDown(Source, 0x43, 46, , 1050, Broken_)
	Same(1040, KLHook.last_tick, "a key nobody could name is no activity")
	Same(3, Keystats._pending_entries.Length)
}





; ============================
; ============================
; ======= 4/ Admission =======
; ============================
; ============================

Case_Closed() {
	Ready()
	Closed := [[() => (Keystats.initialized := false), () => (Keystats.initialized := true)],
		[() => (Keystats._shutting_down := true), () => (Keystats._shutting_down := false)],
		[() => (KLHook.capture_stopping := true), () => (KLHook.capture_stopping := false)],
		[() => Suspend(true), () => Suspend(false)]]
	for Pair in Closed {
		Pair[1].Call()
		Char("a", 1010), Key(0x0D, 1020)
		Same("<> 1000 0", Shown() . " " . KLHook.last_tick . " " . KL_Hook_HasPendingInput(), "closed " . A_Index)
		Pair[2].Call()
	}
	Char("a", 1010)
	Same("a 10, <a>", Shown())
}

Judged(Meanwhile) {
	Meanwhile.Call()
	return false
}

; A key that something ends while it is being judged writes nothing.
Case_Revoked() {
	Ends := [() => (KLHook.capture_generation += 1), () => (Keystats.lifecycle_generation += 1), () => (KLHook.capture_stopping := true)]
	for End_ in Ends {
		Ready()
		KLHook.capture_stopping := false
		KL_Hook_OnChar(Source, "a", Judged.Bind(End_), 1010)
		Same("<> 1000 0", Shown() . " " . KLHook.last_tick . " " . Keystats.health_privacy_hits, "ended " . A_Index)
		Same(false, KL_Hook_HasPendingInput())
	}
	KLHook.capture_stopping := false
	; Another window or another choice makes it private instead
	Moves := [() => (MetricsFocusCache.generation += 1), () => (MetricsFilters.disabled_apps := Map()),
		() => (MetricsFilters.private_browsing := true), () => (MetricsFilters.secure_field := true),
		() => (MetricsFilters.system_auth := true), () => (KLPasswordCache.focus_generation += 1)]
	for Move_ in Moves {
		Ready()
		KL_Hook_OnChar(Source, "a", Judged.Bind(Move_), 1010)
		Same("<> 1010 " . A_Index, Shown() . " " . KLHook.last_tick . " " . Keystats.health_privacy_hits, "moved " . A_Index)
	}
}

Case_Hints() {
	Ready()
	Key(0x41, 1010, 30)
	Same("65 30 5", KLHook.last_vk . " " . KLHook.last_sc . " " . KLHook.last_hint_lifecycle)
	Keystats.lifecycle_generation := 6
	Char("a", 1020)
	Same("a 20, <a>", Shown(), "a key heard by an earlier journal names nothing")
	Same("0 0 6", KLHook.last_vk . " " . KLHook.last_sc . " " . KLHook.last_hint_lifecycle)
	Key(0x41, 1030, 30), Char(HIGH, 1030)
	Epoch := Keystats.scalar_epoch, Generation := KLHook.capture_generation
	Calls(), Critical(31)
	KL_Hook_InvalidateCapture()
	Same(31, A_IsCritical)
	Critical("Off")
	Same("0 0 0 0 0 0 0 1 1", KLHook.last_vk . " " . KLHook.last_sc . " " . KLHook.last_hint_lifecycle . " " . KLHook.control_char_echo
		. " " . Keystats.scalar_fragment . " " . Keystats.scalar_history . " " . KLHook.capture_stopping . " "
		. (Keystats.scalar_epoch - Epoch) . " " . (KLHook.capture_generation - Generation))
	Same("roi-discard", Calls())
	KL_Hook_InvalidateCapture(true)
	Same(1, KLHook.capture_stopping)
}

; A tab leaves the field: the key itself belongs to the field it was pressed in.
Case_Tab() {
	Ready()
	MetricsFilters.secure_field := false
	Before := KLPasswordCache.generation
	Key(0x09, 1010, 15)
	Same("[TAB] 10 kc9 sk15, <\t>", Shown())
	Same(true, KLPasswordCache.generation > Before)
	Before := KLPasswordCache.generation
	Key(0x0D, 1020)
	Same(Before, KLPasswordCache.generation, "no other key leaves it")
	Suspend(true)
	try Key(0x09, 1030)
	finally Suspend(false)
	Same(Before, KLPasswordCache.generation)
	Keystats.initialized := false
	Key(0x09, 1030)
	Same(true, KLPasswordCache.generation > Before, "the field is left even when nothing is recorded")
}

Case_Activity() {
	Ready()
	Same(40, KL_Hook_NoteActivity(false, true, 1040))
	Same("1040 1040", KLHook.last_tick . " " . KLWatch.last_authorized_tick)
	Same(10, KL_Hook_NoteActivity(true, true, 1050))
	Same("1050 1040", KLHook.last_tick . " " . KLWatch.last_authorized_tick, "a shortcut already moved the session")
	Same(10, KL_Hook_NoteActivity(false, true, 1060, true))
	Same("1060 1040", KLHook.last_tick . " " . KLWatch.last_authorized_tick, "generated text is no presence")
	Same(10, KL_Hook_NoteActivity(false, false, 1070))
	Same("1070 1040 1070", KLHook.last_tick . " " . KLWatch.last_authorized_tick . " " . KLWatch.privacy_started_at)
	Same(0, KL_Hook_NoteActivity(false, true, 1080, false, () => false))
	Same(1070, KLHook.last_tick)
	Asked := 0
	Same(0, KL_Hook_NoteActivity(true, true, 1080, false, () => ++Asked == 1))
	Same("2 1070", Asked . " " . KLHook.last_tick, "revoked before the clock moves")
	KLHook.last_tick := 0
	Same(0, KL_Hook_NoteActivity(true, true, 1080))
	Keystats.synth_active := 1
	Now := A_TickCount
	KLWatch.last_authorized_tick := 3
	KL_Hook_NoteActivity()
	Same(true, KLHook.last_tick >= Now)
	Same(3, KLWatch.last_authorized_tick)
}

Child_Main([Case_Characters, Case_NoKey, Case_NamedKeys, Case_Editing, Case_Echo, Case_Halves, Case_Parted, Case_LostHalves, Case_ManyLostHalves, Case_RunsOfLostHalves,
	Case_LostThenKey, Case_History, Case_HistoryLimits, Case_Private, Case_BrokenFilter, Case_Generated, Case_RecordedText,
	Case_Shortcuts, Case_Closed, Case_Revoked, Case_Hints, Case_Tab, Case_Activity])
ExitApp(0)
