; tests/unit/dictionary/test_words_host.ahk

; ==============================================================================
; MODULE: Word Engine Host Client over a Real Pipe
; DESCRIPTION:
; dictionary/engine/words_host.ahk against a named pipe this test serves in the
; host's place, opened as lua_host.c opens it: the requests as they are
; written, the answers cut anywhere, their order, and what ends the host
; (another program on the pipe, a pipe that never opens, an answer that never
; comes, a server that leaves). The program itself is checked by
; test:word-engine-host.
; ==============================================================================

#Requires AutoHotkey v2.0

; The pipe a host would serve, for one client.
class _WHT_Server {
	__New(Path) {
		; Duplex, byte by byte, never waiting: the client and its server share this thread.
		this.Handle := DllCall("Kernel32\CreateNamedPipeW", "Str", Path, "UInt", 3, "UInt", 1, "UInt", 1,
			"UInt", 65536, "UInt", 65536, "UInt", 0, "Ptr", 0, "Ptr")
		if this.Handle == -1
			throw OSError(A_LastError)
	}

	; What the client wrote, "" for nothing.
	Read() {
		Bytes := Buffer(65536), Got := 0
		DllCall("Kernel32\ReadFile", "Ptr", this.Handle, "Ptr", Bytes, "UInt", Bytes.Size, "UInt*", &Got, "Ptr", 0)
		return Got ? StrGet(Bytes, Got, "UTF-8") : ""
	}

	; Writes Size bytes of Bytes from At.
	Send(Bytes, At, Size) {
		Written := 0
		DllCall("Kernel32\WriteFile", "Ptr", this.Handle, "Ptr", Bytes.Ptr + At, "UInt", Size, "UInt*", &Written, "Ptr", 0)
		AssertEqual(Size, Written, "the server writes its answer")
	}

	Answer(Text) {
		Bytes := Buffer(StrPut(Text, "UTF-8"))
		this.Send(Bytes, 0, StrPut(Text, Bytes, "UTF-8") - 1)
	}

	Leave() {
		if this.Handle != -1
			DllCall("Kernel32\CloseHandle", "Ptr", this.Handle)
		this.Handle := -1
	}
}

; Runs Body(Host, Server, State) with the poll turns run by hand; ServerPid is the process the task claims to be.
_WHT_With(Body, ServerPid := 0, Serve := true) {
	State := { Args: "", OnDone: 0, Failures: [], Ended: 0 }
	Spawn(Executable, Args, OnDone) {
		State.Executable := Executable, State.Args := Args, State.OnDone := OnDone
		return { start: (*) => true, terminate: (*) => (State.Ended += 1, true),
			processId: (*) => ServerPid ? ServerPid : DllCall("Kernel32\GetCurrentProcessId", "UInt") }
	}
	PreviousCritical := Critical("On")
	Server := 0
	Host := WordsHost("C:\vendor\lua_host.exe", ["shared", "data", "words"], (Why) => State.Failures.Push(Why), Spawn)
	try {
		if Serve
			Server := _WHT_Server(Host.PipePath)
		Body.Call(Host, Server, State)
	} finally {
		Host.Close()
		if Server
			Server.Leave()
		Critical(PreviousCritical)
	}
}

