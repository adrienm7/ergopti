; tests/unit/shortcuts/engine/test_paste_plain_wrap_outcomes.ahk

; ==============================================================================
; MODULE: Plain Paste, Wrap and Transform Outcomes (Windows)
; DESCRIPTION:
; A plain paste puts the user's clipboard back whatever happens, and a wrap or a
; case change keeps the selection's text and only reaches the window that asked.
; The clipboard, the keyboard and the windows are recording doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4PasteWorld() {
	return {Trace: [], Reads: ["rich", "rich"], Target: Map("hwnd", 1), Token: 9, Excel: false,
		Snapshot: true, Current: [true, true], Readers: true, Sent: true, Sequence: 5, Written: true,
		Debt: false, Timers: []}
}

_A4Note(World, Text, Answer := true) {
	World.Trace.Push(Text)
	return Answer
}

_A4Next(Queue) {
	return Queue.Length > 1 ? Queue.RemoveAt(1) : Queue[1]
}

; These two write in their caller's variable, which only a function that
; declares it can: they replace the call itself.
_A4ByReference(Target, Replacement) {
	_A4Stub(Target, (*) => 0)
	Target.DefineProp("Call", {Call: Replacement})
}

_A4PasteSnapshot(World, Self, Owner, &Captured) {
	Captured := Map("saved", "old")
	return _A4Note(World, "snapshot " . Owner, World.Snapshot)
}

_A4PasteWrite(World, Self, Captured, Text, &Sequence) {
	Sequence := World.Sequence
	return _A4Note(World, "write " . Captured["saved"] . " " . Text, World.Written)
}

_A4PasteStubs(World) {
	_A4Stub(_SendInstantCaptureAdmittedTarget, (*) => World.Target)
	_A4Stub(CB_TryBeginPasteTransaction, (Owner) => _A4Note(World, "begin " . Owner, World.Token))
	_A4Stub(WinActive, (Title) => Title == "ahk_exe EXCEL.EXE" && World.Excel)
	_A4Stub(CB_Read, (*) => _A4Next(World.Reads))
	_A4ByReference(CB_SavePlainSnapshot, _A4PasteSnapshot.Bind(World))
	_A4ByReference(CB_WritePlainSnapshot, _A4PasteWrite.Bind(World))
	_A4Stub(CB_AwaitPasteReaders, (*) => _A4Note(World, "await " . (A_IsCritical != 0), World.Readers))
	_A4Stub(CB_DescribeClipboardHolder, (*) => Map("summary", "a viewer"))
	_A4Stub(_SendInstantTargetCurrent, (Target) => _A4Next(World.Current))
	_A4Stub(SendFinalResult, (Keys, *) => _A4Note(World, "send " . Keys, World.Sent))
	_A4Stub(CB_RestorePlainSnapshotEventually,
		(Old, Sequence, Owner, Why) => _A4Note(World, "restore " . Old . " " . Sequence . " " . Owner . " " . Why))
	_A4Stub(CB_HasRestoreDebtForOwner, (Owner) => World.Debt)
	_A4Stub(CB_EndOwnedTransaction, (Owner) => _A4Note(World, "end " . Owner))
}

; Runs one plain paste and returns what it did, in order.
_A4Paste(World, Records) {
	_A4PasteStubs(World)
	_A4Stub(SetTimer, (Callback, Period) => World.Timers.Push([Callback, Period]))
	GesturePastePlain()
	Text := ""
	for Index, Step in World.Trace
		Text .= (Index > 1 ? "; " : "") . Step
	return Text
}

_A4PasteCase(Body) {
	try Body.Call(_A4Logs())
	finally _A4Unstub()
}

_A4PasteRestores(Records) {
	World := _A4PasteWorld()
	World.Reads := ["rich", "plain"]
	Trace := _A4Paste(World, Records)
	AssertEqual("begin gesture_paste_plain; snapshot 9; write old plain; await 1; send ^v", Trace,
		"the lease is kept for the deferred restore")
	AssertEqual(1, World.Timers.Length)
	AssertEqual(-SEND_INSTANT_PASTE_DELAY_MS, World.Timers[1][2], "restored once the paste was read")
	World.Trace := []
	World.Timers[1][1].Call()
	AssertEqual("restore old 5 9 gesture_paste_plain", World.Trace[1], "the user's clipboard comes back")
	AssertEqual(0, A_IsCritical)
}
Test("paste plain: the clipboard is coerced, pasted and restored (paste-wrap)",
	_A4PasteCase.Bind(_A4PasteRestores))

