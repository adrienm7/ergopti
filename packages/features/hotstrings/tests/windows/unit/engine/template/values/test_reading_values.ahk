; tests/unit/hotstrings/engine/template/values/test_reading_values.ahk

; ==============================================================================
; MODULE: Template Values: Reading Them One By One
; DESCRIPTION:
; How the values of a template are read within one deadline: in order, once each,
; and what a silent, late, repeated or failing source leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The fetch =======
; ============================
; ============================

; A fetch over noted sources with a clock of its own.
_TRV_Fetch(Needs, Sources, Deadline := 1000) {
	Box := { Clock: 50, Calls: [], Values: 0, Armed: [], Fetch: 0 }
	Requirements := []
	for Need in Needs {
		Part := StrSplit(Need, ":")
		Requirements.Push(Part.Length == 1 ? Map("name", Part[1]) : Map("name", Part[1], "argument", Part[2]))
	}
	Log := (Name) => (Args*) => Box.Calls.Push(Name . ":" . _HUI_Join(Args))
	Box.Do := (Action) => _HUI_With([[LoggerWarn, Log("warn")], [LoggerError, Log("error")]], Action)
	Arm := (Fn, Ms) => (Box.Calls.Push("armed:" . Ms), Box.Armed.Push(Fn), () => Box.Calls.Push("disarmed"))
	Box.Fetch := HsTplFetch(Requirements, Map("deadline_ms", Deadline, "ports", Sources, "arm", Arm, "now", () => Box.Clock), (Values) => (Box.Calls.Push("done"), Box.Values := Values))
	Box.Text := () => _HUI_Join(Box.Calls, " / ")
	return Box
}

_TRV_Shown(Values) {
	Text := ""
	for Key, Value in Values
		Text .= (Text == "" ? "" : " ") . Key . "=" . (Value.Has("value") ? Value["value"] : "!" . Value["reason"])
	return Text
}

_TRV_InOrder() {
	Seen := []
	Give := (Name) => (Argument, Request, Answer) => (Seen.Push(Name . ":" . Argument . "@" . Request.Remaining()), Answer.Call(Map("value", Name . Argument)))
	Box := _TRV_Fetch(["user", "pi:a", "user", "pi:b", "pi:a"], Map("user", Give("u"), "pi", Give("p")))
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact("u:@1000 / p:a@1000 / p:b@1000", _HUI_Join(Seen, " / "), "each value once, in the order of the text")
	AssertExact("armed:1000 / disarmed / done", Box.Text.Call())
	AssertExact("pi:a=pa pi:b=pb user:=u", _TRV_Shown(Box.Values))
	Box := _TRV_Fetch([], Map())
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact("done", Box.Text.Call(), "nothing to read, no deadline")
	Box := _TRV_Fetch(["nobody"], Map())
	AssertExact("ValueError: template provider has no source for nobody", _TRF_Raised(() => Box.Do.Call(() => Box.Fetch.Start())))
	Raise(*) {
		throw OSError(5)
	}
	Box := _TRV_Fetch(["user", "host"], Map("user", Raise, "host", Give("h")))
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact("armed:1000 / error:HsTemplate|The source of '{1}' raised ({2}).|user|OSError / disarmed / done", Box.Text.Call())
	AssertExact("host:=h user:=!unavailable", _TRV_Shown(Box.Values), "the next one is still read")
	; What goes wrong after the last value is no fault of its source.
	Failing := HsTplFetch([Map("name", "host")], Map("deadline_ms", 1000, "ports", Map("host", Give("h")), "arm", (*) => 0, "now", () => 0), Raise)
	AssertTrue(InStr(_TRF_Raised(() => Failing.Start()), "OSError") == 1, "the run itself hears about it")
}
Test("template values: read once each, in order (template-reading-values)", _TRV_InOrder)