TestWordsHost_AsksAndHears() {
	Check(Host, Server, State) {
		AssertEqual("C:\vendor\lua_host.exe", State.Executable)
		AssertEqual("words,--pipe," . StrReplace(Host.PipePath, "\\.\pipe\") . ","
			. DllCall("Kernel32\GetCurrentProcessId", "UInt") . ",shared,data,words", _DT_Text(State.Args),
			"the host is told its use, the pipe, its only client and its folders")
		AssertTrue(RegExMatch(Host.PipePath, "D)^\\\\\.\\pipe\\words-[0-9a-f]{32}$"), "the pipe has a name drawn at random")
		Heard := []
		Hear(Answer) => Heard.Push(Answer.Kind . ":" . _DT_Text(Answer.Fields))
		Host.Ask(["correct", "normal", "un`tcafé\`n🙂"], Hear)
		Host.Ask(["suggest", "normal", "1", "bon"], Hear)
		AssertEqual("", Server.Read(), "nothing is written before the pipe is open")
		Host._Poll()
		AssertEqual("correct`tnormal`tun\tcafé\\\n🙂`nsuggest`tnormal`t1`tbon`n", Server.Read(),
			"each request is one line, its own signs escaped")
		Host._Poll()
		AssertEqual(0, Heard.Length, "nothing is heard before an answer")
		; The answers come in pieces, one of them inside an « é ».
		Text := "ok`tcafé\\t\t.`nnone`n"
		Bytes := Buffer(StrPut(Text, "UTF-8"))
		Size := StrPut(Text, Bytes, "UTF-8") - 1
		Server.Send(Bytes, 0, 7)
		Host._Poll()
		AssertEqual(0, Heard.Length, "half an answer is kept, not heard")
		Server.Send(Bytes, 7, Size - 7)
		Host._Poll()
		AssertEqual("ok:café\t`t.|none:", Heard[1] . "|" . Heard[2], "the answers come in the order asked")
		AssertEqual(0, State.Failures.Length)
	}
	_WHT_With(Check)
}
Test("words host: requests and answers cross the pipe in order, whatever their characters (windows-words)",
	TestWordsHost_AsksAndHears)

TestWordsHost_AnswersWithin() {
	Check(Host, Server, State) {
		Heard := []
		Host.Ask(["correct", "normal", "tres", "x"], (Answer) => Heard.Push(Answer.Kind))
		Host.AnswerWithin(0, () => Heard.Length > 0)
		AssertEqual(0, Heard.Length, "a wait that ends hears nothing")
		AssertEqual("correct`tnormal`ttres`tx`n", Server.Read(), "but the request is on its way")
		Server.Answer("none`n")
		Host.AnswerWithin(5000, () => Heard.Length > 0)
		AssertEqual("none", _DT_Text(Heard), "an answer in time ends the wait")
		AssertEqual(0, State.Failures.Length)
	}
	_WHT_With(Check)
}
Test("words host: a held key hears its answer without a timer turn (words-computers-menus)",
	TestWordsHost_AnswersWithin)

TestWordsHost_OneBadHearerEndsNothing() {
	Check(Host, Server, State) {
		Heard := []
		Fail(*) {
			throw Error("a hearer that fails")
		}
		Host.Ask(["learn", "a"], Fail)
		Host.Ask(["learn", "b"], (Answer) => Heard.Push(Answer.Kind))
		Host._Poll()
		Server.Answer("ok`nrefused`twhy`n")
		Host._Poll()
		AssertEqual("refused", _DT_Text(Heard), "the next answer is still heard")
		AssertEqual(0, State.Failures.Length, "the host goes on")
	}
	_WHT_With(Check)
}
Test("words host: a hearer that fails takes no answer from the next one (windows-words)",
	TestWordsHost_OneBadHearerEndsNothing)

; What ends the host is told once, and nothing more is asked of it.
_WHT_Fails(Why, Prepare, ServerPid := 0, Serve := true) {
	Check(Host, Server, State) {
		Host.Ask(["save"], (*) => 0)
		Prepare.Call(Host, Server, State)
		Host._Poll()
		AssertEqual(1, State.Failures.Length, Why)
		AssertEqual(1, State.Ended, "its process is ended")
		AssertThrows(() => Host.Ask(["save"], (*) => 0), "a host that failed is asked nothing")
		State.OnDone.Call(1, "", "")
		AssertEqual(1, State.Failures.Length, "and it is told once")
		return State.Failures[1]
	}
	_WHT_With(Check, ServerPid, Serve)
}

TestWordsHost_Failures() {
	_WHT_Fails("another program that serves the pipe is not believed", (*) => 0, 4)
	_WHT_Fails("a pipe that never opens", (Host, *) => Host.Started -= Host.StartTimeoutMs + 1000, , false)
	_WHT_Fails("an answer that never comes",
		(Host, *) => (Host._Poll(), Host.Awaited[1].Asked -= Host.AnswerTimeoutMs + 1000))
	_WHT_Fails("a server that leaves", (Host, Server, *) => (Host._Poll(), Server.Leave()))
	_WHT_Fails("an answer nobody asked for", (Host, Server, *) => (Host._Poll(), Server.Answer("ok`nok`n")))
	Check(Host, Server, State) {
		State.OnDone.Call(3, "", "")
		AssertEqual("its process ended with code 3", State.Failures[1])
	}
	_WHT_With(Check)
}
Test("words host: a host that cannot answer is ended and reported once (windows-words)", TestWordsHost_Failures)
