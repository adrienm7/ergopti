; tests/unit/ai/servers/test_ollama_install_files_settlement.ahk

; ==============================================================================
; MODULE: Ollama File Port Settlement Tests
; DESCRIPTION:
; Proves how the managed Ollama file port ends an operation: which evidence it
; hands to the file owner, when it frees its slot, what a cancellation keeps, and
; what a running helper's output and a closed port still answer.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Terminal evidence =======
; ====================================
; ====================================

_NFS_Evidence(ExitCode, Stdout, Stderr) {
	Rig := _NFP_Rig()
	AssertEqual(true, Rig.Run())
	Rig.Done.Call(ExitCode, Stdout, Stderr)
	return Rig.Evidence[1]["terminal"]
}

_NFS_ObservedFields() {
	for Row in [[0, "a", "b", true, true], ["0", "a", "b", false, true], [3, 0, "b", true, false], [3, "a", 0, true, false],
			["", 0, 0, false, false]] {
		Terminal := _NFS_Evidence(Row[1], Row[2], Row[3])
		_NFP_AssertMap(Map("exit", Row[1], "stdout", Row[2], "stderr", Row[3], "dispatched", true,
			"exit_observed", Row[4], "output_observed", Row[5]), Terminal, "evidence " . A_Index)
	}
}
Test("Ollama file port settlement: only typed exits and outputs count as observed", _NFS_ObservedFields)

_NFS_InlineCompletion() {
	Rig := _NFP_Rig()
	Seen := -1
	Finish() {
		Rig.Done.Call(0, "inline", "")
		Seen := Rig.Evidence.Length
		AssertEqual(true, Rig.Port.HasOwner(), "the dispatch frame still owns the operation")
	}
	Rig.OnStart := Finish
	AssertEqual(true, Rig.Run(), "a task that ends inside its start was still dispatched")
	AssertEqual(0, Seen, "nothing is published inside the start")
	AssertEqual("authorize spawn start physical result", Rig.Order())
	AssertEqual("inline", Rig.Results[1]["stdout"])
	AssertEqual(false, Rig.Port.HasOwner())
}
Test("Ollama file port settlement: a completion inside the start publishes once dispatched", _NFS_InlineCompletion)

_NFS_FirstTerminalWins() {
	Rig := _NFP_Rig()
	Rig.Acknowledge := false
	Rig.Run()
	Rig.Done.Call(7, "first", "one")
	Rig.Done.Call(0, "second", "two")
	AssertEqual(1, Rig.Evidence.Length, "a repeated completion is ignored")
	Rig.Acknowledge := true
	AssertEqual(true, Rig.Port.Cancel(), "the retained evidence settles on retry")
	_NFP_AssertMap(Map("exit", 7, "stdout", "first", "stderr", "one", "dispatched", true, "exit_observed", true,
		"output_observed", true), Rig.Evidence[2]["terminal"], "the retried evidence")
	AssertEqual(0, Rig.Results.Length, "a cancelled operation publishes no result")
}
Test("Ollama file port settlement: the first completion is the one retried", _NFS_FirstTerminalWins)

_NFS_EvidenceCopies() {
	Rig := _NFP_Rig()
	Rig.Acknowledge := false
	Rig.Run()
	Rig.OnPhysical := (Count) => (Rig.Evidence[Count]["terminal"]["exit"] := 99, Rig.Evidence[Count]["request"]["TicketId"] := "edited")
	Rig.Done.Call(4, "", "")
	Rig.OnPhysical := (Count) => 0
	Rig.Acknowledge := true
	AssertEqual(true, Rig.Port.Cancel())
	AssertEqual(4, Rig.Evidence[2]["terminal"]["exit"], "an observer's edit does not reach the retained evidence")
	AssertEqual("captured", Rig.Evidence[2]["request"]["TicketId"], "nor the retained request")
}
Test("Ollama file port settlement: observers receive copies", _NFS_EvidenceCopies)





; =======================================
; =======================================
; ======= 2/ File acknowledgement =======
; =======================================
; =======================================

