; tests/unit/ai/servers/test_ollama_runtime_retirement.ahk

; ==============================================================================
; MODULE: Owned Ollama Runtime Retirement
; DESCRIPTION:
; How the runtime owner lets go: the order of a stop, what a refused
; termination or file release keeps, who hears of an exit, and the final
; retirement of its callbacks. The recording runtime of the admission tests
; answers every port; nothing real is stopped or removed.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Stop =======
; =======================
; =======================

_LORT_Started(Extra := 0) {
	W := _LORO_World(Extra)
	AssertEqual(true, W.Run())
	W.Take()
	return W
}

_LORT_StopRefused() {
	for Answer in [false, "1", 1.0, 2, ""] {
		W := _LORT_Started()
		try {
			W.StopAnswer := Answer
			AssertEqual(false, W.Owner.Stop(), "termination receipt " . A_Index)
			AssertEqual("read pid terminate", W.Take(), "no file is released under a live task")
			AssertEqual(true, W.Owner.HasOwner())
			W.StopAnswer := true
			AssertEqual(true, W.Owner.Stop())
			AssertEqual("terminate retire", W.Take(), "the retry keeps the receipt it captured")
			AssertEqual(1, W.Counts["retire"])
		} finally W.Close()
		W := _LORT_Started()
		try {
			W.RetireAnswer := Answer
			AssertEqual(false, W.Owner.Stop(), "file release receipt " . A_Index)
			AssertEqual(true, W.Owner.HasOwner(), "refused files keep the owner")
			W.Take()
			W.RetireAnswer := true
			AssertEqual(true, W.Owner.Stop())
			AssertEqual("retire", W.Take(), "an ended task is not terminated again")
		} finally W.Close()
	}
	W := _LORT_Started()
	try {
		W.StopAnswer := OSError("denied")
		AssertEqual(false, W.Owner.Stop())
		AssertEqual("termination: OSError: denied", _LORO_Join(W.Errors, "|"))
		W.StopAnswer := true, W.RetireAnswer := OSError("in use")
		AssertEqual(false, W.Owner.Stop())
		AssertEqual("physical retirement: OSError: in use", W.Errors[2])
		AssertEqual(2, W.Errors.Length)
		AssertEqual(true, W.Owner.HasOwner(), "a release that throws keeps the owner")
		W.RetireAnswer := true
		AssertEqual(true, W.Owner.Stop(), "and may be asked again")
		AssertEqual(true, W.Owner.Stop(), "nothing is left to stop")
		AssertEqual(0, W.Counts.Get("exit", 0), "a cancelled runtime publishes no exit")
	} finally W.Close()
}
Test("owned runtime retirement: a refused stop or release keeps the owner (ollama-runtime-retirement)", _LORT_StopRefused)

_LORT_RetiredTarget() {
	W := _LORT_Started()
	try {
		AssertEqual(true, W.Owner.Stop())
		Expected := _LORO_Target()
		Expected["ready_file_identity"] := "2a1b2c3d:2123456789abcdef"
		Expected["ready_image_sha256"] := _LORO_Digits("d", 64)
		AssertEqual(Expected.Count, W.RetiredTarget.Count)
		for Name, Value in Expected
			AssertEqual(Value, W.RetiredTarget[Name], "released " . Name)
	} finally W.Close()
}
Test("owned runtime retirement: the released version is the launched one with its receipt (ollama-runtime-retirement)", _LORT_RetiredTarget)

/** A stop asked again while a port of the first one runs. */
_LORT_NestedStop() {
	for Row in [["terminate", true, "read pid terminate terminate retire"], ["retire", false, "read pid terminate retire"]] {
		W := _LORT_Started()
		try {
			Nested := []
			W.At(Row[1], () => Nested.Push(W.Owner.Stop()))
			AssertEqual(true, W.Owner.Stop(), "stop inside " . Row[1])
			AssertEqual(Row[2], Nested[1], "only a settled owner answers true")
			AssertEqual(Row[3], W.Take())
			AssertEqual(false, W.Owner.HasOwner())
		} finally W.Close()
	}
	; The task ends by itself while it is terminated or released.
	for Port in ["terminate", "retire"] {
		W := _LORT_Started()
		try {
			W.At(Port, () => W.Done.Call(0, "", ""))
			AssertEqual(true, W.Owner.Stop(), "end inside " . Port)
			AssertEqual(1, W.Counts["retire"], Port)
			AssertEqual(0, W.Counts.Get("exit", 0), Port)
		} finally W.Close()
	}
	; A termination that refuses although the task ended releases it anyway.
	W := _LORT_Started()
	try {
		W.At("terminate", () => (W.StopAnswer := false, W.Done.Call(0, "", "")))
		AssertEqual(false, W.Owner.Stop(), "the refusal is reported")
		AssertEqual(false, W.Owner.HasOwner(), "but the ended task holds nothing")
	} finally W.Close()
}
Test("owned runtime retirement: nested stops release the files once (ollama-runtime-retirement)", _LORT_NestedStop)

