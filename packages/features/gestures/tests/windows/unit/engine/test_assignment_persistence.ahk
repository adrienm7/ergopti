; tests/unit/gestures/engine/test_assignment_persistence.ahk

; ==============================================================================
; MODULE: Gesture Assignment Persistence
; DESCRIPTION:
; What a restart reads back, what an assignment writes, and what stays unchanged
; when a parameter is missing or the file cannot be written.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; Runs Body over private assignments, parameters and a recording writer. No file
; is touched: the writer answers for the disk.
_GAP_With(Body, Accept := true, Show := false) {
	global GestureAssignments, GestureActionParameters, ConfigurationFile, _IniCache
	SavedAssignments := GestureAssignments, SavedParameters := GestureActionParameters
	SavedPath := ConfigurationFile, SavedCache := _IniCache
	State := { Writes: [], Notes: [], Accept: Accept, Log: "" }
	Writer(Path, Updates) {
		State.Writes.Push(Updates)
		return State.Accept
	}
	State.Writer := Writer
	State.Notify := (Message, *) => State.Notes.Push(Message)
	try {
		GestureAssignments := Map("tap_3", "none", "tap_4", "paste")
		GestureActionParameters := Map()
		GestureActionParameters.CaseSense := "On"
		ConfigurationFile := A_Temp . "\ergopti_gap_" . A_TickCount . "_" . Random(1, 999999) . ".toml"
		AssertEqual("absent", ConfigMigrateBoot(ConfigurationFile)["status"])
		State.Log := UpdaterLog_Of(Body.Bind(State))
		if Show
			FileAppend(State.Log, "*")
	} finally {
		GestureAssignments := SavedAssignments, GestureActionParameters := SavedParameters
		ConfigurationFile := SavedPath, _IniCache := SavedCache
	}
	return State
}

; The updates of one write as "section.key=value" lines.
_GAP_Lines(Updates) {
	Text := ""
	for Update in Updates
		Text .= Update.Section . "." . Update.Key . "=" . Update.Value . "`n"
	return Text
}





; ==========================
; ==========================
; ======= 2/ Reading =======
; ==========================
; ==========================

_GAP_Read(State) {
	global GestureAssignments, GestureActionParameters, _IniCache
	S := GestureSlotIds()
	GestureAssignments := Map(S[1], "copy", S[2], "paste", S[3], "undo", S[4], "copy")
	GestureActionParameters := Map("gesture__tap_5__open_url", "https://deleted-from-disk.example")
	_IniCache := Map(
		"gestures", Map(S[1], "paste", S[2], "action_of_a_newer_version", S[3], "none"),
		"action_parameters", Map(
			"gesture__tap_3__open_url", "https://lower.example",
			"Gesture__tap_3__open_url", "https://upper.example",
			"gesture__removed_gesture_slot__open_url", "https://retired.example"))
	GesturesReadConfig()
}

_GAP_ReadBack() {
	Results := {}
	Body(State) {
		global GestureAssignments, GestureActionParameters
		_GAP_Read(State)
		Results.Assignments := GestureAssignments, Results.Parameters := GestureActionParameters
	}
	State := _GAP_With(Body)
	AssertEqual("paste", Results.Assignments[GestureSlotIds()[1]], "the saved action is restored")
	AssertEqual("paste", Results.Assignments[GestureSlotIds()[2]], "an unknown action keeps the default")
	AssertEqual("none", Results.Assignments[GestureSlotIds()[3]], "a gesture turned off stays off")
	AssertEqual("copy", Results.Assignments[GestureSlotIds()[4]], "an absent slot keeps the default")
	AssertContains(State.Log, "action_of_a_newer_version")
	AssertContains(State.Log, "[WARNING]")
	AssertEqual("https://lower.example", Results.Parameters["gesture__tap_3__open_url"])
	AssertEqual("https://upper.example", Results.Parameters["Gesture__tap_3__open_url"], "exact identities")
	AssertEqual(2, Results.Parameters.Count, "a value deleted from disk and a retired slot are not kept")
	AssertContains(State.Log, "gesture__removed_gesture_slot")
}
Test("gestures: a restart reads back the saved actions and their parameters (gesture-config-read)",
	_GAP_ReadBack)





; ==============================
; ==============================
; ======= 3/ One gesture =======
; ==============================
; ==============================

_GAP_SaveOne() {
	State := _GAP_With(_GAP_SaveOneBody)
	AssertEqual(1, State.Writes.Length)
	AssertEqual("gestures.tap_3=copy`n", _GAP_Lines(State.Writes[1]), "exactly the changed slot")
	AssertEqual(0, State.Notes.Length)
}
_GAP_SaveOneBody(State) {
	global GestureAssignments
	AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	AssertEqual("copy", GestureAssignments["tap_3"])
	AssertEqual("paste", GestureAssignments["tap_4"])
}
Test("gestures: assigning an action writes that slot and applies it (gesture-assignment-save)", _GAP_SaveOne)

