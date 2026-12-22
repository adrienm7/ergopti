; tests/unit/hotstrings/engine/template/test_value_sources.ahk

; ==============================================================================
; MODULE: Hotstring Template Providers (Windows)
; DESCRIPTION:
; The fetch (sources.ahk) resolves every provider a template needs under one
; deadline: each source answers a value or a reason of the registry's
; vocabulary, a late answer is ignored, an unanswered source is cancelled at
; the deadline, a raising source is unavailable and never logs its message.
; The personal file is read only below the personal folder, through its real
; path. The system sources (battery, locale, clipboard history, UUID) are read
; for real and must answer in the contract's shape.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The fetch =======
; ============================
; ============================

_TVS_Requirement(Name, Argument := "") {
	return Map("name", Name, "argument", Argument)
}

_TVS_Answer(Result, Argument, Request, Answer) {
	Answer.Call(Result)
}

_TVS_Raise(Argument, Request, Answer) {
	throw Error("a message that could hold a value")
}

_TVS_Keep(Kept, Argument, Request, Answer) {
	Kept.Push(Answer)
}

_TVS_Collect(Box, Values) {
	Box.Values := Values
	Box.Calls += 1
}

_TVS_Arm(Armed, Fn, Ms) {
	Armed.Push(Fn)
	return () => 0
}

_TVS_SynchronousSources() {
	Calls := Map("clipboard", 0)
	Count(Argument, Request, Answer) {
		Calls["clipboard"] += 1
		Answer.Call(Map("value", "copied"))
	}
	Ports := Map("clipboard", Count,
		"title", _TVS_Answer.Bind(Map("reason", "made_up")),
		"user", _TVS_Answer.Bind(Map("value", 42)),
		"host", _TVS_Raise,
		"pi", _TVS_Answer.Bind(Map("reason", "not_found")))
	Box := {Values: 0, Calls: 0}
	Armed := []
	Fetch := HsTplFetch([_TVS_Requirement("clipboard"), _TVS_Requirement("title"), _TVS_Requirement("clipboard"),
		_TVS_Requirement("user"), _TVS_Requirement("host"), _TVS_Requirement("pi", "iban")],
		Map("deadline_ms", 1000, "ports", Ports, "arm", _TVS_Arm.Bind(Armed)), _TVS_Collect.Bind(Box))
	Fetch.Start()
	AssertEqual(1, Box.Calls, "done once, at once")
	Values := Box.Values
	AssertEqual("copied", Values[HsTplProviderKey("clipboard")]["value"], "a value")
	AssertEqual(1, Calls["clipboard"], "a source named twice is read once")
	AssertEqual("unavailable", Values[HsTplProviderKey("title")]["reason"], "a reason outside the vocabulary")
	AssertEqual("unavailable", Values[HsTplProviderKey("user")]["reason"], "a value that is no text")
	AssertEqual("unavailable", Values[HsTplProviderKey("host")]["reason"], "a source that raises")
	AssertEqual("not_found", Values[HsTplProviderKey("pi", "iban")]["reason"], "a reason of the vocabulary")
	Armed[1].Call()
	AssertEqual(1, Box.Calls, "the deadline after the end changes nothing")
}
Test("hotstring template providers: answers are normalised to the contract (template-providers)",
	_TVS_SynchronousSources)

_TVS_DeadlineCancels() {
	Kept := []
	Armed := []
	Box := {Values: 0, Calls: 0}
	Ports := Map("selection", _TVS_Keep.Bind(Kept), "clipboard", _TVS_Answer.Bind(Map("value", "x")))
	Fetch := HsTplFetch([_TVS_Requirement("selection"), _TVS_Requirement("clipboard")],
		Map("deadline_ms", 1500, "ports", Ports, "arm", _TVS_Arm.Bind(Armed)), _TVS_Collect.Bind(Box))
	Fetch.Start()
	AssertEqual(0, Box.Calls, "an asynchronous source is waited for")
	AssertEqual(1, Armed.Length, "under one deadline")
	Armed[1].Call()
	AssertEqual(1, Box.Calls, "the deadline ends the fetch")
	AssertEqual("cancelled", Box.Values[HsTplProviderKey("selection")]["reason"], "the pending source is cancelled")
	AssertEqual("cancelled", Box.Values[HsTplProviderKey("clipboard")]["reason"], "and so is every later one")
	Kept[1].Call(Map("value", "late"))
	AssertEqual(1, Box.Calls, "a late answer is ignored")
	AssertEqual("cancelled", Box.Values[HsTplProviderKey("selection")]["reason"], "and changes nothing")
}
Test("hotstring template providers: the one deadline cancels what has not answered (template-providers)",
	_TVS_DeadlineCancels)

