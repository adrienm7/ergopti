; tests/unit/ai/api/test_ollama_stream_launch.ahk

; ==============================================================================
; MODULE: Ollama Stream Launch Tests
; DESCRIPTION:
; A streamed prediction reserves its handle first, then reads its origin, checks
; curl, opens its private folder, writes its body and launches. Each of these can
; be interrupted by a pause, a cancellation or another server. The cases stop the
; launch at each step and check the one answer, the files and the process left.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Recorded boundaries =======
; ======================================
; ======================================

; One streamed request. Each hook runs inside its step, after the step is recorded.
class _OSLA_Launch {
	__New(S) {
		this.S := S, this.OnGate := 0, this.OnFolder := 0, this.OnWrite := 0, this.OnLaunch := 0
		this.Reply := "", this.Owner := S.Owner(), this.Body := "", this.Launched := 0, this.Path := ""
		S.Replace(_HTTP_CurlRuntimeLimitSupported, (Self, Path, *) => this.Gate(Path))
	}

	Gate(Path) {
		; The size limit is asked again while the command is built; only the first question is a step.
		if this.S.Events.Length == 0
			this.S.Events.Push("gate " . StrReplace(Path, A_WinDir, "windows"))
		return this.OnGate ? this.OnGate.Call() : true
	}

	Folder() {
		this.S.Events.Push("folder")
		if this.OnFolder
			this.OnFolder.Call()
		return this.S.Dir
	}

	Write(Path, Body) {
		this.S.Events.Push("write")
		this.Path := Path, this.Body := Body
		FileAppend(Body, Path, "UTF-8-RAW")
		return this.OnWrite ? this.OnWrite.Call() : true
	}

	Launch(Command, Folder, Options, &Pid, &Owner) {
		global _LLM_Ollama_ActiveStreams
		this.S.Events.Push("run")
		this.Launched := {Command: Command, Folder: Folder, Options: Options, Critical: A_IsCritical}
		if this.Reply != "" {
			Handle := _LLM_Ollama_ActiveStreams[_LLM_Ollama_ActiveStreams.Length]
			FileAppend("HTTP/1.1 200 OK`r`n`r`n", Handle.TmpHeaders, "UTF-8-RAW")
			FileAppend(this.Reply, Handle.TmpStdout, "UTF-8-RAW")
		}
		if this.OnLaunch
			this.OnLaunch.Call()
		Pid := 4242, Owner := this.Owner
	}

	Go() {
		Port := Map("temp_dir", ObjBindMethod(this, "Folder"), "write", ObjBindMethod(this, "Write"),
			"run", ObjBindMethod(this, "Launch"))
		return LLM_OllamaGenerate_Streaming("m:1b", "Use PREFIX TAIL.", "typed", 0, this.S.Cb("on_partial"),
			this.S.Cb("on_success"), this.S.Cb("on_fail"), ["S"], 5, false, "end", Port)
	}
}

; Launches once and checks that nothing of the request is left.
_OSLA_Stops(S, Launch, Expected, Note) {
	global _LLM_Ollama_ActiveStreams
	Other := {Pid: 0, ProcessOwner: 0, Cancelled: false}
	_LLM_Ollama_ActiveStreams := [Other]
	Handle := Launch.Go()
	Suspend(false)
	S.Happened(Expected, Note)
	AssertEqual(1, _LLM_Ollama_ActiveStreams.Length, Note . ": the stream is not registered any more")
	AssertEqual(Other, _LLM_Ollama_ActiveStreams[1], Note . ": the other stream stays")
	AssertFalse(Other.Cancelled, Note . ": the other stream is untouched")
	Files := 0
	loop files, S.Dir . "\*"
		Files += 1
	AssertEqual(0, Files, Note . ": no private file is left")
	S.Armed("", Note)
	S.Logs := []
	return Handle
}





; ==================================
; ==================================
; ======= 2/ Complete launch =======
; ==================================
; ==================================

