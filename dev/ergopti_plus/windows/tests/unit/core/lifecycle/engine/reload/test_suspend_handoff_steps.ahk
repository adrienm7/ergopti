; tests/unit/core/lifecycle/engine/reload/test_suspend_handoff_steps.ahk

; ==============================================================================
; MODULE: Suspend Hand-off Step Tests
; DESCRIPTION:
; Each step of the pause marker over a filesystem in memory: what it reads and
; writes, in which order, what it reports when one call fails, and what it
; leaves behind. The marker across a whole reload is in
; settings/engine/persistence/test_suspend_marker_handoff.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Files held in memory. Refuse names one « operation path » that answers false,
; Raise one that throws; Trace keeps every call in order.
class _SHS_Disk {
	__New(Files := Map(), Refuse := "", Raise := "") {
		this.Files := Files, this.Refuse := Refuse, this.Raise := Raise, this.Trace := "", this.Said := "", this.Toggles := 0
	}
	Admit(Call) {
		this.Trace .= (this.Trace == "" ? "" : ",") . Call
		if Call == this.Raise
			throw Error("refused by the disk")
		return Call != this.Refuse
	}
	Write(Path, Text) {
		if !this.Admit("write " . Path)
			return false
		this.Files[Path] := Text
		return true
	}
	Read(Path) {
		if !this.Admit("read " . Path)
			return false
		return this.Files.Get(Path, false)
	}
	Move(From, To, Overwrite := true) {
		if !this.Admit("move " . From . ">" . To . (Overwrite ? "" : " new"))
			return false
		this.Files[To] := this.Files.Delete(From)
		return true
	}
	Delete(Path) {
		if !this.Admit("delete " . Path)
			return false
		this.Files.Delete(Path)
		return true
	}
	Exists(Path) {
		if !this.Admit("exists " . Path)
			return true
		return this.Files.Has(Path)
	}
	Failed(Stage, Path) => this.Said .= (this.Said == "" ? "" : ",") . Stage . " " . Path
	Fn(Name) => ObjBindMethod(this, Name)
	Left() {
		Text := ""
		for Path, Content in this.Files
			Text .= (Text == "" ? "" : ",") . Path . "=" . Content
		return Text
	}
}

; What Body threw, as « Type: message », "" when it returned.
_SHS_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}





; =============================
; =============================
; ======= 1/ The Marker =======
; =============================
; =============================

_SHS_TheMarkerPath() {
	AssertEqual("suspend_restore.marker", SUSPEND_MARKER_FILENAME)
	AssertEqual("D:\folder\pause.flag", SuspendHandoffMarkerPath("D:\folder\paths.toml", "pause.flag"))
	AssertEqual("", SuspendHandoffMarkerPath(""))
	AssertEqual("", SuspendHandoffMarkerPath(5), "a locator that is no text names no marker")
}
Test("suspend hand-off: the marker lies beside the locator (suspend-handoff-steps)", _SHS_TheMarkerPath)

_SHS_Prepare(Disk, Path := "m", Content := "1 x") {
	return SuspendHandoffPrepare(Path, Disk.Fn("Write"), Disk.Fn("Read"), Disk.Fn("Move"), Disk.Fn("Delete"), Content)
}

_SHS_APreparationIsReadBack() {
	Disk := _SHS_Disk()
	AssertEqual(1, _SHS_Prepare(Disk))
	AssertEqual("write m.pending.stage,read m.pending.stage,move m.pending.stage>m.pending", Disk.Trace)
	AssertEqual("m.pending=1 x", Disk.Left(), "only an inert file is left")
	for Row in [
		["write m.pending.stage", "", "write m.pending.stage,delete m.pending.stage"],
		["read m.pending.stage", "", "write m.pending.stage,read m.pending.stage,delete m.pending.stage"],
		["move m.pending.stage>m.pending", "",
			"write m.pending.stage,read m.pending.stage,move m.pending.stage>m.pending,delete m.pending.stage"]
	] {
		Disk := _SHS_Disk(Map("m.pending.stage", "old"), Row[1])
		AssertEqual(0, _SHS_Prepare(Disk), Row[1])
		AssertEqual(Row[3], Disk.Trace)
		AssertEqual(Row[2], Disk.Left(), "a failed preparation removes its scratch file")
	}
	; A stage that reads back otherwise was not written whole.
	Torn := _SHS_Disk()
	AssertEqual(0, SuspendHandoffPrepare("m", Torn.Fn("Write"), (*) => "1", Torn.Fn("Move"), Torn.Fn("Delete"), "1 x"))
	AssertEqual("", Torn.Left())
	Raising := _SHS_Disk(, , "move m.pending.stage>m.pending")
	AssertEqual("Error: refused by the disk", _SHS_Thrown(() => _SHS_Prepare(Raising)), "an error reaches the caller")
	AssertEqual("", Raising.Left(), "after its scratch file is removed")
	for Path in ["", 5] {
		Untouched := _SHS_Disk()
		AssertEqual(0, _SHS_Prepare(Untouched, Path))
		AssertEqual("", Untouched.Trace, "no path, no file")
	}
	Default := _SHS_Disk()
	SuspendHandoffPrepare("m", Default.Fn("Write"), Default.Fn("Read"), Default.Fn("Move"), Default.Fn("Delete"))
	AssertEqual("m.pending=1", Default.Left())
}
Test("suspend hand-off: a preparation is read back before it counts (suspend-handoff-steps)", _SHS_APreparationIsReadBack)