_A4PasteNative(Records) {
	World := _A4PasteWorld()
	World.Excel := true
	AssertEqual("begin gesture_paste_plain; await 1; send ^+v; end 9", _A4Paste(World, Records), "Excel")
	_A4Unstub()
	World := _A4PasteWorld()
	World.Reads := [""]
	AssertEqual("begin gesture_paste_plain; await 1; send ^v; end 9", _A4Paste(World, Records), "no text")
	_A4Unstub()
	World := _A4PasteWorld()
	World.Snapshot := false
	Records := _A4Logs()
	AssertEqual("begin gesture_paste_plain; snapshot 9; await 1; send ^v; end 9", _A4Paste(World, Records),
		"no snapshot, no write")
	AssertContains(_A4LogText(Records), "warn gestures GesturePastePlain: clipboard snapshot is unavailable")
	_A4Unstub()
	World := _A4PasteWorld()
	World.Reads := ["rich", ""]
	AssertEqual("begin gesture_paste_plain; snapshot 9; await 1; send ^v; end 9",
		_A4Paste(World, _A4Logs()), "a new non-text copy is pasted intact")
	AssertEqual(0, World.Timers.Length)
}
Test("paste plain: without text to coerce the native paste is used (paste-wrap)",
	_A4PasteCase.Bind(_A4PasteNative))

_A4PasteRefusals(Records) {
	World := _A4PasteWorld()
	World.Target := 0
	AssertEqual("", _A4Paste(World, Records))
	AssertContains(_A4LogText(Records), "info gestures Plain paste refused: no input target")
	_A4Unstub()
	World := _A4PasteWorld(), World.Token := 0
	Records := _A4Logs()
	AssertEqual("begin gesture_paste_plain", _A4Paste(World, Records))
	AssertContains(_A4LogText(Records), "warn gestures Plain paste refused while another clipboard transaction")
	_A4Unstub()
	World := _A4PasteWorld(), World.Current := [false]
	Records := _A4Logs()
	AssertEqual("begin gesture_paste_plain; snapshot 9; end 9", _A4Paste(World, Records),
		"a moved target leaves the clipboard alone")
	AssertContains(_A4LogText(Records), "info gestures Plain paste refused: the target or the input changed during")
}
Test("paste plain: a refused paste changes nothing (paste-wrap)", _A4PasteCase.Bind(_A4PasteRefusals))

_A4PasteFailures(Records) {
	World := _A4PasteWorld(), World.Current := [true, false]
	AssertEqual("begin gesture_paste_plain; snapshot 9; write old rich; await 1; restore old 5 9 "
		. "gesture_paste_plain_refused; end 9", _A4Paste(World, Records), "the target moved at the chord")
	AssertContains(_A4LogText(Records), "info gestures Plain paste refused: the target or the input changed before")
	_A4Unstub()
	World := _A4PasteWorld(), World.Readers := false
	Records := _A4Logs()
	AssertContains(_A4Paste(World, Records), "await 1; restore old 5 9 gesture_paste_plain_refused; end 9")
	AssertContains(_A4LogText(Records), "warn gestures Plain paste refused: a clipboard reader kept the lock (a viewer).")
	AssertEqual(0, World.Timers.Length)
	_A4Unstub()
	World := _A4PasteWorld(), World.Sent := false
	AssertContains(_A4Paste(World, _A4Logs()), "send ^v; restore old 5 9 gesture_paste_plain_refused; end 9")
}
Test("paste plain: a paste that fails puts the clipboard back at once (paste-wrap)",
	_A4PasteCase.Bind(_A4PasteFailures))

_A4PasteWriteFails(Records) {
	World := _A4PasteWorld(), World.Written := false
	AssertEqual("begin gesture_paste_plain; snapshot 9; write old rich; restore old 5 9 "
		. "gesture_paste_plain_rollback; end 9", _A4Paste(World, Records), "a partial write is rolled back")
	AssertContains(_A4LogText(Records), "error gestures GesturePastePlain clipboard rollback retained: clipboard write failed.")
	_A4Unstub()
	World := _A4PasteWorld(), World.Sequence := 0
	Records := _A4Logs()
	AssertEqual("begin gesture_paste_plain; snapshot 9; write old rich; end 9", _A4Paste(World, Records),
		"nothing owned, nothing to restore")
	AssertContains(_A4LogText(Records), "rollback retained: clipboard sequence unavailable.")
	_A4Unstub()
	World := _A4PasteWorld(), World.Written := false, World.Debt := true
	AssertFalse(InStr(_A4Paste(World, _A4Logs()), "end 9"), "a restore still owed keeps the lease")
}
Test("paste plain: a failed write is rolled back (paste-wrap)", _A4PasteCase.Bind(_A4PasteWriteFails))