_TRV_LateAnswers() {
	Held := []
	Hold := (Argument, Request, Answer) => Held.Push(Answer)
	Give := (Argument, Request, Answer) => Answer.Call(Map("value", "x"))
	Box := _TRV_Fetch(["url", "user", "title"], Map("url", Hold, "user", Hold, "title", Give))
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact(1, Held.Length, "the second waits for the first")
	Held[1].Call(Map("value", "first"))
	Held[1].Call(Map("value", "again"))
	AssertExact("armed:1000", Box.Text.Call(), "a repeated answer changes nothing")
	Held[2].Call(Map("value", "second"))
	AssertExact("title:=x url:=first user:=second", _TRV_Shown(Box.Values))
	Box.Do.Call(() => (Box.Fetch.Expire(), Box.Fetch.Finish(), Box.Fetch.Next()))
	AssertExact("armed:1000 / disarmed / done", Box.Text.Call(), "it ends once")
	Held := []
	Box := _TRV_Fetch(["url", "user", "pi:iban"], Map("url", Hold, "user", Hold, "pi", Hold))
	Box.Do.Call(() => Box.Fetch.Start())
	Held[1].Call(Map("value", "first"))
	Box.Do.Call(() => Box.Armed[1].Call())
	AssertExact("armed:1000 / warn:HsTemplate|The template deadline passed before '{1}' was read.|user / warn:HsTemplate|The template deadline passed before '{1}' was read.|pi / disarmed / done", Box.Text.Call())
	AssertExact("pi:iban=!cancelled url:=first user:=!cancelled", _TRV_Shown(Box.Values))
	Held[2].Call(Map("value", "late"))
	AssertExact("pi:iban=!cancelled url:=first user:=!cancelled", _TRV_Shown(Box.Values), "a late answer is not taken")
}
Test("template values: a late or repeated answer changes nothing (template-reading-values)", _TRV_LateAnswers)

; The values belong to whoever the fetch handed them to: a deadline that fires
; after the end neither warns nor writes its reason into them.
_TRV_DeadlineAfterTheEnd() {
	Give := (Argument, Request, Answer) => Answer.Call(Map("value", "x"))
	Box := _TRV_Fetch(["user", "title"], Map("user", Give, "title", Give))
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact("title:=x user:=x", _TRV_Shown(Box.Values))
	; The consumer takes the values out once it has read them.
	Box.Values.Clear()
	Box.Do.Call(() => Box.Armed[1].Call())
	AssertExact("armed:1000 / disarmed / done", Box.Text.Call(), "a late deadline neither warns nor ends again")
	AssertExact("", _TRV_Shown(Box.Values), "a late deadline writes nothing into the values handed out")
}
Test("template values: a deadline after the end changes nothing (template-reading-values)", _TRV_DeadlineAfterTheEnd)

_TRV_Clock() {
	Slow := (Took) => (Argument, Request, Answer) => (Box.Clock += Took, Answer.Call(Map("value", "x")))
	Box := _TRV_Fetch(["user", "host"], Map("user", Slow(999), "host", Slow(0)))
	AssertExact(1000, Box.Fetch.Remaining())
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact("host:=x user:=x", _TRV_Shown(Box.Values), "one millisecond is left")
	AssertExact(1, Box.Fetch.Remaining())
	Box := _TRV_Fetch(["user", "host"], Map("user", Slow(1000), "host", Slow(0)))
	Box.Do.Call(() => Box.Fetch.Start())
	AssertExact("host:=!cancelled user:=x", _TRV_Shown(Box.Values), "none is left")
	Usual := HsTplFetch([], Map("deadline_ms", 5000), (Values) => 0)
	AssertTrue(Usual.Remaining() > 3000 && Usual.Remaining() <= 5000, "the clock of Windows when none is given")
	Usual := HsTplFetch([Map("name", "user")], Map("deadline_ms", 5000, "ports", Map("user", (Args*) => 0)), (Values) => 0)
	Armed := ""
	_HUI_With([[_HsTplArmOnce, (Fn, Ms) => (Armed .= Ms, 0)]], () => Usual.Start())
	AssertExact("5000", Armed, "and its timers")
	AssertTrue(Usual.Waiting == true && Usual.Finished == false)
	Usual.Expire()
	AssertTrue(Usual.Finished == true, "with nothing to disarm")
}
Test("template values: the time that is left (template-reading-values)", _TRV_Clock)

