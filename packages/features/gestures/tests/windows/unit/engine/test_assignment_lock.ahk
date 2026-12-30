; tests/unit/gestures/engine/test_assignment_lock.ahk

; ==============================================================================
; MODULE: One Assignment At A Time And What A Binding Is Asked
; DESCRIPTION:
; A binding being written refuses a second write until the first ends, an
; incomplete parameter is a defect, a failed write names what it was writing,
; and a binding is asked for its parameter only when the action can take it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; Runs Body over private assignments, parameters, locks and a configuration path
; no file is written to: the writer answers for the disk.
_GAL_With(Body, Accept := true) {
	global GestureAssignments, GestureActionParameters, GestureBindingWriteOwners, ConfigurationFile, _IniCache
	Saved := [GestureAssignments, GestureActionParameters, GestureBindingWriteOwners, ConfigurationFile, _IniCache]
	State := { Writes: [], Notes: [], Accept: Accept, Log: "", During: 0 }
	Writer(Path, Updates) {
		State.Writes.Push(Updates)
		if State.During
			State.During.Call()
		return State.Accept
	}
	State.Writer := Writer
	State.Notify := (Message, *) => State.Notes.Push(Message)
	try {
		GestureAssignments := Map("tap_3", "none", "tap_4", "none")
		GestureActionParameters := Map()
		GestureActionParameters.CaseSense := "On"
		GestureBindingWriteOwners := Map()
		ConfigurationFile := A_Temp . "\ergopti_gal_" . A_TickCount . "_" . Random(1, 999999) . ".toml"
		AssertEqual("absent", ConfigMigrateBoot(ConfigurationFile)["status"])
		State.Log := UpdaterLog_Of(Body.Bind(State))
	} finally {
		GestureAssignments := Saved[1], GestureActionParameters := Saved[2]
		GestureBindingWriteOwners := Saved[3], ConfigurationFile := Saved[4], _IniCache := Saved[5]
	}
	return State
}





; ==============================
; ==============================
; ======= 2/ Write owner =======
; ==============================
; ==============================

_GAL_Reentry() {
	_GAL_With(_GAL_ReentryBody)
}
_GAL_ReentryBody(State) {
	global GestureBindingWriteOwners
	Held := [], Nested := []
	State.During := () => (
		Held.Push(GestureBindingWriteOwners.Has("gesture__tap_3")),
		Nested.Push(GestureSaveAssignment("tap_3", "paste", State.Writer, State.Notify)))
	AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	AssertTrue(Held[1], "the binding is owned while it is written")
	AssertFalse(Nested[1], "a second write of the same binding is refused")
	AssertEqual(1, State.Writes.Length)
	AssertEqual(0, State.Notes.Length, "refused before it reaches the file, with nothing to tell")
	AssertEqual(0, GestureBindingWriteOwners.Count, "and the binding is free again")
}
Test("gestures: a binding being written refuses a second write (gesture-assignment-lock)", _GAL_Reentry)

_GAL_Ownership() {
	_GAL_With(_GAL_OwnershipBody)
}
_GAL_OwnershipBody(State) {
	global GestureBindingWriteOwners, GestureAssignments, GestureActionParameters
	Other := {}
	State.During := () => GestureBindingWriteOwners["gesture__tap_3"] := Other
	AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	AssertTrue(GestureBindingWriteOwners["gesture__tap_3"] == Other, "another writer's claim is left to it")
	GestureBindingWriteOwners := Map()
	Seen := []
	State.During := () => Seen.Push(GestureBindingWriteOwners.Count)
	AssertTrue(_GestureCommitAssignment(&GestureAssignments, &GestureActionParameters, "gestures", "tap_4", "copy",
		Map("has_value", false), State.Writer, State.Notify))
	AssertEqual(0, Seen[1], "a write that names no binding claims none")
	AssertEqual(0, GestureBindingWriteOwners.Count)
}
Test("gestures: a write claims only its own binding and releases only its own claim (gesture-assignment-lock)",
	_GAL_Ownership)

; The bindings being written, noting whether another thread could run at each access.
class _GAL_Owners extends Map {
	Levels := []
	Has(Key) {
		this.Levels.Push(A_IsCritical)
		return super.Has(Key)
	}
	Delete(Key) {
		this.Levels.Push(A_IsCritical)
		return super.Delete(Key)
	}
}

