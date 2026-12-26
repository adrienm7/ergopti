; tests/unit/hotstrings/engine/personal/saving/test_write_steps.ahk

; ==============================================================================
; MODULE: Writing The Personal File, Step By Step
; DESCRIPTION:
; The new text is written beside the file, checked, then takes its place. At
; every step that fails the user keeps their file and the log says why.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The replace =======
; ==============================
; ==============================

; What each step does in a test: it is noted, then answers or throws.
_PWS_Step(Steps, Name, Answer := 1) {
	Run(Args*) {
		Steps.Push(Name)
		if Answer is Error
			throw Answer
		return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
	}
	return Run
}

; Writes « new » over a file holding « old » with the given steps. Answers
; « result steps text log ».
_PWS_Write(Given, NewFile := "new") {
	Steps := []
	Body(Path, Logged) {
		Write(Name, Default := 1) => Given.HasOwnProp(Name) ? _PWS_Step(Steps, Name, Given.%Name%) : Default
		Stage := (File, Text) => FSWriteDurable(File, Text)
		Writer := _PWS_Step(Steps, "write", Given.HasOwnProp("write") ? Given.write : Stage)
		Replacer := Given.HasOwnProp("replace") ? _PWS_Step(Steps, "replace", Given.replace) : 0
		Answer := _PersonalTomlWriteAtomic(Path, NewFile, Writer, Replacer, Write("delete", 0), Write("authorize", 0), Write("publish", 0))
		SplitPath Path, , &Folder
		loop files Folder . "\*.tmp"
			Steps.Push("left behind")
		return Answer . " " . _JoinParts(Steps) . " / " . FSReadUtf8Exact(Path) . " / " . RegExReplace(_PRS_Take(Logged), "FILE\.[\d-]+\.tmp", "STAGE")
	}
	return _PRS_WithFile("old", Body)
}

_PWS_Replaces() {
	Says(Given, Expected) => AssertTrue(_PWS_Write(Given) == Expected, _PWS_Write(Given))
	Says({}, "1 write / new / ")
	Says({ authorize: 1, publish: 1 }, "1 write authorize publish / new / ")
	Kept := " / old / PersonalToml: "
	for Answer in [0, 2, "yes"]
		Says({ write: Answer }, "0 write" . Kept . "Writing staging file for 'FILE' was refused. The previous contents are intact.")
	Says({ write: Error("disk full") }, "0 write" . Kept . "Writing staging file for 'FILE' failed: disk full. The previous contents are intact.")
	for Answer in [0, "yes"]
		Says({ authorize: Answer }, "0 write authorize" . Kept . "Authorization before publishing 'FILE' was refused. The previous contents are intact.")
	Says({ authorize: 2 }, "1 write authorize / new / ")
	Says({ authorize: Error("closed") }, "0 write authorize" . Kept . "Authorization before publishing 'FILE' failed: closed. The previous contents are intact.")
	for Answer in [0, 2, "yes"]
		Says({ replace: Answer }, "0 write replace" . Kept . "Atomic replace of 'FILE' was refused. The previous contents are intact.")
	Says({ replace: Error("held") }, "0 write replace" . Kept . "Atomic replace of 'FILE' failed: held. The previous contents are intact.")
	Says({ write: (File, Text) => (FSWriteDurable(File, Text), 0), delete: 0 }, "0 delete write delete left behind / old / PersonalToml: Could not clean unpublished staging file 'STAGE': delete adapter returned false"
		. " | PersonalToml: Writing staging file for 'FILE' was refused. The previous contents are intact. | PersonalToml: Could not clean unpublished staging file 'STAGE': delete adapter returned false")
	Says({ delete: Error("held") }, "1 delete write / new / PersonalToml: Could not clean unpublished staging file 'STAGE': held")
}
Test("personal write: a step that fails leaves the file as it was (personal-write-steps)", _PWS_Replaces)

