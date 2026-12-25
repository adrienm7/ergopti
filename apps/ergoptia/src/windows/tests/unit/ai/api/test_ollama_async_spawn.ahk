; tests/unit/ai/api/test_ollama_async_spawn.ahk

; ==============================================================================
; MODULE: Ollama Async Spawn Tests
; DESCRIPTION:
; The deferred step writes the body and launches curl. It is the last place where
; a cancelled, paused or withdrawn request can be stopped, before the write, just
; before the launch and just after it. The cases record the write, the exact curl
; command and the process, and check what each stop leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Recorded boundaries =======
; ======================================
; ======================================

; One spawn of request 7001. A hook runs inside its step and gives the step's answer.
class _OASP_Run {
	__New(S, JobFields*) {
		this.S := S, this.OnWrite := 0, this.OnLaunch := 0, this.Launched := 0
		this.Job := S.Job(7001, JobFields*)
		this.Entry := S.Entry(7001)
		this.Owner := S.Owner()
	}

	Write(Path, Body) {
		this.S.Events.Push((Path == this.Entry["tmp_payload"] ? "write " : "write elsewhere ") . Body)
		return this.OnWrite ? this.OnWrite.Call() : true
	}

	Delete(Path) {
		this.S.Events.Push(Path == this.Entry["tmp_payload"] ? "delete" : "delete elsewhere")
		return FSDelete(Path)
	}

	Launch(Command, Folder, Options, &Pid, &Owner) {
		this.Launched := {Command: Command, Folder: Folder, Options: Options, Pid: Pid, Critical: A_IsCritical}
		this.S.Events.Push("run")
		if this.OnLaunch
			this.OnLaunch.Call()
		Pid := 4242, Owner := this.Owner
	}

	Go(Payload := "{}") {
		Port := Map("write", ObjBindMethod(this, "Write"), "delete", ObjBindMethod(this, "Delete"),
			"run", ObjBindMethod(this, "Launch"), "poll", (Id) => this.S.Events.Push("poll " . Id))
		_LLM_Ollama_DoSpawn(7001, Payload, this.Entry["tmp_payload"], this.Entry["tmp_stdout"], this.Job, Port)
	}
}

; Runs one stop twice: a job with a failure callback is told once, one without
; is retired without a word. Both release the slot to the parked request.
_OASP_Stops(S, Prepare, Before, Note, Paused := false) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	for Fields in [[], ["on_fail", unset]] {
		_LLM_Ollama_Async := Map(), _LLM_Ollama_Pending := ""
		Run := _OASP_Run(S, Fields*)
		S.Park()
		S.Logs := []
		Prepare(Run)
		Run.Go()
		Suspend(false)
		Told := A_Index == 1 ? "on_fail() | named on_fail" : ""
		S.Happened(Before . (Before != "" && Told != "" ? " | " : "") . Told, Note . ", callback " . (A_Index == 1))
		AssertFalse(_LLM_Ollama_Async.Has(7001), Note . ": the slot is released")
		if Paused
			S.AssertParked(Note)
		else
			S.AssertDrained(Note)
	}
	return Run
}

; Takes the slot of request 7001 away, or gives it to Successor.
_OASP_Lose(Successor := 0) {
	global _LLM_Ollama_Async
	if Successor
		_LLM_Ollama_Async[7001] := Successor
	else
		_LLM_Ollama_Async.Delete(7001)
	return false
}





; ====================================
; ====================================
; ======= 2/ Before the launch =======
; ====================================
; ====================================

_OASP_LaunchIsExact(S) {
	Run := _OASP_Run(S)
	Run.Go()
	S.Happened("write {} | run | poll 7001", "a request that starts")
	Environment := Run.Launched.Command["environment"]
	AssertEqual('"' . A_WinDir . '\System32\curl.exe" --disable -s -S -m 180 --max-filesize 8388608 -X POST '
		. '-H "Content-Type: application/json" --data-binary @"' . Run.Entry["tmp_payload"]
		. '" "http://127.0.0.1:11/api/chat" -o "' . Run.Entry["tmp_stdout"] . '"',
		Environment["_ERGOPTI_CURL_COMMAND"], "the curl command")
	AssertEqual(Run.Entry["tmp_status"], Environment["_ERGOPTI_CURL_STATUS"], "the status file")
	AssertEqual(Run.Entry["tmp_exit"], Environment["_ERGOPTI_CURL_EXIT"], "the exit file")
	AssertEqual("", Run.Launched.Folder, "no working folder")
	AssertEqual("Hide", Run.Launched.Options, "no window")
	AssertEqual(0, Run.Launched.Pid, "no process number is assumed")
	AssertTrue(Run.Launched.Critical > 0, "the check and the launch are one step")
	AssertEqual(4242, Run.Entry["pid"])
	AssertEqual(Run.Owner, Run.Entry["process_owner"], "the slot holds its process")
	AssertEqual(false, Run.Owner["released"])
	S.Logged()
}
Test("Ollama spawn: curl is launched with the exact command", _OAAD_In.Bind(_OASP_LaunchIsExact))

