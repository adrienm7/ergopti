; tests/unit/core/lifecycle/engine/reload/test_take_over_calls.ahk

; ==============================================================================
; MODULE: Reload Take-Over Call Tests
; DESCRIPTION:
; What each call answers at each stage of a take-over, the write that makes one,
; and the offers and files a boot beside the previous driver keeps. The order of
; the owners is in test_take_over.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, "" when it returned.
_TOC_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

; Runs Body(State) on the process's own take-over, emptied, then puts it back.
_TOC_WithProcess(Body) {
	State := _ReloadTakeOverState(), Saved := State.Clone()
	SavedOffer := ReloadHandoverPrepared.Offer, SavedFiles := ReloadHandoverPrepared.Files
	for Key, Value in ReloadTakeOverNew()
		State[Key] := Value
	ReloadHandoverPrepared.Offer := 0, ReloadHandoverPrepared.Files := []
	try Body.Call(State)
	finally {
		for Key, Value in Saved
			State[Key] := Value
		ReloadHandoverPrepared.Offer := SavedOffer, ReloadHandoverPrepared.Files := SavedFiles
	}
}

_TOC_EachStageAnswers() {
	State := ReloadTakeOverNew(), Seen := []
	AssertEqual("preparing", State["stage"])
	AssertEqual("", State["reason"])
	AssertEqual(0, ReloadTakeOver_IsDone(State))
	AssertEqual(0, ReloadTakeOver_HasOnlyKeys(State))
	ReloadTakeOver_Prepare((Reason) => Seen.Push(State["stage"] . " " . Reason . " " . State["reason"]), State)
	ReloadTakeOver_Own(() => Seen.Push(State["stage"]), State)
	AssertEqual(1, ReloadTakeOver_Keys("ready", State))
	AssertEqual("asking ready ready", Seen[1], "the reason is known while the previous driver is asked")
	AssertEqual("keys", State["stage"])
	AssertEqual(1, ReloadTakeOver_HasOnlyKeys(State))
	AssertEqual(0, ReloadTakeOver_IsDone(State))
	AssertEqual("The boot has already taken over: it cannot be prepared.",
		_TOC_Thrown(() => ReloadTakeOver_Prepare((*) => 0, State)))
	AssertEqual(1, ReloadTakeOver("later", State))
	AssertEqual("taking", Seen[2], "an owner starts during the take-over")
	AssertEqual("ready", State["reason"], "the first reason is kept")
	AssertEqual("done", State["stage"])
	AssertEqual(1, ReloadTakeOver_IsDone(State))
	AssertEqual(0, ReloadTakeOver_HasOnlyKeys(State))
	AssertEqual(0, State["owners"].Length)
	AssertEqual(0, ReloadTakeOver_Keys("again", State))
	AssertEqual(0, ReloadTakeOver("again", State))
}
Test("reload take-over: each stage has its own answers (reload-take-over-calls)", _TOC_EachStageAnswers)

_TOC_AWriteTakesOver(State) {
	Started := []
	ReloadTakeOver_Own(() => Started.Push("mutex"))
	AssertEqual(0, Started.Length)
	ReloadTakeOver_BeforeWrite("C:\config.toml")
	AssertEqual("a write to C:\config.toml", State["reason"], "the log names the file that ended the preparation")
	AssertEqual(1, Started.Length)
	AssertEqual(1, ReloadTakeOver_IsDone())
	ReloadTakeOver_BeforeWrite("C:\other.toml")
	AssertEqual("a write to C:\config.toml", State["reason"])
}
Test("reload take-over: the first write ends the preparation (reload-take-over-calls)",
	() => _TOC_WithProcess(_TOC_AWriteTakesOver))

