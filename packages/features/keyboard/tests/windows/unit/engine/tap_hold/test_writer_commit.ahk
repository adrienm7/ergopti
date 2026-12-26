; tests/unit/keyboard/engine/tap_hold/test_writer_commit.ahk

; ==============================================================================
; MODULE: Tap-Hold Commit Admission
; DESCRIPTION:
; Who may change the tap-holds, and what a change does to the running driver:
; the authorities a commit checks before and after its callback, the failures a
; transaction reports, and the master switch, which keeps the user's choice
; while the keys stay native.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Authorization =======
; ================================
; ================================

; Runs Body(Owner) while this test owns the tap-hold file.
_THWR_Owning(Target, Body) {
	Owner := _ConfigWriteLeaseTryAcquire(Target, "writer-test")
	Assert(Owner is Object, "the test owns the file")
	try return Body.Call(Owner)
	finally _ConfigWriteLeaseRelease(Owner)
}

_THWR_AuthorizeRefusals(Target, Owner) {
	global TapHold, _ConfigDir
	State := TapHold, Folder := _ConfigDir
	Restore() {
		global TapHold, _ConfigDir
		TapHold := State, _ConfigDir := Folder
	}
	Replace(Value) {
		global TapHold
		TapHold := Value
		return 1
	}
	Move() {
		global _ConfigDir
		_ConfigDir := Folder . "elsewhere\"
		return 1
	}
	Check(Label, Expected, Start, Before, AuthorizeFn) {
		Restore()
		if Before
			Before.Call()
		Heard := _THWR_Listen(() => _TH_AuthorizeTapHoldCommit(Owner, Target, Start, AuthorizeFn))
		Restore()
		AssertEqual("", Heard.thrown, Label)
		AssertEqual("Integer", Type(Heard.result), Label)
		AssertEqual(Expected, Heard.result, Label)
	}
	Copy := State.Clone()
	Check("nothing changed", 1, State, 0, 0)
	Check("the callback accepts", 1, State, 0, (*) => 1)
	Check("another live state", 0, Copy, 0, 0)
	Check("no start state", 0, 5, 0, 0)
	Check("no live state", 0, State, () => Replace(5), 0)
	Check("the folder moved", 0, State, () => Move(), 0)
	for Answer in [0, 2, "1", "", 1.0]
		Check("the callback answers " . Type(Answer) . " " . Answer, 0, State, 0, _THWR_Say.Bind(Answer))
	Check("the live state is replaced meanwhile", 0, State, 0, (*) => Replace(Copy))
	Check("the live state goes meanwhile", 0, State, 0, (*) => Replace(5))
	Check("the folder moves meanwhile", 0, State, 0, (*) => Move())
	Check("the owner lets go meanwhile", 0, State, 0, (*) => _ConfigWriteLeaseRelease(Owner))
	Check("the file is no longer owned", 0, State, 0, 0)
}

_THWR_Say(Answer, *) => Answer

Test("tap-hold writer: a commit needs its owner, its path and its live state, before and after the callback",
	() => _THWR_In((Target) => _THWR_Owning(Target, (Owner) => _THWR_AuthorizeRefusals(Target, Owner))))

