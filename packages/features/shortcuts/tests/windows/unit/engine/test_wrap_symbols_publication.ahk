; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_publication.ahk

; ==============================================================================
; MODULE: Wrap-symbol publication
; DESCRIPTION:
; What happens between the staging file and the live symbols when something goes
; wrong: a write or a replacement that fails, a file created or edited by another
; program at the last moment, a driver started again meanwhile. The user keeps the
; previous file and symbols, no staging file stays, and the log names the cause.
; Runs in the private world of test_wrap_symbols_catalogue.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_WSP_Throw(Message, *) {
	throw Error(Message)
}

_WSP_Answer(Value, *) => Value

; Records the calls of an adapter, then does what it stands for.
_WSP_Recorded(Calls, Name, Fn, Args*) {
	Calls.Push(Name)
	return Fn.Call(Args*)
}





; ===================================
; ===================================
; ======= 1/ Failing adapters =======
; ===================================
; ===================================

_WSP_FailingAdapters(World) {
	Written := "Writing staging file", Replaced := "Atomic replacement of"
	Cases := [
		["a refused write", (*) => false, 0, Written, "was refused"],
		["a write that answers text", (*) => "1", 0, Written, "was refused"],
		["a write that fails", _WSP_Throw.Bind("disk went away"), 0, Written, "failed: disk went away"],
		["a refused replacement", 0, (*) => false, Replaced, "was refused"],
		["a replacement that answers text", 0, (*) => "1", Replaced, "was refused"],
		["a replacement that answers 2", 0, (*) => 2, Replaced, "was refused"],
		["a replacement that fails", 0, _WSP_Throw.Bind("folder went away"), Replaced, "failed: folder went away"],
		["a replacement that did nothing", 0, (*) => 1, "did not match its candidate", "reload before retrying"]
	]
	for Row in Cases {
		_WSW_Refuses(World, _WSP_Toggle.Bind(World, Row), Row[4], Row[1])
		AssertContains(_WSW_Log(World, _WSP_Toggle.Bind(World, Row)), Row[5], Row[1])
	}
}

; An adapter that lies about its work leaves its own staging file behind.
_WSP_Toggle(World, Row) {
	Result := WrapSymbols_Toggle("(", Row[2], Row[3])
	if Row[5] == "reload before retrying"
		FileDelete(World.Root . "\*.tmp")
	return Result
}
Test("wrap symbols publication: a failing write or replacement keeps the file and says why",
	_WSW_Run.Bind(_WSP_FailingAdapters, _WSM_SETTINGS))

_WSP_SingleAdapters(World) {
	Calls := []
	Write := _WSP_Recorded.Bind(Calls, "write", FSWriteDurable)
	Replace := _WSP_Recorded.Bind(Calls, "replace", FSAtomicMoveReplace)
	Delete := _WSP_Recorded.Bind(Calls, "delete", (Path) => (FileDelete(Path), 1))
	AssertEqual(1, WrapSymbols_Toggle("(", Write), "only a writer")
	AssertEqual(1, WrapSymbols_Toggle("(", , Replace), "only a replacement")
	AssertEqual(1, WrapSymbols_Toggle("(", , , Delete), "only a cleanup")
	AssertEqual(2, Calls.Length, "each given adapter is used, the cleanup only on a refusal")
	AssertEqual("write", Calls[1])
	AssertEqual("replace", Calls[2])
	AssertEqual(0, WrapSymbols_Toggle("[", , (*) => false, Delete))
	AssertEqual("delete", Calls[3], "a refused stage goes through the given cleanup")
	AssertEqual("", _WSW_Stages(World))
	AssertEqual("(:1 [:1 | ab", _WSM_State(), "three changes were kept, the refused one was not")
	Gone := (Stage, Path) => (FileDelete(Path), 1)
	AssertContains(_WSW_Log(World, () => WrapSymbols_Toggle("(", , Gone), &Result), "did not match its candidate",
		"a replacement that lost the file")
	AssertEqual(0, Result)
}
Test("wrap symbols publication: each adapter given alone is the one used",
	_WSW_Run.Bind(_WSP_SingleAdapters, _WSM_SETTINGS))

