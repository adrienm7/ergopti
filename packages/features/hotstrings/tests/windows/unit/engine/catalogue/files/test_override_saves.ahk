; tests/unit/hotstrings/engine/catalogue/files/test_override_saves.ahk

; ==============================================================================
; MODULE: Saving the Override File, Step by Step
; DESCRIPTION:
; A save writes a copy, checks it, and puts it in place of the file. Whatever
; step fails, the user's file keeps its text, no copy is left behind, and the
; log says which step it was.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Refused before writing =======
; =========================================
; =========================================

global _OSV_TEXT := "[rolls]`npriority = 3`n"

; The save is refused, says Expected and leaves the folder as it was.
_OSV_Refused(Path, Logged, Expected, Args*) {
	global _OSV_TEXT
	AssertTrue(_SaveOverrides(Args*) == false, Expected)
	AssertExact(Expected == "" ? "" : "ERROR HotstringsConfig: " . Expected, _PRS_Take(Logged))
	_OSV_Alone(Path, _OSV_TEXT)
}

; The file holds Text and nothing else is in its folder.
_OSV_Alone(Path, Text) {
	Names := ""
	loop files, Path . "\..\*"
		Names .= A_LoopFileName . " "
	AssertExact("overrides.toml ", Names)
	AssertExact(Text, FSReadUtf8Exact(Path))
}

_OSV_Before() {
	global _OSV_TEXT
	Body(Path, Logged) {
		global _HotstringsOverridesPath
		Refused := _OSV_Refused.Bind(Path, Logged), Live := _HotstringsOverrides
		NoPlace := "Cannot write overrides before HotstringsConfigInit has provided a target path. The change is NOT persisted."
		Refused(NoPlace, Live, , , ""), Refused(NoPlace, Live, , , 5)
		_HotstringsOverridesPath := ""
		Refused(NoPlace, Live)
		_HotstringsOverridesPath := Path
		NoCall := "Cannot write overrides: a transaction callback is not callable. The change is NOT persisted."
		Refused(NoCall, Live, , , , "x"), Refused(NoCall, Live, , , , 5), Refused(NoCall, Live, , , , , "x"), Refused(NoCall, Live, , , , , 5)
		Refused("Cannot write overrides: the candidate state is not a Map. The change is NOT persisted.", 5)
		NoOrigin := "Cannot write overrides without the source receipt captured with the candidate. Reload is required."
		Refused(NoOrigin, Map()), Refused(NoOrigin, Live.Clone())
		Refused(NoOrigin, Map(), , , , , , , {})
		Refused("", Live, , , , , , , , "x"), Refused("", Live, , , , , , , , 5)
		Changed := "Cannot write overrides because their admitted source changed. Reload is required."
		Refused(Changed, Live, , , , (*) => 0), Refused(Changed, _ParseOverrides(Path), , , , , (*) => 1)
		Refused(Changed, Live, , , , , , , , _ConfigWriteLeaseTryAcquire(Path . ".other", "probe"))
		_ConfigWriteLeaseRelease(_ConfigWriteLeaseOwners()[_ConfigWriteLeaseKey(Path . ".other")])
		Live["a b"] := Live["rolls"]
		Refused("Cannot write overrides: invalid category identifier. The change is NOT persisted.", Live)
		Live.Delete("a b")
		_EXP_WithPorts(Map(_HotstringsOverrideSourceIsRepresentable, (This, File, &Why, *) => (Why := "too rich", 0)),
			() => Refused("Cannot rewrite overrides without losing source data: too rich. The existing file and live state are unchanged.", Live))
		_HUI_With([[FSResolveAbsolutePath, Broken]], () => Refused("Cannot capture the override publication target: no luck.", Live))
	}
	Broken(*) {
		throw Error("no luck")
	}
	_ORL_With(_OSV_TEXT, Body)
}
Test("override save: a save that cannot be sure writes nothing (override-saves)", _OSV_Before)





; ===============================
; ===============================
; ======= 2/ Failed steps =======
; ===============================
; ===============================

