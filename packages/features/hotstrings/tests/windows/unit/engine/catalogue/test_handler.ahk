; tests/unit/hotstrings/engine/catalogue/test_handler.ahk

; ==============================================================================
; MODULE: Hotstring Output Rules
; DESCRIPTION:
; What one typed trigger sends: the erase, the text, the end character, the
; delay, and the options of the entry. Every case types its trigger through the
; matcher and fires it with HSE_DispatchMatch, the path of the keyboard hook
; (_HTF_Type and _HTF_Fire of test_full.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ The delay gate =======
; =================================
; =================================

; Without a proof that the last letter was typed recently, nothing is typed.
TestHH_UnprovenDelayRefuses() {
	for Row in [
			{ Name: "no time is known", Trigger: "ab", Times: Map() },
			{ Name: "only another letter has a time", Trigger: "xy", Times: Map("x", A_TickCount) },
			{ Name: "the last letter is older than the delay", Trigger: "ab", Times: Map("b", A_TickCount - 1500) }] {
		Result := _HTF_Fire(CreateHotstring.Bind("", Row.Trigger, "z", Map("TimeActivationSeconds", 1)),
			Row.Trigger . " ", Row.Times)
		_HTF_AssertRefused(Result, "z " . Row.Trigger . " ", Row.Name)
	}
}
Test("hotstring output: a delay that cannot be proven sends nothing", TestHH_UnprovenDelayRefuses)

TestHH_DelayAdmits() {
	for Row in [
			{ Name: "a fresh last letter", Delay: 1, Age: 0 },
			{ Name: "no delay, an hour later", Delay: 0, Age: 3600 * 1000 }] {
		Result := _HTF_Fire(CreateHotstring.Bind("", "ab", "x", Map("TimeActivationSeconds", Row.Delay)),
			"ab ", Map("b", A_TickCount - Row.Age))
		_HTF_AssertBurst(Result, "{BackSpace 3}{Text}x ", "z x ", Row.Name)
	}
}
Test("hotstring output: a fresh letter, or no delay at all, lets the entry fire", TestHH_DelayAdmits)





; =========================================
; =========================================
; ======= 2/ The erase and the text =======
; =========================================
; =========================================

; One burst holds the erase as keys, then the text as text, then the end
; character: nothing typed meanwhile can fall between them.
TestHH_LiteralBursts() {
	for Row in [
			["a", "", "b", "{BackSpace 1}{Text}b"],
			["ab", "", "abc", "{BackSpace 2}{Text}abc"],
			["hello", "", "world", "{BackSpace 5}{Text}world"],
			["★", "", "x", "{BackSpace 1}{Text}x"],
			["ab★", "", "x", "{BackSpace 3}{Text}x"],
			["ab", "", "REPLACE", "{BackSpace 2}{Text}REPLACE"],
			["ab", "", " leading", "{BackSpace 2}{Text} leading"],
			["ab", "", "", "{BackSpace 2}{Text}"],
			["->", "", "→", "{BackSpace 2}{Text}→"],
			["ok", "", "👍", "{BackSpace 2}{Text}👍"],
			["ab", " ", "x", "{BackSpace 3}{Text}x "],
			["ab", "!", "x", "{BackSpace 3}{Text}x!"]] {
		Result := _HTF_Fire(CreateHotstring.Bind(Row[2] == "" ? "*?" : "?", Row[1], Row[3]), Row[1] . Row[2])
		_HTF_AssertBurst(Result, Row[4], "z " . Row[3] . Row[2], "« " . Row[1] . Row[2] . " »")
	}
}
Test("hotstring output: one burst erases the trigger, types the text, then the end character", TestHH_LiteralBursts)

; Without OnlyText the text is keys, and the end character is still typed as itself.
TestHH_KeyBursts() {
	for Row in [
			["", "{Enter}", "{BackSpace 2}{Enter}"],
			["", "x", "{BackSpace 2}x"],
			["!", "x", "{BackSpace 3}x{!}"]] {
		Result := _HTF_Fire(CreateHotstring.Bind(Row[1] == "" ? "*" : "", "ab", Row[2], Map("OnlyText", false)),
			"ab" . Row[1])
		_HTF_AssertBurst(Result, Row[3], "", "« " . Row[2] . " » as keys")
	}
}
Test("hotstring output: an entry of keys sends its keys and forgets the line", TestHH_KeyBursts)

TestHH_FinalResultBursts() {
	for Row in [["ab", "!", "x", "{BackSpace 3}{Text}x!"], ["xy", ".", "hello", "{BackSpace 3}{Text}hello."]] {
		Result := _HTF_Fire(CreateHotstring.Bind("", Row[1], Row[3], Map("FinalResult", true)), Row[1] . Row[2])
		; The engine forgets a final output, so nothing can chain on it.
		_HTF_AssertBurst(Result, Row[4], "", "the final « " . Row[1] . " »")
	}
}
Test("hotstring output: a final entry sends the same burst, end character included", TestHH_FinalResultBursts)

; An entry with no trigger would erase nothing and type its text at any key.
TestHH_EmptyTriggerNeverFires() {
	AssertFalse(IsObject(_HTF_Type(CreateHotstring.Bind("*?", "", "x"), "ab ")), "no key completes an empty trigger")
}
Test("hotstring output: an entry without a trigger never fires", TestHH_EmptyTriggerNeverFires)

; Types Text for Body with every output an owner defers under the test's hand,
; and with the fire log's own timer kept off: _HTF_Type resets the watcher.
_TestHH_WithOwner(Exe, Register, Text, Body) {
	_HNP_Run(Isolated)
	Isolated() {
		global _HSE_FireLogScheduled
		_AHK04_SetSendVerdict(true)
		OutputHostResolverPrimeForTest(Exe)
		try {
			Match := _HTF_Type(Register, Text)
			_HSE_FireLogScheduled := true
			AssertTrue(IsObject(Match), "the trigger matches")
			Body.Call(Match)
		} finally HSE_RegistryClear()
	}
}

; Several lines leave the key callback: the deferred owner pastes them whole, so
; no Enter is pressed between them.
TestHH_MultiLine() {
	Text := "line1`nline2"
	_TestHH_WithOwner("test.exe", CreateHotstring.Bind("*", "ml", Text), "ml", Body)
	Body(Match) {
		global _AHK04_SendCalls, HSE_Buffer
		Owner := HSE_DispatchMatch(Match, "")
		AssertTrue(Owner is Map, "the lines wait for their owner")
		TestTimerTurn()
		AssertTrue(Owner["FinalSucceeded"], "the owner sent them")
		AssertEqual(1, _AHK04_SendCalls.Length, "in one paste")
		AssertEqual("SendInstant", _AHK04_SendCalls[1].Name)
		AssertTrue(_AHK04_SendCalls[1].Args[1] == "line1`r`nline2", "both lines, as Windows breaks them")
		AssertEqual("{BackSpace}{BackSpace}", _AHK04_SendCalls[1].Args[2], "the trigger is erased with it")
		AssertTrue(HSE_Buffer == "z " . Text, "the engine holds both lines")
	}
}
Test("hotstring output: a text of several lines keeps its line breaks", TestHH_MultiLine)





; ==========================
; ==========================
; ======= 3/ Notepad =======
; ==========================
; ==========================

; Notepad loses fast keys, so the erase and the text are one edit of the editor,
; whatever the entry's options, and no key is sent.
TestHH_NotepadIsOneEdit() {
	for Row in [["x", false], ["x", true], ["REPL", false], ["★", false]]
		_TestHH_WithOwner("notepad.exe", CreateHotstring.Bind("", "ab", Row[1], Map("FinalResult", Row[2])), "ab!",
			Body.Bind(Row[1]))
	Body(Replacement, Match) {
		global _AHK04_SendCalls
		State := Map("Requests", [])
		Owner := HSE_DispatchMatch(Match, "!", , false, _HNP_Record.Bind(State))
		AssertTrue(Owner is Map, "the edit waits for its verdict")
		AssertEqual(1, State["Requests"].Length, "one edit")
		Request := State["Requests"][1]
		AssertTrue(Request.Text == Replacement . "!", "the text and the end character together: " . Request.Text)
		AssertEqual("ab!", Request.Opts["deleted_text"], "it replaces what was typed")
		AssertEqual(3, Request.Opts["erase_before"], "and nothing before it")
		_HNP_Settle(State)
		AssertTrue(Owner["FinalSucceeded"], "the edit commits")
		AssertEqual(0, _AHK04_SendCalls.Length, "no key was sent")
	}
}
Test("hotstring output: Notepad receives the erase, the text and the end character as one edit", TestHH_NotepadIsOneEdit)
