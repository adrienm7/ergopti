; tests/unit/gestures/adapters/test_screenshots_delivery.ahk

; ==============================================================================
; MODULE: Direct Screenshot Delivery (Windows)
; DESCRIPTION:
; What happens once a direct capture worker ends: publication to the folder or
; the clipboard, every refusal and every late cancellation, the notification and
; the clipboard transaction the user's next copy depends on.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include test_screenshots_direct.ahk

_GShot_Idle() {
	AssertEqual(0, CBClipboardOwner.active.Count, "no clipboard transaction stays open")
}





; ==================================
; ==================================
; ======= 1/ Saved captures ========
; ==================================
; ==================================

_GShot_SaveSucceeds(World) {
	AssertTrue(_GShot_Capture(World))
	World.Deliver()
	_GShot_ExpectResult(World, true, "")
	AssertEqual(1, World.Published.Length)
	AssertEqual("C:\gshot\final.png", World.Published[1])
	AssertEqual(0, World.RolledBack.Length)
	AssertEqual(1, World.Cleaned.Length, "the private stage is removed")
	AssertEqual(0, GestureScreenshotWorkerState.jobs.Count)
	World.Done()
	AssertEqual(1, World.Results.Length, "a second terminal reports nothing")
}
Test("screenshots delivery: a saved capture is published once", _GShot_With.Bind(_GShot_SaveSucceeds))

_GShot_Exit(Spec, World) {
	AssertTrue(_GShot_Capture(World))
	if Spec["stage"]
		World.Deliver(), World.Results := [], AssertTrue(_GShot_Capture(World))
	Published := World.Published.Length
	for _, Job in GestureScreenshotWorkerState.jobs
		World.Files[Job["stage"]] := Spec["stage"]
	World.Done(World.Handles.Length, Spec["exit"], Spec["stderr"])
	_GShot_ExpectResult(World, false, Spec["reason"])
	AssertEqual(Published, World.Published.Length, "nothing is published")
}
for _GShot_Exited in [
		Map("name", "failed exit", "exit", 1, "stderr", "GDI refused.", "stage", false,
			"reason", "worker exited without staged output: GDI refused"),
		Map("name", "failed exit with a stage", "exit", 3, "stderr", "", "stage", true,
			"reason", "worker exited without staged output"),
		Map("name", "no staged file", "exit", 0, "stderr", "", "stage", false,
			"reason", "worker exited without staged output")]
	Test("screenshots delivery: " . _GShot_Exited["name"], _GShot_With.Bind(_GShot_Exit.Bind(_GShot_Exited)))

_GShot_LateDelivery(Spec, World) {
	global _GestureDirectCaptures, _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World))
	if Spec == "driver suspended"
		Suspend(true)
	else
		_GestureDirectCaptures[_GestureDirectCaptureEpoch]["timeout_ms"] := 0
	World.Deliver()
	_GShot_ExpectResult(World, false, Spec)
	AssertEqual(0, World.Published.Length)
}
for _GShot_Late in ["driver suspended", "capture timeout"]
	Test("screenshots delivery: a completion after " . _GShot_Late . " publishes nothing",
		_GShot_With.Bind(_GShot_LateDelivery.Bind(_GShot_Late)))

; A cancellation that lands while the file is being published.
_GShot_CancelDuringPublish(Spec, World) {
	AssertTrue(_GShot_Capture(World))
	World.PublishOwns := Spec["owns"]
	if Spec["how"] == "cancel"
		World.OnPublish := () => GestureScreenshotCancelAll("suspended")
	else if Spec["how"] == "suspend"
		World.OnPublish := () => Suspend(true)
	else {
		Job := World.Job()
		World.OnPublish := () => Job["cancel_requested"] := true
	}
	World.Deliver()
	AssertEqual(Spec["owns"] ? 1 : 0, World.RolledBack.Length, "only an owned destination is removed")
	AssertEqual(Spec["how"] == "cancel" ? 1 : 0, World.Results.Length,
		"the stale generation reports nothing of its own")
}
for _GShot_How in ["cancel", "suspend", "job"]
	for _GShot_Owns in [true, false]
		Test("screenshots delivery: " . _GShot_How . " during publication, owned " . _GShot_Owns,
			_GShot_With.Bind(_GShot_CancelDuringPublish.Bind(Map("how", _GShot_How, "owns", _GShot_Owns))))