_TVS_AsyncOrder() {
	Kept := []
	Box := {Values: 0, Calls: 0}
	Ports := Map("url", _TVS_Keep.Bind(Kept), "title", _TVS_Answer.Bind(Map("value", "Page")))
	Fetch := HsTplFetch([_TVS_Requirement("url"), _TVS_Requirement("title")],
		Map("deadline_ms", 1500, "ports", Ports, "arm", _TVS_Arm.Bind([])), _TVS_Collect.Bind(Box))
	Fetch.Start()
	Kept[1].Call(Map("reason", "no_browser_url"))
	AssertEqual(1, Box.Calls, "the fetch goes on after an asynchronous answer")
	AssertEqual("no_browser_url", Box.Values[HsTplProviderKey("url")]["reason"], "the reason is kept")
	AssertEqual("Page", Box.Values[HsTplProviderKey("title")]["value"], "and the next source is read")
}
Test("hotstring template providers: an asynchronous answer resumes the fetch (template-providers)", _TVS_AsyncOrder)





; ====================================
; ====================================
; ======= 2/ The personal file =======
; ====================================
; ====================================

_TVS_RealPath(Links, Path) {
	return Links.Has(Path) ? Links[Path] : Map("reason", "not_found")
}

_TVS_Read(Contents, Path, MaxBytes) {
	return Contents.Get(Path, false)
}

_TVS_PersonalFile() {
	Links := Map("C:\P", Map("path", "C:\Real\P"),
		"C:\P\notes\a.txt", Map("path", "C:\Real\P\notes\a.txt"),
		"C:\P\out.txt", Map("path", "C:\Elsewhere\secret.txt"),
		"C:\P\big.txt", Map("path", "C:\Real\P\big.txt"))
	Contents := Map("C:\Real\P\notes\a.txt", "hello")
	Real := _TVS_RealPath.Bind(Links)
	Read := _TVS_Read.Bind(Contents)
	AssertEqual("hello", HsTplPersonalFile("C:\P", "notes/a.txt", 100, Real, Read)["value"], "a file below the folder")
	AssertEqual("unavailable", HsTplPersonalFile("C:\P", "out.txt", 100, Real, Read)["reason"],
		"a link that leads out of the folder is refused")
	AssertEqual("not_found", HsTplPersonalFile("C:\P", "none.txt", 100, Real, Read)["reason"], "a missing file")
	AssertEqual("unavailable", HsTplPersonalFile("C:\P", "big.txt", 100, Real, Read)["reason"],
		"a file the bounded reader refuses (too big, not UTF-8)")
	AssertEqual("unavailable", HsTplPersonalFile("C:\None", "a.txt", 100, Real, Read)["reason"],
		"no personal folder")
	; A sibling folder whose name starts like the personal one is outside it.
	Links["C:\P\x.txt"] := Map("path", "C:\Real\P2\x.txt")
	AssertEqual("unavailable", HsTplPersonalFile("C:\P", "x.txt", 100, Real, Read)["reason"], "a prefix is no parent")
}
Test("hotstring template providers: a file is read below the personal folder only (template-providers)",
	_TVS_PersonalFile)

_TVS_RealPathAdapter() {
	Folder := A_Temp . "\ergopti_template_real_" . ProcessExist()
	DirCreate(Folder)
	FileOpen(Folder . "\a.txt", "w", "UTF-8-RAW").Write("x")
	Real := HsTplDesktopRealPath(Folder . "\a.txt")
	AssertTrue(Real.Has("path") && SubStr(Real["path"], -6) = "\a.txt", "an existing file has a real path")
	AssertEqual("not_found", HsTplDesktopRealPath(Folder . "\missing.txt")["reason"], "a missing file is not_found")
}
Test("hotstring template providers: the real path adapter resolves a file and says when it is missing (template-providers)",
	_TVS_RealPathAdapter)