_OASP_TimeLimitIsInSeconds(S) {
	global LLM_OLLAMA_TIMEOUT
	for Vector in [[180000, 180], [1001, 2], [1000, 1], [200, 1]] {
		LLM_OLLAMA_TIMEOUT := Vector[1]
		Run := _OASP_Run(S)
		Run.Go()
		AssertContains(Run.Launched.Command["environment"]["_ERGOPTI_CURL_COMMAND"], " -m " . Vector[2] . " --max",
			Vector[1] . " ms")
	}
}
Test("Ollama spawn: the time limit is rounded up to whole seconds", _OAAD_In.Bind(_OASP_TimeLimitIsInSeconds))

_OASP_StopsBeforeTheWrite(S) {
	Skipped := "info|LLM.ollama|Deferred spawn for req 7001 skipped — "
	_OASP_Stops(S, (Run) => Run.Entry["cancelled"] := true, "", "cancelled")
	S.Logged(Skipped . "cancelled before dispatch.")
	_OASP_Stops(S, (Run) => Run.Entry["requester_current"] := (*) => false, "", "withdrawn")
	S.Logged(Skipped . "cancelled before dispatch.")
	_OASP_Stops(S, (Run) => Suspend(true), "", "paused", true)
	S.Logged(Skipped . "suspended.")
	Run := _OASP_Run(S)
	_OASP_Lose()
	Run.Go()
	S.Happened("", "a request that is gone")
}
Test("Ollama spawn: a stopped request writes nothing", _OAAD_In.Bind(_OASP_StopsBeforeTheWrite))

_OASP_OldCurlIsRefused(S) {
	Asked := []
	S.Replace(_HTTP_CurlRuntimeLimitSupported, (Self, Path, *) => (Asked.Push(Path), false))
	_OASP_Stops(S, (Run) => 0, "", "a curl without a size limit")
	AssertEqual(A_WinDir . "\System32\curl.exe", Asked[1], "the system curl is asked")
	S.Logged("warn|LLM.ollama|curl cannot enforce the live response-size limit.")
}
Test("Ollama spawn: a curl that cannot limit the answer is refused", _OAAD_In.Bind(_OASP_OldCurlIsRefused))

_OASP_RefusedWriteIsCleaned(S) {
	Run := _OASP_Stops(S, (Run) => Run.OnWrite := (*) => false, "write {} | delete", "a refused write")
	AssertEqual("tmp_stdout tmp_status tmp_exit", S.Left(Run.Entry), "the partial body goes")
	S.Logged("warn|LLM.ollama|Failed to write curl payload file.")
}
Test("Ollama spawn: a refused write is cleaned and told once", _OAAD_In.Bind(_OASP_RefusedWriteIsCleaned))





; ================================
; ================================
; ======= 3/ At the launch =======
; ================================
; ================================

_OASP_StopsDuringTheWrite(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	Skipped := "info|LLM.ollama|Deferred spawn for req 7001 skipped — "
	Before := "write {} | delete"
	Run := _OASP_Stops(S, (Run) => Run.OnWrite := (*) => Run.Entry["cancelled"] := true, Before, "cancelled")
	S.Logged(Skipped . "cancelled before launch.")
	AssertEqual("tmp_stdout tmp_status tmp_exit", S.Left(Run.Entry), "the written body goes")
	; The requester is asked twice before the write and twice before the launch.
	_OASP_Stops(S, (Run) => Run.Entry["requester_current"] := S.Script(true, true, false), Before, "withdrawn")
	S.Logged(Skipped . "cancelled before launch.")
	_OASP_Stops(S, (Run) => Run.OnWrite := (*) => (Suspend(true), true), Before, "paused", true)
	S.Logged(Skipped . "suspended.")
	; The slot was lost during the write: its new owner tells its own caller.
	_LLM_Ollama_Async := Map(), _LLM_Ollama_Pending := ""
	Run := _OASP_Run(S)
	Run.OnWrite := (*) => (_OASP_Lose(), true)
	Run.Go()
	S.Happened(Before, "a slot lost during the write")
	; The slot was lost while the requester answered.
	S.Park()
	for Successor in [0, Map("cancelled", false)] {
		Run := _OASP_Run(S)
		Run.Entry["requester_current"] := S.Script(true, true, _OASP_Lose.Bind(Successor))
		Run.Go()
		S.Happened(Before, "a slot lost before the launch, case " . A_Index)
		S.AssertParked("a slot lost before the launch, case " . A_Index)
		if Successor
			AssertEqual(Successor, _LLM_Ollama_Async[7001], "the successor stays")
	}
}
Test("Ollama spawn: a request stopped during the write is not launched", _OAAD_In.Bind(_OASP_StopsDuringTheWrite))