_WSP_Cleanup(World) {
	Stage := World.Root . "\left.tmp"
	Log := _WSW_Log(World, () => _WS_CleanupStage(Stage), &Result)
	AssertEqual(1, Result, "a stage already gone is clean")
	AssertEqual("", Log, "and nothing is said about it")
	_WSW_Write(Stage, "left")
	AssertEqual(1, _WS_CleanupStage(Stage), "a stage left behind is removed")
	AssertEqual("", _WSW_Stages(World))
	AssertEqual(1, _WS_CleanupStage(Stage, (*) => 1), "a cleanup that says it is done")
	for Answer in [0, 2, "1", ""]
		AssertContains(_WSW_Log(World, _WS_CleanupStage.Bind(Stage, _WSP_Answer.Bind(Answer)), &Result),
			"the delete adapter refused it", "answer <" . Answer . ">"), AssertEqual(0, Result)
	AssertContains(_WSW_Log(World, () => _WS_CleanupStage(Stage, _WSP_Throw.Bind("still open")), &Result), "still open")
	AssertEqual(0, Result, "a stage that cannot be removed is reported")
}
Test("wrap symbols publication: a rejected staging file is removed or reported", _WSW_Run.Bind(_WSP_Cleanup))





; =================================================
; =================================================
; ======= 2/ Another program, another start =======
; =================================================
; =================================================

; The path of the receipt is asked once more just before the rename: a program that
; creates the file at that very moment is not overwritten.
_WSP_CreatedAtTheLastMoment(Writer, World, Save) {
	Receipt := _WS_CurrentSourceReceipt(World.Path)
	State := {Armed: false, Key: Receipt.path}
	Appear(This) {
		if State.Armed {
			State.Armed := false
			_WSW_Write(World.Path, "someone else's")
		}
		return State.Key
	}
	Receipt.DefineProp("path", {Get: Appear})
	Log := _WSW_Log(World, Save.Bind(Map("source", Receipt, "writer", Writer, "before", () => State.Armed := true)), &Result)
	AssertFalse(State.Armed, "the file did appear before the rename")
	AssertEqual(0, Result, "the change is refused")
	AssertEqual("someone else's", _WSW_Read(World.Path), "the other program's file is kept")
	AssertEqual("| ", _WSM_State(), "the live symbols too")
	AssertEqual("", _WSW_Stages(World))
}
Test("wrap symbols publication: a file created at the last moment is kept (held stage)",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_CreatedAtTheLastMoment.Bind(0))))
Test("wrap symbols publication: a file created at the last moment is kept (given writer)",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_CreatedAtTheLastMoment.Bind(FSWriteDurable))))

_WSP_BeforeTheRename(World, Save) {
	Calls := []
	Replace := (Args*) => (Calls.Push("replace"), FSAtomicMoveReplace(Args*))
	for Writer in [0, FSWriteDurable] {
		for Before in ["x", 5]
			_WSW_Refuses(World, Save.Bind(Map("writer", Writer, "before", Before)), "cutpoint is not callable",
				"cutpoint <" . Before . ">")
	}
	Edited := _WSM_SETTINGS . "# edited`n"
	Log := _WSW_Log(World, Save.Bind(Map("replace", Replace, "before", () => _WSW_Write(World.Path, Edited))), &Result)
	AssertEqual(0, Result, "a file edited at the last moment")
	AssertContains(Log, "changed before native publication")
	AssertEqual(0, Calls.Length, "is not replaced")
	AssertEqual(Edited, _WSW_Read(World.Path))
	_WSW_Write(World.Path, _WSM_SETTINGS)
	AssertEqual(1, Save.Call(Map("replace", Replace, "before", () => Calls.Push("before"))))
	AssertEqual("before", Calls[1], "the cutpoint comes just before the replacement")
	AssertEqual(2, Calls.Length)
}
Test("wrap symbols publication: a file edited at the last moment is not replaced",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_BeforeTheRename), _WSM_SETTINGS))

