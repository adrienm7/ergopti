; tests/unit/gestures/adapters/test_screenshots_interrupts.ahk

; ==============================================================================
; MODULE: Screenshot Interruptions (Windows)
; DESCRIPTION:
; Another AutoHotkey thread may supersede a capture between any two steps. The
; registries the module reads are replaced by ones that play that thread at one
; exact read or write, so each late check is met every time, not by timing luck.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_contract.ahk

; The worker registry, telling a test about each ownership question.
class _GShotI_Jobs extends Map {
	OnHas := 0
	Has(Key) {
		if IsObject(this.OnHas)
			this.OnHas.Call()
		return super.Has(Key)
	}
}

; The direct owners: the entry is retired right after it is read, once armed.
class _GShotI_Owners extends Map {
	Armed := 0
	__Item[Key] {
		get {
			Value := super[Key]
			if IsObject(this.Armed) && this.Armed.Call() {
				this.Armed := 0
				this.Delete(Key)
			}
			return Value
		}
		set => super[Key] := value
	}
}

; The region owner: once armed, another thread ends it while its worker number
; is read.
class _GShotI_Region extends Map {
	Armed := 0
	Act := 0
	__Item[Key] {
		get {
			Value := super[Key]
			if Key == "worker_id" && IsObject(this.Armed) && this.Armed.Call() {
				this.Armed := 0
				this.Act.Call()
			}
			return Value
		}
		set => super[Key] := value
	}
}

; The clipboard's expected changes, telling a test about each new one.
class _GShotI_Changes extends Array {
	OnPush := 0
	Push(Values*) {
		super.Push(Values*)
		if IsObject(this.OnPush)
			this.OnPush.Call(Values[1])
	}
}

; The open clipboard transactions, telling a test when one opens.
class _GShotI_Transactions extends Map {
	OnOpen := 0
	__Item[Key] {
		get => super[Key]
		set {
			super[Key] := value
			if IsObject(this.OnOpen)
				this.OnOpen.Call()
		}
	}
}





; ==================================================
; ==================================================
; ======= 1/ Canceled while taking the stage =======
; ==================================================
; ==================================================

_GShotI_CancelAtSecondRead(Seen, Job) {
	Seen.Push(A_IsCritical)
	if Seen.Length == 2
		Job["cancel_requested"] := true
}

_GShotI_LateCancel(World, Root) {
	Stage := Root . "\late.png"
	Ran := [], Seen := []
	Jobs := _GShotI_Jobs()
	GestureScreenshotWorkerState.jobs := Jobs
	GestureScreenshotWorkerState.spawn_fn := ObjBindMethod(World, "Spawn")
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage, () => Ran.Push(1), (*) => 0)
	Jobs.OnHas := _GShotI_CancelAtSecondRead.Bind(Seen, Jobs[Id])
	Message := ""
	Critical("Off")
	try World.Handles[1]["capture"].Call()
	catch as Err
		Message := Err.Message
	finally Jobs.OnHas := 0
	try {
		AssertContains(Message, "during stage acquisition.")
		AssertEqual(0, Ran.Length, "a canceled worker reads no pixel")
		AssertTrue(Seen[2] != 0, "ownership of the new stage is read uninterrupted")
	} finally World.Done()
}
Test("screenshots interrupts: canceled while the stage is taken", _GShot_Real(_GShotI_LateCancel))





; ========================================================
; ========================================================
; ======= 2/ Retired between the check and the end =======
; ========================================================
; ========================================================

_GShotI_DirectRetired(Owns, World) {
	global _GestureDirectCaptures
	Owners := _GShotI_Owners()
	_GestureDirectCaptures := Owners
	World.PublishOwns := Owns
	AssertTrue(_GShot_Capture(World))
	Owners.Armed := () => World.Published.Length > 0
	World.Deliver()
	AssertEqual(Owns ? 1 : 0, World.RolledBack.Length, "a stale file of its own is removed")
	AssertEqual(0, World.Count("completion failed"))
	AssertEqual(0, World.Results.Length, "the thread that retired it reports, not this one")
}
for _GShotI_Held in [true, false]
	Test("screenshots interrupts: a saved capture retired late, owned " . _GShotI_Held,
		_GShot_With.Bind(_GShotI_DirectRetired.Bind(_GShotI_Held)))

_GShotI_RegionRetired(World) {
	global _GestureRegionCapture
	State := _GShot_Saving(World)
	Held := _GShotI_Region()
	for Key, Value in State
		Held[Key] := Value
	_GestureRegionCapture := Held
	Held.Act := () => GestureRegionCaptureFinish(State["epoch"], "newer")
	Held.Armed := () => World.Published.Length > 0
	World.Deliver()
	_GShot_ExpectResult(World, false, "newer")
	AssertEqual(1, World.RolledBack.Length, "the file saved for an ended capture is removed")
	AssertEqual(0, World.Count("completion failed"))
	AssertEqual(0, World.Count("Region screenshot saved"))
	_GShot_ClipboardBack()
}
Test("screenshots interrupts: a saved selection retired late", _GShot_Clip(_GShotI_RegionRetired))





; ============================================
; ============================================
; ======= 3/ Superseded while starting =======
; ============================================
; ============================================

; Runs Body with the clipboard's expected changes recorded in Changes.
_GShotI_Observed(Changes, Body) {
	Observed := CBClipboardOwner.observer_active
	Pending := CBClipboardOwner.pending
	CBClipboardOwner.observer_active := true
	CBClipboardOwner.pending := Changes
	try Body.Call()
	finally {
		CBClipboardOwner.observer_active := Observed
		CBClipboardOwner.pending := Pending
	}
}