; A slot that refuses to record a process.
class _OASP_RefusingEntry extends Map {
	__Item[Key] {
		get => super[Key]
		set {
			if Key == "process_owner" && Value is Map
				throw Error("refused")
			super[Key] := Value
		}
	}
}

_OASP_FailedLaunchIsCleaned(S) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	Before := "write {} | run | delete"
	Run := _OASP_Stops(S, (Run) => Run.OnLaunch := Refuse, Before, "a launch that raises")
	AssertEqual("tmp_stdout tmp_status tmp_exit", S.Left(Run.Entry), "the written body goes")
	S.Logged("warn|LLM.ollama|curl launch failed: no process.")
	; The slot was lost during the launch.
	_LLM_Ollama_Async := Map()
	Run := _OASP_Run(S)
	Run.OnLaunch := (*) => (_OASP_Lose(), Refuse())
	S.Park()
	Run.Go()
	S.Happened(Before, "a slot lost during a launch that raises")
	S.AssertDrained("a slot lost during a launch that raises")
	; The slot cannot record its process: the process must not outlive it.
	_LLM_Ollama_Async := Map()
	Run := _OASP_Run(S)
	Refusing := _OASP_RefusingEntry()
	for Key, Value in Run.Entry
		Refusing[Key] := Value
	_LLM_Ollama_Async[7001] := Refusing
	Run.Go()
	S.Happened("write {} | run | terminate | delete | on_fail() | named on_fail", "a process that cannot be recorded")
	AssertEqual(true, Run.Owner["released"])
	Refuse(*) {
		throw Error("no process")
	}
}
Test("Ollama spawn: a failed launch leaves no process and no body", _OAAD_In.Bind(_OASP_FailedLaunchIsCleaned))





; ===================================
; ===================================
; ======= 4/ After the launch =======
; ===================================
; ===================================

_OASP_StopsAfterTheLaunch(S) {
	global _LLM_Ollama_Async
	Before := "write {} | run | terminate"
	Run := _OASP_Run(S)
	Run.Entry["requester_current"] := S.Script(true, true, true, true, false)
	S.Park()
	Run.Go()
	S.Happened(Before, "withdrawn after the launch")
	AssertEqual("", S.Left(Run.Entry), "its files go")
	S.AssertDrained("withdrawn after the launch")
	AssertFalse(_LLM_Ollama_Async.Has(7001))
	; The slot changed hands in the same moment.
	for Successor in [0, Map("cancelled", false)] {
		_LLM_Ollama_Async := Map()
		Run := _OASP_Run(S)
		Run.Entry["requester_current"] := S.Script(true, true, true, true, _OASP_Lose.Bind(Successor))
		Run.Go()
		S.Happened(Before, "a slot lost after the launch, case " . A_Index)
		if Successor
			AssertEqual(Successor, _LLM_Ollama_Async[7001], "the successor stays")
	}
	; The slot is gone although its requester still answers.
	_LLM_Ollama_Async := Map()
	Run := _OASP_Run(S)
	Run.Entry["requester_current"] := S.Script(true, true, true, true, (*) => (_OASP_Lose(), true), true)
	Run.Go()
	S.Happened(Before . " | poll 7001", "a slot that is gone keeps no process")
}
Test("Ollama spawn: a request stopped after the launch keeps no process", _OAAD_In.Bind(_OASP_StopsAfterTheLaunch))

_OASP_LogExcerptIsBounded(S) {
	Long := ""
	loop 17
		Long .= "0123456789"
	for Length in [2, 160, 161] {
		Run := _OASP_Run(S)
		Run.Go(SubStr(Long, 1, Length))
		AssertEqual(Length == 161 ? SubStr(Long, 1, 160) . "…" : SubStr(Long, 1, Length), Run.Entry["payload_snip"],
			Length . " characters")
	}
	Run := _OASP_Run(S, "payload", unset)
	Run.Go("{}")
	AssertEqual("{}", Run.Entry["payload_snip"], "a built body is quoted")
	Run := _OASP_Run(S, "payload", "{}")
	Run.Go("{}")
	AssertEqual("", Run.Entry["payload_snip"], "a written body is never quoted")
}
Test("Ollama spawn: the log excerpt is bounded and never a written body", _OAAD_In.Bind(_OASP_LogExcerptIsBounded))
