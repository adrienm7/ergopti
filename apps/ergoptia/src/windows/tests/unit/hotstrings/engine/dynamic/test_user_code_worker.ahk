; tests/unit/hotstrings/engine/dynamic/test_user_code_worker.ahk

; ==============================================================================
; MODULE: The Program That Runs the User's Code
; DESCRIPTION:
; The user's code runs in a program of its own, from a copy of the file it was
; read from. Its answer is delivered once, its files are deleted, and a failure
; at any step is an answer too: nothing waits for a program that never came.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../hotstrings/engine/dynamic/user_code.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with a worker of its own over a file on disk. The bench of
; _UCS_With gains: worker, answers (what was delivered), native (the calls
; that reach Windows), task (its answers), and event, stage, writes and
; deletes, the answers of Windows.
_UCW_With(Body, Context := 0) {
	_UCS_With(0, Run)
	Run(Bench) {
		global _UserHotstringsJobs
		_UCS_Write(Bench, "code")
		Bench.answers := [], Bench.native := [], Bench.event := 9, Bench.eventError := 0, Bench.stage := true, Bench.writes := true
		Bench.deletes := true, Bench.keeps := "|", Bench.starts := true, Bench.ends := true, Bench.task := 0
		Bench.worker := UserHotstringWorker(Map("path", Bench.path, "present", 1, "content", "code"), "execute", "clock",
			(Code, Out, Err) => (Bench.answers.Push(Code . "|" . Out . "|" . Err), "done"), Context, "@c", "é")
		_UserHotstringsJobs[Bench.worker] := Bench.worker
		_EXP_WithPorts(_UCW_Ports(Bench), () => Body.Call(Bench, Bench.worker))
	}
}

_UCW_Ports(Bench) {
	Delete := FSDelete, Make := FSCreateDirectoryExclusiveStrict, Write := FSWriteCreateDurable
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Event(_This, Name, &EventError) {
		Bench.name := Name, EventError := Bench.eventError
		return Bench.event
	}
	Spawn(_This, Program, Args, OnDone, OnChunk?, Adopt?, Limit := 0, *) {
		Bench.program := Program, Bench.args := Args, Bench.finish := OnDone, Bench.limit := Limit
		Bench.task := { start: (*) => (Bench.native.Push("start"), Bench.starts), terminate: (*) => (Bench.native.Push("terminate"), Bench.ends) }
		return Bench.task
	}
	Create(This, Path) {
		Bench.folderMade := Path
		return Bench.stage ? Native(Make, Path) : false
	}
	Store(This, Path, Text) {
		SplitPath Path, &Name
		return Bench.writes == Name ? false : Native(Write, Path, Text)
	}
	return Map(UHN_CreateCancellationEvent, Event, UHN_SignalEvent, (_This, Handle) => Bench.native.Push("signal" . Handle),
		UHN_CloseEvent, (_This, Handle) => Bench.native.Push("close" . Handle), ShellRunner_SpawnTreeOwned, Spawn,
		FSCreateDirectoryExclusiveStrict, Create, FSWriteCreateDurable, Store,
		FSDelete, (_This, Path) => Bench.deletes && !InStr(Path, Bench.keeps) ? Native(Delete, Path) : false)
}

; The deliveries, native calls and jobs left since the last call.
_UCW_State(Bench) {
	global _UserHotstringsJobs
	Text := _JoinParts(Bench.answers) . " / " . _JoinParts(Bench.native) . " / " . _UserHotstringsJobs.Count
	Bench.answers := [], Bench.native := []
	return Text
}





; ===========================
; ===========================
; ======= 2/ A launch =======
; ===========================
; ===========================

_UCW_Starts() {
	_UCW_With(Body)
	Body(Bench, Worker) {
		global _UserHotstringsJobs
		_UserHotstringsJobs := Map()
		AssertEqual(1, Worker.start())
		AssertTrue(_UserHotstringsJobs.Has(Worker), "the driver knows it runs")
		AssertTrue(Bench.timers[1] == _UserHotstringsPoll && Bench.timers[2] == TimingsGet("hotstrings", "user_code_worker_poll_ms"))
		AssertTrue(Bench.timers[3] == Worker.timer && Bench.timers[4] == -1, "the program is launched outside the typing")
		AssertEqual("execute clock @c é   0 0 0 0", Worker.mode . " " . Worker.id . " " . Worker.suffix . " " . Worker.preview . " " . Worker.stage
			. " " . " " . Worker.task . " " . Worker.event . " " . Worker.cancelled . " " . Worker.pending)
		Reader := UserHotstringWorker(Map(), "load", "", 0)
		AssertExact("|", Reader.suffix . "|" . Reader.preview, "a reading of the rules has no trigger")
	}
}
Test("user code worker: a run is launched outside the typing (user-code-worker)", _UCW_Starts)