_GShot_FailedPublication(Spec, World) {
	AssertTrue(_GShot_Capture(World))
	World.PublishOk := Spec["ok"], World.PublishOwns := Spec["owns"], World.PublishCreates := Spec["creates"]
	World.Deliver()
	_GShot_ExpectResult(World, false, "worker output could not be published")
	AssertEqual(Spec["owns"] ? 1 : 0, World.RolledBack.Length)
}
for _GShot_Publication in [
		Map("ok", false, "owns", true, "creates", true),
		Map("ok", false, "owns", false, "creates", true),
		Map("ok", true, "owns", true, "creates", false)]
	Test("screenshots delivery: unpublished file, published " . _GShot_Publication["ok"] . " owned "
		. _GShot_Publication["owns"] . " present " . _GShot_Publication["creates"],
		_GShot_With.Bind(_GShot_FailedPublication.Bind(_GShot_Publication)))





; ======================================
; ======================================
; ======= 2/ Clipboard captures ========
; ======================================
; ======================================

_GShot_ClipSucceeds(World) {
	AssertTrue(_GShot_Capture(World, "clipboard"))
	World.Deliver()
	_GShot_ExpectResult(World, true, "")
	AssertEqual(1, World.Saves, "the user's clipboard is snapshotted first")
	AssertEqual(0, World.Restored.Length, "a successful copy stays in the clipboard")
	_GShot_Idle()
}
Test("screenshots delivery: a clipboard capture is copied", _GShot_With.Bind(_GShot_ClipSucceeds))

_GShot_ClipBusy(World) {
	AssertTrue(_GShot_Capture(World, "clipboard"))
	Token := CB_TryBeginOwnedTransaction("gshot_fixture")
	try {
		World.Deliver()
		_GShot_ExpectResult(World, false, "clipboard transaction busy")
		AssertEqual(0, World.Published.Length)
		AssertEqual(0, World.Saves)
	} finally CB_EndOwnedTransaction(Token)
}
Test("screenshots delivery: a busy clipboard is left alone", _GShot_With.Bind(_GShot_ClipBusy))

_GShot_ClipSnapshotFails(World) {
	World.ClipboardSnapshot := "__CB_SAVE_ERROR__"
	AssertTrue(_GShot_Capture(World, "clipboard"))
	World.Deliver()
	_GShot_ExpectResult(World, false, "clipboard snapshot failed before publication")
	AssertEqual(0, World.Published.Length, "an unsaved clipboard is never overwritten")
	_GShot_Idle()
}
Test("screenshots delivery: an unreadable clipboard is not overwritten", _GShot_With.Bind(_GShot_ClipSnapshotFails))

_GShot_ClipFailed(Spec, World) {
	World.ClipboardPublished := Spec["published"], World.ClipboardBump := Spec["bump"]
	if Spec["name"] == "another copy"
		World.OnClipboard := () => World.Sequence += 1
	else if Spec["name"] == "no image"
		World.OnClipboard := () => World.HasImage := false
	AssertTrue(_GShot_Capture(World, "clipboard"))
	World.Deliver()
	_GShot_ExpectResult(World, false, "worker output could not be published")
	AssertEqual(Spec["restores"], World.Restored.Length, "only a clipboard we changed is restored")
	if Spec["restores"] {
		AssertEqual("user clipboard", World.Restored[1]["snapshot"])
		AssertEqual(101, World.Restored[1]["sequence"])
	}
	_GShot_Idle()
}
for _GShot_Failure in [
		Map("name", "untouched", "published", false, "bump", 0, "restores", 0),
		Map("name", "reported without a change", "published", true, "bump", 0, "restores", 0),
		Map("name", "partial", "published", false, "bump", 1, "restores", 1),
		Map("name", "another copy", "published", true, "bump", 1, "restores", 1),
		Map("name", "no image", "published", true, "bump", 1, "restores", 1)]
	Test("screenshots delivery: failed clipboard copy, " . _GShot_Failure["name"],
		_GShot_With.Bind(_GShot_ClipFailed.Bind(_GShot_Failure)))

_GShot_ClipCancelled(Spec, World) {
	World.ClipboardBump := Spec["bump"]
	AssertTrue(_GShot_Capture(World, "clipboard"))
	if Spec["how"] == "cancel"
		World.OnClipboard := () => GestureScreenshotCancelAll("suspended")
	else if Spec["how"] == "suspend"
		World.OnClipboard := () => Suspend(true)
	else {
		Job := World.Job()
		World.OnClipboard := () => Job["cancel_requested"] := true
	}
	World.Deliver()
	AssertEqual(Spec["bump"], World.Restored.Length, "a changed clipboard is given back")
	AssertEqual(Spec["how"] == "cancel" ? 1 : 0, World.Results.Length, World.Results.Length ? World.Results[1]["reason"] : "")
	_GShot_Idle()
}
for _GShot_How2 in ["cancel", "suspend", "job"]
	for _GShot_Bump in [0, 1]
		Test("screenshots delivery: " . _GShot_How2 . " during the clipboard copy, changed " . _GShot_Bump,
			_GShot_With.Bind(_GShot_ClipCancelled.Bind(Map("how", _GShot_How2, "bump", _GShot_Bump))))