; A driver started again while the stage is written owns the symbols from then on.
_WSP_StartedAgain(World, Save) {
	global _WS_StateEpoch
	Calls := []
	Write := (Path, Text) => (FSWriteDurable(Path, Text), _WS_StateEpoch += 1, 1)
	Replace := (*) => (Calls.Push("replace"), 1)
	Log := _WSW_Log(World, Save.Bind(Map("writer", Write, "replace", Replace, "before", () => Calls.Push("before"))), &Result)
	AssertEqual(0, Result)
	AssertContains(Log, "Authorization before publishing", "the older change is no longer allowed")
	AssertEqual(0, Calls.Length, "so nothing is replaced")
	AssertEqual("", _WSW_Stages(World))
	AssertEqual(_WSM_SETTINGS, _WSW_Read(World.Path))
}
Test("wrap symbols publication: a change overtaken by a new start is dropped",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_StartedAgain), _WSM_SETTINGS))

_WSP_Authorization(World, Save) {
	global _WS_Config_Path, _WS_StateEpoch, _WS_LoadFailed
	Owner := _ConfigWriteLeaseCurrent(World.Path), Source := _WS_CurrentSourceReceipt(World.Path), Calls := []
	Expect(Context, Epoch := _WS_StateEpoch) {
		AssertEqual(0, _WS_AuthorizeCommit(Owner, World.Path, Epoch), Context)
		AssertEqual(0, _WS_BeforeHeldPublication(Owner, World.Path, Epoch, Source, () => Calls.Push("before")), Context)
		AssertEqual(0, _WS_LatchUnacknowledgedPublication(Source, World.Path, Epoch), Context . ": nothing to fence")
		AssertFalse(_WS_LoadFailed, Context)
	}
	Expect("an older state", _WS_StateEpoch - 1)
	_WS_Config_Path := World.Root . "\other.toml"
	Expect("another file")
	_WS_Config_Path := World.Path
	AssertEqual(0, _WS_LatchUnacknowledgedPublication(0, World.Path, _WS_StateEpoch), "a state with no receipt")
	AssertEqual(0, Calls.Length, "the cutpoint is reserved to a current change")
	AssertEqual(1, _WS_AuthorizeCommit(Owner, World.Path, _WS_StateEpoch))
	AssertEqual(1, _WS_LatchUnacknowledgedPublication(Source, World.Path, _WS_StateEpoch), "the current one is fenced")
	AssertTrue(_WS_LoadFailed)
}
Test("wrap symbols publication: only the current state and file are authorized",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_Authorization), _WSM_SETTINGS))





; =============================================================
; =============================================================
; ======= 3/ The file is written, the live state is not =======
; =============================================================
; =============================================================

; The file is replaced, then the live state changes hands before it is published.
_WSP_LiveStateChangedHands(World, Save) {
	global _WS_Custom, _WS_Config_Path, _WS_StateEpoch
	Custom := _WS_Custom, Epoch := _WS_StateEpoch
	Steps := [
		["other pairs", () => _WS_Custom := []],
		["another file", () => _WS_Config_Path := World.Root . "\other.toml"],
		["a newer state", () => _WS_StateEpoch += 1]
	]
	for Step in Steps {
		_WSW_Write(World.Path, _WSM_SETTINGS)
		Log := _WSW_Log(World, Save.Bind(Map("replace", _WSP_ReplaceThen.Bind(Step[2]))), &Result)
		AssertEqual(0, Result, Step[1] . ": the change is not said to be live")
		AssertContains(Log, "live publication was refused", Step[1])
		AssertContains(_WSW_Read(World.Path), 'char = "("', Step[1] . ": the file is the new one")
		_WS_Custom := Custom, _WS_Config_Path := World.Path, _WS_StateEpoch := Epoch
		AssertEqual("[:1 | ab", _WSM_State(), Step[1] . ": the live symbols are not")
	}
}

_WSP_ReplaceThen(Step, Stage, Path) {
	Moved := FSAtomicMoveReplace(Stage, Path)
	Step.Call()
	return Moved
}
Test("wrap symbols publication: a state that changed hands is not overwritten",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_LiveStateChangedHands), _WSM_SETTINGS))

