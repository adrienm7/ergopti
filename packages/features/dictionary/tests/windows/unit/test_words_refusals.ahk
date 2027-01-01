; tests/unit/dictionary/test_words_refusals.ahk

; ==============================================================================
; MODULE: Words That Do Not Come, an Engine That Does Not Start
; DESCRIPTION:
; dictionary/engine/word_files.ahk, words.ahk and words_host.ahk where a file, a
; program or a pipe refuses: what is told, what is kept, what is asked again. The
; owner and its host are those of test_words.ahk, the pipe that of
; test_words_host.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The files ==========
; ===============================
; ===============================

; Runs Body(Files, French, Asked, Arrived) with French asked for, its download answered by the test.
_WRT_Files(Body) {
	Check(Dir) {
		Asked := [], Arrived := []
		French := _WDT_Offer("fr", "les mots")
		Files := WordFiles(Dir, [French], (Code) => Arrived.Push(Code),
			(Url, Path, Bytes, OnDone) => Asked.Push({ Path: Path, OnDone: OnDone }), (Fn) => 0)
		Body.Call(Files, French, Asked, Arrived)
	}
	_WDT_InFolder(Check)
}

; Opens a file so that nobody else may delete or rename it, runs Body, then lets it go.
_WRT_Held(Path, Body) {
	Held := FileOpen(Path, "r-d", "UTF-8-RAW")
	try Body.Call()
	finally Held.Close()
}

; Lets the timers run until Done answers true.
_WRT_Until(Done) {
	Wait() {
		Started := A_TickCount
		while !Done.Call() && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(1)
	}
	TestTimersAwait(Wait)
}

TestWordFiles_AFileOfAnotherSize() {
	Check(Files, French, Asked, Arrived) {
		Files.Sync(["fr"])
		FileAppend("les", Asked[1].Path, "UTF-8-RAW")
		Log := _DCL_Log(() => Asked[1].OnDone.Call(true))
		AssertContains(Log, "the file is not " . French.Bytes . " bytes")
		AssertEqual("", _WDT_Names(Files.Dir), "a file cut short is not kept")
		AssertTrue(Files.Failed("fr"))
	}
	_WRT_Files(Check)
}
Test("word files: a file of another size is told and not kept (windows-words)", TestWordFiles_AFileOfAnotherSize)