_OSLA_LaunchIsExact(S) {
	global _LLM_Ollama_ActiveStreams, _LLM_Ollama_LastSweepTick
	Polled := []
	S.Replace(_LLM_Ollama_StreamPoll, (Self, Values*) => Polled.Push(Values))
	_LLM_Ollama_LastSweepTick := 0
	Launch := _OSLA_Launch(S), Before := A_TickCount
	Handle := Launch.Go()
	S.Happened("gate windows\System32\curl.exe | folder | write | run", "the steps, in order")
	S.Armed("-1", "the leftovers of a crash are swept")
	AssertEqual('{"model":"m:1b","messages":[{"role":"system","content":"Use PREFIX TAIL."},'
		. '{"role":"user","content":"PREFIX: \"typed\"\nTAIL: \"end\""}],"stream":true,"think":false,"keep_alive":"7m",'
		. '"options":{"temperature":0,"num_predict":5,"thinking_budget":0,"stop":["S"]}}', Launch.Body, "the body")
	AssertTrue(RegExMatch(Handle.TmpPayload, "^\Q" . S.Dir . "\ergopti_ollama_\E(\d+_\d+)\.json$", &Name) > 0,
		"the body file is private: " . Handle.TmpPayload)
	Base := S.Dir . "\ergopti_ollama_" . Name[1]
	AssertEqual(Base . ".json", Launch.Path, "the body is written there")
	AssertEqual(Base . ".out", Handle.TmpStdout)
	AssertEqual(Base . ".out.headers", Handle.TmpHeaders)
	AssertEqual('"' . A_WinDir . '\System32\curl.exe" --disable -N -s -S -m 180 --max-filesize 8388608 -X POST '
		. '-H "Content-Type: application/json" --data-binary @"' . Base . '.json" "http://127.0.0.1:11/api/chat" '
		. '--dump-header "' . Base . '.out.headers" -o "' . Base . '.out"', Launch.Launched.Command, "the curl command")
	AssertEqual("", Launch.Launched.Folder, "no working folder")
	AssertEqual("Hide", Launch.Launched.Options, "no window")
	AssertTrue(Launch.Launched.Critical > 0, "the check and the launch are one step")
	AssertEqual(0, A_IsCritical, "the caller's own interruptibility comes back")
	AssertEqual(4242, Handle.Pid)
	AssertEqual(Launch.Owner, Handle.ProcessOwner, "the handle holds its process")
	AssertEqual(Handle, _LLM_Ollama_ActiveStreams[1], "the stream is registered")
	AssertEqual(1, Polled.Length, "the first poll follows at once")
	AssertEqual(Handle, Polled[1][1])
	State := Polled[1][2]
	AssertEqual(4, State.Count, "a new stream has read nothing")
	AssertEqual("", State["acc"])
	AssertEqual(0, State["last_pos"])
	AssertEqual(185000, State["timeout_ms"])
	AssertTrue(State["start_tick"] >= Before && State["start_tick"] <= A_TickCount, "the deadline starts now")
}
Test("Ollama stream launch: curl is launched with the exact command", _OAAD_In.Bind(_OSLA_LaunchIsExact))

_OSLA_TimeLimitIsInSeconds(S) {
	global LLM_OLLAMA_TIMEOUT
	S.Replace(_LLM_Ollama_StreamPoll, (*) => 0)
	for Vector in [[180000, 180], [1001, 2], [1000, 1], [200, 1]] {
		LLM_OLLAMA_TIMEOUT := Vector[1]
		Launch := _OSLA_Launch(S)
		Launch.Go()
		AssertContains(Launch.Launched.Command, " -m " . Vector[2] . " --max", Vector[1] . " ms")
	}
}
Test("Ollama stream launch: the time limit is rounded up to whole seconds", _OAAD_In.Bind(_OSLA_TimeLimitIsInSeconds))

_OSLA_FinishedChildAnswersAtOnce(S) {
	Launch := _OSLA_Launch(S)
	Launch.Reply := '{"message":{"content":"answer"},"done":true}' . "`n"
	Launch.Owner := S.Owner(0)
	_OSLA_Stops(S, Launch, "gate windows\System32\curl.exe | folder | write | run | on_partial(answer) | named on_partial"
		. " | on_success(answer) | named on_success", "a child that already finished")
	AssertEqual(true, Launch.Owner["released"])
}
Test("Ollama stream launch: a finished child answers at once", _OAAD_In.Bind(_OSLA_FinishedChildAnswersAtOnce))

; The handle exists before the first step that can be interrupted.
_OSLA_HandleIsReservedFirst(S) {
	global _LLM_Ollama_ActiveStreams
	Seen := []
	S.Replace(LLM_OllamaCaptureOriginCustody, Capture)
	S.Replace(_LLM_Ollama_StreamPoll, (*) => 0)
	Handle := _OSLA_Launch(S).Go()
	AssertEqual(1, Seen.Length)
	AssertEqual("pid 0 owner 0 cancelled 0 files <> epoch 41", Seen[1], "a new handle")
	AssertEqual("http://captured", Handle.Origin)
	AssertEqual("mark", Handle.OriginOwned)
	AssertEqual(true, Handle.OriginCustody.Call("current"))
	Capture(*) {
		global _LLM_Ollama_ActiveStreams
		Early := _LLM_Ollama_ActiveStreams[1]
		Seen.Push("pid " . Early.Pid . " owner " . Early.ProcessOwner . " cancelled " . Early.Cancelled . " files <"
			. Early.TmpPayload . Early.TmpStdout . Early.TmpHeaders . "> epoch " . Early.OriginGeneration)
		return (Action, *) => Action == "origin" ? "http://captured" : Action == "owned" ? "mark" : true
	}
}
Test("Ollama stream launch: the handle is reserved before the origin is read", _OAAD_In.Bind(_OSLA_HandleIsReservedFirst))





; =================================
; =================================
; ======= 3/ Stopped launch =======
; =================================
; =================================