_SHS_ACommitMovesItsOwn() {
	Commit := (Disk, Path := "m", Content := "1 x") => SuspendHandoffCommit(Path, Disk.Fn("Read"), Disk.Fn("Move"), Content)
	Disk := _SHS_Disk(Map("m.pending", "1 x"))
	AssertEqual(1, Commit(Disk))
	AssertEqual("read m.pending,move m.pending>m", Disk.Trace)
	AssertEqual("m=1 x", Disk.Left())
	for Other in ["1", "1 y", "1 x "] {
		Foreign := _SHS_Disk(Map("m.pending", Other))
		AssertEqual(0, Commit(Foreign), "an intent of <" . Other . "> is another reload's")
		AssertEqual("read m.pending", Foreign.Trace)
	}
	AssertEqual(0, Commit(_SHS_Disk()), "nothing was prepared")
	AssertEqual(0, Commit(_SHS_Disk(Map("m.pending", "1 x"), "move m.pending>m")))
	AssertEqual(0, Commit(_SHS_Disk(), ""))
	AssertEqual(0, Commit(_SHS_Disk(), 5))
	Default := _SHS_Disk(Map("m.pending", "1"))
	AssertEqual(1, SuspendHandoffCommit("m", Default.Fn("Read"), Default.Fn("Move")))
}
Test("suspend hand-off: a commit publishes only its own preparation (suspend-handoff-steps)", _SHS_ACommitMovesItsOwn)

_SHS_ARetractionLeavesOthers() {
	Retract := (Disk, Path := "m") => SuspendHandoffRetract(Path, "1 x", Disk.Fn("Exists"), Disk.Fn("Read"), Disk.Fn("Delete"))
	for Row in [
		["1 x", "", 1, "exists m,read m,delete m", ""],
		["1 y", "", 1, "exists m,read m", "m=1 y"],
		["1 x", "read m", 0, "exists m,read m", "m=1 x"],
		["1 x", "delete m", 0, "exists m,read m,delete m", "m=1 x"]
	] {
		Disk := _SHS_Disk(Map("m", Row[1]), Row[2])
		AssertEqual(Row[3], Retract(Disk), Row[1] . " refusing <" . Row[2] . ">")
		AssertEqual(Row[4], Disk.Trace)
		AssertEqual(Row[5], Disk.Left())
	}
	Absent := _SHS_Disk()
	AssertEqual(1, Retract(Absent), "no marker is a retracted one")
	AssertEqual("exists m", Absent.Trace)
	for Path in ["", 5]
		AssertEqual(1, Retract(Absent, Path))
	AssertEqual("exists m", Absent.Trace)
}
Test("suspend hand-off: a retraction deletes only its own marker (suspend-handoff-steps)", _SHS_ARetractionLeavesOthers)

_SHS_AnAbortClearsBothScratchFiles() {
	Abort := (Disk, Path := "m") => SuspendHandoffAbort(Path, Disk.Fn("Exists"), Disk.Fn("Delete"))
	Whole := "exists m.pending.stage,delete m.pending.stage,exists m.pending.stage,"
		. "exists m.pending,delete m.pending,exists m.pending"
	Disk := _SHS_Disk(Map("m", "live", "m.pending", "a", "m.pending.stage", "b"))
	AssertEqual(1, Abort(Disk))
	AssertEqual(Whole, Disk.Trace)
	AssertEqual("m=live", Disk.Left(), "the live marker is never an abort's to delete")
	AssertEqual(1, Abort(Disk), "a second abort finds nothing")
	; One failure is reported, and the other file is still removed.
	for Failure in ["delete m.pending.stage", "delete m.pending"] {
		for Raises in [false, true] {
			Disk := _SHS_Disk(Map("m.pending", "a", "m.pending.stage", "b"), Raises ? "" : Failure, Raises ? Failure : "")
			AssertEqual(0, Abort(Disk), Failure)
			AssertEqual(Failure == "delete m.pending" ? "m.pending=a" : "m.pending.stage=b", Disk.Left())
		}
	}
	for Probe in ["exists m.pending.stage", "exists m.pending"]
		AssertEqual(0, Abort(_SHS_Disk(, , Probe)), "an unreadable folder proves nothing: " . Probe)
	; A deletion that answers yes and leaves the file is a failure too.
	AssertEqual(0, SuspendHandoffAbort("m", (*) => true, (*) => true))
	AssertEqual(1, SuspendHandoffAbort("", (*) => true, (*) => true))
	AssertEqual(1, SuspendHandoffAbort(5, (*) => true, (*) => true))
	Disk := _SHS_Disk(Map("m.pending", "a"), "delete m.pending")
	AssertEqual(0, SuspendHandoffDiscardPending("m", Disk.Fn("Exists"), Disk.Fn("Delete"), Disk.Fn("Failed")))
	AssertEqual("discard-pending m", Disk.Said)
	AssertEqual(0, SuspendHandoffDiscardPending("m", Disk.Fn("Exists"), Disk.Fn("Delete")), "a report is optional")
	Clean := _SHS_Disk()
	AssertEqual(1, SuspendHandoffDiscardPending("m", Clean.Fn("Exists"), Clean.Fn("Delete"), Clean.Fn("Failed")))
	AssertEqual("", Clean.Said)
}
Test("suspend hand-off: an abort removes the scratch files and nothing else (suspend-handoff-steps)",
	_SHS_AnAbortClearsBothScratchFiles)