_TRV_Timer() {
	Ran := []
	Cancel := _HsTplArmOnce(() => Ran.Push("a"), 0)
	_HsTplArmOnce(() => Ran.Push("b"), 1)
	Cancel.Call()
	TestTimerTurn()
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while (Ran.Length == 0 && A_TickCount < Deadline)
		Sleep(1)
	AssertExact("b", _HUI_Join(Ran), "one is canceled, the other fires once")
	Given := ""
	_HUI_With([[TimerArmOneShotMs, (Fn, Ms) => Given .= Ms . " "]], () => (_HsTplArmOnce(() => 0, -5), _HsTplArmOnce(() => 0, 0), _HsTplArmOnce(() => 0, 2)))
	AssertExact("1 1 2 ", Given, "never less than a millisecond")
	Answers := [Map("value", "v"), Map("value", ""), Map("value", 3), Map("value", 3, "reason", "not_found"), Map("reason", "not_found"), Map("reason", "secret"), Map(), "text", 0, Map("value", "v", "reason", "cancelled")]
	Read := ""
	for Answer in Answers
		Read .= _TRV_Shown(Map("a", HsTplNormalizeAnswer(Answer))) . " "
	AssertExact("a=v a= a=!unavailable a=!not_found a=!not_found a=!unavailable a=!unavailable a=!unavailable a=!unavailable a=v ", Read)
}
Test("template values: a turn of the timers, and what counts as an answer (template-reading-values)", _TRV_Timer)





; ==============================
; ==============================
; ======= 2/ The sources =======
; ==============================
; ==============================

; What a source answers with parts of the driver replaced, after the calls they got.
_TRV_Asked(Name, Argument, Request, Fakes*) {
	Told := []
	Rows := []
	for Row in Fakes
		Rows.Push([Row[1], Row[3] is Func ? Row[3] : _HUI_Note(Told, Row[2], Row[3])])
	_HUI_With(Rows, () => HsTplDefaultSources()[Name].Call(Argument, Request, (Result) => Told.Push(_TRV_Shown(Map("", Result)))))
	return _HUI_Join(Told, " / ")
}

_TRV_Desktop() {
	Request := _TDS_Request(700)
	AssertExact("=!unavailable", _TRV_Asked("app", "", Request, [WMGetFocused, "front", (*) => Map("process", "", "title", "")]))
	AssertExact("=Notes", _TRV_Asked("app", "", Request, [WMGetFocused, "front", (*) => Map("process", "Notes.EXE", "title", "")]))
	AssertExact("=a.exe.b", _TRV_Asked("app", "", Request, [WMGetFocused, "front", (*) => Map("process", "a.exe.b", "title", "")]))
	AssertExact("=T", _TRV_Asked("title", "", Request, [WMGetFocused, "front", (*) => Map("process", "p", "title", "T")]))
	AssertExact("language: / =!unavailable", _TRV_Asked("lang", "", Request, [I18nGetLocale, "language", ""]))
	AssertExact("language: / =!unavailable", _TRV_Asked("lang", "", Request, [I18nGetLocale, "language", 0]))
	AssertExact("language: / =fr", _TRV_Asked("lang", "", Request, [I18nGetLocale, "language", "fr"]))
	AssertExact("battery: / =80", _TRV_Asked("battery", "", Request, [HsTplDesktopBattery, "battery", Map("value", "80")]))
	AssertExact("locale: / =fr-FR", _TRV_Asked("locale", "", Request, [HsTplDesktopLocale, "locale", Map("value", "fr-FR")]))
	History := []
	Answer := _TRV_Asked("clipboard_history", "3", Request, [HsTplDesktopClipboardHistory, "history", (Index, End, Poll) => (History.Push(Type(Index) . Index, End - A_TickCount, Poll), Map("value", "h"))])
	AssertExact("=h Integer3 15", Answer . " " . History[1] . " " . History[3])
	AssertTrue(History[2] > 500 && History[2] <= 700, "until the deadline: " . History[2])
	Given := _TRV_Asked("file", "a.txt", Request, [PersonalTomlPath, "path", (*) => "C:\Folder\personal.toml"], [HsTplPersonalFile, "file", (Folder, Path, Max, Real, Read) => Map("value", Folder . " " . Path . " " . Max . (Real == HsTplDesktopRealPath && Read == FSReadUtf8ExactBounded ? " real" : ""))])
	AssertExact("=C:\Folder a.txt 20 real", Given)
	Names := ""
	for Name in _HsTplBrowserProcesses()
		Names .= Name . " "
	AssertExact("brave.exe chrome.exe firefox.exe msedge.exe ", Names, "the browsers whose address is read")
}
Test("template values: each source asks its own part of the driver (template-reading-values)", _TRV_Desktop)