_NFS_AcknowledgementAnswers() {
	for Answer in [false, "1", 2, ""] {
		Rig := _NFP_Rig()
		Rig.Acknowledge := Answer
		Rig.Run()
		Rig.Done.Call(0, "", "")
		AssertEqual(true, Rig.Port.HasOwner(), "file answer " . A_Index . " keeps the debt")
		AssertEqual(0, Rig.Results.Length)
		AssertEqual(false, Rig.Port.Cancel(), "a retry with the same answer settles nothing")
		AssertEqual(2, Rig.Evidence.Length, "each retry shows the evidence again")
		AssertEqual(false, Rig.Port.Run("inspect", Map(), Rig.Authority, (*) => 0), "the debt blocks a successor")
	}
}
Test("Ollama file port settlement: only an exact acknowledgement frees the port", _NFS_AcknowledgementAnswers)

_NFS_Throw(Message) {
	throw Error(Message)
}

_NFS_PhysicalThrow() {
	Rig := _NFP_Rig()
	Rig.OnPhysical := (Count) => _NFS_Throw("adoption refused")
	Rig.Run()
	Rig.Done.Call(0, "", "")
	AssertEqual(1, Rig.Errors.Length)
	AssertEqual("physical retirement", Rig.Errors[1]["phase"])
	AssertEqual("adoption refused", Rig.Errors[1]["error"].Message)
	AssertEqual(true, Rig.Port.HasOwner(), "a failed adoption keeps the debt")
	AssertEqual(0, Rig.Results.Length)
	Rig.OnPhysical := (Count) => 0
	AssertEqual(true, Rig.Port.Cancel(), "the adoption can be tried again")
	AssertEqual(false, Rig.Port.HasOwner())
}
Test("Ollama file port settlement: a failed adoption is reported and retried", _NFS_PhysicalThrow)

_NFS_AdoptionReentry() {
	Rig := _NFP_Rig()
	Answers := []
	Reenter(Count) {
		if Count == 1
			Answers.Push(Rig.Port.Cancel())
	}
	Rig.OnPhysical := Reenter
	Rig.Run()
	Rig.Done.Call(0, "", "")
	AssertEqual(1, Rig.Evidence.Length, "a cancellation inside the adoption does not adopt twice")
	AssertEqual(false, Answers[1], "it reports the settlement as still running")
	AssertEqual(0, Rig.Results.Length, "it withdraws the result")
	AssertEqual(false, Rig.Port.HasOwner(), "the adoption it interrupted still settles")
}
Test("Ollama file port settlement: a cancellation inside the adoption is not a second one", _NFS_AdoptionReentry)

_NFS_PublicationAuthority() {
	; The files are adopted whatever the source says; the result is not published.
	for Answer in [false, "1"] {
		Rig := _NFP_Rig()
		Rig.CurrentAnswers := [true, true, true, true, Answer]
		AssertEqual(true, Rig.Run())
		Rig.Done.Call(0, "", "")
		AssertEqual("authorize spawn start physical", Rig.Order(), "a withdrawn source receives no result")
		AssertEqual(false, Rig.Port.HasOwner())
	}
	Rig := _NFP_Rig()
	Rig.OnCurrent := (Count) => Count == 5 ? _NFS_Throw("source unreadable") : 0
	Rig.Run()
	Rig.Done.Call(0, "", "")
	AssertEqual("result authority", Rig.Errors[1]["phase"])
	AssertEqual("source unreadable", Rig.Errors[1]["error"].Message)
	AssertEqual(0, Rig.Results.Length, "an unreadable source publishes nothing")
	AssertEqual(false, Rig.Port.HasOwner(), "its adopted files free the port")
	; The question itself cancels, or pauses.
	Rig := _NFP_Rig()
	Rig.OnCurrent := (Count) => Count == 5 ? Rig.Port.Cancel() : 0
	Rig.Run()
	Rig.Done.Call(0, "", "")
	AssertEqual(0, Rig.Results.Length, "a source that cancels during the question gets no result")
	AssertEqual(false, Rig.Port.HasOwner())
	Previous := A_IsSuspended
	try {
		Rig := _NFP_Rig()
		Rig.OnCurrent := (Count) => Count == 5 ? Suspend(true) : 0
		Rig.Run()
		Rig.Done.Call(0, "", "")
		AssertEqual(0, Rig.Results.Length, "nor does one paused during it")
	} finally Suspend(Previous)
}
Test("Ollama file port settlement: a result needs a source that is still current", _NFS_PublicationAuthority)