_SHS_EveryStepNeedsItsCallbacks() {
	Yes := (*) => true
	Steps := [["Suspend hand-off preparation requires filesystem callbacks.", SuspendHandoffPrepare.Bind("m"), 4],
		["Suspend hand-off commit requires read and move callbacks.", SuspendHandoffCommit.Bind("m"), 2],
		["Suspend hand-off retraction requires filesystem callbacks.", SuspendHandoffRetract.Bind("m", "1"), 3],
		["Suspend hand-off abort requires filesystem callbacks.", SuspendHandoffAbort.Bind("m"), 2],
		["Suspend hand-off requires prepare and reload callbacks.", SuspendHandoffReload.Bind(false, "m"), 2],
		["Suspend hand-off requires filesystem and toggle callbacks.", SuspendHandoffConsume.Bind("m", false), 4]]
	for Step in Steps {
		loop Step[3] {
			Callbacks := []
			loop Step[3]
				Callbacks.Push(Yes)
			Callbacks[A_Index] := 0
			AssertEqual("TypeError: " . Step[1], _SHS_Thrown(Step[2].Bind(Callbacks*)), "callback " . A_Index)
		}
	}
	for Content in ["", 1] {
		AssertEqual("ValueError: Suspend hand-off intent must be a non-empty string.",
			_SHS_Thrown(SuspendHandoffPrepare.Bind("m", Yes, Yes, Yes, Yes, Content)))
		AssertEqual("ValueError: Suspend hand-off intent must be a non-empty string.",
			_SHS_Thrown(SuspendHandoffCommit.Bind("m", Yes, Yes, Content)))
		AssertEqual("ValueError: Suspend hand-off intent must be a non-empty string.",
			_SHS_Thrown(SuspendHandoffRetract.Bind("m", Content, Yes, Yes, Yes)))
	}
}
Test("suspend hand-off: a step refuses to run without its callbacks (suspend-handoff-steps)", _SHS_EveryStepNeedsItsCallbacks)





; =============================
; =============================
; ======= 2/ The Reload =======
; =============================
; =============================

_SHS_AReloadPreparesOnlyAPause() {
	for Row in [
		; paused, path, prepared, reload's answer, cancel's answer -> answer, calls, reports
		[true, "m", 1, 1, 1, 1, "prepare m,before,reload", ""],
		[false, "m", 1, 1, 1, 1, "before,reload", ""],
		[false, "", 0, 1, 1, 1, "before,reload", ""],
		[true, "", 1, 1, 1, 0, "", "prepare "],
		[true, "m", 0, 1, 1, 0, "prepare m", "prepare m"],
		[true, "m", 1, 0, 1, 0, "prepare m,before,reload,cancel m", ""],
		[true, "m", 1, 2, 1, 0, "prepare m,before,reload,cancel m", ""],
		[true, "m", 1, "1", 1, 0, "prepare m,before,reload,cancel m", ""],
		[true, "m", 1, 0, 0, 0, "prepare m,before,reload,cancel m", "cancel m"],
		[true, "m", 1, 0, "1", 0, "prepare m,before,reload,cancel m", "cancel m"],
		[true, "m", 1, 0, "raise", 0, "prepare m,before,reload,cancel m", "cancel m"],
		[false, "m", 1, 0, 1, 0, "before,reload", ""]
	] {
		Trace := [], Disk := _SHS_Disk()
		Answer := SuspendHandoffReload(Row[1], Row[2], _SHS_Step.Bind(Trace, "prepare", Row[3]), _SHS_Step.Bind(Trace, "reload", Row[4]),
			_SHS_Step.Bind(Trace, "before", 1), Disk.Fn("Failed"), _SHS_Step.Bind(Trace, "cancel", Row[5]))
		AssertEqual(Row[6], Answer, "row " . A_Index)
		AssertEqual(Row[7], _RTP_Join(Trace), "row " . A_Index)
		AssertEqual(Row[8], Disk.Said, "row " . A_Index)
	}
	; The optional callbacks are optional, and a paused reload without a cancel says so.
	AssertEqual(0, SuspendHandoffReload(true, "m", (*) => 1, () => 0))
	AssertEqual(0, SuspendHandoffReload(true, "m", (*) => 0, () => 1))
	Disk := _SHS_Disk()
	SuspendHandoffReload(true, "m", (*) => 1, () => 0, 0, Disk.Fn("Failed"))
	AssertEqual("cancel m", Disk.Said)
}
_SHS_Step(Trace, Name, Answer, Path := "") {
	Trace.Push(Name . (Path == "" ? "" : " " . Path))
	if Answer == "raise"
		throw Error("refused")
	return Answer
}
Test("suspend hand-off: a pause is prepared before the reload and withdrawn after a refusal (suspend-handoff-steps)",
	_SHS_AReloadPreparesOnlyAPause)