_GShotI_ExpectedThenSuperseded(Added, Change) {
	Added.Push(Change["id"])
	GestureScreenshotCancelAll("newer")
}

_GShotI_Superseded(World) {
	Changes := _GShotI_Changes()
	Added := []
	Changes.OnPush := _GShotI_ExpectedThenSuperseded.Bind(Added)
	; The clear answers its own receipt, so the only expected change is the tool's.
	Ports := Map("clear", (*) => Map("sequence", CB_GetSequenceNumber()), "restore", (*) => true)
	_GShotI_Observed(Changes, () => AssertFalse(_GShot_Region(World, 0, "C:\gshot\r.png", true, Ports)))
	_GShot_ExpectResult(World, false, "start failure")
	AssertEqual(1, Added.Length, "the tool was expected once")
	for Change in Changes
		AssertTrue(Change["id"] != Added[1], "the tool that never opened is no longer expected")
	AssertFalse(IsObject(_GShot_Current()))
}
Test("screenshots interrupts: superseded while expecting the tool", _GShot_Clip(_GShotI_Superseded))

_GShotI_SupersededAtSequence(*) {
	GestureScreenshotCancelAll("newer")
	return CB_GetSequenceNumber()
}

_GShotI_SupersededAfterClear(World) {
	Changes := _GShotI_Changes()
	Added := []
	Changes.OnPush := (Change) => Added.Push(Change)
	Ports := Map("clear", (*) => true, "sequence", _GShotI_SupersededAtSequence, "restore", (*) => true)
	_GShotI_Observed(Changes, () => AssertFalse(_GShot_Region(World, 0, "C:\gshot\r.png", true, Ports)))
	_GShot_ExpectResult(World, false, "start failure")
	AssertEqual(0, Added.Length, "a superseded request expects no clipboard change")
}
Test("screenshots interrupts: superseded once the clipboard is empty",
	_GShot_Clip(_GShotI_SupersededAfterClear))

_GShotI_SupersededAtClaim(World) {
	Saves := []
	Open := CBClipboardOwner.active
	Transactions := _GShotI_Transactions()
	Transactions.OnOpen := () => GestureScreenshotCancelAll("newer")
	CBClipboardOwner.active := Transactions
	try {
		AssertFalse(_GShot_Region(World, 0, "C:\gshot\r.png", true,
			Map("save", (*) => (Saves.Push(1), ""))))
		AssertEqual(0, Transactions.Count, "the claim is released")
	} finally CBClipboardOwner.active := Open
	AssertEqual(0, Saves.Length, "a superseded request never reads the clipboard")
	_GShot_ExpectResult(World, false, "start failure")
}
Test("screenshots interrupts: superseded while claiming the clipboard",
	_GShot_Clip(_GShotI_SupersededAtClaim))





; ===============================================
; ===============================================
; ======= 4/ Ended as soon as it is known =======
; ===============================================
; ===============================================

; Runs Body with Fn answered by Replacement(Original, Args*).
_GShotI_Answering(Fn, Replacement, Body) {
	Original := (Args*) => Func.Prototype.Call.Call(Fn, Args*)
	Fn.DefineProp("Call", { Call: (Self, Args*) => Replacement.Call(Original, Args*) })
	try Body.Call()
	finally Fn.DeleteProp("Call")
}

; Plays Act once, at the last admission of a request: the only one asked uninterrupted.
_GShotI_AtPublication(Act, World) {
	Played := []
	Admission(Original, Epoch) {
		Admitted := Original.Call(Epoch)
		if A_IsCritical && Admitted {
			Played.Push(1)
			Act.Call()
		}
		return Admitted
	}
	_GShotI_EndedAtOnce(World, _GestureRegionCaptureStartCurrent, Admission)
	AssertEqual(1, Played.Length, "the capture was published once")
}

; The request opens no tool, and its owner hears once that it ended.
_GShotI_EndedAtOnce(World, Fn, Replacement) {
	Sent := []
	Critical("Off")
	_GShotI_Answering(Fn, Replacement, () => AssertFalse(_GShot_Region(World, (*) => Sent.Push(1))))
	Suspend(false)
	AssertEqual(0, Sent.Length, "the selection tool is not opened for a capture that is over")
	AssertFalse(IsObject(_GShot_Current()), "nothing waits for an image")
	_GShot_ExpectResult(World, false, "suspended")
	_GShot_ClipboardBack()
}
Test("screenshots interrupts: paused as the capture is published",
	_GShot_Clip(_GShotI_AtPublication.Bind(() => Suspend(true))))

_GShotI_NewerEpoch() {
	global _GestureRegionCaptureEpoch
	_GestureRegionCaptureEpoch += 1
}
Test("screenshots interrupts: a newer request as the capture is published",
	_GShot_Clip(_GShotI_AtPublication.Bind(_GShotI_NewerEpoch)))

; Another thread took the capture back before the tool was opened.
_GShotI_TakenBack(World) {
	Asked := []
	Ownership(Original, Args*) {
		Asked.Push(1)
		return Asked.Length == 1 ? 0 : Original.Call(Args*)
	}
	_GShotI_EndedAtOnce(World, _GestureRegionCaptureState, Ownership)
}
Test("screenshots interrupts: taken back as the capture is published", _GShot_Clip(_GShotI_TakenBack))