_GAP_SaveRefused() {
	State := _GAP_With(_GAP_SaveRefusedBody, false)
	AssertEqual(1, State.Writes.Length)
	AssertEqual(1, State.Notes.Length, "the user is told the save failed")
}
_GAP_SaveRefusedBody(State) {
	global GestureAssignments
	AssertFalse(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	AssertEqual("none", GestureAssignments["tap_3"], "a refused write changes nothing")
}
Test("gestures: a refused write keeps the previous action (gesture-assignment-save)", _GAP_SaveRefused)

_GAP_UnknownRefused() {
	State := _GAP_With(_GAP_UnknownRefusedBody)
	AssertEqual(0, State.Writes.Length)
	AssertContains(State.Log, "no_such_action")
}
_GAP_UnknownRefusedBody(State) {
	global GestureAssignments
	AssertFalse(GestureSaveAssignment("tap_3", "no_such_action", State.Writer, State.Notify))
	AssertEqual("none", GestureAssignments["tap_3"])
}
Test("gestures: an unknown action is never written (gesture-assignment-save)", _GAP_UnknownRefused)

; A second assignment of the same slot during its own write is refused, and the
; slot is free again afterwards, after a success as after a refusal.
_GAP_Reentrant() {
	_GAP_With(_GAP_ReentrantBody)
}
_GAP_ReentrantBody(State) {
	global GestureAssignments, GestureBindingWriteOwners
	Inner := []
	Again(Path, Updates) {
		Inner.Push(GestureSaveAssignment("tap_3", "paste", State.Writer, State.Notify))
		return true
	}
	AssertTrue(GestureSaveAssignment("tap_3", "copy", Again, State.Notify))
	AssertEqual(1, Inner.Length)
	AssertFalse(Inner[1], "the slot is busy during its own write")
	AssertEqual(0, State.Writes.Length)
	AssertEqual("copy", GestureAssignments["tap_3"])
	AssertFalse(GestureBindingWriteOwners.Has("gesture__tap_3"), "released after the write")
	AssertTrue(GestureSaveAssignment("tap_3", "paste", State.Writer, State.Notify))
	State.Accept := false
	AssertFalse(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	State.Accept := true
	AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify), "released after a refusal")
}
Test("gestures: a slot takes one write at a time and is freed after it (gesture-assignment-save)", _GAP_Reentrant)

_GAP_ProgramsStopFirst() {
	State := _GAP_With(_GAP_ProgramsStopBody)
	AssertEqual(0, State.Writes.Length)
}
_GAP_ProgramsStopBody(State) {
	UpdaterDoubles_With([[ProgramActions_Stop, (*) => false]], Refused)
	Refused() {
		AssertFalse(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
		AssertFalse(GestureSetActionParameter("gesture__tap_3", "open_url", "https://a.example",
			State.Writer, State.Notify))
	}
}
Test("gestures: nothing is written while a running program cannot be stopped (gesture-assignment-save)",
	_GAP_ProgramsStopFirst)

_GAP_HeldButton() {
	State := _GAP_With(_GAP_HeldButtonBody)
	AssertContains(State.Log, "[ERROR]")
}
_GAP_HeldButtonBody(State) {
	global GestureAssignments
	GestureAssignments["tap_3"] := "left_click_toggle"
	Calls := []
	Owner := { BindingId: "gesture__tap_3" }
	Capture(Binding, Action) {
		Calls.Push("capture " . Binding . " " . Action)
		return Owner
	}
	Release(Action, Held) {
		Calls.Push("release " . Action . " " . (Held == Owner))
		return Action != "left_click_toggle"
	}
	Replace() {
		AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify),
			"the assignment is saved even when the release is still pending")
		AssertTrue(GestureSaveAssignment("tap_3", "copy", State.Writer, State.Notify))
	}
	UpdaterDoubles_With([[GestureCaptureBindingHold, Capture], [GestureReleaseCapturedBindingHold, Release]], Replace)
	AssertEqual(2, Calls.Length, "the same action again releases nothing")
	AssertEqual("capture gesture__tap_3 left_click_toggle", Calls[1])
	AssertEqual("release left_click_toggle 1", Calls[2])
}
Test("gestures: replacing a held click releases its button (gesture-assignment-save)", _GAP_HeldButton)





; ====================================
; ====================================
; ======= 4/ With a parameter ========
; ====================================
; ====================================

_GAP_Assign(State, Answer, Action := "open_url", Scope := "gesture") {
	global GestureAssignments
	Asked := 0
	Input(*) {
		Asked += 1
		return Answer
	}
	Assignments := GestureAssignments
	Assign() {
		State.Result := GestureAssignConfiguredAction(&Assignments, Scope, "gestures", "tap_3", Action,
			State.Writer, State.Notify)
	}
	UpdaterDoubles_With([[Ui_InputBox, Input]], Assign)
	State.Asked := Asked, State.Assignments := Assignments
}