_THWR_HeldAdmission(Target, Owner) {
	global TapHold
	State := TapHold
	Absent := Map("path", Target, "source_present", 0, "source_content", "")
	Strict(Label, Expected, Answer) {
		AssertEqual("Integer", Type(Answer), Label)
		AssertEqual(Expected, Answer, Label)
	}
	Strict("no source to compare", 1, _TH_BeforeHeldPublication(Owner, Target, State, 0, 0))
	Strict("the source is as captured", 1, _TH_BeforeHeldPublication(Owner, Target, State, 0, Absent))
	Strict("the callback refuses", 0, _TH_BeforeHeldPublication(Owner, Target, State, (*) => 0, Absent))
	Postures := []
	_TH_BeforeHeldPublication(Owner, Target, State, (*) => (Postures.Push(A_IsCritical), 1), 0)
	Assert(Postures[1] != 0 && !A_IsCritical, "only the authorization is uninterrupted")
	Strict("final, no source", 1, _TH_FinalHeldAdmission(Owner, Target, State, 0))
	Strict("final, a whole-file change", 1, _TH_FinalHeldAdmission(Owner, Target, State, Absent))
	KeySource := _TH_CaptureDurationContext(Absent.Clone(), "caps_lock")
	Strict("final, the key is as captured", 1, _TH_FinalHeldAdmission(Owner, Target, State, KeySource))
	State["keys"]["caps_lock"]["tap_action"] := "copy"
	Strict("final, the key changed meanwhile", 0, _TH_FinalHeldAdmission(Owner, Target, State, KeySource))
	Assert(FSWriteDurable(Target, "# someone else's file`n"))
	Strict("the source appeared meanwhile", 0, _TH_BeforeHeldPublication(Owner, Target, State, 0, Absent))
	Strict("final, another live state", 0, _TH_FinalHeldAdmission(Owner, Target, State.Clone(), 0))
	Strict("another live state", 0, _TH_BeforeHeldPublication(Owner, Target, State.Clone(), 0, 0))
}
Test("tap-hold writer: the last checks before a rename compare the file, the live state and the key",
	() => _THWR_In((Target) => _THWR_Owning(Target, (Owner) => _THWR_HeldAdmission(Target, Owner))))





; ====================================
; ====================================
; ======= 2/ The master switch =======
; ====================================
; ====================================

_THWR_MasterSwitch(Target) {
	global TapHold, CategoryEnabled
	SavedCategories := CategoryEnabled
	Gate := MasterGateState()
	try {
		for Enabled in [true, false] {
			CategoryEnabled := SavedCategories.Clone()
			CategoryEnabled["TapHolds"] := Enabled
			Gate["initialized"] := true
			Gate["tap_hold"] := _THWR_State()
			TapHold := Map("keys", Map(), "inherit_defaults", true)
			AssertEqual(1, WriteTapHoldTap("caps_lock", "enter", _THWR_Ports({}, Target)*))
			AssertEqual("enter", Gate["tap_hold"]["keys"]["caps_lock"]["tap_action"], "the user's choice is kept")
			AssertEqual(Enabled ? 1 : 0, TapHold["keys"].Count, "a key acts only while the category is on")
			Assert(TapHold != Gate["tap_hold"], "the running map is a copy of the choice")
		}
		; Before the boot reads the switch, the running map is the only state.
		Gate["initialized"] := false
		Kept := Gate["tap_hold"], TapHold := _THWR_State()
		AssertEqual(1, WriteTapHoldTap("caps_lock", "copy", _THWR_Ports({}, Target)*))
		AssertEqual("copy", TapHold["keys"]["caps_lock"]["tap_action"])
		Assert(Gate["tap_hold"] == Kept, "no intent is recorded before the boot owns it")
	} finally CategoryEnabled := SavedCategories
}
Test("tap-hold writer: with the category off a change is kept as the choice and arms no key",
	() => _THWR_In(_THWR_MasterSwitch))

_THWR_PublishNeedsAuthority(Target) {
	global TapHold
	Before := TapHold, Candidate := _THWR_State()
	Answer := _TH_PublishTapHoldCandidate(Candidate, Candidate, Map(), 0, Target, Before)
	AssertEqual("Integer", Type(Answer))
	AssertEqual(0, Answer, "without the file's owner nothing is published")
	Assert(TapHold == Before, "the running map is untouched")
}
Test("tap-hold writer: a candidate without an owner never becomes the running map",
	() => _THWR_In(_THWR_PublishNeedsAuthority))





; =====================================
; =====================================
; ======= 3/ Transaction errors =======
; =====================================
; =====================================

_THWR_Accept(Candidate) => 1