class _NFS_ResultOwner {
	__New(Counter) {
		this.Counter := Counter
	}
	Call(*) {
		this.Counter.Calls += 1
	}
	__Delete() {
		this.Counter.Deleted += 1
	}
}

_NFS_ReleasesTheResultOwner() {
	; The task keeps its completion callback; the result owner must not stay with it.
	for Cancelled in [false, true] {
		Counter := {Calls: 0, Deleted: 0}
		Rig := _NFP_Rig()
		AssertEqual(true, Rig.Port.Run("prepare", Map("TicketId", "captured"), Rig.Authority, _NFS_ResultOwner(Counter)))
		AssertEqual(0, Counter.Deleted, "a running operation retains its result owner")
		if Cancelled
			AssertEqual(false, Rig.Port.Cancel(), "the running task has not stopped yet")
		else
			Rig.Done.Call(0, "", "")
		AssertEqual(Cancelled ? 0 : 1, Counter.Calls)
		AssertEqual(1, Counter.Deleted, "a finished or cancelled operation releases it at once")
		if Cancelled
			Rig.Done.Call(0, "", "")
	}
}
Test("Ollama file port settlement: the result owner is released with the operation", _NFS_ReleasesTheResultOwner)





; ===============================
; ===============================
; ======= 3/ Cancellation =======
; ===============================
; ===============================

_NFS_CancelBeforeTheTask() {
	; During the authorization there is no task yet, and the operation is not over.
	Rig := _NFP_Rig()
	Answers := []
	Rig.OnAuthorize := (Request) => Answers.Push(Rig.Port.Cancel())
	AssertEqual(false, Rig.Run(), "a cancelled authorization builds nothing")
	AssertEqual(false, Answers[1], "the cancellation waits for the dispatch frame")
	AssertEqual("authorize physical", Rig.Order())
	AssertEqual(1, Rig.Currents.Length, "a cancelled operation does not ask its source again")
	; During the construction, before the task is adopted.
	Rig := _NFP_Rig()
	Rig.StopAnswer := true
	Rig.OnSpawn := (Adopt) => (Answers.Push(Rig.Port.Cancel()), Adopt.Call(Rig.Task), Rig.Task)
	AssertEqual(false, Rig.Run())
	AssertEqual(false, Answers[2])
	AssertEqual("authorize spawn terminate physical", Rig.Order(), "the task adopted afterwards is still stopped")
	AssertEqual("native_quiescence", Rig.Evidence[1]["terminal"]["kind"])
	AssertEqual(false, Rig.Port.HasOwner())
}
Test("Ollama file port settlement: a cancellation during the construction stops its task", _NFS_CancelBeforeTheTask)

_NFS_CancelRunning() {
	Rig := _NFP_Rig()
	Rig.StopAnswer := true
	Rig.Run()
	AssertEqual(true, Rig.Port.Cancel(), "a stopped task whose files are adopted settles at once")
	_NFP_AssertMap(Map("kind", "native_quiescence", "dispatched", false, "exit_observed", false, "output_observed", false),
		Rig.Evidence[1]["terminal"], "quiescence evidence")
	AssertEqual(0, Rig.Results.Length)
	Rig.Done.Call(0, "", "")
	AssertEqual(1, Rig.Evidence.Length, "a late completion of the settled task is ignored")
	for Answer in [false, "1", 2] {
		Rig := _NFP_Rig()
		Rig.StopAnswer := Answer
		Rig.Run()
		AssertEqual(false, Rig.Port.Cancel(), "stop answer " . A_Index . " proves nothing")
		AssertEqual(0, Rig.Evidence.Length)
		AssertEqual(false, Rig.Port.Cancel())
		AssertEqual("authorize spawn start terminate terminate", Rig.Order(), "the retained task is asked again")
	}
	Rig := _NFP_Rig()
	Rig.OnTerminate := () => _NFS_Throw("job refused")
	Rig.Run()
	AssertEqual(false, Rig.Port.Cancel())
	AssertEqual("termination", Rig.Errors[1]["phase"])
	AssertEqual("job refused", Rig.Errors[1]["error"].Message)
	AssertEqual(true, Rig.Port.HasOwner())
}
Test("Ollama file port settlement: a running task is freed by its exact stop alone", _NFS_CancelRunning)