_A4PasteRestorePort(Records) {
	Seen := []
	_A4Stub(CB_RestorePlainSnapshotEventually, (Args*) => (Seen.Push(Args), "owed"))
	AssertEqual("owed", _GesturePastePlainRestore("o", 2, 3))
	AssertEqual("gesture_paste_plain", Seen[1][4])
}
Test("paste plain: the deferred restore answers the clipboard owner (paste-wrap)",
	_A4PasteCase.Bind(_A4PasteRestorePort))

_A4PasteAdmission(Records) {
	Trace := [], Token := [4]
	_A4Stub(CB_TryBeginOwnedTransaction, (Owner) => (Trace.Push("begin " . Owner), Token[1]))
	_A4Stub(CB_EndOwnedTransaction, (Owner) => Trace.Push("end " . Owner))
	AssertEqual("done", _GestureWithPasteAdmission(() => (Trace.Push("emit"), "done")))
	AssertThrows(() => _GestureWithPasteAdmission(() => _A4Raise("send failed")))
	AssertEqual("end 4", Trace[Trace.Length], "the lease is given back even when the send fails")
	AssertEqual("emit", Trace[2])
	Token[1] := 0, Trace.Length := 0
	AssertTrue(_GestureWithPasteAdmission(() => Trace.Push("emit")) == false)
	AssertEqual(1, Trace.Length, "a busy clipboard is not pasted from")
	AssertContains(_A4LogText(Records), "warn gestures Paste refused while another clipboard transaction is active.")
}
Test("paste: a catalogue paste takes the clipboard lease for the send only (paste-wrap)",
	_A4PasteCase.Bind(_A4PasteAdmission))

_A4TransformWorld() {
	return {Trace: [], Current: [true], Target: Map("hwnd", 1), Input: 3, Holds: true, Selection: "abc",
		Admission: 0, Mark: 6, SendError: false, Timers: []}
}

_A4TransformStubs(World) {
	_A4Stub(TapHoldNewOwner, (*) => "owner")
	_A4Stub(TapHoldOwnerCurrent, (Owner) => Owner == "owner" && World.Holds)
	_A4Stub(KS_GetPhysicalInputGeneration, (*) => World.Input)
	_A4Stub(_SendInstantCaptureTarget, (*) => (_A4Note(World, "target " . (A_IsCritical != 0)), World.Target))
	_A4Stub(_SendInstantTargetCurrent, (Target) => _A4Next(World.Current))
	_A4Stub(GetSelectionAsync, (OnReady, *) => (OnReady.Call(World.Selection), "asked"))
	_A4Stub(KL_MarkSynthetic, (Why) => _A4Note(World, "mark " . Why, World.Mark))
	_A4Stub(KL_ClearSynthetic, (Owner) => _A4Note(World, "clear " . Owner))
	_A4Stub(SendInstant, _A4TransformSend.Bind(World))
}

_A4TransformSend(World, Text, Keys, Target) {
	World.Admission := Target
	if World.SendError
		throw Error("paste failed")
	_A4Note(World, "paste " . Text)
}

; Runs Act with the timers recorded and returns the trace.
_A4Transform(World, Act) {
	_A4TransformStubs(World)
	_A4Stub(SetTimer, (Callback, Period) => World.Timers.Push([Callback, Period]))
	World.Answer := Act.Call()
	Text := ""
	for Index, Step in World.Trace
		Text .= (Index > 1 ? "; " : "") . Step
	return Text
}

_A4TransformApplies(Records) {
	World := _A4TransformWorld()
	Trace := _A4Transform(World, () => GestureTransformSelection((Text) => "<" . Text . ">"))
	AssertEqual("target 1; mark case-transform; paste <abc>", Trace)
	AssertEqual("asked", World.Answer)
	AssertEqual(0, A_IsCritical)
	AssertEqual(-TimingsGet("gestures", "synthetic_clear_ms"), World.Timers[1][2])
	World.Trace := []
	World.Timers[1][1].Call()
	AssertEqual("clear 6", World.Trace[1])
	Admission := World.Admission["admission"]
	AssertTrue(Admission.Call(), "the same hold and no new input")
	World.Holds := false
	AssertFalse(Admission.Call(), "the hold ended")
	World.Holds := true, World.Input := 4
	AssertFalse(Admission.Call(), "the user typed since")
	World.Input := 3
	Suspend(true)
	try AssertFalse(Admission.Call(), "the driver is paused")
	finally Suspend(false)
}
Test("transform: the selection is replaced by its transform (paste-wrap)",
	_A4PasteCase.Bind(_A4TransformApplies))