_THWR_CommitArguments(Target) {
	global TapHold, _ConfigDir
	State := TapHold, Folder := _ConfigDir
	NoBuilder := "Refusing a tap-hold update with no candidate builder."
	for Builder in [0, "build", Map()]
		_THWR_Refuses("builder " . Type(Builder), NoBuilder, _TH_CommitTapHoldMutation.Bind("test", Builder))
	BadPort := "Refusing a tap-hold update with an invalid transaction adapter."
	loop 5 {
		Position := A_Index
		for Port in [1, "0", 0.0, Map()] {
			Ports := [0, 0, 0, 0, 0]
			Ports[Position] := Port
			_THWR_Refuses("port " . Position . " " . Type(Port), BadPort,
				_TH_CommitTapHoldMutation.Bind("test", _THWR_Accept, Ports*))
		}
	}
	try {
		TapHold := 5
		_THWR_Refuses("no live state", "TapHold state is unavailable; the change was not persisted.",
			_TH_CommitTapHoldMutation.Bind("test", _THWR_Accept))
		TapHold := State, _ConfigDir := ""
		NoPath := "The tap-hold target path is unavailable; the change was not persisted."
		_THWR_Refuses("no folder", NoPath, _TH_CommitTapHoldMutation.Bind("test", _THWR_Accept))
		_ConfigDir := Folder
		_THWR_Refuses("an empty path", NoPath, _TH_CommitTapHoldMutation.Bind("test", _THWR_Accept),
			[[_TH_TapHoldConfigPath, (*) => ""]])
	} finally TapHold := State, _ConfigDir := Folder
	Assert(!FileExist(Target))
}
Test("tap-hold writer: a commit refuses a missing builder, port, live state or path, and names it",
	() => _THWR_In(_THWR_CommitArguments))

_THWR_Fail(Message, *) {
	throw Error(Message)
}

_THWR_BuildFailures(Target) {
	global TapHold
	Before := TapHold
	Refused := "Building tap-hold change 'test' was refused."
	for Answer in [0, 2, "1", ""]
		_THWR_Refuses("the builder answers " . Type(Answer) . " " . Answer, Refused,
			_TH_CommitTapHoldMutation.Bind("test", _THWR_Say.Bind(Answer)))
	_THWR_Refuses("the builder throws", "Building tap-hold change 'test' failed: no such key.",
		_TH_CommitTapHoldMutation.Bind("test", _THWR_Fail.Bind("no such key")))
	; An error without a text is still a failure, not an accepted candidate.
	_THWR_Refuses("the builder throws no text", Refused, _TH_CommitTapHoldMutation.Bind("test", _THWR_Fail.Bind("")))
	Assert(!FileExist(Target), "a refused candidate writes no file")
	_THWR_Refuses("the persistence throws", "Persisting tap-hold change 'test' failed: registry gone.",
		_TH_CommitTapHoldMutation.Bind("test", _THWR_Accept),
		[[TapHoldMigrationWriteRefusal, _THWR_Fail.Bind("registry gone")]])
	; A present file that is not UTF-8 cannot be captured, and stays as it is.
	Bytes := Buffer(2, 0xFF)
	Stream := FileOpen(Target, "w")
	Stream.RawWrite(Bytes), Stream.Close()
	_THWR_Refuses("an unreadable source", "Building tap-hold change 'test' failed: The tap-hold source cannot be captured..",
		_TH_CommitTapHoldMutation.Bind("test", _THWR_Accept))
	AssertEqual(2, FSReadBytesStrict(Target).Size, "the unreadable file is not rewritten")
	Assert(TapHold == Before, "no failure changes the running map")
}
Test("tap-hold writer: a change that cannot be built or persisted says at which step and why",
	() => _THWR_In(_THWR_BuildFailures))