_GAP_AssignParameterized() {
	State := _GAP_With(_GAP_AssignParameterizedBody)
	AssertEqual(1, State.Writes.Length, "one batch for the action and its parameter")
	AssertEqual("gestures.tap_3=open_url`naction_parameters.gesture__tap_3__open_url=https://a.example`n",
		_GAP_Lines(State.Writes[1]))
}
_GAP_AssignParameterizedBody(State) {
	global GestureActionParameters
	_GAP_Assign(State, { Result: "OK", Value: "https://a.example" })
	AssertTrue(State.Result)
	AssertEqual(1, State.Asked, "asked once")
	AssertEqual("open_url", State.Assignments["tap_3"])
	AssertEqual("https://a.example", GestureActionParameters["gesture__tap_3__open_url"])
	AssertEqual("On", GestureActionParameters.CaseSense)
}
Test("gestures: a missing parameter is asked once and saved with the action (gesture-assignment-parameter)",
	_GAP_AssignParameterized)

_GAP_AssignCanceled() {
	State := _GAP_With(_GAP_AssignCanceledBody)
	AssertEqual(0, State.Writes.Length, "nothing is written without the parameter")
}
_GAP_AssignCanceledBody(State) {
	global GestureActionParameters
	_GAP_Assign(State, { Result: "Cancel", Value: "" })
	AssertFalse(State.Result)
	AssertEqual(1, State.Asked)
	AssertEqual("none", State.Assignments["tap_3"])
	AssertEqual(0, GestureActionParameters.Count)
}
Test("gestures: without its parameter the action is not assigned (gesture-assignment-parameter)",
	_GAP_AssignCanceled)

_GAP_AssignNotAsked() {
	State := _GAP_With(_GAP_AssignNotAskedBody)
	AssertEqual(0, State.Writes.Length)
	AssertContains(State.Log, "no_such_action")
}
_GAP_AssignNotAskedBody(State) {
	_GAP_Assign(State, { Result: "Cancel", Value: "" }, "no_such_action")
	AssertFalse(State.Result)
	AssertEqual(0, State.Asked)
	Page := []
	Unused(*) {
		Page.Push("asked")
		return false
	}
	Program() {
		_GAP_Assign(State, { Result: "Cancel", Value: "" }, "run_program", "tap_hold")
		AssertFalse(State.Result, "a tap-hold cannot run a program")
	}
	UpdaterDoubles_With([[GesturePromptActionParameter, Unused]], Program)
	AssertEqual(0, Page.Length, "it is refused before any question")
}
Test("gestures: an unknown action or an unsupported program binding asks nothing (gesture-assignment-parameter)",
	_GAP_AssignNotAsked)

_GAP_Ensure() {
	State := _GAP_With(_GAP_EnsureBody)
	AssertEqual(1, State.Writes.Length)
	AssertEqual("action_parameters.tap_hold__space__open_url=https://a.example`n", _GAP_Lines(State.Writes[1]))
}
_GAP_EnsureBody(State) {
	global GestureActionParameters
	Answers := [{ Result: "Cancel", Value: "" }, { Result: "OK", Value: "https://a.example" }]
	Run() {
		AssertTrue(GestureEnsureActionParameter("tap_hold__space", "copy", State.Writer, State.Notify),
			"an action without a parameter is ready at once")
		AssertFalse(GestureEnsureActionParameter("tap_hold__space", "open_url", State.Writer, State.Notify))
		AssertTrue(GestureEnsureActionParameter("tap_hold__space", "open_url", State.Writer, State.Notify))
	}
	UpdaterDoubles_With([[Ui_InputBox, (*) => Answers.RemoveAt(1)]], Run)
	AssertEqual("https://a.example", GestureActionParameters["tap_hold__space__open_url"])
}
Test("gestures: a tap-hold gets its parameter written on its own (gesture-assignment-parameter)", _GAP_Ensure)

_GAP_SetRefused() {
	State := _GAP_With(_GAP_SetRefusedBody, false)
	AssertEqual(1, State.Notes.Length)
}
_GAP_SetRefusedBody(State) {
	global GestureActionParameters
	AssertFalse(GestureSetActionParameter("gesture__tap_3", "open_url", "https://a.example", State.Writer, State.Notify))
	AssertEqual(0, GestureActionParameters.Count)
}
Test("gestures: a refused parameter write keeps the old value (gesture-assignment-parameter)", _GAP_SetRefused)

_GAP_Incomplete() {
	State := _GAP_With(_GAP_IncompleteBody)
	AssertEqual(0, State.Writes.Length)
}
_GAP_IncompleteBody(State) {
	global GestureAssignments, GestureActionParameters, GestureBindingWriteOwners
	for Candidate in [Map("has_value", true, "value", "v"), Map("has_value", true, "key", "k")]
		AssertThrows(_GestureCommitAssignment.Bind(&GestureAssignments, &GestureActionParameters, "gestures",
			"tap_3", "open_url", Candidate, State.Writer, State.Notify), "an incomplete candidate is a defect")
	Nothing := 0
	AssertFalse(_GestureCommitAssignment(&GestureAssignments, &GestureActionParameters, "gestures",
		"tap_3", "open_url", Nothing, State.Writer, State.Notify), "a canceled candidate writes nothing")
}
Test("gestures: an incomplete or canceled candidate writes nothing (gesture-assignment-parameter)", _GAP_Incomplete)
