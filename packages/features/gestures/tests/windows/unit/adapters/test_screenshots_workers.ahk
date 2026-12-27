; tests/unit/gestures/adapters/test_screenshots_workers.ahk

; ==============================================================================
; MODULE: Screenshot Worker Lifecycle (Windows)
; DESCRIPTION:
; Every screenshot worker is started, canceled, completed and cleaned up by one
; registry. These tests watch what that registry answers, what it logs, when a
; private stage is removed and when a failed removal is retried.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_direct.ahk

_GShot_Noop(*) {
}

; A worker built directly, with a harmless capture.
_GShot_Worker(World, Done := _GShot_Noop, Stage := "C:\gshot\stage.png", Capture := _GShot_Noop) {
	Id := _GestureScreenshotCreateWorker("fixture", 7, Stage, Capture, Done)
	AssertTrue(Id > 0)
	return Id
}

_GShot_Has(Id) => GestureScreenshotWorkerState.jobs.Has(Id)





; =====================================
; =====================================
; ======= 1/ Start and discard ========
; =====================================
; =====================================

_GShot_Ids(World) {
	First := _GShot_Worker(World)
	Second := _GShot_Worker(World)
	AssertEqual(First + 1, Second, "each worker has its own identity")
	AssertTrue(_GShot_Has(First) && _GShot_Has(Second))
}
Test("screenshots workers: identities are unique", _GShot_With.Bind(_GShot_Ids))

_GShot_Starting(World) {
	AssertFalse(_GestureScreenshotStartWorker(-5), "an unknown worker cannot start")
	Id := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Id, "canceled")
	AssertFalse(_GestureScreenshotStartWorker(Id), "a canceled worker cannot start")
	AssertEqual(0, World.Handles[1]["starts"])
	AssertTrue(_GestureScreenshotStartWorker(_GShot_Worker(World)))
	World.StartResult := false
	AssertFalse(_GestureScreenshotStartWorker(_GShot_Worker(World)))
	World.StartResult := "throw"
	AssertFalse(_GestureScreenshotStartWorker(_GShot_Worker(World)))
	AssertEqual(1, World.Count("Screenshot worker start failed (fixture): start refused by the fixture."))
}
Test("screenshots workers: start answers whether the worker runs", _GShot_With.Bind(_GShot_Starting))

; A very short capture may end before start() returns.
_GShot_SynchronousEnd(Kept, World) {
	World.StartResult := false
	World.CleanupResult := Kept ? 0 : 1
	Id := _GShot_Worker(World)
	World.Handles[1]["done"] := GestureScreenshotWorkerDone.Bind(Id)
	Handle := GestureScreenshotWorkerState.jobs[Id]["handle"]
	Handle.start := (*) => (World.Done(), false)
	AssertTrue(_GestureScreenshotStartWorker(Id), "a finished worker is a successful start")
	AssertEqual(Kept, _GShot_Has(Id))
}
for _GShot_Kept in [true, false]
	Test("screenshots workers: completion during start, debt kept " . _GShot_Kept,
		_GShot_With.Bind(_GShot_SynchronousEnd.Bind(_GShot_Kept)))

_GShot_Discard(World) {
	AssertFalse(_GestureScreenshotDiscardUnstartedWorker(-5))
	Calls := []
	Id := _GShot_Worker(World, (*) => Calls.Push(1))
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Id))
	AssertFalse(_GShot_Has(Id), "a worker never started is released at once")
	AssertEqual(0, World.Handles[1]["kills"])
	AssertEqual(1, World.Cleaned.Length)

	Started := _GShot_Worker(World, (*) => Calls.Push(1))
	AssertTrue(_GestureScreenshotStartWorker(Started))
	World.TerminateResult := 0
	AssertTrue(_GestureScreenshotDiscardUnstartedWorker(Started))
	AssertEqual(1, World.Handles[2]["kills"], "a started worker is told to stop")
	AssertEqual(1, World.Count("termination request failed (fixture, start failed)"))
	AssertTrue(_GShot_Has(Started), "and kept until it is quiet")
	World.Done(2)
	AssertFalse(_GShot_Has(Started))
	AssertEqual(0, Calls.Length, "a discarded owner is never called")
}
Test("screenshots workers: discarding releases only what is quiet", _GShot_With.Bind(_GShot_Discard))





; ================================
; ================================
; ======= 2/ Cancellation ========
; ================================
; ================================

_GShot_CancelQuiet(World) {
	AssertFalse(GestureScreenshotCancelWorker(-5, "canceled"))
	Id := _GShot_Worker(World)
	AssertTrue(GestureScreenshotCancelWorker(Id, "canceled"), "an exact receipt proves quiet")
	AssertTrue(_GShot_Has(Id), "a normal cancellation waits for the completion")
	AssertEqual(0, World.Cleaned.Length)
	AssertTrue(GestureScreenshotCancelWorker(Id, "canceled"))
	AssertEqual(1, World.Handles[1]["kills"], "a quiet worker is not killed again")
	AssertEqual(0, World.Count("termination"))
	World.Done()
	AssertFalse(_GShot_Has(Id))
}
Test("screenshots workers: cancellation with a receipt", _GShot_With.Bind(_GShot_CancelQuiet))