; =====================================
; =====================================
; ======= 3/ The system sources =======
; =====================================
; =====================================

; A system answer in the contract's shape: text, or a reason of the vocabulary.
_TVS_AssertShape(Result, What) {
	Vocabulary := HsTplSharedRegistry().ProviderReason
	AssertTrue((Result is Map) && ((Result.Has("value") && Result["value"] is String)
		|| (Result.Has("reason") && Vocabulary.Has(Result["reason"]))), What . " answers in the contract's shape")
}

_TVS_SystemSources() {
	Battery := HsTplDesktopBattery()
	_TVS_AssertShape(Battery, "the battery")
	if Battery.Has("value")
		AssertTrue(RegExMatch(Battery["value"], "^(100|[1-9]?[0-9])$") > 0, "an integer percent")
	Locale := HsTplDesktopLocale()
	_TVS_AssertShape(Locale, "the locale")
	if Locale.Has("value")
		AssertTrue(RegExMatch(Locale["value"], "^[a-z]{2,3}(-[A-Za-z0-9]+)*$") > 0, "a BCP 47 tag")
	_TVS_AssertShape(HsTplDesktopClipboardHistory(1, A_TickCount + 1500, 15), "the clipboard history")
	Uuid := HsTplDesktopUuid()
	AssertTrue(RegExMatch(Uuid, "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$") > 0,
		"a lowercase version 4 UUID")
	AssertTrue(Uuid != HsTplDesktopUuid(), "a new one each time")
}
Test("hotstring template providers: the Windows system sources answer in the contract's shape (template-providers)",
	_TVS_SystemSources)

_TVS_DriverLanguage() {
	Compiled := HsTplAdmitEntry("{date:full}", 1, false)
	for Code, Expected in Map("fr", "dimanche 6 décembre 2026", "de", "Sonntag, 6. Dezember 2026",
			"en", "Sunday, December 6, 2026") {
		Env := {Os: "windows", Now: Map("year", 2026, "month", 12, "day", 6, "hour", 0, "min", 0, "sec", 0),
			Timestamp: 0, Lang: Code, Provider: HsTplValuesProvider(Map())}
		Result := HsTplRender(HsTplSharedRegistry(), Compiled, Env)
		AssertEqual(Expected, Result["ops"][1]["text"], "the date in " . Code)
	}
	; The port hands the driver's own language, one the registry has dates for.
	AssertTrue(HsTplSharedRegistry().Data["locales"].Has(HsTplDefaultPorts()["language"].Call()),
		"the driver language has dates and numbers")
}
Test("hotstring template providers: the dates follow the driver language (template-providers)",
	_TVS_DriverLanguage)

_TVS_SecureRandom() {
	Seen := Map()
	Loop 400
		Seen[CryptoRandomInteger(3, 6)] := true
	AssertEqual(4, Seen.Count, "every value of the range is drawn, and no other")
	for Value in Seen
		AssertTrue(Value >= 3 && Value <= 6, "a draw stays in its range")
	AssertEqual(7, CryptoRandomInteger(7, 7), "a range of one value")
	AssertThrows(() => CryptoRandomInteger(2, 1), "an empty range is a bug of the caller")
}
Test("hotstring template providers: the password generator draws inside its range (template-providers)",
	_TVS_SecureRandom)

_TVS_DefaultSourcesCoverTheContract() {
	Sources := HsTplDefaultSources()
	for Name in ["clipboard", "selection", "url", "title", "app", "user", "host", "locale", "lang", "battery",
			"clipboard_history", "pi", "file"]
		AssertTrue(Sources.Has(Name) && HasMethod(Sources[Name]), "a source for " . Name)
	AssertEqual(13, Sources.Count, "and nothing else")
}
Test("hotstring template providers: every provider of the contract has a Windows source (template-providers)",
	_TVS_DefaultSourcesCoverTheContract)