_NFS_CompletionDuringStop() {
	Rig := _NFP_Rig()
	Rig.StopAnswer := true
	Rig.OnTerminate := () => Rig.Done.Call(5, "last words", "")
	Rig.Run()
	AssertEqual(false, Rig.Port.Cancel(), "the completion delivered during the stop already settled the port")
	AssertEqual(1, Rig.Evidence.Length, "its files are adopted once")
	AssertEqual(5, Rig.Evidence[1]["terminal"]["exit"])
	AssertEqual(false, Rig.Port.HasOwner())
	AssertEqual(true, Rig.Port.Cancel(), "the free port has nothing left to stop")
}
Test("Ollama file port settlement: a completion delivered during the stop keeps its evidence", _NFS_CompletionDuringStop)





; =====================================
; =====================================
; ======= 4/ Output and closing =======
; =====================================
; =====================================

_NFS_OutputTail() {
	Rig := _NFP_Rig()
	Reads := []
	AssertEqual(false, Rig.Port.OutputTail("prepare", "captured", 64), "an idle port has no output")
	Rig.OnAuthorize := (Request) => Reads.Push(Rig.Port.OutputTail("prepare", "captured", 64))
	Rig.Run()
	AssertEqual(1, Reads.Length)
	AssertEqual(false, Reads[1], "nor has an operation without a task")
	Rig.Task.outputTail := (Self, MaxBytes) => "tail of " . MaxBytes
	AssertEqual("tail of 64", Rig.Port.OutputTail("prepare", "captured", 64))
	AssertEqual(false, Rig.Port.OutputTail("publish", "captured", 64), "another action")
	AssertEqual(false, Rig.Port.OutputTail("prepare", "another", 64), "another ticket")
	AssertEqual(false, Rig.Port.OutputTail("prepare", "", 64), "no ticket")
	Rig.Port.Cancel()
	AssertEqual(false, Rig.Port.OutputTail("prepare", "captured", 64), "a cancelled helper that still runs")
	Rig := _NFP_Rig()
	Rig.Run("inspect", Map("ManagedRoot", "C:\owned"))
	Rig.Task.outputTail := (Self, MaxBytes) => "inspection"
	AssertEqual("inspection", Rig.Port.OutputTail("inspect", "", 1), "an action without a ticket is read without one")
}
Test("Ollama file port settlement: only the running helper's own output is read", _NFS_OutputTail)

_NFS_CloseIdle() {
	Rig := _NFP_Rig()
	Physical := Rig.Port.Options["on_physical"], Failure := Rig.Port.Options["on_error"]
	Rig.Run()
	AssertEqual(false, Rig.Port.RetireCallbacks(), "a live operation keeps its observers")
	Rig.Done.Call(0, "", "")
	AssertEqual(1, Rig.Results.Length, "the refused closing changed nothing")
	AssertEqual(true, Rig.Port.RetireCallbacks(&Retired))
	AssertEqual(2, Retired.Length)
	AssertTrue(Retired[1] == Physical, "the file observer is handed over first")
	AssertTrue(Retired[2] == Failure, "then the error observer")
	AssertEqual(0, Rig.Port.Options["on_physical"], "the closed port keeps neither")
	AssertEqual(0, Rig.Port.Options["on_error"])
	AssertEqual(true, Rig.Port.Cancel())
}
Test("Ollama file port settlement: closing an idle port hands its observers over", _NFS_CloseIdle)