; The file is written, but the driver could not take it over.
_PWS_NotTaken() {
	Told := []
	Report(What, Code, Detail, Loud) => (Told.Push(What . "|" . Code . "|" . Detail . "|" . Loud), false)
	Says(Given, Expected) {
		Text := _HUI_With([[ConfigReportPersistenceFailure, Report]], () => _PWS_Write(Given))
		AssertTrue(Text == Expected, Text)
	}
	Start := "0 write publish / new / PersonalToml: Atomic replacement of 'FILE' succeeded, but live publication "
	Says({ publish: Error("busy") }, Start . "failed: busy. Verify the current image and reload if stale.")
	for Answer in [0, 2, "yes"]
		Says({ publish: Answer }, Start . "was refused. Verify the current image and reload if stale.")
	AssertEqual("personal TOML live publication|0|The durable target was replaced, but live publication was not acknowledged. Verify the current image and reload if stale.|0", Told[1])
	AssertEqual(4, Told.Length)
	Body(Path, Logged) {
		AssertTrue(_PersonalTomlWriteAtomic(Path, "new", , , , , "nobody") == false)
		AssertEqual("PersonalToml: Refusing to write 'FILE': the live-publication callback is not callable.", _PRS_Take(Logged))
		AssertEqual("old", FSReadUtf8Exact(Path))
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: a text the driver could not take over is reported (personal-write-steps)", _PWS_NotTaken)

_PWS_Native() {
	Body(Path, Logged) {
		Seen := [], Text := "é new"
		Write(Args*) => _PersonalTomlWriteAtomic(Path, Args*)
		AssertTrue(Write(Text, , , , () => (Seen.Push("allowed " . (A_IsCritical > 0)), 1), () => (Seen.Push("taken " . (A_IsCritical > 0)), 1), , , , () => Seen.Push("last")) == true)
		AssertEqual("allowed 1 last taken 1", _JoinParts(Seen), "nothing interrupts the two decisions")
		AssertTrue(FSReadUtf8Exact(Path) == Text)
		AssertTrue(Write("", , , ) == true && FSReadUtf8Exact(Path) == "", "an empty text is a text")
		Write(Text)
		for Args in [["z", , , , () => 0], ["z", , , , () => "yes"], ["z", , , , _PWS_Step([], "", Error("closed"))], ["z", , , , , , , , , "nobody"]] {
			AssertTrue(Write(Args*) == false)
			AssertTrue(InStr(_PRS_Take(Logged), "PersonalToml: Owned personal publication was refused: ") == 1)
			AssertTrue(FSReadUtf8Exact(Path) == Text)
		}
		Critical("On")
		Answer := Write("last"), Held := A_IsCritical, Critical("Off")
		AssertEqual("1 1 last", Answer . " " . (Held > 0) . " " . FSReadUtf8Exact(Path))
		SplitPath Path, , &Folder
		loop files Folder . "\*"
			AssertEqual("words.toml", A_LoopFileName, "nothing is left beside it")
		AssertTrue(_PersonalTomlWriteAtomic("", "z") == false && _PRS_Take(Logged) != "", "no place to write")
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: the driver's own steps do the same (personal-write-steps)", _PWS_Native)

_PWS_Cleanup() {
	Seen := []
	Warn(Path, Detail) => Seen.Push(Path . ": " . Detail)
	AssertTrue(_PersonalTomlCleanupStage("A", (Path) => Path == "A", Warn) == true)
	AssertTrue(_PersonalTomlCleanupStage("A", (Path) => 0, Warn) == false)
	AssertTrue(_PersonalTomlCleanupStage("A", _PWS_Step([], "", Error("held")), Warn) == false)
	AssertEqual("A: delete adapter returned false A: held", _JoinParts(Seen))
	Body(Path, Logged) {
		AssertTrue(_PersonalTomlCleanupStage(Path) == true && !FileExist(Path), "the file is deleted")
		AssertTrue(_PersonalTomlCleanupStage(Path) == true, "nothing to delete is as good")
		AssertTrue(_PersonalTomlCleanupStage(Path, (*) => 0, _PWS_Step([], "", Error("mute"))) == false)
		AssertEqual("PersonalToml: Could not report staging residue for 'FILE': mute", _PRS_Take(Logged))
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: a working file that stays is named in the log (personal-write-steps)", _PWS_Cleanup)





; ===============================
; ===============================
; ======= 2/ Small change =======
; ===============================
; ===============================

_PWS_Patch() {
	Body(Path, Logged) {
		Refused(Expected, Args*) {
			AssertTrue(_PersonalTomlCommitPatch(Args*) == false)
			Said := _PRS_Take(Logged)
			AssertTrue(Said == Expected, Said)
			AssertEqual("old", FSReadUtf8Exact(Path))
			Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
			AssertTrue(_PersonalTomlWriteLeaseRelease(Lease), "the file is free again")
		}
		Add := (Text) => Text . "+"
		Refused("PersonalToml: Refusing to patch 'FILE': no candidate builder was provided.", Path, 0)
		Refused("PersonalToml: Refusing to patch 'FILEx': the durable source file does not exist.", Path . "x", Add)
		Refused("PersonalToml: Reading 'FILE' for a metadata patch failed: held. The previous contents are intact.", Path, Add, _PWS_Step([], "", Error("held")))
		Refused("PersonalToml: Refusing to patch 'FILE': its reader returned a non-string snapshot.", Path, Add, (*) => 3)
		Refused("PersonalToml: Building a metadata patch for 'FILE' failed: broken. The previous contents are intact.", Path, _PWS_Step([], "", Error("broken")))
		Refused("PersonalToml: Refusing to patch 'FILE': its builder returned non-string content.", Path, (*) => 3)
		Unread := (File) => (_TomlUnreadableFiles[File] := true, "")
		Refused("PersonalToml: Refusing to patch 'FILE': its current contents could not be read. The previous contents are intact.", Path, Add, Unread)
		_TomlUnreadableFiles.Delete(Path)
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		AssertTrue(_PersonalTomlCommitPatch(Path, Add) == false)
		AssertEqual("PersonalToml: Refusing to patch 'FILE': another personal TOML transaction is already in progress.", _PRS_Take(Logged))
		_PersonalTomlWriteLeaseRelease(Lease)
		Critical("On")
		Answer := _PersonalTomlCommitPatch(Path, Add), Held := A_IsCritical, Critical("Off")
		AssertEqual("1 1 old+", Answer . " " . (Held > 0) . " " . FSReadUtf8Exact(Path))
		AssertTrue(_PersonalTomlCommitPatch(Path, Add, , , , , () => 0) == false)
		AssertTrue(_PersonalTomlCommitPatch(Path, Add, (*) => "read") == true)
		AssertEqual("read+", FSReadUtf8Exact(Path))
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: a small change to the file is whole or refused (personal-write-steps)", _PWS_Patch)