_GAL_Uninterrupted() {
	_GAL_With(_GAL_UninterruptedBody)
}
_GAL_UninterruptedBody(State) {
	global GestureBindingWriteOwners
	Owners := _GAL_Owners()
	GestureBindingWriteOwners := Owners
	Before := Critical("Off")
	try AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	finally Critical(Before)
	AssertEqual(3, Owners.Levels.Length, "the claim, then the check and the release")
	for Index, Level in Owners.Levels
		AssertTrue(Level != 0, "no other thread runs at access " . Index)
	AssertEqual(0, Owners.Count)
}
Test("gestures: a binding is claimed and released uninterrupted (gesture-assignment-lock)", _GAL_Uninterrupted)





; =============================
; =============================
; ======= 3/ Candidates =======
; =============================
; =============================

_GAL_Candidates() {
	_GAL_With(_GAL_CandidatesBody)
}
_GAL_CandidatesBody(State) {
	global GestureBindingWriteOwners, GestureAssignments, GestureActionParameters
	Commit(Candidate) => _GestureCommitAssignment(&GestureAssignments, &GestureActionParameters, "gestures",
		"tap_3", "open_url", Candidate, State.Writer, State.Notify, "gesture__tap_3")
	AssertTrue(Commit(Map()), "a candidate without a value only assigns")
	AssertEqual(1, State.Writes[1].Length)
	AssertEqual(0, GestureActionParameters.Count)
	for Candidate in [Map("has_value", true, "key", "gesture__tap_3__open_url"),
			Map("has_value", true, "value", "https://example.org")] {
		Caught := ""
		try Commit(Candidate)
		catch ValueError as Err
			Caught := Err.Message
		AssertEqual("Parameterized action candidate is incomplete.", Caught)
	}
	AssertEqual(1, State.Writes.Length, "an incomplete candidate writes nothing")
	AssertEqual(0, GestureBindingWriteOwners.Count, "and leaves no binding owned")
}
Test("gestures: an incomplete parameter is refused and frees its binding (gesture-assignment-candidate)",
	_GAL_Candidates)

_GAL_PreviousAction() {
	_GAL_With(_GAL_PreviousActionBody)
}
_GAL_PreviousActionBody(State) {
	Captured := []
	Capture(Binding, Action) {
		Captured.Push([Binding, Action])
		return 0
	}
	UpdaterDoubles_With([[GestureCaptureBindingHold, Capture]],
		() => GestureSaveAssignment("never_stored", "copy", State.Writer, State.Notify))
	AssertEqual(1, Captured.Length)
	AssertEqual("gesture__never_stored", Captured[1][1])
	AssertEqual("", Captured[1][2], "a slot with nothing assigned held no action")
}
Test("gestures: the first assignment of a slot releases no earlier action (gesture-assignment-lock)",
	_GAL_PreviousAction)