_THWR_UnversionedFiles(Target) {
	global TapHold, _TomlUnreadableFiles
	Before := TapHold
	Newer := '[_meta]`nschema_version = 9999`n[tap_hold.keys.caps_lock]`ntap_action = "copy"`n'
	Assert(FSWriteDurable(Target, Newer))
	; A whole-file delay change reads the running map, so only the last guard is left.
	Commit := _TH_CommitTapHoldMutation.Bind("test", _THWR_Accept, 0, 0, 0, 0, _THWR_Say.Bind(0))
	_THWR_Refuses("a newer build's file",
		"Refusing to rewrite '" . Target . "': the file was saved by a newer build (schema v9999).", Commit)
	_TomlUnreadableFiles[Target] := true
	try _THWR_Refuses("a file the start could not read", "Refusing to rewrite '" . Target
		. "': it could not be read at load, so the in-memory tap-hold map holds the shipped defaults rather than"
		. " the user's configuration. Restart the driver once the file is readable.", Commit)
	finally _TomlUnreadableFiles.Delete(Target)
	Assert(FSUtf8ExactMatches(Target, Newer), "the user's file keeps every byte")
	Assert(TapHold == Before)
}
Test("tap-hold writer: a file from a newer build, or unreadable at start, is never rewritten",
	() => _THWR_In(_THWR_UnversionedFiles))





; =========================
; =========================
; ======= 4/ Owners =======
; =========================
; =========================

; The Nth release answers Answer after really letting go, so nothing leaks.
_THWR_ReleaseAnswers(Nth, Answer) {
	Count := 0
	Release(Self, Owner) {
		Real := _THWR_Real(Self, Owner)
		return Mod(++Count - 1, 2) + 1 == Nth ? Answer : Real
	}
	return [[_ConfigWriteLeaseRelease, Release]]
}

_THWR_ReleaseIsStrict(Target) {
	global TapHold
	Line := "The tap-hold write owner could not be released; later configuration changes may be refused."
	for Nth in [1, 2] {
		for Answer in [0, 2, "1"] {
			TapHold := _THWR_State()
			_THWR_Refuses("release " . Nth . " answers " . Type(Answer) . " " . Answer, Line,
				WriteTapHoldTap.Bind("caps_lock", "enter", _THWR_Ports({}, Target)*), _THWR_ReleaseAnswers(Nth, Answer))
		}
	}
	; The other owner has the file, and the master owner cannot be let go.
	_THWR_Owning(Target, (Owner) => _THWR_MasterStaysOwned())
}
_THWR_MasterStaysOwned() {
	Heard := _THWR_Listen(WriteTapHoldTap.Bind("caps_lock", "enter"), _THWR_ReleaseAnswers(1, 0))
	AssertEqual("The rejected tap-hold master owner could not be released.", Heard.thrown)
}
Test("tap-hold writer: an owner that is not let go is a failure the user is told about",
	() => _THWR_In(_THWR_ReleaseIsStrict))

_THWR_ConfigPath(Target) {
	global _ConfigDir, _AhkSubDir
	Folder := _ConfigDir
	AssertEqual(Target, _TH_TapHoldConfigPath())
	Refused(Label) {
		Answer := _TH_TapHoldConfigPath()
		AssertEqual("Integer", Type(Answer), Label)
		AssertEqual(0, Answer, Label)
	}
	try {
		_AhkSubDir := "ahk\"
		AssertEqual(Folder . "ahk\tap_hold.toml", _TH_TapHoldConfigPath(), "the driver's folder is part of the path")
		_AhkSubDir := 5
		Refused("a folder that is no text")
		_AhkSubDir := unset
		Refused("no driver folder yet")
		_AhkSubDir := ""
		for Value in ["", 5] {
			_ConfigDir := Value
			Refused("a configuration folder of " . Type(Value))
		}
		_ConfigDir := unset
		Refused("no configuration folder yet")
	} finally _ConfigDir := Folder, _AhkSubDir := ""
}
Test("tap-hold writer: the file has no path until both folders are known",
	() => _THWR_In(_THWR_ConfigPath))