; The last claim loses to a finish that lands after the validation.
_GShot_ClipLosesClaim(World) {
	global _GestureDirectCaptures, _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World, "clipboard"))
	Epoch := _GestureDirectCaptureEpoch
	GestureScreenshotWorkerState.clipboard_has_image_fn := () => (
		GestureDirectCaptureFinish(Epoch, false, "late"), true)
	World.Deliver()
	_GShot_ExpectResult(World, false, "late")
	AssertEqual(1, World.Restored.Length, "a copy nobody claims is taken back")
	_GShot_Idle()
}
Test("screenshots delivery: a copy that loses its claim is taken back", _GShot_With.Bind(_GShot_ClipLosesClaim))

; The publisher asks, just before writing, whether the capture is still wanted.
_GShot_Admission(Spec, World) {
	global _GestureDirectCaptures, _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World, "clipboard"))
	Epoch := _GestureDirectCaptureEpoch
	Job := World.Job()
	Answers := []
	World.OnClipboard := () => (
		Spec == "suspended" ? Suspend(true)
			: Spec == "cancelled" ? Job["cancel_requested"] := true
			: Spec == "finished" ? _GestureDirectCaptures.Delete(Epoch)
			: Spec == "expired" ? _GestureDirectCaptures[Epoch]["timeout_ms"] := 0 : 0,
		Answers.Push(World.Admissions[1].Call()))
	World.Deliver()
	AssertEqual(1, Answers.Length)
	AssertEqual(Spec == "current", Answers[1] ? true : false)
}
for _GShot_Admitted in ["current", "suspended", "cancelled", "finished", "expired"]
	Test("screenshots delivery: clipboard admission of a " . _GShot_Admitted . " capture",
		_GShot_With.Bind(_GShot_Admission.Bind(_GShot_Admitted)))





; ==========================================
; ==========================================
; ======= 3/ Completion and notice =========
; ==========================================
; ==========================================

_GShot_FinishOnce(World) {
	global _GestureDirectCaptures, _GestureDirectCaptureEpoch
	AssertTrue(_GShot_Capture(World))
	Epoch := _GestureDirectCaptureEpoch
	AssertFalse(GestureDirectCaptureFinish(Epoch + 1, true), "an unknown capture cannot finish")
	AssertTrue(GestureDirectCaptureFinish(Epoch, true, "done"))
	AssertFalse(GestureDirectCaptureFinish(Epoch, true, "done"))
	_GShot_ExpectResult(World, true, "done")
	AssertEqual(0, World.Handles[1]["kills"], "a finish cancels no worker unless asked")
}
Test("screenshots delivery: a capture finishes exactly once", _GShot_With.Bind(_GShot_FinishOnce))

_GShot_CompletionFault(World) {
	AssertTrue(GestureCaptureRegion(1, 2, 30, 40, "save", "C:\gshot\f.png", _GShot_Throwing))
	GestureScreenshotCancelAll()
	AssertEqual(1, World.Count("Screenshot completion callback failed: callback fault."))
}
Test("screenshots delivery: a failing completion is logged", _GShot_With.Bind(_GShot_CompletionFault))

_GShot_DefaultCancelReason(World) {
	AssertTrue(_GShot_Capture(World))
	GestureScreenshotCancelAll()
	_GShot_ExpectResult(World, false, "canceled")
}
Test("screenshots delivery: canceling everything reports it", _GShot_With.Bind(_GShot_DefaultCancelReason))

_GShot_Notices(World) {
	GestureScreenshotComplete("Window", "save", "C:\gshot\a.png", true)
	GestureScreenshotComplete("Fullscreen", "clipboard", "", true)
	AssertEqual(2, World.Notes.Length)
	AssertEqual(t("notify.screenshot_saved"), World.Notes[1]["message"])
	AssertEqual("C:\gshot\a.png", World.Notes[1]["title"], "the notice says where the file is")
	AssertEqual(t("notify.screenshot_copied"), World.Notes[2]["message"])
	AssertEqual(t("notify.clipboard"), World.Notes[2]["title"])
	AssertEqual(1, World.Count("Window screenshot saved: 'C:\gshot\a.png'."))
	AssertEqual(1, World.Count("Fullscreen screenshot copied to clipboard."))
	GestureScreenshotComplete("Window", "save", "C:\gshot\a.png", false, "disk full")
	AssertEqual(2, World.Notes.Length, "a failed capture announces no success")
	AssertEqual(1, World.Count("Window screenshot failed: disk full."))
}
Test("screenshots delivery: success is announced, failure only logged", _GShot_With.Bind(_GShot_Notices))