_A4TransformRefused(Records) {
	Act := () => GestureTransformSelection((Text) => Text)
	World := _A4TransformWorld(), World.Target := 0
	AssertEqual("target 1", _A4Transform(World, Act))
	AssertTrue(World.Answer == false)
	_A4Unstub()
	World := _A4TransformWorld(), World.Current := [false]
	AssertEqual("target 1", _A4Transform(World, Act), "no capture for a window already left")
	AssertTrue(World.Answer == false)
	_A4Unstub()
	World := _A4TransformWorld(), World.Current := [true, false]
	AssertEqual("target 1", _A4Transform(World, Act), "no paste into a window left during the capture")
	_A4Unstub()
	World := _A4TransformWorld(), World.Selection := ""
	AssertEqual("target 1", _A4Transform(World, Act), "nothing selected, nothing pasted")
	_A4Unstub()
	World := _A4TransformWorld()
	AssertEqual("target 0; mark case-transform; paste x",
		_A4Transform(World, () => _GestureSendTransformedSelection("x", (Text) => Text)),
		"a caller without a target takes the focused one")
}
Test("transform: nothing is typed without a selection and its window (paste-wrap)",
	_A4PasteCase.Bind(_A4TransformRefused))

_A4TransformFails(Records) {
	World := _A4TransformWorld(), World.SendError := true
	AssertThrows(() => _A4Transform(World, () => GestureTransformSelection((Text) => Text)))
	AssertEqual("clear 6", World.Trace[World.Trace.Length], "the synthetic mark is not left behind")
	_A4Unstub()
	World := _A4TransformWorld()
	_A4TransformStubs(World)
	_A4Stub(KL_MarkSynthetic, (*) => _A4Raise("no metrics"))
	_A4Stub(SetTimer, (Callback, Period) => World.Timers.Push([Callback, Period]))
	GestureTransformSelection((Text) => Text)
	World.Timers[1][1].Call()
	AssertEqual("clear 0", World.Trace[World.Trace.Length], "an unmarked paste clears nothing of another")
}
Test("transform: a failed paste releases the synthetic mark (paste-wrap)", _A4PasteCase.Bind(_A4TransformFails))

_A4WrapBinding(Records) {
	Stored := ["("], Done := []
	_A4Stub(GestureGetActionParameter, (Binding, Name) => Binding == "b" && Name == "wrap_selection" ? Stored[1] : "")
	global _WS_BUILTIN_PAIRS
	Saved := _WS_BUILTIN_PAIRS
	_WS_BUILTIN_PAIRS := [Map("left", "(", "right", ")")]
	try _A4WrapWith(Records, Stored, Done)
	finally _WS_BUILTIN_PAIRS := Saved
}

_A4WrapWith(Records, Stored, Done) {
	Pair := GestureWrapPairFor("(")
	AssertTrue(Pair is Map, "a built-in pair is found")
	Transform := GestureWrapSelectionTransform("b")
	AssertEqual(Pair["left"] . "mot" . Pair["right"], Transform.Call("mot"), "the text stays between the pair")
	_A4Stub(GestureTransformSelection, (Wrap) => Done.Push(Wrap.Call("x")))
	GestureWrapSelection("b")
	AssertEqual(Pair["left"] . "x" . Pair["right"], Done[1])
	AssertEqual("", GestureWrapSelectionTransform("other"))
	GestureWrapSelection()
	AssertEqual(1, Done.Length, "an unbound wrap types nothing")
	AssertContains(_A4LogText(Records), "warn gestures wrap_selection ignored for binding '': no valid pair")
	_A4Stub(GestureGetActionParameter, (Binding, Name) => Binding == "" ? "(" : "")
	GestureWrapSelection()
	AssertEqual(2, Done.Length, "a run without a binding reads its own value")
}
Test("wrap: the binding's pair surrounds the selection (paste-wrap)", _A4PasteCase.Bind(_A4WrapBinding))