_GShot_CancelRefused(Answer, World) {
	World.TerminateResult := Answer
	Id := _GShot_Worker(World)
	AssertFalse(GestureScreenshotCancelWorker(Id, "canceled"), "no exact receipt, no quiet")
	AssertFalse(GestureScreenshotCancelWorker(Id, "canceled"))
	AssertEqual(1, World.Handles[1]["kills"], "termination is requested once")
	AssertEqual(1, World.Count("Screenshot worker termination request failed (fixture, canceled)"))
	AssertEqual(Answer == "throw" ? 1 : 0,
		World.Count("Screenshot worker termination threw (fixture, canceled): kill refused by the fixture."))
}
for _GShot_Answer in [0, "1", "throw"]
	Test("screenshots workers: cancellation answered " . _GShot_Answer,
		_GShot_With.Bind(_GShot_CancelRefused.Bind(_GShot_Answer)))

_GShot_Shutdown(Answer, World) {
	World.TerminateResult := Answer
	Id := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Id, "shutdown")
	AssertEqual(!Answer, _GShot_Has(Id), "shutdown removes a quiet stage at once")
	AssertEqual(Answer, World.Cleaned.Length)
	AssertEqual(Answer ? 0 : 1,
		World.Count("Screenshot staging debt remains at shutdown for 'C:\gshot\stage.png'"))
}
for _GShot_Receipt in [0, 1]
	Test("screenshots workers: shutdown, receipt " . _GShot_Receipt,
		_GShot_With.Bind(_GShot_Shutdown.Bind(_GShot_Receipt)))

_GShot_ShutdownDebtIsNotRetried(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	GestureScreenshotCancelWorker(Id, "shutdown")
	Critical("Off")
	Sleep(350) ; host-bound: the absence of a retry only shows across several 100 ms retry periods
	AssertEqual(1, World.Cleaned.Length, "no retry is scheduled once the driver is closing")
	_GestureScreenshotRetryCleanup()
	AssertEqual(1, World.Cleaned.Length)
}
Test("screenshots workers: shutdown debt is not retried", _GShot_With.Bind(_GShot_ShutdownDebtIsNotRetried))

_GShot_CancelAllOrphans(World) {
	Id := _GShot_Worker(World)
	First := GestureScreenshotCancelAll("suspended")
	AssertEqual(First + 1, GestureScreenshotCancelAll("suspended"), "each cancellation opens a generation")
	AssertEqual(1, World.Handles[1]["kills"], "a worker without owner is canceled too")
}
Test("screenshots workers: cancel all reaches ownerless workers", _GShot_With.Bind(_GShot_CancelAllOrphans))





; ==========================================
; ==========================================
; ======= 3/ Completion and cleanup ========
; ==========================================
; ==========================================

_GShot_Delivered(World) {
	GestureScreenshotWorkerDone(-5, 0, "", "")
	Seen := []
	Id := 0
	Done := (WorkerId, Job, Exit, Out, Err) => (
		Seen.Push([WorkerId, Exit, Out, Err]),
		; A cancellation inside the completion must not remove the stage under it.
		GestureScreenshotCancelWorker(WorkerId, "shutdown"),
		Seen.Push(World.Cleaned.Length))
	Id := _GShot_Worker(World, Done)
	GestureScreenshotWorkerDone(Id, 4, "out", "err")
	AssertEqual(2, Seen.Length)
	AssertEqual(Id, Seen[1][1])
	AssertEqual(4, Seen[1][2])
	AssertEqual("out", Seen[1][3])
	AssertEqual("err", Seen[1][4])
	AssertEqual(0, Seen[2], "the stage survives until the owner has finished")
	AssertEqual(1, World.Cleaned.Length)
	AssertFalse(_GShot_Has(Id))
}
Test("screenshots workers: one delivery, then the cleanup", _GShot_With.Bind(_GShot_Delivered))

_GShot_Silenced(World) {
	Calls := []
	Id := _GShot_Worker(World, (*) => Calls.Push(1))
	GestureScreenshotCancelWorker(Id, "canceled")
	World.Done()
	AssertEqual(0, Calls.Length, "a canceled worker reaches no owner")
	Id := _GShot_Worker(World, _GShot_Throwing)
	GestureScreenshotWorkerDone(Id, 0, "", "")
	AssertEqual(1, World.Count("Screenshot owner completion failed (fixture): callback fault."))
	AssertFalse(_GShot_Has(Id), "a failing owner does not strand the stage")
}
Test("screenshots workers: canceled and failing owners", _GShot_With.Bind(_GShot_Silenced))

