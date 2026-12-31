; tests/unit/hotstrings/engine/template/run/test_ports_in_detail.ahk

; ==============================================================================
; MODULE: Template Ports In Detail
; DESCRIPTION:
; What the driver hands a template run, port by port, with the parts of the
; desktop replaced: which one is asked, with what, and what a refusal writes.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Values =======
; =========================
; =========================

_TPD_Calls(Body, Fakes*) {
	Calls := []
	Rows := []
	for Row in Fakes
		Rows.Push([Row[1], _HUI_Note(Calls, Row[2], Row.Length > 2 ? Row[3] : 0)])
	Answer := _HUI_With(Rows, Body)
	return _HUI_Join(Calls, " / ") . " = " . (IsObject(Answer) ? Type(Answer) : Answer)
}

_TPD_Values() {
	Ports := HsTplDefaultPorts()
	AssertExact(TimingsGet("hotstrings", "template_prefetch_deadline_ms") . " " . TimingsGet("hotstrings", "template_prefetch_poll_ms"), Ports["deadline_ms"] . " " . Ports["poll_ms"])
	AssertExact("path: / next:C:\c.json|invoice = 7", _TPD_Calls(() => Ports["counter"].Call("invoice"), [HsTplCountersPath, "path", "C:\c.json"], [HsTplCountersNext, "next", 7]))
	AssertExact("path: / save:C:\c.json|<Array> = 1", _TPD_Calls(() => Ports["commit"].Call([]), [HsTplCountersPath, "path", "C:\c.json"], [HsTplCountersCommit, "save", 1]))
	AssertExact("secure: = 1", _TPD_Calls(() => Ports["secure"].Call(), [SFD_IsSecureField, "secure", 1]))
	AssertExact("language: = pl", _TPD_Calls(() => Ports["language"].Call(), [I18nGetLocale, "language", "pl"]))
	AssertExact("text:some.key = Texte", _TPD_Calls(() => Ports["translate"].Call("some.key"), [t, "text", "Texte"]))
	AssertExact("host: / rule:notes.exe = 5", _TPD_Calls(() => Ports["insertion_rule"].Call(), [OutputHostResolve, "host", Map("Exe", "notes.exe")], [InsertionPolicyRule, "rule", 5]))
	AssertExact("host: / pasted:<Map> = 1", _TPD_Calls(() => Ports["paste_text"].Call(), [OutputHostResolve, "host", Map("Exe", "notes.exe")], [OutputHostTakesTextByPaste, "pasted", 1]))
	AssertExact("same:<Map> = 1", _TPD_Calls(() => Ports["back"].Call(Map()), [_HsTplSameDestination, "same", 1]))
	AssertExact("keys:0|a{Asc 94}`n = 1", _TPD_Calls(() => Ports["retype"].Call("a^`r`n"), [_HsTplSendKeys, "keys", 1]))
	AssertTrue(Ports["palette"]["catalogue"] == HotstringPalette_Catalogue && Ports["palette"]["open"] == HotstringPalette_Pick && Ports["palette"]["choose"] == HotstringPalette_Choose, "the palette of the hotstrings")
	AssertTrue(Ports["capture"] == _HsTplCapture && Ports["same"] == _HsTplSameInput && Ports["now"] == _HsTplNow && Ports["reset"] == _HsTplResetMatcher && Ports["sink"] == _HsTplDefaultSink && Ports["arm"] == _HsTplArmOnce)
	AssertTrue(Ports["uuid"] == HsTplDesktopUuid && Ports["secure_random"] == CryptoRandomInteger)
	AssertTrue(Ports["sources"].Has("clipboard"))
	Shown := 0
	_HUI_With([[NotifierSend, (Text, Options) => Shown := Text . " " . Options["level"]]], () => Ports["notice"].Call("why"))
	AssertExact("why warning", Shown)
}
Test("template ports: each value of a run comes from its own part of the driver (template-ports-detail)", _TPD_Values)

_TPD_Sink() {
	global _HsTplGeneration
	Sink := _HsTplDefaultSink(true, Map("hwnd", 1, "control", 2), 3)
	AssertExact("keys:1|ab = 1", _TPD_Calls(() => Sink["burst"].Call("ab"), [_HsTplSendKeys, "keys", 1]))
	Seen := ""
	_HUI_With([[TextSend, (Text, Options, Done) => Seen .= "paste " . Text . " " . Options["mode"] . " " . Done . "/"], [NotifierSend, (Text, Options) => Seen .= "notice " . Text . " " . Options["level"] . "/"],
		[WorkflowsRunEntryAction, (Entry) => Seen .= Entry["action"] . " " . Entry["workflow"] . "/"], [TimerArmOneShotMs, (Fn, Ms) => Seen .= "after " . Fn . " " . Ms . "/"]],
		() => (Sink["paste"].Call("p", "done"), Sink["notify"].Call("n"), Sink["workflow"].Call("w"), Sink["after"].Call(500, "f"), Sink["after"].Call(0, "f"), Sink["after"].Call(1, "f"), Sink["after"].Call(2, "f")))
	AssertExact("paste p clipboard done/notice n info/run_workflow w/after f 500/after f 1/after f 1/after f 2/", Seen)
	AssertExact("same:<Map>|3 = 1", _TPD_Calls(() => Sink["current"].Call(), [_HsTplSameDestination, "same", 1]))
	AssertExact("url:https://a = 1", _TPD_Calls(() => Sink["open"].Call("https://a"), [_HsTplOpenUrl, "url", 1]))
	AssertTrue(Sink["beep"] == HsTplDesktopBeep && Sink["chord"] == HsTplChordKeys)
}
Test("template ports: each operation goes to its own part of the driver (template-ports-detail)", _TPD_Sink)