_TOC_OnlyAPreparedBootKeepsFiles(State) {
	Dir := A_Temp . "\lifecycle_handover_files_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir . "\config\metrics"), DirCreate(Dir . "\config\logs"), DirCreate(Dir . "\config\autohotkey")
	Loop Files, Dir, "D"
		Dir := A_LoopFileFullPath
	try {
		for Name in ["\paths.toml", "\config\config.toml", "\config\metrics\data.sql", "\config\logs\driver.log"]
			FileAppend("x", Dir . Name, "UTF-8-RAW")
		ReloadHandover_KeepLocator(Dir . "\paths.toml")
		ReloadHandover_KeepFiles(Dir . "\config\", Dir . "\config\logs\")
		AssertEqual(0, ReloadHandoverPrepared.Files.Length, "an ordinary boot copies nothing")
		ReloadHandoverPrepared.Offer := Map("pid", 1)
		ReloadHandover_KeepLocator(Dir . "\paths.toml")
		AssertEqual(1, ReloadHandoverPrepared.Files.Length)
		AssertTrue(ReloadHandoverPrepared.Files[1].Copies.Has(Dir . "\paths.toml"))
		ReloadHandover_KeepFiles(Dir . "\config\", Dir . "\config\logs\")
		AssertEqual(3, ReloadHandoverPrepared.Files.Length)
		AssertTrue(ReloadHandoverPrepared.Files[2].Copies.Has(Dir . "\config\autohotkey\personal_shortcuts.ahk"),
			"a file AutoHotkey reads by itself is kept, even absent")
		Folder := ReloadHandoverPrepared.Files[3]
		AssertEqual(1, Folder.Copies.Count, "the metrics and the logs go on changing: they are not compared")
		AssertTrue(Folder.Copies.Has(Dir . "\config\config.toml"))
		for Files in ReloadHandoverPrepared.Files
			AssertEqual("", Files.Change())
		AssertEqual("preparing", State["stage"], "keeping files takes nothing over")
		; A folder that cannot be read back is no preparation: the boot takes over at once.
		Held := FileOpen(Dir . "\config\config.toml", "rw-rwd")
		try ReloadHandover_KeepFiles(Dir . "\config\", Dir . "\config\logs\")
		finally Held.Close()
		AssertEqual("done", State["stage"])
		AssertEqual(1, InStr(State["reason"], "unreadable ("), State["reason"])
		AssertEqual(4, ReloadHandoverPrepared.Files.Length, "the refused folder is not kept")
	} finally DirDelete(Dir, true)
}
Test("reload hand-over: a prepared boot keeps the user's files before it reads them (reload-take-over-calls)",
	() => _TOC_WithProcess(_TOC_OnlyAPreparedBootKeepsFiles))

_TOC_AnOfferIsReadStrictly() {
	Prefix := "Local\" . Identifiers.App.NAME . "KeysReleased-"
	AssertEqual(Prefix, ReloadHandover_EventPrefix())
	Offer := ReloadHandover_Parse("1234567890|9223372036854775807|" . Prefix . "5-6")
	AssertEqual(1234567890, Offer["pid"])
	AssertEqual(9223372036854775807, Offer["hwnd"])
	AssertEqual(Prefix . "5-6", Offer["event"])
	AssertEqual(3, Offer.Count)
	for Broken in ["12345678901|2|" . Prefix . "5-6", "1|0|" . Prefix . "5-6", "1|02|" . Prefix . "5-6", "01|2|" . Prefix . "5-6",
			"1|2|" . Prefix . "5-", "1|2|" . Prefix . "-6", "1|2|" . StrLower(Prefix) . "5-6", "1|2|x" . Prefix . "5-6",
			"1|2|" . Prefix . "5-6 ", " 1|2|" . Prefix . "5-6"]
		AssertEqual(0, ReloadHandover_Parse(Broken), "no offer: " . Broken)
}
Test("reload hand-over: an offer names a process, a window and its own event (reload-take-over-calls)",
	_TOC_AnOfferIsReadStrictly)

_TOC_AnInheritedOfferIsTakenOnce(State) {
	Name := ReloadHandover_OfferEnv()
	AssertEqual("ERGOPTI_RELOAD_OFFER", Name)
	EnvSet(Name, "")
	AssertEqual(0, ReloadHandover_TakeInherited(), "an ordinary boot inherits nothing")
	EnvSet(Name, "not an offer")
	try {
		AssertEqual(0, ReloadHandover_TakeInherited(), "a text that is no offer prepares nothing")
		AssertEqual("", EnvGet(Name), "no child of this process inherits it again")
		AssertEqual(0, ReloadHandoverPrepared.Offer)
	} finally EnvSet(Name, "")
}
Test("reload hand-over: a boot takes the offer out of its environment (reload-take-over-calls)",
	() => _TOC_WithProcess(_TOC_AnInheritedOfferIsTakenOnce))

; Runs Body(Lines) with the log captured.
_TOC_Logged(Body) {
	global _LOGGER_DEDUP_KEY
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Lines)
	finally LoggerClearTestSink()
}

_TOC_AFallbackIsReportedOnce(Lines) {
	Name := ReloadHandover_FallbackEnv()
	AssertEqual("ERGOPTI_RELOAD_FALLBACK", Name)
	EnvSet(Name, "")
	ReloadHandover_ReportFallback()
	AssertEqual(0, Lines.Length, "an ordinary boot has nothing to explain")
	EnvSet(Name, "a changed file: C:\x.toml")
	try {
		ReloadHandover_ReportFallback()
		ReloadHandover_ReportFallback()
	} finally EnvSet(Name, "")
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "The prepared reload started again as an ordinary one: a changed file: C:\x.toml.")
}
Test("reload hand-over: the boot that replaces a prepared one says why, once (reload-take-over-calls)",
	() => _TOC_Logged(_TOC_AFallbackIsReportedOnce))

_TOC_AnOrdinaryReloadSaysWhy(Lines) {
	global _LOGGER_DEDUP_KEY
	AssertEqual("", ReloadHandover_Offer("bundle", false, true, (*) => 0))
	AssertEqual(0, Lines.Length, "the setting is off: nothing to explain")
	AssertEqual("", ReloadHandover_Offer("bundle", true, true, (*) => 1))
	AssertContains(Lines[1], "This reload replaces the driver without preparing the next one: the driver is paused.")
	AssertEqual("", ReloadHandover_Offer("bundle", true, false, (*) => 2))
	AssertContains(Lines[2], "This reload replaces the driver without preparing the next one: a configuration save could not be settled.")
	AssertEqual(2, Lines.Length)
}
Test("reload hand-over: a reload that is not prepared says why (reload-take-over-calls)",
	() => _TOC_Logged(_TOC_AnOrdinaryReloadSaysWhy))

_TOC_ASecondOfferReplacesTheFirst(Lines) {
	Saved := ReloadHandoverOffered.Event
	ReloadHandoverOffered.Event := 0
	try {
		First := ReloadHandover_Parse(ReloadHandover_Offer("bundle", true, false, (*) => 1))
		AssertTrue(ReloadHandoverOffered.Event != 0)
		; The name holds the tick: the next one makes another name.
		Tick := A_TickCount
		while A_TickCount == Tick
			Sleep(1)
		Second := ReloadHandover_Parse(ReloadHandover_Offer("bundle", true, false, (*) => 1))
		AssertFalse(First["event"] == Second["event"], "each reload has its own event")
		AssertEqual(0, PLC_OpenNamedEvent(First["event"]), "the event of the reload before is closed")
		Opened := PLC_OpenNamedEvent(Second["event"])
		AssertTrue(Opened != 0)
		PLC_CloseNativeHandle(Opened)
	} finally {
		PLC_CloseNativeHandle(ReloadHandoverOffered.Event)
		ReloadHandoverOffered.Event := Saved
	}
}
Test("reload hand-over: a second reload closes the first one's event (reload-take-over-calls)",
	() => _TOC_Logged(_TOC_ASecondOfferReplacesTheFirst))