_GShot_Refusals(Answer, World) {
	World.CleanupResult := Answer
	Id := _GShot_Worker(World)
	World.Done()
	AssertTrue(_GShot_Has(Id), "an unacknowledged removal is retained")
	AssertEqual(1, World.Count("Screenshot staging cleanup remains pending for 'C:\gshot\stage.png' after attempt 1: "
		. (Answer == "throw" ? "cleanup refused by the fixture." : "native deletion was not acknowledged.")))
	Loop 39
		AssertFalse(_GestureScreenshotCleanupStage(GestureScreenshotWorkerState.jobs[Id]))
	AssertEqual(3, World.Count("Screenshot staging cleanup remains pending"), "attempts 1, 20 and 40 only")
	AssertEqual(1, World.Count("after attempt 20:"))
	AssertEqual(1, World.Count("after attempt 40:"))
	World.CleanupResult := 1
	Job := GestureScreenshotWorkerState.jobs[Id]
	AssertTrue(_GestureScreenshotCleanupStage(Job))
	AssertFalse(_GShot_Has(Id))
	AssertEqual(0, Job["handle"], "the released job keeps no handle alive")
	AssertFalse(_GestureScreenshotCleanupStage(Job), "a released job is not cleaned again")
}
for _GShot_Cleanup in [0, "1", "throw"]
	Test("screenshots workers: cleanup answered " . _GShot_Cleanup,
		_GShot_With.Bind(_GShot_Refusals.Bind(_GShot_Cleanup)))

_GShot_RetriedByTimer(World) {
	World.CleanupResult := 0
	Id := _GShot_Worker(World)
	World.Done()
	Critical("Off")
	_GShot_WaitFor(() => World.Cleaned.Length >= 3)
	World.CleanupResult := 1
	_GShot_WaitFor(() => !_GShot_Has(Id))
}
Test("screenshots workers: a failed cleanup is retried until it succeeds", _GShot_With.Bind(_GShot_RetriedByTimer))

_GShot_CleanupGates(World) {
	Id := _GShot_Worker(World)
	Job := GestureScreenshotWorkerState.jobs[Id]
	AssertFalse(_GestureScreenshotCleanupStage(Job), "a running worker keeps its stage")
	Job["quiescent"] := true, Job["delivery_active"] := true
	AssertFalse(_GestureScreenshotCleanupStage(Job), "so does one being delivered")
	Job["delivery_active"] := false, Job["cleanup_claimed"] := true
	AssertFalse(_GestureScreenshotCleanupStage(Job), "and one already being cleaned")
	Job["cleanup_claimed"] := false
	AssertFalse(_GestureScreenshotCleanupStage(Job.Clone()), "a stale copy owns nothing")
	AssertEqual(0, World.Cleaned.Length)
	AssertTrue(_GestureScreenshotCleanupStage(Job))
}
Test("screenshots workers: cleanup waits for the worker to be quiet", _GShot_With.Bind(_GShot_CleanupGates))

; A stage acquired without a retained handle is never removed by its name.
_GShot_LostLease(World) {
	GestureScreenshotWorkerState.cleanup_stage_fn := 0
	Id := _GShot_Worker(World)
	Job := GestureScreenshotWorkerState.jobs[Id]
	Job["quiescent"] := true, Job["stage_acquired"] := true
	AssertFalse(_GestureScreenshotCleanupStage(Job))
	AssertTrue(_GShot_Has(Id))
	AssertEqual(1, World.Count("The retained screenshot stage identity is unavailable."))
}
Test("screenshots workers: a lost lease is reported, not guessed", _GShot_With.Bind(_GShot_LostLease))

_GShot_Rollbacks(World) {
	GestureScreenshotWorkerState.rollback_file_fn := _GShot_Throwing
	AssertFalse(_GestureScreenshotRollbackFile("C:\gshot\x.png", Map()))
	AssertEqual(1, World.Count("Canceled screenshot file rollback threw for 'C:\gshot\x.png': callback fault."))
	Token := CB_TryBeginOwnedTransaction("gshot_fixture")
	AssertTrue(_GestureScreenshotRollbackClipboard("kept", 9, Token))
	AssertEqual(9, World.Restored[1]["sequence"])
	AssertEqual(0, CBClipboardOwner.active.Count, "the transaction is released")
	GestureScreenshotWorkerState.clipboard_restore_fn := _GShot_Throwing
	Token := CB_TryBeginOwnedTransaction("gshot_fixture")
	AssertFalse(_GestureScreenshotRollbackClipboard("kept", 9, Token))
	AssertEqual(0, CBClipboardOwner.active.Count)
	AssertEqual(1, World.Count("Canceled screenshot clipboard rollback threw: callback fault."))
}
Test("screenshots workers: a failing rollback is reported and releases", _GShot_With.Bind(_GShot_Rollbacks))