_OSLA_StopsBeforeTheBody(S) {
	global LLM_OLLAMA_BASE_URL
	Told := "on_fail() | named on_fail", Gate := "gate windows\System32\curl.exe | "
	LLM_OLLAMA_BASE_URL := ""
	AssertEqual(true, _OSLA_Stops(S, _OSLA_Launch(S), Told, "no server address").Cancelled)
	LLM_OLLAMA_BASE_URL := "http://127.0.0.1:11"
	Suspend(true)
	AssertEqual(true, _OSLA_Stops(S, _OSLA_Launch(S), Told, "paused before").Cancelled)
	Launch := _OSLA_Launch(S)
	Launch.OnGate := (*) => (Suspend(true), true)
	AssertEqual(true, _OSLA_Stops(S, Launch, Gate . Told, "paused during the check").Cancelled)
	Launch := _OSLA_Launch(S)
	Launch.OnGate := (*) => false
	Launch.Go()
	S.Happened(Gate . Told, "a curl without a size limit")
	S.Logged("warn|LLM.ollama|curl cannot enforce the live response-size limit.")
	_OSLA_Stops(S, Launch, Gate . Told, "a curl without a size limit")
	Launch := _OSLA_Launch(S)
	Launch.OnFolder := Refuse
	Launch.Go()
	S.Happened(Gate . "folder | " . Told, "a refused folder")
	S.Logged("error|LLM.ollama|Private curl directory unavailable: no folder")
	_OSLA_Stops(S, Launch, Gate . "folder | " . Told, "a refused folder")
	Refuse(*) {
		throw Error("no folder")
	}
}
Test("Ollama stream launch: a stop before the body leaves nothing", _OAAD_In.Bind(_OSLA_StopsBeforeTheBody))

; A boundary that is not callable is a programming error: it is raised, not told.
_OSLA_WrongBoundaryIsRaised(S) {
	global _LLM_Ollama_ActiveStreams
	Refusal := _OAAD_Refusal(LLM_OllamaGenerate_Streaming, "m", "s", "t", 0, 0, 0, S.Cb("on_fail"), "", "", false, "", Map("write", 5))
	AssertEqual("TypeError: curl artifact port 'write' must be callable", Refusal)
	S.Happened("", "a raised error is the only answer")
	AssertEqual(0, _LLM_Ollama_ActiveStreams.Length, "the reservation is released")
}
Test("Ollama stream launch: a wrong boundary is raised and releases the handle", _OAAD_In.Bind(_OSLA_WrongBoundaryIsRaised))

_OSLA_StopsAroundTheWrite(S) {
	global LLM_OLLAMA_BASE_URL
	Told := " | on_fail() | named on_fail"
	Steps := "gate windows\System32\curl.exe | folder"
	; What was on its way when the user moved on: a cancellation and a pause are
	; told, another server is not.
	Stops := [[CancelNewest, Told], [(*) => Suspend(true), Told], [MoveServer, ""]]
	for Stop in Stops {
		Launch := _OSLA_Launch(S)
		Launch.OnFolder := Stop[1]
		_OSLA_Stops(S, Launch, Steps . Stop[2], "stop " . A_Index . " with the folder")
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:11"
		Launch := _OSLA_Launch(S)
		Launch.OnWrite := After.Bind(Stop[1])
		_OSLA_Stops(S, Launch, Steps . " | write" . Stop[2], "stop " . A_Index . " during the write")
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:11"
	}
	Launch := _OSLA_Launch(S)
	Launch.OnWrite := (*) => false
	_OSLA_Stops(S, Launch, Steps . " | write" . Told, "a refused write")
	CancelNewest(*) {
		global _LLM_Ollama_ActiveStreams
		LLM_OllamaCancelStream(_LLM_Ollama_ActiveStreams[2])
	}
	MoveServer(*) {
		global LLM_OLLAMA_BASE_URL
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:12"
	}
	After(Stop) {
		Stop()
		return true
	}
}
Test("Ollama stream launch: a stop around the write launches nothing", _OAAD_In.Bind(_OSLA_StopsAroundTheWrite))

_OSLA_FailedLaunchIsCleaned(S) {
	global _LLM_Ollama_ActiveStreams
	Steps := "gate windows\System32\curl.exe | folder | write | run"
	Launch := _OSLA_Launch(S)
	Launch.OnLaunch := Refuse
	_OSLA_Stops(S, Launch, Steps . " | on_fail() | named on_fail", "a launch that raises")
	; The handle cannot record its process: the process must not outlive it.
	Launch := _OSLA_Launch(S)
	Launch.OnLaunch := (*) => _LLM_Ollama_ActiveStreams[2].DefineProp("ProcessOwner", {Get: (*) => 0, Set: Refuse})
	_OSLA_Stops(S, Launch, Steps . " | terminate | on_fail() | named on_fail", "a process that cannot be recorded")
	AssertEqual(true, Launch.Owner["released"])
	Refuse(*) {
		throw Error("no process")
	}
}
Test("Ollama stream launch: a failed launch leaves no process and no file", _OAAD_In.Bind(_OSLA_FailedLaunchIsCleaned))