_WSP_PublicationFails(World, Save) {
	Pairs := []
	Pairs.DefineProp("DefineProp", {Call: _WSP_Throw.Bind("pairs are sealed")})
	Log := _WSW_Log(World, Save.Bind(Map("custom", Pairs)), &Result)
	AssertEqual(0, Result)
	AssertContains(Log, "live publication failed: pairs are sealed")
	AssertEqual("[:1 | ab", _WSM_State(), "the live symbols are the old ones")
}
Test("wrap symbols publication: a failure after the file is written names its cause",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_PublicationFails), _WSM_SETTINGS))

; The disk never confirmed the replaced file: the user is told what is true.
_WSP_NeverConfirmed(Overtaken, Words, World) {
	Unconfirmed(This, Path, Content, Suffix, &Detail, Stage, Before, Admission, Existing, &Publication) {
		Publication := {renamed: true, durable: false}
		Detail := "flush refused"
		if Overtaken
			WrapSymbols_Init(World.Root . "\")
		return false
	}
	Notices := []
	Notice := (This, Message, Options) => (Notices.Push(Options["level"]), true)
	Answer := {Value: -1}
	Change := () => _WSW_Log(World, () => Answer.Value := WrapSymbols_Toggle("("))
	Log := _WSV_Instead(NotifierSend, Notice, () => _WSV_Instead(FSWriteReplaceOwned, Unconfirmed, Change))
	AssertEqual(0, Answer.Value)
	AssertEqual(1, Notices.Length, "the user is told once")
	AssertContains(Log, "Could not persist wrap-symbol publication: the file was replaced but durable completion was not acknowledged; "
		. Words . "flush refused")
}
Test("wrap symbols publication: an unconfirmed file is reported and fenced", _WSW_Run.Bind(
	_WSP_NeverConfirmed.Bind(false, "the old live projection was fenced pending a reload. "), _WSM_SETTINGS))
Test("wrap symbols publication: an unconfirmed file of an older start fences nothing", _WSW_Run.Bind(
	_WSP_NeverConfirmed.Bind(true, "this superseded completion no longer owns the current live state. "), _WSM_SETTINGS))

; Each check that decides runs where no other thread can slip in.
_WSP_DecisionsAreNotInterrupted(World, Save) {
	Seen := Map("authorization", [], "publication", [])
	Phase := ""
	Key(This, Path) {
		if Seen.Has(Phase)
			Seen[Phase].Push(A_IsCritical)
		return FileReadActivityKey(Path)
	}
	Write := (Path, Text) => (Written := FSWriteDurable(Path, Text), Phase := "authorization", Written)
	Replace := (Stage, Path) => (Moved := FSAtomicMoveReplace(Stage, Path), Phase := "publication", Moved)
	Result := _WSV_Instead(_ConfigWriteLeaseKey, Key,
		Save.Bind(Map("writer", Write, "replace", Replace, "before", () => Phase := "")))
	AssertEqual(1, Result)
	for Name, Levels in Seen {
		AssertTrue(Levels.Length > 0, Name . " was observed")
		for Level in Levels
			AssertTrue(Level > 0, "the " . Name . " cannot be interrupted")
	}
}
Test("wrap symbols publication: the last checks cannot be interrupted",
	_WSW_Run.Bind(_WSV_Owned.Bind(_WSP_DecisionsAreNotInterrupted), _WSM_SETTINGS))

; The pairs of an earlier start: they note whether a key could interrupt their replacement.
class _WSP_OldPairs extends Map {
	static Levels := []
	__Delete() => _WSP_OldPairs.Levels.Push(A_IsCritical)
}

_WSP_StartReplacesAtOnce(World) {
	global _WS_ACTIVE_PAIRS
	_WSP_OldPairs.Levels := []
	_WS_ACTIVE_PAIRS := _WSP_OldPairs()
	Before := Critical("Off")
	try AssertEqual(1, WrapSymbols_Init(World.Root . "\"))
	finally Critical(Before)
	AssertEqual(1, _WSP_OldPairs.Levels.Length, "the earlier pairs are let go once")
	AssertTrue(_WSP_OldPairs.Levels[1] != 0, "no key meets the replacement half done")
}
Test("wrap symbols publication: a start replaces the pairs uninterrupted", _WSW_Run.Bind(_WSP_StartReplacesAtOnce))