_GAL_FailureNames() {
	State := _GAL_With(_GAL_FailureNamesBody, false)
	AssertContains(State.Log, "the action assignment for 'tap_3'")
	AssertContains(State.Log, "the parameter for action 'open_url'")
}
_GAL_FailureNamesBody(State) {
	AssertFalse(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	AssertFalse(GestureSetActionParameter("gesture__tap_3", "open_url", "https://example.org",
		State.Writer, State.Notify))
}
Test("gestures: a write that fails names what it was writing (gesture-assignment-report)", _GAL_FailureNames)





; =======================================
; =======================================
; ======= 4/ What a slot is asked =======
; =======================================
; =======================================

; Assigns Action to tap_3 with the prompt answering Answer. Result: whether it
; was accepted and how often the prompt opened.
_GAL_Assign(State, Action, Answer, Supported := true) {
	global GestureAssignments
	Run := { Prompts: 0, Result: 0 }
	Prompt(Binding, Name) {
		Run.Prompts += 1
		return Answer
	}
	UpdaterDoubles_With([[GesturePromptActionParameter, Prompt],
		[ProgramActions_BindingSupported, (Binding) => Supported]],
		() => Run.Result := GestureAssignConfiguredAction(&GestureAssignments, "gesture", "gestures", "tap_3",
			Action, State.Writer, State.Notify))
	return Run
}

_GAL_Offer() {
	_GAL_With(_GAL_OfferBody)
}
_GAL_OfferBody(State) {
	Plain := Map("has_value", false)
	Run := _GAL_Assign(State, "run_program", Plain, false)
	AssertFalse(Run.Result)
	AssertEqual(0, Run.Prompts, "a slot that cannot start a program is not asked for one")
	Run := _GAL_Assign(State, "copy", Plain, false)
	AssertTrue(Run.Result, "the program restriction concerns no other action")
	Run := _GAL_Assign(State, "run_program", Plain, true)
	AssertTrue(Run.Result)
	AssertEqual(1, Run.Prompts)
	Run := _GAL_Assign(State, "no_such_action", Plain)
	AssertFalse(Run.Result)
	AssertEqual(0, Run.Prompts, "an unknown action is refused before any question")
}
Test("gestures: only an action a slot can take is asked about (gesture-assign-configured)", _GAL_Offer)

_GAL_Ensure() {
	_GAL_With(_GAL_EnsureBody)
}
_GAL_EnsureBody(State) {
	Result := []
	UpdaterDoubles_With([[GesturePromptActionParameter, (*) => Map()]],
		() => Result.Push(GestureEnsureActionParameter("gesture__tap_3", "copy", State.Writer, State.Notify)))
	AssertTrue(Result[1], "an action with nothing to configure needs no write")
	AssertEqual(0, State.Writes.Length)
}
Test("gestures: an action with no value to store is ready without writing (gesture-ensure-parameter)",
	_GAL_Ensure)





; =========================
; =========================
; ======= 5/ Labels =======
; =========================
; =========================

_GAL_Labels() {
	_GAL_With(_GAL_LabelsBody)
}
_GAL_LabelsBody(State) {
	global GestureActionParameters
	GestureActionParameters["gesture__tap_3__run_program"] := "secret command line"
	AssertEqual(_GestureActionLabel("run_program"),
		GestureActionDisplayLabel("run_program", "gesture__tap_3"), "a program's text is never on a menu")
	Read := []
	Get(Binding, Action) {
		Read.Push(Binding)
		return ""
	}
	UpdaterDoubles_With([[GestureGetActionParameter, Get]],
		() => AssertEqual(_GestureActionLabel("open_url"), GestureActionDisplayLabel("open_url")))
	AssertEqual(0, Read.Length, "a label with no binding reads no stored value")
	Caught := ""
	try UpdaterDoubles_With([[_GestureActionLabel, (*) => "No marker here"],
			[GestureGetActionParameter, (*) => "https://example.org"]],
		() => GestureActionDisplayLabel("open_url", "gesture__tap_3"))
	catch ValueError as Err
		Caught := Err.Message
	AssertEqual("Parameterized action label has no configurable marker: open_url", Caught)
	AssertEqual("", GestureActionParameterSpec("no_such_action"), "an unknown action takes no parameter")
}
Test("gestures: a menu label reads a value only for a binding that may show it (gesture-action-label)",
	_GAL_Labels)





; ===================================
; ===================================
; ======= 6/ Retired bindings =======
; ===================================
; ===================================

; Reads the stored URL of Binding while the slot catalogue answers it retired.
_GAL_Retired(Binding, Path) {
	global GestureActionParameters, ConfigurationFile
	Run := { Value: "", Reports: [] }
	GestureActionParameters := Map(Binding . "__open_url", "https://example.org")
	ConfigurationFile := Path
	Report(File, Key) => Run.Reports.Push([File, Key])
	UpdaterDoubles_With([[TomlConfigParameterBindingStatus, (*) => "retired"],
		[TomlConfigReportRetiredGestureParameter, Report]],
		() => Run.Value := GestureGetActionParameter(Binding, "open_url"))
	return Run
}

_GAL_RetiredBindings() {
	_GAL_With(_GAL_RetiredBody)
}
_GAL_RetiredBody(State) {
	for Binding in ["tap_key__gone", "script__gone", "keyboard__gone"] {
		Run := _GAL_Retired(Binding, "C:\config.toml")
		AssertEqual("", Run.Value, "a retired binding reads nothing: " . Binding)
		AssertEqual(1, Run.Reports.Length, Binding)
		AssertEqual("C:\config.toml", Run.Reports[1][1])
		AssertEqual(Binding . "__open_url", Run.Reports[1][2])
		Run := _GAL_Retired(Binding, "")
		AssertEqual("", Run.Value)
		AssertEqual(0, Run.Reports.Length, "no configuration file, nothing to report")
	}
	Run := _GAL_Retired("gesture__tap_3", "C:\config.toml")
	AssertEqual("https://example.org", Run.Value, "a gesture slot is never retired this way")
	AssertEqual(0, Run.Reports.Length)
}
Test("gestures: a retired binding's value is not used and is reported (gesture-retired-parameter)",
	_GAL_RetiredBindings)

_GAL_Snapshot() {
	Caught := ""
	try _GestureCloneActionParameters("not a map")
	catch TypeError as Err
		Caught := Err.Message
	AssertEqual("A gesture parameter snapshot must be a Map.", Caught)
}
Test("gestures: a parameter snapshot is only taken of a map (gesture-parameter-snapshot)", _GAL_Snapshot)