/** A new runtime started while an older record's callbacks are still held. */
_LORT_StaleRecord() {
	W := _LORT_Started()
	try {
		Old := W.Owner.Record, OldDone := W.Done
		AssertEqual(true, W.Owner.Stop())
		AssertEqual(true, W.Owner._CancelRecord(Old), "a retired record is already settled")
		AssertEqual(true, W.Run())
		New := W.Owner.Record
		W.Take()
		AssertEqual(false, W.Owner._CancelRecord(Old), "it cannot answer for its successor")
		AssertEqual(false, W.Owner._Release(Old))
		OldDone.Call(7, "", "")
		AssertEqual("", W.Take(), "nothing of the successor is touched")
		AssertEqual(true, W.Owner.Record == New)
		AssertEqual(false, W.Owner._Release(New), "a live task is never released")
		AssertEqual("", W.Take())
		; The same record under another generation is not the current one.
		W.Owner.Generation += 1
		AssertEqual(false, W.Owner.ObserveReady())
		W.Owner.Generation -= 1
		AssertEqual(true, W.Owner.ObserveReady())
	} finally W.Close()
}
Test("owned runtime retirement: a retired record never acts for its successor (ollama-runtime-retirement)", _LORT_StaleRecord)





; =======================
; =======================
; ======= 2/ Exit =======
; =======================
; =======================