_UCW_Launches() {
	_UCW_With(Body)
	Body(Bench, Worker) {
		global _SharedDir, _VendorDir, USER_HOTSTRINGS_MAX_WIRE_BYTES
		AssertEqual(1, Worker.Run())
		AssertEqual(" / start / 1", _UCW_State(Bench))
		AssertTrue(RegExMatch(Bench.name, "^Local\\\w+\.UserHotstrings\.([0-9a-f]+-[0-9a-f]+-[0-9a-f]+)$", &Unique) > 0, Bench.name)
		SplitPath Worker.stage, &Leaf, &Parent
		AssertEqual(A_Temp, Parent)
		AssertEqual("user_hotstrings_" . Unique[1], SubStr(Leaf, InStr(Leaf, "user_hotstrings_")), "its folder and its event share one unique name")
		AssertEqual(A_AhkPath, Bench.program)
		AssertEqual("/script|/ErrorStdOut=utf-8|" . Worker.stage . "\worker.ahk|execute|clock|" . Bench.name . "|4063|c3a9", _UCW_Join(Bench.args))
		AssertEqual(USER_HOTSTRINGS_MAX_WIRE_BYTES, Bench.limit)
		AssertEqual(2097152, Bench.limit, "an endless answer is cut")
		AssertEqual("code", FSReadUtf8Exact(Worker.stage . "\source.ahk"), "it runs a copy of the text that was read")
		Included := StrSplit(FSReadUtf8Exact(Worker.stage . "\worker.ahk"), "`n")
		AssertEqual(4, Included.Length)
		AssertEqual("#Include " . _SharedDir . "\hotstrings\data\catalogue\user_code.ahk", Included[1])
		AssertEqual(1, InStr(Included[2], "#Include " . _VendorDir . "\"))
		AssertTrue(FileExist(SubStr(Included[2], StrLen("#Include ") + 1)) != "", "the part that calls the user's rules is shipped")
		AssertEqual("#Include " . Worker.stage . "\source.ahk|", Included[3] . "|" . Included[4], "the user's own code comes last")
		Stage := Worker.stage, Bench.timers := []
		AssertEqual("done", Bench.finish.Call(0, "out", "err"))
		AssertEqual("0|out|err / terminate close9 / 0", _UCW_State(Bench))
		AssertFalse(DirExist(Stage), "its files are deleted")
		AssertTrue(Bench.timers.Length == 2 && Bench.timers[1] == _UserHotstringsPoll && Bench.timers[2] == 0, "nothing is watched any more")
		AssertEqual("0 0 0 0", Worker.timer . " " . Worker.task . " " . Worker.event . " " . Worker.pending)
	}
}
_UCW_Join(Parts) {
	Text := ""
	for Part in Parts
		Text .= (A_Index > 1 ? "|" : "") . Part
	return Text
}
Test("user code worker: the user's code runs from a copy, in its own program (user-code-worker)", _UCW_Launches)

_UCW_LaunchFailures() {
	Try_(Change, Native) {
		_UCW_With(Body)
		Body(Bench, Worker) {
			Change.Call(Bench)
			AssertEqual("done", Worker.Run(), "a failed launch is answered")
			AssertEqual("1|| / " . Native . " / 0", _UCW_State(Bench))
			AssertFalse(Worker.stage != "" && DirExist(Worker.stage), "no folder is left")
			if Bench.HasOwnProp("folderMade") && DirExist(Bench.folderMade)
				throw Error("the stage folder is left behind")
		}
	}
	Try_((Bench) => _UCS_Write(Bench, "changed"), "")
	Try_((Bench) => Bench.event := 0, "")
	Try_((Bench) => Bench.eventError := 183, "close9")
	Try_((Bench) => Bench.stage := false, "close9")
	Try_((Bench) => Bench.writes := "source.ahk", "close9")
	Try_((Bench) => Bench.writes := "worker.ahk", "close9")
	Try_((Bench) => Bench.starts := false, "start terminate close9")
}
Test("user code worker: each failed step of a launch is answered and cleaned (user-code-worker)", _UCW_LaunchFailures)

_UCW_UnwantedLaunches() {
	Wanted := 0
	_UCW_With(Unwanted, Map("cancelled", () => !Wanted))
	Unwanted(Bench, Worker) {
		AssertEqual("done", Worker.Run())
		AssertEqual("0|ERGOPTI_USER_HOTSTRINGS_V1`nCANCEL`nEND`n| /  / 0", _UCW_State(Bench), "typed over before it began: no program")
	}
	Wanted := 1
	_UCW_With((Bench, Worker) => (AssertEqual(1, Worker.Run()), AssertEqual(1, Worker.cancel())), Map("cancelled", () => !Wanted))
	_UCW_With(Cancelled)
	Cancelled(Bench, Worker) {
		Worker.cancelled := true
		AssertEqual(1, Worker.Run())
		AssertEqual(" /  / 0", _UCW_State(Bench), "nobody waits for a cancelled run")
	}
}
Test("user code worker: a run no longer wanted starts no program (user-code-worker)", _UCW_UnwantedLaunches)





; ============================
; ============================
; ======= 3/ An ending =======
; ============================
; ============================

_UCW_Cancels() {
	_UCW_With(Body)
	Body(Bench, Worker) {
		Worker.Run(), _UCW_State(Bench)
		Stage := Worker.stage, Timer := Worker.timer, Bench.timers := [], Bench.ends := false
		AssertEqual(0, Worker.cancel())
		AssertEqual(" / signal9 terminate / 1", _UCW_State(Bench), "a program that will not end is kept in sight")
		AssertTrue(Bench.timers[1] == Timer && Bench.timers[2] == 0, "a launch still waiting is dropped")
		AssertTrue(DirExist(Stage) != "", "with its files")
		AssertEqual(0, Bench.finish.Call(0, "late", ""))
		AssertEqual(" / terminate / 1", _UCW_State(Bench))
		Bench.ends := true
		AssertEqual(1, Worker.cancel())
		AssertEqual(" / signal9 terminate close9 / 0", _UCW_State(Bench))
		AssertFalse(DirExist(Stage))
		AssertEqual(1, Bench.finish.Call(0, "late", ""), "its late answer is taken")
		AssertEqual(" /  / 0", _UCW_State(Bench), "and dropped")
		AssertEqual(1, Worker.cancel(), "a second cancellation is harmless")
	}
}
Test("user code worker: a cancelled program ends and answers nothing (user-code-worker)", _UCW_Cancels)

; Files still held by another program: the answer waits, is told once, then comes.
_UCW_WaitsForItsFiles() {
	_UCW_With(Body)
	Body(Bench, Worker) {
		Reports := []
		Finish(Args*) => _EXP_WithPorts(Map(_UserHotstringsReport, (_This, Kind, Id) => Reports.Push(Kind . ":" . Id)), () => Worker.Finish(Args*))
		Worker.Run(), _UCW_State(Bench)
		Bench.deletes := false
		AssertEqual(0, Finish(0, "out", "err"))
		AssertEqual("0 out err", _JoinParts(Worker.pending), "the answer is kept")
		AssertEqual(0, Finish(Worker.pending*))
		AssertEqual("stage-cleanup-refused:worker", _JoinParts(Reports), "one report, not one per try")
		AssertEqual(" / terminate terminate / 1", _UCW_State(Bench))
		Bench.deletes := true, Worker.finishing := true
		AssertEqual(0, Finish(0, "again", ""), "an answer being delivered is not delivered twice")
		Worker.finishing := false
		AssertEqual("done", Finish(Worker.pending*))
		AssertEqual("0|out|err / terminate close9 / 0", _UCW_State(Bench))
		AssertEqual(0, Worker.finishing)
	}
	; One of its two files is held.
	_UCW_With(Held)
	Held(Bench, Worker) {
		Worker.Run(), Bench.keeps := "source.ahk"
		AssertEqual(0, Worker.cancel())
		Bench.keeps := "|"
		AssertEqual(1, Worker.cancel())
	}
	_UCW_With(Foreign)
	; A file nobody expected keeps the folder, so the run is not over.
	Foreign(Bench, Worker) {
		Worker.Run(), _UCW_State(Bench)
		FileAppend("x", Worker.stage . "\foreign.txt")
		AssertEqual(0, Worker.cancel())
		AssertEqual(" / signal9 terminate / 1", _UCW_State(Bench))
		FileDelete(Worker.stage . "\foreign.txt")
		AssertEqual(1, Worker.cancel())
		AssertEqual(" / signal9 terminate close9 / 0", _UCW_State(Bench))
	}
}
Test("user code worker: an answer waits until its files are deleted (user-code-worker)", _UCW_WaitsForItsFiles)

; Another run goes on: the watch stays.
_UCW_KeepsWatchingOthers() {
	_UCW_With(Body)
	Body(Bench, Worker) {
		global _UserHotstringsJobs
		_UserHotstringsJobs["other"] := 1
		AssertEqual(1, Worker.cancel())
		AssertEqual(" /  / 1", _UCW_State(Bench))
		AssertEqual(2, Bench.timers.Length, "only its own launch is dropped")
	}
}
Test("user code worker: the end of one run leaves the others watched (user-code-worker)", _UCW_KeepsWatchingOthers)

; The answer's text reaches the owner, a failure is named, none is invented.
_UCW_Invokes() {
	Owner := _UCS_Owner(), Source := Map("path", "p", "present", 1, "content", "code"), Owner.source := Source
	_UCS_With(Owner, Body)
	Body(Bench) {
		Launched := []
		Launch(_This, Args*) {
			Launched.Push(Args)
			return "the worker"
		}
		Done(Result, Failure := "") => Type(Result) . " " . Result . " " . Failure
		UserHotstringWorker.DefineProp("Call", { Call: Launch })
		try AssertEqual("the worker", _UserHotstringsInvoke(_UCR_Rule(), "context", Done, "capture"))
		finally UserHotstringWorker.DeleteProp("Call")
		Given := Launched[1]
		AssertEqual("code execute clock context @c The time 7", Given[1]["content"] . " " . Given[2] . " " . Given[3] . " " . Given[5] . " "
			. Given[6] . " " . Given[7] . " " . Given.Length)
		AssertTrue(Given[1] != Source, "a later change of the file cannot reach this run")
		Head := "ERGOPTI_USER_HOTSTRINGS_V1`n"
		AssertEqual("String a ", Given[4].Call(0, Head . "TEXT`t61`nEND", ""))
		AssertEqual("Integer 0 ", Given[4].Call(0, Head . "CANCEL`nEND", ""))
		AssertEqual("Integer 1 ", Given[4].Call(0, Head . "ACTION`nEND", ""))
		AssertEqual("Integer 0 worker-failed", Given[4].Call(0, "garbage", ""))
		AssertEqual("Integer 0 worker-failed", Given[4].Call(1, Head . "TEXT`t61`nEND", ""))
	}
}
Test("user code worker: a program's text, action or failure reaches the rule (user-code-worker)", _UCW_Invokes)

_UCW_OwnTurn() {
	_UCW_With(Body)
	Body(Bench, Worker) {
		Ran := 0
		Worker.DefineProp("Run", { Call: (*) => Ran += 1 })
		AssertTrue(Worker.start() == true)
		AssertEqual(0, Ran, "never in the turn of the key")
		Bench.timers[3].Call()
		AssertEqual(1, Ran)
		Worker.paths := [Bench.path . ".a", Bench.path . ".b"], Bench.deletes := false
		AssertTrue(Worker.Cleanup() == false, "no file could be deleted")
		Bench.deletes := true, Worker.paths := []
		AssertTrue(Worker.Cleanup() == true)
		Bench.timers := []
		AssertTrue(Worker.cancel() == true, "a run that is over may be cancelled again")
		for Timer in Bench.timers
			AssertTrue(!(Timer is Integer) || A_Index > 1, "it has no timer left to stop")
	}
}
Test("user code worker: a run gets its own turn and ends once (user-code-worker)", _UCW_OwnTurn)

; The example is a file AutoHotkey reads, whose rule answers the time.
_UCW_Example() {
	Written := ""
	_HUI_With([[FSWriteCreateDurable, (Path, Text) => (Written := Text, 1)]], () => AssertTrue(UserHotstringsCreateExample() == true))
	Stem := A_Temp . "\hotstring_example_" . A_ScriptHwnd . "_" . A_TickCount
	try {
		FileAppend(SubStr(Written, 2) . 'Rule := ErgoptiDynamicHotstrings(0)[1]`nTell(Cancelled) => Rule["callback"].Call(Map("cancelled", () => Cancelled))`n'
			. 'FileAppend(Rule["id"] . " " . Rule["suffix"] . " " . Rule["preview"] . " " . StrLen(Tell(false)) . " " . Tell(true), A_Args[1])`n', Stem . ".ahk", "UTF-8")
		RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Stem . '.ahk" "' . Stem . '.txt"', , "Hide")
		AssertEqual("clock @clock Current time 5 0", FSReadUtf8Exact(Stem . ".txt"))
	} finally {
		try FileDelete(Stem . ".*")
	}
}
Test("user code worker: the example the menu creates works as it is (user-code-worker)", _UCW_Example)