; =========================
; =========================
; ======= 2/ Typing =======
; =========================
; =========================

_TPD_Typing() {
	_TDP_WithSends(Body)
	Body(Sent) {
		Told := []
		_HUI_With([[KL_MarkSynthetic, _HUI_Note(Told, "mark", 7)], [KL_ClearSynthetic, _HUI_Note(Told, "clear")], [PrefixWatcherSuppress, _HUI_Note(Told, "hidden")]],
			() => (_HsTplSendKeys(true, "z"), Sleep(3 * HSE_SUPPRESS_RELEASE_DELAY_MS + 60)))
		AssertExact("hidden:1 / mark:hotstring|1 / hidden:0 / clear:7", _HUI_Join(Told, " / "), "hidden and marked, then let go once, when the keys are out")
		Lines := []
		Note := (Args*) => Lines.Push(_HUI_Join(Args))
		Refuse(*) {
			throw OSError(5)
		}
		Verdict := _HUI_With([[LoggerError, Note], [_HSE_SendWithAltGrUp, Refuse]], () => _HsTplSendKeys(false, "x"))
		AssertTrue(Verdict == false, "Windows took nothing")
		AssertExact("HsTemplate|A template burst was refused by Windows ({1}).|OSError", _HUI_Join(Lines, " / "))
		AssertExact(1, Sent.Length)
		; The text is typed even when the statistics cannot be told about it.
		AssertTrue(_HUI_With([[KL_MarkSynthetic, Refuse]], () => _HsTplSendKeys(false, "y")) == true)
		AssertExact("y", Sent[2])
	}
}
Test("template ports: a burst Windows refuses is written in the log (template-ports-detail)", _TPD_Typing)

_TPD_Recorded() {
	Seen := []
	_TDP_WithSends((Sent) => AssertTrue(_HsTplSendKeys(false, "a") == true), (Args*) => (Seen.Push(_HUI_Join(Args)), true))
	AssertExact("SendFinalResult|a|0", _HUI_Join(Seen, " / "), "a recorder is told it is the last text of the hotstring")
}
Test("template ports: a recorder hears each burst (template-ports-detail)", _TPD_Recorded)

_TPD_Addresses() {
	Lines := []
	Refuse(*) {
		throw OSError(5)
	}
	_TDP_WithShell(Body)
	Body(Opened, Notices) {
		Answer := _HUI_With([[LoggerWarn, (Args*) => Lines.Push(_HUI_Join(Args))]], () => _HsTplOpenUrl("https://broken.example.org"))
		AssertTrue(Answer == false)
	}
	AssertExact("HsTemplate|The shell refused to open a template address ({1}).|OSError", _HUI_Join(Lines, " / "))
}
Test("template ports: an address the shell refuses is written in the log (template-ports-detail)", _TPD_Addresses)

_TPD_InlineCompletion() {
	Host := Map("Exe", "browser.exe")
	Heard := []
	Schedule(Owner, Asked, Next, Delay) {
		Heard.Push(Owner["Backspaces"] . " " . Asked["Exe"] . " " . Delay)
		Owner["Backspaces"] += 1
		Next.Call()
		return "scheduled"
	}
	Ask(Wanted, Given*) => _HUI_With([[OutputHostResolve, () => (Heard.Push("host"), Host)], [HSE_InlineCompletionWanted, (Seen, Erase) => (Heard.Push("wanted " . Seen["Exe"] . " " . Erase), Wanted)], [HSE_InlineCompletionSchedule, Schedule]],
		() => _HsTplInlineCompletion(4, (Count) => Heard.Push("erase " . Count), Given*))
	AssertExact("scheduled", Ask(true))
	AssertExact("host / wanted browser.exe 4 / 4 browser.exe 0 / erase 5", _HUI_Join(Heard, " / "), "the window in front")
	Heard := []
	AssertExact("scheduled", Ask(true, Map("Exe", "other.exe")))
	AssertExact("wanted other.exe 4 / 4 other.exe 0 / erase 5", _HUI_Join(Heard, " / "), "the window that was given")
	Heard := []
	AssertTrue(Ask(false) == false, "no browser")
	AssertExact("host / wanted browser.exe 4", _HUI_Join(Heard, " / "))
}
Test("template ports: a browser is asked for its own completion first (template-ports-detail)", _TPD_InlineCompletion)

_TPD_Forgetting() {
	HSE_TestReset()
	try AssertExact("left:gone / typography: / prefix:1 = ", _TPD_Calls(() => (_HsTplResetMatcher(), ""), [TypedWord_Leave, "left"], [TypographyLayer_Forget, "typography"], [_ResetPrefixBuffer, "prefix"]))
	finally HSE_TestReset()
}
Test("template ports: the word that was typed is left behind (template-ports-detail)", _TPD_Forgetting)