; ================================
; ================================
; ======= 3/ The Next Boot =======
; ================================
; ================================

_SHS_Consume(Disk, IsSuspended := false, Path := "m") {
	return SuspendHandoffConsume(Path, IsSuspended, Disk.Fn("Exists"), Disk.Fn("Move"), Disk.Fn("Delete"),
		() => Disk.Trace .= ",toggle", () => Disk.Trace .= ",before", Disk.Fn("Failed"))
}

_SHS_AMarkerIsConsumedOnce() {
	for Row in [
		; files, paused already, what fails, whether it raises -> answer, calls, reports, files left
		[["m"], false, "", 0, 1, "exists m.claim,exists m,move m>m.claim new,delete m.claim,before,toggle", "", ""],
		[["m"], true, "", 0, 1, "exists m.claim,exists m,move m>m.claim new,delete m.claim", "", ""],
		[["m.claim"], false, "", 0, 1, "exists m.claim,exists m,delete m.claim,before,toggle", "", ""],
		[["m", "m.claim"], false, "", 0, 1, "exists m.claim,exists m,delete m,delete m.claim,before,toggle", "", ""],
		[[], false, "", 0, 1, "exists m.claim,exists m", "", ""],
		[["m"], false, "exists m.claim", 1, 0, "exists m.claim", "probe m", "m=1"],
		[["m"], false, "exists m", 1, 0, "exists m.claim,exists m", "probe m", "m=1"],
		[["m"], false, "move m>m.claim new", 0, 0, "exists m.claim,exists m,move m>m.claim new", "claim m", "m=1"],
		[["m"], false, "move m>m.claim new", 1, 0, "exists m.claim,exists m,move m>m.claim new", "claim m", "m=1"],
		[["m", "m.claim"], false, "delete m", 0, 0, "exists m.claim,exists m,delete m", "coalesce m", "m=1,m.claim=1"],
		[["m", "m.claim"], false, "delete m", 1, 0, "exists m.claim,exists m,delete m", "coalesce m", "m=1,m.claim=1"],
		[["m"], false, "delete m.claim", 0, 0, "exists m.claim,exists m,move m>m.claim new,delete m.claim", "consume m.claim", "m.claim=1"],
		[["m"], false, "delete m.claim", 1, 0, "exists m.claim,exists m,move m>m.claim new,delete m.claim", "consume m.claim", "m.claim=1"]
	] {
		Files := Map()
		for Path in Row[1]
			Files[Path] := "1"
		Disk := _SHS_Disk(Files, Row[4] ? "" : Row[3], Row[4] ? Row[3] : "")
		AssertEqual(Row[5], _SHS_Consume(Disk, Row[2]), "row " . A_Index)
		AssertEqual(Row[6], Disk.Trace, "row " . A_Index)
		AssertEqual(Row[7], Disk.Said, "row " . A_Index)
		AssertEqual(Row[8], Disk.Left(), "row " . A_Index)
	}
	Nowhere := _SHS_Disk()
	AssertEqual(1, _SHS_Consume(Nowhere, false, ""))
	AssertEqual("", Nowhere.Trace)
	Quiet := _SHS_Disk(Map("m", "1"), "delete m.claim")
	AssertEqual(0, SuspendHandoffConsume("m", false, Quiet.Fn("Exists"), Quiet.Fn("Move"), Quiet.Fn("Delete"), (*) => 0),
		"a report is optional")
}
Test("suspend hand-off: a boot restores one pause from its marker, or says why not (suspend-handoff-steps)",
	_SHS_AMarkerIsConsumedOnce)