_LORT_ExitTold() {
	W := _LORT_Started()
	try {
		Seen := []
		W.At("exit", () => (Seen.Push(W.Owner.Record["terminal"], W.Owner.Record["task"], W.Owner.HasOwner(), W.Run()),
			W.ExitTarget["managed_root"] := "Z:\"))
		W.Done.Call(42, "out", "err")
		AssertEqual("current exit retire", W.Take(), "the exit is told before its files are released")
		AssertEqual(42, W.ExitCode)
		AssertEqual("1 0 1 0", _LORO_Join(Seen, " "), "during it the runtime is ended, still held, and not replaced")
		AssertEqual("C:\own", W.RetiredTarget["managed_root"], "the observer received a copy")
		AssertEqual(false, W.Owner.HasOwner())
		W.Done.Call(42, "", "")
		AssertEqual("", W.Take(), "a second end is ignored")
	} finally W.Close()
	W := _LORT_Started()
	try {
		W.At("exit", () => W.Owner.Stop())
		W.Done.Call(0, "", "")
		AssertEqual("current exit retire", W.Take(), "a stop inside the exit releases once")
	} finally W.Close()
	; An observer that throws still releases the files, and its failure is not hidden.
	W := _LORT_Started()
	try {
		W.At("exit", _LORT_Throw)
		Caught := ""
		try W.Done.Call(0, "", "")
		catch Any as Err
			Caught := Err.Message
		AssertEqual("observer", Caught)
		AssertEqual("current exit retire", W.Take())
		AssertEqual(false, W.Owner.HasOwner())
	} finally W.Close()
}
Test("owned runtime retirement: an exit is told once, before the release (ollama-runtime-exit)", _LORT_ExitTold)

_LORT_Throw() {
	throw Error("observer")
}

_LORT_ExitUntold() {
	for Row in [["paused", (W) => Suspend(true), "retire", ""],
			["not current", (W) => W.Current := false, "current retire", ""],
			["a textual currentness", (W) => W.Current := "1", "current retire", ""],
			["a currentness that throws", (W) => W.Current := OSError("gone"), "current retire", "terminal authority: OSError: gone"],
			["stopped meanwhile", (W) => W.At("current", () => W.Owner.Stop()), "current read pid terminate retire", ""],
			["paused meanwhile", (W) => W.At("current", () => Suspend(true)), "current retire", ""],
			["cancelled", (W) => (W.StopAnswer := false, W.Owner.Stop(), W.Take()), "retire", ""]] {
		W := _LORT_Started()
		try {
			Row[2].Call(W)
			W.Done.Call(1, "", "")
			AssertEqual(Row[3], W.Take(), Row[1])
			AssertEqual(Row[4], _LORO_Join(W.Errors, "|"), Row[1])
			AssertEqual(0, W.Counts.Get("exit", 0), Row[1] . " publishes no exit")
			AssertEqual(false, W.Owner.HasOwner(), Row[1] . " still releases its files")
		} finally W.Close()
	}
	; Files the end could not release are released by a later stop, without the task.
	W := _LORT_Started()
	try {
		W.RetireAnswer := false
		W.Done.Call(1, "", "")
		AssertEqual("current exit retire", W.Take())
		AssertEqual(true, W.Owner.HasOwner())
		AssertEqual(false, W.Owner.ObserveReady(), "an ended runtime is never ready")
		AssertEqual(false, W.Run(), "nor replaced before its files are released")
		W.RetireAnswer := true
		AssertEqual(true, W.Owner.Stop())
		AssertEqual("retire", W.Take())
	} finally W.Close()
}
Test("owned runtime retirement: a withdrawn source hears of no exit (ollama-runtime-exit)", _LORT_ExitUntold)





; =================================
; =================================
; ======= 3/ Last Callbacks =======
; =================================
; =================================

_LORT_RetireCallbacks() {
	global _OllamaIdentityPendingHandles
	Release := (*) => true, Report := (*) => 0
	W := _LORT_Started(Map("on_retired", Release, "on_error", Report))
	Saved := _OllamaIdentityPendingHandles
	try {
		Kept := "untouched"
		AssertEqual(false, W.Owner.RetireCallbacks(&Kept), "a held runtime keeps its callbacks")
		AssertEqual("untouched", Kept)
		AssertEqual(false, W.Owner.CallbacksRetired)
		AssertEqual(true, W.Owner.Stop())
		_OllamaIdentityPendingHandles := Map(0x7FFFFFF1, true)
		AssertEqual(false, W.Owner.RetireCallbacks(), "so does an unsettled probe")
		_OllamaIdentityPendingHandles := Saved
		AssertEqual(true, W.Owner.RetireCallbacks(&Kept))
		AssertEqual(0, A_IsCritical, "the caller's state is given back")
		AssertEqual(2, Kept.Length)
		AssertEqual(true, Kept[1] == Release, "the caller holds the last references")
		AssertEqual(true, Kept[2] == Report)
		AssertEqual(true, W.Owner.CallbacksRetired)
		AssertEqual(0, W.Owner.Options["on_retired"])
		AssertEqual(0, W.Owner.Options["on_error"])
		W.Take()
		AssertEqual(false, W.Run(), "a retired owner launches nothing")
		AssertEqual(false, W.Owner.Start(0, 0), "and does not even read what it is asked")
		AssertEqual("", W.Take())
		AssertEqual(true, W.Owner.RetireCallbacks(), "the receiver is optional")
	} finally {
		_OllamaIdentityPendingHandles := Saved
		W.Close()
	}
	Owner := OllamaRuntimeOwner(_LORO_LeastOptions())
	AssertEqual(true, Owner.RetireCallbacks(&Fresh))
	AssertEqual(0, Fresh[2], "an owner without an error observer holds none")
	; The callbacks may retire while a start settles the identity probes.
	W := _LORO_World()
	try {
		W.At("retire", () => W.Owner.CallbacksRetired := true)
		AssertEqual(true, W.Run())
		AssertEqual(true, W.Owner.Stop())
		AssertEqual(false, W.Run())
	} finally W.Close()
}
Test("owned runtime retirement: an idle owner retires its callbacks for good (ollama-runtime-retirement)", _LORT_RetireCallbacks)

_LORT_LoggedFailure() {
	W := _LORO_World()
	W.Owner.Options.Delete("on_error")
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		W.StartAnswer := OSError("no process")
		AssertEqual(false, W.Run())
	} finally {
		LoggerClearTestSink()
		W.Close()
	}
	AssertEqual(1, Lines.Length, "an unobserved failure is logged once")
	AssertContains(Lines[1], "Owned Ollama start failed: no process.")
}
Test("owned runtime retirement: a failure without an observer is logged (ollama-runtime-retirement)", _LORT_LoggedFailure)