_TRV_Files() {
	Real := (Links) => (Path) => Links.Has(Path) ? Map("path", Links[Path]) : Map("reason", InStr(Path, "denied") ? "denied" : "not_found")
	Read(Folder, Relative, Links) {
		Asked := ""
		Result := HsTplPersonalFile(Folder, Relative, 9, Real(Links), (Path, Max) => (Asked := Path . " " . Max, InStr(Path, "big") ? 0 : "content"))
		return _TRV_Shown(Map("", Result)) . " " . Asked
	}
	Links := Map("C:\P", "D:\R", "C:\P\", "D:\R\", "C:\P\a.txt", "D:\R\a.txt", "C:\P\s\a.txt", "D:\R\s\a.txt", "C:\P\out.txt", "D:\Other\out.txt", "C:\P\near.txt", "D:\R2\near.txt", "C:\P\big.txt", "D:\R\big.txt", "C:\Q", "D:\R\")
	Cases := [["C:\P", "a.txt"], ["C:\P\", "a.txt"], ["C:\P", "s/a.txt"], ["C:\P", "out.txt"], ["C:\P", "near.txt"], ["C:\P", "big.txt"], ["C:\P", "none.txt"], ["C:\P", "denied.txt"], ["C:\None", "a.txt"]]
	_TXP_AssertAll("the file", (Which) => Read(Cases[Which][1], Cases[Which][2], Links),
		[[1, "=content D:\R\a.txt 9"], [2, "=content D:\R\a.txt 9"], [3, "=content D:\R\s\a.txt 9"], [4, "=!unavailable "], [5, "=!unavailable "], [6, "=!unavailable D:\R\big.txt 9"], [7, "=!not_found "], [8, "=!unavailable "], [9, "=!unavailable "]])
}
Test("template values: a file stays below the personal folder (template-reading-values)", _TRV_Files)

_TRV_Browser() {
	_TDS_WithBrowser(Body)
	Body(Window, Posted) {
		Asked := (Rest*) => _TRV_Asked("url", "", _TDS_Request(16), Rest*)
		Busy := [UIASW_IsIdle, "idle", false], Never := [_HsTplArmOnce, "later", (Fn, Ms) => 0]
		AssertExact("idle: / ready: / start:0 / =!not_supported", Asked(Busy, [UIASW_IsReady, "ready", false], [UIASW_StartWhenQuiet, "start", false], Never), "no reader can start")
		AssertExact("idle: / ready: / start:0", Asked(Busy, [UIASW_IsReady, "ready", false], [UIASW_StartWhenQuiet, "start", true], Never), "it starts, and is asked again")
		AssertExact("idle: / ready: / later:<Closure>|15", Asked(Busy, [UIASW_IsReady, "ready", true], [UIASW_StartWhenQuiet, "start", false], [_HsTplArmOnce, "later", 0]), "it is busy")
		AssertExact("idle: / request:<Map>|<Closure>|16", Asked([UIASW_IsIdle, "idle", true], [UIASW_RequestUrl, "request", true]))
		AssertExact("idle: / request:<Map>|<Closure>|1 / =!unavailable", _TRV_Asked("url", "", _TDS_Request(-5), [UIASW_IsIdle, "idle", true], [UIASW_RequestUrl, "request", false]))
	}
}
Test("template values: the reader of a browser's address, asleep or busy (template-reading-values)", _TRV_Browser)