; Saves with the given writer (0 for the driver's own) and what replaces the file.
_OSV_Steps() {
	global _OSV_TEXT
	Kept := " The previous contents are intact and the change is NOT persisted."
	Write(Stage, Text) => FSWriteDurable(Stage, Text)
	Move(Stage, Target) => (FileMove(Stage, Target, true), 1)
	Broken(*) {
		throw Error("no luck")
	}
	; Accepts the first look, then answers.
	Second(Answer) {
		Looks := 0
		return (*) => ++Looks == 1 ? 1 : HasMethod(Answer, "Call") ? Answer.Call() : Answer
	}
	Body(Path, Logged) {
		Refused := _OSV_Refused.Bind(Path, Logged), Live := _HotstringsOverrides
		HalfWritten(Stage, Text) {
			FileAppend("half", Stage)
			throw Error("no luck")
		}
		Refused("Failed to write override staging file for 'FILE': no luck." . Kept, Live, HalfWritten, Move)
		for Answer in [0, "1", 2]
			Refused("Writing override staging file for 'FILE' was refused." . Kept, Live, ((Value, Stage, Text) => (Write(Stage, Text), Value)).Bind(Answer), Move)
		_HUI_With([[FSUtf8ExactMatches, (*) => 0]],
			() => Refused("Override staging file for 'FILE' failed exact readback validation." . Kept, Live, , Move))
		for Answer in [0, "1", 2]
			Refused("Authorization before publishing override file 'FILE' was refused." . Kept, Live, Write, Move, , Second(Answer))
		Refused("Authorization before publishing override file 'FILE' raised: no luck." . Kept, Live, Write, Move, , Second(Broken))
		Answers := [1, 0, 1, 1]
		Refused("Authorization before publishing override file 'FILE' was refused." . Kept, Live, Write, Move, , (*) => Answers.RemoveAt(1))
		Refused("Atomic replacement of override file 'FILE' raised: no luck." . Kept, Live, Write, Broken)
		Failing(Value, *) {
			A_LastError := 5
			return Value
		}
		for Answer in [0, "1", 2]
			Refused("Atomic replacement of override file 'FILE' failed (Windows error 5)." . Kept, Live, Write, Failing.Bind(Answer))
		_HUI_With([[FSConfigAtomicMoveReplace, (*) => Failing(0)]],
			() => Refused("Atomic replacement of override file 'FILE' failed (Windows error 5)." . Kept, Live, Write))
		Refused("The published override image is not the staged candidate. Reload is required.", Live, Write, (*) => 1)
		Refused("Authorization before publishing override file 'FILE' was refused." . Kept, Live, Write, , , Second(0))
	}
	_ORL_With(_OSV_TEXT, Body)
}
Test("override save: a failed step leaves the file and no copy (override-saves)", _OSV_Steps)

; The file is written but the settings in use could not follow.
_OSV_NotLive() {
	global _OSV_TEXT
	Write(Stage, Text) => FSWriteDurable(Stage, Text)
	Move(Stage, Target) => (FileMove(Stage, Target, true), 1)
	Broken(*) {
		throw Error("no luck")
	}
	Why := "ERROR HotstringsConfig: Override file 'FILE' was replaced but live publication "
	for Row in [[(*) => 0, "was refused. Reload is required."], [(*) => "1", "was refused. Reload is required."], [(*) => 2, "was refused. Reload is required."],
		[Broken, "raised: no luck. Reload is required."]] {
		Publish := Row[1], Told := Row[2]
		_ORL_With(_OSV_TEXT, Adapted.Bind(Publish, Told)), _ORL_With(_OSV_TEXT, Native.Bind(Publish))
	}
	Adapted(Publish, Told, Path, Logged) {
		Before := _HotstringsOverrideSourceFor(_HotstringsOverrides, Path)
		AssertTrue(_SaveOverrides(_HotstringsOverrides, Write, Move, , , Publish) == false)
		AssertExact(Why . Told, _PRS_Take(Logged))
		AssertTrue(_HotstringsOverrideSourceFor(_HotstringsOverrides, Path) == Before, "the settings keep their older origin")
	}
	Native(Publish, Path, Logged) {
		Calls := []
		_HUI_With([[ConfigReportPersistenceFailure, _HUI_Note(Calls, "told", 0)]],
			() => AssertTrue(_SaveOverrides(_HotstringsOverrides, , , , , Publish) == 0))
		AssertExact("told:hotstring override publication|0|Native replacement occurred, but the live projection was not acknowledged. Verify the current file and reload. "
			. (Publish == Broken ? "no luck" : "") . "|0", _HUI_Join(Calls))
		AssertEqual(0, Logged.Length)
	}
}
Test("override save: a file ahead of the settings in use is reported (override-saves)", _OSV_NotLive)

; The driver's own way: a held copy renamed over the file.
_OSV_Native() {
	global _OSV_TEXT
	Body(Path, Logged) {
		Live := _HotstringsOverrides
		With(Expected, Answer, Renamed, Durable) {
			Calls := []
			Publish(This, Target, Text, Suffix, &Detail, StageFn, Preflight, Admission, Replaces, &Publication) {
				AssertExact(Path . " 1", Target . " " . Replaces)
				AssertEqual(1, RegExMatch(Suffix, "^\." . A_ScriptHwnd . "-\d+\.tmp$"))
				Detail := "no luck", Publication := { renamed: Renamed, durable: Durable }
				return Answer
			}
			_HUI_With([[ConfigReportPersistenceFailure, _HUI_Note(Calls, "told", 0)]],
				() => _EXP_WithPorts(Map(FSWriteReplaceOwned, Publish), () => AssertTrue(_SaveOverrides(Live) == 0)))
			AssertExact(Expected, _PRS_Take(Logged) . _HUI_Join(Calls))
			_OSV_Alone(Path, _OSV_TEXT)
		}
		Refused := "ERROR HotstringsConfig: Owned override publication was refused: no luck. No target was replaced."
		With(Refused, 0, false, false), With(Refused, "1", false, false), With(Refused, 2, false, false), With(Refused, 0, true, true), With(Refused, 0, false, true)
		With("told:hotstring override publication|0|A native replacement occurred without complete durable acknowledgement. Verify the saved image and reload if the live source is stale. no luck|0",
			0, true, false)
		With("told:hotstring override publication|0|Native replacement was acknowledged, but later readback could not confirm the candidate. Verify the current file and reload.|0",
			1, true, true)
	}
	_ORL_With(_OSV_TEXT, Body)
}
Test("override save: a held copy that does not take the file's place is reported (override-saves)", _OSV_Native)

; While the copy is held for its renaming, the owner of the file is looked up in
; memory: no file is read and no caller is asked, unless a caller without the
; file's lease has to be.
_OSV_LastLook() {
	global _OSV_TEXT
	Body(Path, Logged) {
		Live := _HotstringsOverrides, Asked := []
		Look(Expected, Args*) {
			Publish(This, Target, Text, Suffix, &Detail, StageFn, Preflight, Admission, Replaces, &Publication) {
				Detail := "", Publication := { renamed: false, durable: false }
				Asked.Length := 0
				Asked.Push(Admission.Call())
				return 0
			}
			_EXP_WithPorts(Map(FSWriteReplaceOwned, Publish), () => _HUI_With([[_FSSourceIsUnchanged, (*) => (Asked.Push("read"), 1)]],
				() => AssertTrue(_SaveOverrides(Live, 0, 0, Path, Args*) == false)))
			AssertExact(Expected, _HUI_Join(Asked, " "))
		}
		Allow(*) => (Asked.Push("ask"), 1)
		Lease := _ConfigWriteLeaseTryAcquire(Path, "probe")
		Look("1", Allow, 0, 0, 0, Lease)
		_ConfigWriteLeaseRelease(Lease)
		Look("1")
		Look("ask read 1", Allow)
	}
	_ORL_With(_OSV_TEXT, Body)
}
Test("override save: nothing is read while the copy is held (override-saves)", _OSV_LastLook)

; A file that was absent is created, never written over one that came meanwhile.
_OSV_CreatesOrReplaces() {
	global _OSV_TEXT
	Write(Stage, Text) => FSWriteDurable(Stage, Text)
	Body(Expected, Path, Logged) {
		Calls := []
		_HUI_With([[FSConfigAtomicMoveCreate, (*) => (Calls.Push("create"), 0)], [FSConfigAtomicMoveReplace, (*) => (Calls.Push("replace"), 0)]],
			() => AssertTrue(_SaveOverrides(_HotstringsOverrides, Write) == false))
		AssertExact(Expected, _HUI_Join(Calls))
	}
	_ORL_With(_OSV_TEXT, Body.Bind("replace")), _ORL_With(0, Body.Bind("create"))
}
Test("override save: an absent file is created, another one is replaced (override-saves)", _OSV_CreatesOrReplaces)





; =============================
; =============================
; ======= 3/ Good saves =======
; =============================
; =============================

_OSV_Good() {
	global _OSV_TEXT
	Seen := []
	Write(Stage, Text) => (Seen.Push(Stage, A_IsCritical), FSWriteDurable(Stage, Text))
	Move(Stage, Target) => (Seen.Push(Stage, Target, A_IsCritical), FileMove(Stage, Target, true), 1)
	Allow() => (Seen.Push("allow" . A_IsCritical), 1)
	Publish() => (Seen.Push("publish" . (A_IsCritical > 0)), 1)
	Reaped := []
	Body(Path, Logged) {
		global _HotstringsOverrides
		Live := _HotstringsOverrides
		Save(Args*) {
			Critical(40)
			Done := _SaveOverrides(Args*), After := A_IsCritical
			Critical("Off")
			AssertExact("1 40", (Done == true) . " " . After, "the caller stays uninterrupted")
			AssertExact("DEBUG HotstringsConfig: Override file written: 'FILE'.", _PRS_Take(Logged))
			_OSV_Alone(Path, _HotstringsOverrideSourceFor(_HotstringsOverrides, Path).Source["content"])
		}
		Save(Live, Write, Move, Path, Allow, Publish)
		AssertExact(Seen[2], Seen[6], "the copy that was written is the one that is moved")
		AssertEqual(1, RegExMatch(SubStr(Seen[2], StrLen(Path) + 1), "^\." . A_ScriptHwnd . "-(\d+)\.tmp$", &Number))
		AssertExact("allow0 | 0 | " . "allow1 | allow0 | " . Path . " | 0 | publish1", RegExReplace(StrReplace(_HUI_Join(Seen, " | "), Seen[2] . " | "), "allow(40|[1-9]\d*)", "allow1"),
			"only the last steps hold the keys back")
		Seen.Length := 0
		Live["rolls"].Priority := 4
		Save(Live, Write)
		AssertTrue(RegExMatch(SubStr(Seen[1], StrLen(Path) + 1), "-(\d+)\.tmp$", &Next) > 0)
		AssertEqual(Number[1] + 1, Next[1], "each copy has its own name")
		Live["rolls"].Priority := 5
		Save(Live)
		AssertContains(FileRead(Path, "UTF-8"), "priority = 5")
		Live["rolls"].Priority := 6
		Save(Live, , Move)
		FileDelete(Path)
		_HotstringsOverrides := Live := _ParseOverrides(Path)
		Save(Live)
		FileDelete(Path)
		_HotstringsOverrides := Live := _ParseOverrides(Path)
		Save(Live, Write)
		Candidate := Live.Clone(), Candidate["rolls"] := _HotstringsNewOverrideEntry(), Candidate["rolls"].Color := "#123"
		Origin := _HotstringsOverrideSourceFor(Live, Path)
		Take() {
			global _HotstringsOverrides
			_HotstringsOverrides := Candidate
			return 1
		}
		Save(Candidate, , , Path, , Take, , Origin)
		AssertExact("#123", _ParseOverrides(Path)["rolls"].Color)
		AssertExact(Path . "|" . StaleTempAgeMs(), Reaped[1])
		AssertEqual(7, Reaped.Length, "copies left by a stopped driver are cleaned at each save")
	}
	_ORL_With(_OSV_TEXT, Body, [_TOML_ReapStaleTemps, (Args*) => Reaped.Push(_HUI_Join(Args))])
}
Test("override save: the file is replaced and the settings remember it (override-saves)", _OSV_Good)

_OSV_LeftCopy() {
	Body(Path, Logged) {
		AssertTrue(_HotstringsRemoveOverrideStage(Path) == true)
		AssertFalse(FileExist(Path))
		AssertTrue(_HotstringsRemoveOverrideStage(Path) == true, "nothing to remove")
		DirCreate(Path)
		AssertTrue(_HotstringsRemoveOverrideStage(Path) == false)
		AssertContains(_PRS_Take(Logged), "ERROR HotstringsConfig: Failed to remove rejected override staging file 'FILE': ")
	}
	_ORL_With("", Body)
}
Test("override save: a copy that cannot be removed is reported (override-saves)", _OSV_LeftCopy)