TestWordFiles_HeldByAnotherProgram() {
	Check(Files, French, Asked, Arrived) {
		Earlier := "words-fr-0123456789abcdef.gz"
		FileAppend("avant", Files.Dir . "\" . Earlier, "UTF-8-RAW")
		Files.Sync(["fr"])
		FileAppend(French.Text, Asked[1].Path, "UTF-8-RAW")
		Log := ""
		_WRT_Held(Asked[1].Path, () => Log := _DCL_Log(() => Asked[1].OnDone.Call(true)))
		AssertContains(Log, "it could not be renamed")
		AssertContains(Log, "What is left of a download could not be deleted: " . French.Name . WORD_FILES_PART)
		AssertEqual(0, Arrived.Length, "words that are not in place are not announced")
		AssertEqual(Earlier, Files.Stored("fr"), "the earlier words stay in use")
		FileDelete(Asked[1].Path)
		Files.Sync(["fr"])
		FileAppend(French.Text, Asked[2].Path, "UTF-8-RAW")
		_WRT_Held(Files.Dir . "\" . Earlier, () => Log := _DCL_Log(() => Asked[2].OnDone.Call(true)))
		AssertContains(Log, "The earlier words " . Earlier . " could not be deleted.")
		AssertEqual(French.Name, Files.Stored("fr"), "the new words are used all the same")
	}
	_WRT_Files(Check)
}
Test("word files: a file another program holds is told, and the words in place stay (windows-words)",
	TestWordFiles_HeldByAnotherProgram)

TestWordFiles_ADownloadThatDoesNotStart() {
	Check(Dir) {
		Laters := []
		Refuse(*) {
			throw Error("the download was not admitted")
		}
		Files := WordFiles(Dir, [_WDT_Offer("fr", "les mots")], (Code) => 0, Refuse, (Fn) => Laters.Push(Fn))
		Log := _DCL_Log(() => Files.Sync(["fr"]))
		AssertContains(Log, "the download was not admitted")
		AssertEqual(1, Laters.Length, "it is asked for again later")
		AssertTrue(Files.Failed("fr"))
	}
	_WDT_InFolder(Check)
}
Test("word files: a download that does not start is asked for again later (windows-words)",
	TestWordFiles_ADownloadThatDoesNotStart)

TestWordFiles_TheTransferIsFollowed() {
	Told := [], Turns := 0
	Request := { Status: 200, WaitForResponse: (*) => (Turns += 1) > 1 }
	_WordFiles_Follow(Request, (Answer*) => Told.Push(Answer))
	AssertEqual(0, Told.Length, "a transfer in progress says nothing")
	_WRT_Until(() => Told.Length > 0)
	AssertEqual(1, Told.Length, "told once, when it is over")
	AssertTrue(Told[1][1])
}
Test("word files: a transfer is asked again until it is over (windows-words)", TestWordFiles_TheTransferIsFollowed)

TestWordFiles_WhatTheClientIsAsked() {
	Calls := [], Sent := true
	; A request that writes down what it is asked.
	Note(Name) => (Self, Args*) => Calls.Push(Name . " " . _DT_Text(Args))
	Make() {
		Request := { Status: 200, SetManagedRouting: (Self, Settings, IsAdmitted) => Calls.Push("routing " . IsAdmitted.Call()), SetDeadline: (*) => 0, WaitForResponse: (*) => true,
			Send: (*) => Sent }
		for Name in ["Open", "SetTimeouts", "SetOutputFile", "SetMaxResponseBytes"]
			Request.DefineProp(Name, { Call: Note(Name) })
		return Request
	}
	Told := []
	Limit := TimingsGet("adapters", "word_files_timeout_ms")
	WordFiles_Fetch("https://words.test/fr", "C:\words.part", 100, (Answer*) => Told.Push(Answer), Make)
	AssertEqual("routing 1`nOpen GET,https://words.test/fr,1`nSetTimeouts 0," . Limit . ",0," . Limit
		. "`nSetOutputFile C:\words.part`nSetMaxResponseBytes 100", _WDT_Lines(Calls),
		"off the keyboard thread, into its own file, and no more bytes than the release says")
	AssertTrue(Told[1][1])
	Sent := false
	AssertThrows(() => WordFiles_Fetch("https://words.test/fr", "C:\words.part", 100, (*) => 0, Make),
		"a request that is not admitted is told at once")
}
Test("word files: a download is bounded in time and in size (windows-words)", TestWordFiles_WhatTheClientIsAsked)

TestWordFiles_NoAnswer() {
	; A request that never left, as when the computer is offline.
	Request := CurlAsyncRequest(), Told := 0
	Request.ManagedTransport := true
	Request.DefineProp("WaitForResponse", { Call: (*) => true })
	_WordFiles_Follow(Request, (Answer*) => Told := Answer)
	AssertEqual("0,no answer,0,0", _DT_Text(Told), "what is not known to be offline is not said to be")
	Asked := 0
	Read(Http, IsCurrent) => (Asked := Http == Request && IsCurrent.Call(), Map())
	_HUI_With([[ManagedNetworkFailureWindows_FromTransport, Read], [ManagedNetworkFailureWindows_Kind, (*) => "offline"]],
		() => _WordFiles_Follow(Request, (Answer*) => Told := Answer))
	AssertTrue(Asked, "its own failure is read, whatever changed since")
	AssertEqual("0,no answer,1,0", _DT_Text(Told), "the menu can say that the computer is offline")
}
Test("word files: a transfer without an answer is told, and why (windows-words)", TestWordFiles_NoAnswer)

TestWordFiles_Later() {
	Ran := 0, Fn := (*) => Ran += 1
	WordFiles_Later(Fn)
	try AssertTrue(TimerCancelNextTick(Fn), "a retry waits for its delay")
	finally TimerCancelNextTick(Fn)
	AssertEqual(0, Ran)
}
Test("word files: a failed download is asked for again after a delay (windows-words)", TestWordFiles_Later)





; ================================
; ================================
; ======= 2/ The engine ==========
; ================================
; ================================

TestWords_AComputerWithoutTheEngine() {
	Check(Trial) {
		Trial.Owner.Ports.HostFn := (*) => "tool.json is absent"
		Log := _DCL_Log(() => Trial.Owner.Follow(["fr"], [[]]))
		AssertContains(Log, "The word engine stays off: tool.json is absent.")
		AssertEqual("fr", _WDT_Lines(Trial.Owner.Waiting().Missing), "its words will not come: the menu says so")
		AssertEqual(0, Trial.Laters.Length, "a program this build does not ship is not looked for again")
		AssertFalse(Trial.Owner.IsReady())
	}
	_WDT_Owner(Check)
}
Test("words: a computer without the engine says that no words come (windows-words)",
	TestWords_AComputerWithoutTheEngine)

TestWords_AnEngineThatDoesNotStart() {
	Check(Trial) {
		Start := Trial.Owner.Ports.HostFn
		Refuse(*) {
			throw Error("no memory")
		}
		Trial.Owner.Ports.HostFn := Refuse
		Log := _DCL_Log(() => Trial.Owner.Follow(["fr"], [[]]))
		AssertContains(Log, "The word engine was not started: no memory.")
		AssertEqual(1, Trial.Laters.Length, "it is started again later")
		Trial.Owner.Ports.HostFn := Start
		Trial.Owner.Follow(["fr"], [[]])
		AssertEqual(1, Trial.Started, "a change of the settings starts it before")
		Trial.Laters[1].Call()
		AssertEqual(1, Trial.Started, "the start planned finds it running")
	}
	_WDT_Owner(Check)
}
Test("words: an engine that does not start is started again later (windows-words)", TestWords_AnEngineThatDoesNotStart)

TestWords_OneStartPlanned() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Log := _DCL_Log(() => (Trial.Owner._HostFailed("its pipe closed"), Trial.Owner._HostFailed("again")))
		AssertContains(Log, "The word engine stopped: its pipe closed.")
		AssertEqual(1, Trial.Laters.Length, "however many times it fails, one new start is planned")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: an engine that fails again before its new start plans no other (windows-words)", TestWords_OneStartPlanned)

TestWords_ChangesWhileTheEngineOpens() {
	Check(Trial) {
		Trial.Owner.Follow(["fr"], [[]])
		Trial.Owner.Follow(["en"], [[]])
		AssertEqual(3, Trial.Asked.Length, "nothing is asked for a language before the files are known")
		_WDT_Answer(Trial, "open|||charset.txt|context.toml")
		_WDT_Answer(Trial, "keyboard|azerty|word_keyboards.json")
		_WDT_Answer(Trial, "offers|1.2.3|word_downloads.json", "ok", _WDT_Offers(Trial))
		_WDT_Answer(Trial, "languages|en|")
		_WDT_Answer(Trial, "load-packed|en|" . Trial.English.Name)
		AssertTrue(Trial.Owner.IsReady(), "the last choice is the one followed")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.English))
}
Test("words: a choice made while the engine opens is followed once it is open (windows-words)",
	TestWords_ChangesWhileTheEngineOpens)

TestWords_OneLoadAtATime() {
	Check(Trial) {
		Trial.Owner.Follow(["fr"], [[]])
		_WDT_Answer(Trial, "open|||charset.txt|context.toml")
		_WDT_Answer(Trial, "keyboard|azerty|word_keyboards.json")
		_WDT_Answer(Trial, "offers|1.2.3|word_downloads.json", "ok", _WDT_Offers(Trial))
		_WDT_Answer(Trial, "languages|fr|")
		Trial.Owner.Follow(["fr"], [["sv"]])
		AssertEqual("load-packed|fr|" . Trial.French.Name . "`nlanguages|fr|sv", _WDT_Lines(Trial.Asked),
			"words that load already are not asked twice")
		Log := _DCL_Log(() => _WDT_Answer(Trial, "load-packed|fr|" . Trial.French.Name, "refused", ["cut"]))
		AssertContains(Log, "The words of fr were not loaded.")
		AssertEqual("languages|fr|sv", _WDT_Lines(Trial.Asked), "the same file is not asked again: it would fail again")
		AssertFalse(Trial.Owner.IsReady())
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: words load one language at a time, and a file refused is not asked twice (windows-words)",
	TestWords_OneLoadAtATime)

TestWords_AFolderThatCannotBeRead() {
	Check(Trial) {
		_WDT_Ready(Trial)
		Refuse(*) {
			throw Error("the folder is refused")
		}
		Trial.Owner.Files.DefineProp("Sync", { Call: Refuse })
		Log := _DCL_Log(() => Trial.Owner.Follow(["fr"], [[]]))
		AssertContains(Log, "The words of the languages written could not be followed: the folder is refused.")
		AssertTrue(Trial.Owner.IsReady(), "the words loaded still answer")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: a folder that cannot be read is told, and the words loaded still answer (windows-words)",
	TestWords_AFolderThatCannotBeRead)





; ===================================
; ===================================
; ======= 3/ This computer ==========
; ===================================
; ===================================

TestWords_TheHostThisBuildShips() {
	Check(Dir) {
		Why := _WordsOwner_StartHost(Dir, ["shared"], (*) => 0)
		AssertContains(Why, "is absent", "a build without the program says which file is missing")
		Program := Dir . "\" . Identifiers.WindowsVendor.LUA_HOST_EXE
		FileAppend("no program", Program, "UTF-8-RAW")
		FileAppend('{"exe_sha256":"' . CryptoSha256Bytes(FSReadBytesStrict(Program)) . '"}',
			Dir . "\" . Identifiers.WindowsVendor.LUA_HOST_IDENTITY)
		AssertThrows(() => _WordsOwner_StartHost(Dir, ["shared"], (*) => 0), "a verified file that is no program does not start")
	}
	_WDT_InFolder(Check)
}
Test("words: the host is the verified program of this build (windows-words)", TestWords_TheHostThisBuildShips)

TestWords_TheKeysOfTheSystem() {
	Now := _WordsOwner_Keyboard()
	AssertTrue(Now.Id != "" || Now.Hkl != 0, "the layout in use is always known: the driver's, or the system's")
	Hkl := KS_ResolveKeyboardLayout()
	Typed := _WordsOwner_SystemKeys(Hkl)
	Assert(Typed.Count > 26, "a layout types its letters, its digits and its signs")
	AssertFalse(Typed.Has(WORDS_SPACE_CODE), "the space is told apart")
	for Code, Letter in Typed
		AssertEqual(1, _TextCodepointLength(Letter), Code . " types one character")
}
Test("words: the keys of the system's layout are read without pressing them (words-computers-menus)",
	TestWords_TheKeysOfTheSystem)
TestWords_TheLayoutTheDriverTypes() {
	Selected := "", Ours := true
	Now() => _HUI_With([[IsCategoryGated, (Category) => Category == "Layout"], [KeylayoutEmulation_SelectedId, () => Selected],
		[ErgoptiLayout_LayoutIsSelected, () => Ours], [KS_ResolveKeyboardLayout, () => 77]], _WordsOwner_Keyboard)
	AssertEqual("ergopti 0", Now().Id . " " . Now().Hkl, "both built-in variants have the same letters")
	Selected := "bepo"
	AssertEqual("bepo 0", Now().Id . " " . Now().Hkl)
	Selected := "", Ours := false
	AssertEqual(" 77", Now().Id . " " . Now().Hkl, "none typed by the driver: the system's own")
}
Test("words: the keys are those of the layout the driver types (words-computers-menus)", TestWords_TheLayoutTheDriverTypes)

TestWords_TheMenuFollowsTheWords() {
	global _SharedDir
	Data := _SharedDir . "\dictionary\data"
	Owner := WordsOwner_ForDriver(Data, ParseTomlFile(Data . "\constants.toml")["words.files"]), Stale := []
	_HUI_With([[MenuDeferred_Stale, (Id) => Stale.Push(Id)]], () => Owner.Ports.ChangedFn.Call())
	AssertEqual("hotstrings_menu", _DT_Text(Stale), "the menu that shows the words is drawn again")
}
Test("words: the menu is drawn again when the words change (words-computers-menus)", TestWords_TheMenuFollowsTheWords)

TestWords_TheStatisticsOfThisComputer() {
	Check(Trial) {
		global _ConfigDir
		_WDT_Ready(Trial)
		Folder := KL_MetricsDirFor(_ConfigDir), Timers := [], Read := []
		Reading := StatisticsWords_ForDriver(Trial.Owner, Map("days", 30, "quiet_ms", 0, "turn_s", 0.05, "refresh_s", 600))
		Turn() => Timers.RemoveAt(1).Call()
		Work() {
			Reading.Follow(true)
			Turn()
			_WDT_Answer(Trial, "counted-days|2026-01-02", "ok", ["2026-01-02"])
			Turn()
			AssertEqual("counted-day|2026-01-02|bonjour|3", _WDT_Lines(Trial.Asked), "the engine is told what was counted")
			MetricsShortcuts.enabled := false
			AssertFalse(Reading.Check(), "statistics turned off are not read")
		}
		Enabled := MetricsShortcuts.enabled
		MetricsShortcuts.enabled := true
		try _HUI_With([[KLR_WordDays, (Dir, Count) => (Read.Push(Dir . " " . Count), ["2026-01-02"])],
			[KLR_DayWords, (Dir, Day) => (Read.Push(Dir . " " . Day), [{ Token: "bonjour", Count: 3 }])],
			[TimerArmOneShotMs, (Fn, Ms) => Timers.Push(Fn)]], Work)
		finally MetricsShortcuts.enabled := Enabled
		AssertEqual(Folder . " 30," . Folder . " 2026-01-02", _DT_Text(Read), "from the folder of the statistics")
	}
	_WDT_Owner(Check, , (Trial) => _WDT_Store(Trial, Trial.French))
}
Test("words: the statistics of this computer reach the word engine (statistics-words)", TestWords_TheStatisticsOfThisComputer)





; ==============================
; ==============================
; ======= 4/ The pipe ==========
; ==============================
; ==============================

TestWordsHost_AProgramThatDoesNotStart() {
	Spawn(*) => { start: (*) => false, terminate: (*) => true, processId: (*) => 0 }
	AssertThrows(() => WordsHost("C:\vendor\lua_host.exe", [], (*) => 0, Spawn), "its owner is told at once")
}
Test("words host: a program that does not start is told at once (windows-words)", TestWordsHost_AProgramThatDoesNotStart)

TestWordsHost_AsksOnAnOpenPipe() {
	Check(Host, Server, State) {
		Host._Poll()
		Host.Ask(["keep", "mot"], (*) => 0)
		AssertEqual("keep`tmot`n", Server.Read(), "a pipe that is open takes the request at once")
	}
	_WHT_With(Check)
	Waits(Host, Server, State) {
		Host.Ask(["keep", "mot"], (*) => 0)
		Started := A_TickCount
		Host.AnswerWithin(3, () => false)
		AssertEqual(0, State.Failures.Length, "a host that has not opened its pipe yet is waited for")
		Assert(A_TickCount - Started >= 3, "for as long as the key may wait")
		Host.Close()
		Host._Poll()
		AssertEqual(0, State.Failures.Length, "a turn that comes after the end does nothing")
	}
	_WHT_With(Waits, , false)
}
Test("words host: a request leaves at once on an open pipe, and waits for one (windows-words)",
	TestWordsHost_AsksOnAnOpenPipe)

TestWordsHost_AFullPipe() {
	Check(Host, Server, State) {
		; Together, more than the pipe holds.
		Expected := ""
		loop 100 {
			Text := Format("{:01000}", A_Index)
			Host.Ask(["learn", Text], (*) => 0)
			Expected .= "learn`t" . Text . "`n"
		}
		Host._Poll()
		Assert(Host.Outgoing.Length > 0, "what the pipe cannot take waits, and the keyboard does not")
		Got := Server.Read()
		loop 10 {
			Host._Poll()
			Got .= Server.Read()
		}
		AssertEqual(StrLen(Expected), StrLen(Got), "nothing is lost")
		AssertTrue(Expected == Got, "the requests arrive whole, in order")
		AssertEqual(0, State.Failures.Length)
	}
	_WHT_With(Check)
}
Test("words host: requests the pipe cannot take leave later, in order (windows-words)", TestWordsHost_AFullPipe)

TestWordsHost_AnAnswerThatEndsIt() {
	Check(Host, Server, State) {
		Heard := []
		Host.Ask(["learn", "a"], (*) => Host.Close())
		Host.Ask(["learn", "b"], (Answer) => Heard.Push(Answer.Kind))
		Host._Poll()
		Server.Answer("ok`nok`n")
		Host._Poll()
		AssertEqual(0, Heard.Length, "nothing more is heard from a host that was closed")
		AssertEqual(0, State.Failures.Length)
	}
	_WHT_With(Check)
}
Test("words host: an answer may end the host (windows-words)", TestWordsHost_AnAnswerThatEndsIt)

; Runs a turn of the host while one native call is refused, and checks that this alone ended it.
_WRT_PipeRefuses(Why, Native, Refusal, Prepare := 0) {
	Check(Host, Server, State) {
		if Prepare
			Prepare.Call(Host, Server)
		AssertEqual(0, State.Failures.Length, Why . ": the host ran until then")
		_CNF_Native(Native, (*) => (A_LastError := 5, Refusal), () => Host._Poll())
		AssertEqual("1 1", State.Failures.Length . " " . State.Ended, Why . ": the owner is told once, and the program ended")
		Host._Poll()
		AssertEqual(1, State.Failures.Length, Why . ": nothing more comes from it")
	}
	_WHT_With(Check)
}

TestWordsHost_WindowsRefusesThePipe() {
	Open(Host, Server) => (Host.Ask(["learn", "a"], (*) => 0), Host._Poll())
	Asked(Host, Server) => (Host._Poll(), Host.Outgoing.Push({ Bytes: Buffer(1, 10), Size: 1, At: 0 }))
	Answered(Host, Server) => (Open(Host, Server), Server.Answer("ok`n"))
	_WRT_PipeRefuses("the pipe may not be opened", "CreateFileW", -1)
	_WRT_PipeRefuses("nobody can say who serves it", "GetNamedPipeServerProcessId", 0)
	_WRT_PipeRefuses("it would make the keyboard wait", "SetNamedPipeHandleState", 0)
	_WRT_PipeRefuses("it takes nothing more", "WriteFile", 0, Asked)
	_WRT_PipeRefuses("nobody can say what came", "PeekNamedPipe", 0, Open)
	_WRT_PipeRefuses("what came cannot be read", "ReadFile", 0, Answered)
	AssertThrows(() => _CNF_Native("CoCreateGuid", (*) => -2147467259, _WordsHost_Unique), "a pipe without a name of its own is not opened")
}
Test("words host: a pipe that Windows refuses ends the host, and its owner knows (windows-words)",
	TestWordsHost_WindowsRefusesThePipe)
