; tests/unit/shortcuts/engine/take_note/test_takenote_job_ownership.ahk

; ==============================================================================
; MODULE: TakeNote Job Ownership Tests
; DESCRIPTION:
; What the note job leaves alone: the critical section its own port opened, the
; moment a revoked job is released, and what a freshly loaded driver admits.
; The OS boundary is the journaled fake of the admission tests.
; ==============================================================================

#Requires AutoHotkey v2.0+

_TNJO_Test(Name, Body) {
	Test("take note ownership: " . Name . " (takenote-ownership)", _TNW_Isolated.Bind(Body))
}

_TNJO_Holding(Wanted, Raise, Ops, Index, Name) {
	if Name != Wanted
		return
	Critical("On")
	if Raise
		throw Error("port refused while uninterruptible")
}

; Runs a request whose port opens a critical section, then reports whether it is
; still held afterwards.
_TNJO_HeldAfter(Wanted, Raise) {
	Ops := _TNW_Ops()
	Ops.Hook := _TNJO_Holding.Bind(Wanted, Raise)
	PreviousCritical := Critical("Off")
	TakeNoteRequest(false, "C:\A", true, Ops)
	Held := A_IsCritical
	Critical(PreviousCritical)
	return Held
}

_TNJO_PortSectionSurvives() {
	global _TakeNotePending
	Assert(_TNJO_HeldAfter("Schedule", false), "a request never ends a section its timer port opened")
	_TakeNotePending := Map()
	Assert(_TNJO_HeldAfter("NowTick", true), "nor one a failing port left open")
}
_TNJO_Test("a section opened by a port stays open", _TNJO_PortSectionSurvives)

class _TNJO_Released extends _TNW_Ops {
	__New(Seen) {
		super.__New()
		this.Seen := Seen
	}
	__Delete() {
		this.Seen.Push(A_IsCritical)
	}
}

; The jobs' ports are released once timers run again, never inside the swap.
_TNJO_ReleaseAfterRevocation() {
	Seen := []
	PreviousCritical := Critical("Off")
	_TNJO_QueueAndForget(Seen)
	AssertEqual(0, Seen.Length, "SETUP: the pending job still holds its ports")
	TakeNoteRevokePending()
	Critical(PreviousCritical)
	AssertEqual(1, Seen.Length, "a revoked job is released")
	AssertEqual(0, Seen[1], "and not while timers are held off")
}
_TNJO_QueueAndForget(Seen) {
	TakeNoteRequest(false, "C:\A", true, _TNJO_Released(Seen))
}
_TNJO_Test("revocation releases its jobs outside its critical section", _TNJO_ReleaseAfterRevocation)

; A driver that has just loaded numbers its first job 1, in the first epoch.
_TNJO_FreshDriver() {
	global _DriverDir
	Directory := A_Temp . "\takenote_fresh_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Directory)
	try {
		Owner := _DriverProductionFileForSymbol("TakeNoteRequest", _DriverDir)
		Script := Directory . "\fresh.ahk"
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n#Include " . Owner . "`n"
			. "class Ports {`n static NowTick() => 1`n static Schedule(Callback, Delay) => true`n}`n"
			. 'Epoch := _TakeNoteQueueFinalize("C:\a\Notes.txt", "Notes.txt", "p", false, Ports, 0)`n'
			. "ExitApp(Epoch == 1 ? 7 : 1)`n", Script, "UTF-8")
		AssertEqual(7, RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"'),
			"the first request of epoch 0 is job 1")
	} finally DirDelete(Directory, true)
}
Test("take note ownership: a fresh driver admits its first epoch as job 1 (takenote-ownership)", _TNJO_FreshDriver)
