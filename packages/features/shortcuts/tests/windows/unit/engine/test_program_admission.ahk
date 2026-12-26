; tests/unit/shortcuts/engine/test_program_admission.ahk

; ==============================================================================
; MODULE: User Program Admission Tests
; DESCRIPTION:
; Which binding may run a program: every kind of slot is read from its own
; section of the configuration, and any pause, write, change or withdrawal
; between capture and start refuses it. No program is started here.
; ==============================================================================

#Requires AutoHotkey v2.0

_PAA_Scalar() => '{"version":1,"executable":"C:\\owned\\tool.exe","arguments":["a"]}'

; Runs Body with private assignments and a private configuration file.
_PAA_With(Body) {
	global ConfigurationFile, GestureAssignments, GestureActionParameters, KeyboardShortcutAssignments
	global ScriptShortcutAssignments, TapKeyAssignments, KeyCombinationChords, KeyCombinationTaps
	global _UserProgramPaused, _UserProgramGeneration
	Saved := [ConfigurationFile, GestureAssignments, GestureActionParameters,
		IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset,
		IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset,
		IsSet(TapKeyAssignments) ? TapKeyAssignments : unset,
		IsSet(KeyCombinationChords) ? KeyCombinationChords : unset,
		IsSet(KeyCombinationTaps) ? KeyCombinationTaps : unset,
		_UserProgramPaused, _UserProgramGeneration]
	Directory := A_Temp . "\program_admission_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Directory)
	try {
		ConfigurationFile := Directory . "\configuration.toml"
		GestureAssignments := Map(), GestureActionParameters := Map(), KeyboardShortcutAssignments := Map()
		ScriptShortcutAssignments := Map(), TapKeyAssignments := Map()
		KeyCombinationChords := Map(), KeyCombinationTaps := Map()
		_UserProgramPaused := false
		Body.Call(Directory)
	} finally {
		Suspend(false)
		ConfigurationFile := Saved[1], GestureAssignments := Saved[2], GestureActionParameters := Saved[3]
		KeyboardShortcutAssignments := Saved.Has(4) ? Saved[4] : unset
		ScriptShortcutAssignments := Saved.Has(5) ? Saved[5] : unset
		TapKeyAssignments := Saved.Has(6) ? Saved[6] : unset
		KeyCombinationChords := Saved.Has(7) ? Saved[7] : unset
		KeyCombinationTaps := Saved.Has(8) ? Saved[8] : unset
		_UserProgramPaused := Saved[9], _UserProgramGeneration := Saved[10]
		DirDelete(Directory, true)
	}
}

_PAA_Test(Name, Body) {
	Test("user program admission: " . Name . " (program-admission)", _PAA_With.Bind(Body))
}

; One slot kind: how its assignment is held in memory and stored on disk.
_PAA_Kinds() {
	return [
		{Binding: "gesture__tap_3", Slot: "tap_3", Section: "gestures", Table: "[gestures]", Assign: "gesture"},
		{Binding: "keyboard__primary_p", Slot: "primary_p", Section: "keyboard", Table: "[shortcuts.keyboard]", Assign: "keyboard"},
		{Binding: "script__script_altgr_enter", Slot: "script_altgr_enter", Section: "script_control",
			Table: "[shortcuts.script_control]", Assign: "script"},
		{Binding: "tap_key__number_row_left", Slot: "number_row_left", Section: "tap_keys",
			Table: "[shortcuts.tap_keys]", Assign: "tap_key"},
		{Binding: "combination__pair_tap", Slot: "pair_tap", Section: "key_combination_taps",
			Table: "[shortcuts.key_combination_taps]", Assign: "taps"},
		{Binding: "combination__pair_chord", Slot: "pair_chord", Section: "chord",
			Table: "[mod_combos.config.pair_chord]", Assign: "chords"}
	]
}

_PAA_Assign(Kind, Action) {
	global GestureAssignments, KeyboardShortcutAssignments, ScriptShortcutAssignments
	global TapKeyAssignments, KeyCombinationChords, KeyCombinationTaps
	Maps := Map("gesture", GestureAssignments, "keyboard", KeyboardShortcutAssignments,
		"script", ScriptShortcutAssignments, "tap_key", TapKeyAssignments,
		"chords", KeyCombinationChords, "taps", KeyCombinationTaps)
	Maps[Kind.Assign][Kind.Slot] := Action
}

_PAA_Parameters(Kind, Scalar) {
	global GestureActionParameters
	GestureActionParameters := Map(Kind.Binding . "__run_program", Scalar)
}

_PAA_Write(Kind, StoredAction := "run_program", Scalar := unset, Table := unset) {
	global ConfigurationFile
	if !IsSet(Scalar)
		Scalar := _PAA_Scalar()
	if !IsSet(Table)
		Table := Kind.Table
	Key := Kind.Section == "chord" && Table == Kind.Table ? "combo" : Kind.Slot
	if FileExist(ConfigurationFile)
		FileDelete(ConfigurationFile)
	FileAppend(Table . "`n" . Key . ' = "' . StoredAction . '"`n[action_parameters]`n"' . Kind.Binding
		. '__run_program" = ' . JsonStringLiteral(Scalar) . "`n", ConfigurationFile, "UTF-8-RAW")
}

_PAA_Arrange(Kind) {
	_PAA_Assign(Kind, "run_program")
	_PAA_Parameters(Kind, _PAA_Scalar())
	_PAA_Write(Kind)
}

_PAA_EveryKindReadsItsOwnSection(Directory) {
	global ConfigurationFile, _UserProgramGeneration
	for Kind in _PAA_Kinds() {
		Section := "", Slot := ""
		_PAA_Arrange(Kind)
		AssertEqual("run_program", _ProgramActions_BindingAction(Kind.Binding, &Section, &Slot), Kind.Binding)
		AssertEqual(Kind.Section, Section, Kind.Binding)
		AssertEqual(Kind.Slot, Slot)
		Snapshot := _ProgramActions_Snapshot(Kind.Binding)
		Assert(Snapshot is Map, "the stored slot admits its program: " . Kind.Binding)
		AssertEqual(Kind.Binding, Snapshot["binding"])
		AssertEqual(_PAA_Scalar(), Snapshot["scalar"])
		AssertEqual(FSReadUtf8Exact(ConfigurationFile), Snapshot["source"])
		AssertEqual(ConfigurationFile, Snapshot["path"])
		AssertEqual(_UserProgramGeneration, Snapshot["generation"])
		AssertEqual("C:\owned\tool.exe", Snapshot["program"]["executable"])
		AssertTrue(_ProgramActions_Admitted(Snapshot), Kind.Binding)
		_PAA_Write(Kind, "run_program", , "[unrelated]")
		AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "the same slot elsewhere is not this one: " . Kind.Binding)
		_PAA_Write(Kind, "none")
		AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "a disk assignment to another action refuses")
		_PAA_Arrange(Kind)
		_PAA_Assign(Kind, "none")
		AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "a memory assignment to another action refuses")
		AssertFalse(_ProgramActions_Admitted(Snapshot), "a held capture loses a reassigned slot")
		_PAA_Assign(Kind, "run_program")
	}
}
_PAA_Test("each slot kind is checked against its own stored section", _PAA_EveryKindReadsItsOwnSection)

_PAA_UnassignedSlots(Directory) {
	global GestureAssignments, KeyboardShortcutAssignments, ScriptShortcutAssignments
	global TapKeyAssignments, KeyCombinationChords
	for Kind in _PAA_Kinds()
		AssertEqual("", _ProgramActions_BindingAction(Kind.Binding), "an empty slot runs nothing: " . Kind.Binding)
	for Binding in ["gesture__", "other__a", "xgesture__a", 5] {
		Section := "kept", Slot := "kept"
		AssertEqual("", _ProgramActions_BindingAction(Binding, &Section, &Slot))
	}
	GestureAssignments := 5, KeyboardShortcutAssignments := 5, ScriptShortcutAssignments := 5
	TapKeyAssignments := 5, KeyCombinationChords := 5
	for Kind in _PAA_Kinds()
		AssertEqual("", _ProgramActions_BindingAction(Kind.Binding), "an unusable table runs nothing: " . Kind.Binding)
	KeyboardShortcutAssignments := unset, ScriptShortcutAssignments := unset
	TapKeyAssignments := unset, KeyCombinationChords := unset
	for Kind in _PAA_Kinds()
		if Kind.Assign != "gesture" && Kind.Assign != "taps"
			AssertEqual("", _ProgramActions_BindingAction(Kind.Binding), "an absent table runs nothing: " . Kind.Binding)
}
_PAA_Test("an unassigned or unknown slot runs nothing", _PAA_UnassignedSlots)

_PAA_Supported(Directory) {
	for Binding in ["gesture__a", "keyboard__a", "script__a", "tap_key__a", "combination__a"]
		AssertTrue(ProgramActions_BindingSupported(Binding), Binding)
	for Binding in ["gesture__", "gesture_a", "other__a", "agesture__a", "", 5]
		AssertFalse(ProgramActions_BindingSupported(Binding), Binding . "")
	Step := GestureBindingId("workflow_step", "1")
	AssertTrue(ProgramActions_BindingSupported(Step))
	AssertEqual("run_program", _ProgramActions_BindingAction(Step))
	AssertTrue(ProgramActions_Available())
}
_PAA_Test("only the bindings a user can assign are supported", _PAA_Supported)

_PAA_Refusals(Directory) {
	global ConfigurationFile, GestureActionParameters, _UserProgramPaused
	Kind := _PAA_Kinds()[1]
	_PAA_Arrange(Kind)
	Good := _ProgramActions_Snapshot(Kind.Binding)
	Assert(Good is Map, "SETUP: the arranged slot is admitted")
	AssertFalse(_ProgramActions_Snapshot("other__tap_3"))
	Path := ConfigurationFile
	_UserProgramPaused := true
	AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "paused")
	AssertFalse(_ProgramActions_Admitted(Good), "paused")
	_UserProgramPaused := false
	Suspend(true)
	Captured := _ProgramActions_Snapshot(Kind.Binding), Admitted := _ProgramActions_Admitted(Good)
	Suspend(false)
	AssertFalse(Captured, "suspended")
	AssertFalse(Admitted, "suspended")
	Lease := _ConfigWriteLeaseTryAcquire(Path)
	Assert(Lease is Object, "SETUP: a configuration write is in progress")
	Captured := _ProgramActions_Snapshot(Kind.Binding), Admitted := _ProgramActions_Admitted(Good)
	_ConfigWriteLeaseRelease(Lease)
	AssertFalse(Captured, "a configuration being written")
	AssertFalse(Admitted, "a configuration being written")
	AssertTrue(_ProgramActions_Admitted(Good), "SETUP: every refusal above was temporary")
	ConfigurationFile := 0
	AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "no configuration path")
	ConfigurationFile := Path
	_PAA_Parameters(Kind, "not a program")
	AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "an unparsable program")
	Other := StrReplace(_PAA_Scalar(), "tool.exe", "other.exe")
	_PAA_Parameters(Kind, Other)
	AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "memory differs from the stored program")
	AssertFalse(_ProgramActions_Admitted(Good), "the program changed since capture")
	_PAA_Parameters(Kind, _PAA_Scalar())
	FileDelete(Path)
	FileAppend('[gestures]`ntap_3 = "run_program"`n', Path, "UTF-8-RAW")
	AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "no stored parameter table")
	AssertFalse(_ProgramActions_Admitted(Good), "the file changed since capture")
	_PAA_Write(Kind, "run_program", Other)
	AssertFalse(_ProgramActions_Snapshot(Kind.Binding), "the stored program differs")
}
_PAA_Test("a pause, a write or a changed program refuses it", _PAA_Refusals)

_PAA_HeldCapture(Directory) {
	global ConfigurationFile, _UserProgramGeneration
	Kind := _PAA_Kinds()[1]
	_PAA_Arrange(Kind)
	Good := _ProgramActions_Snapshot(Kind.Binding)
	_ProgramActions_BeforeAdopt(Good, "ignored")
	_UserProgramGeneration += 1
	AssertFalse(_ProgramActions_Admitted(Good), "a stop since capture")
	AssertThrows(() => _ProgramActions_BeforeAdopt(Good), "the native start is aborted")
	_UserProgramGeneration -= 1
	Copy := Directory . "\copy.toml"
	FileCopy(ConfigurationFile, Copy)
	ConfigurationFile := Copy
	AssertFalse(_ProgramActions_Admitted(Good), "another configuration became current")
	ConfigurationFile := Good["path"]
	AssertTrue(_ProgramActions_Admitted(Good))
	FileAppend("# edited`n", ConfigurationFile, "UTF-8-RAW")
	AssertFalse(_ProgramActions_Admitted(Good), "the stored bytes changed")
	FileDelete(ConfigurationFile)
	AssertFalse(_ProgramActions_Admitted(Good), "an unreadable configuration refuses without raising")
}
_PAA_Test("a held capture is refused once anything moved", _PAA_HeldCapture)

_PAA_WorkflowStep(Directory) {
	global ConfigurationFile
	FileAppend("[unrelated]`n", ConfigurationFile, "UTF-8-RAW")
	Seen := []
	Body(BindingId) {
		Snapshot := _ProgramActions_Snapshot(BindingId)
		Seen.Push(Snapshot, Snapshot is Map && _ProgramActions_Admitted(Snapshot))
	}
	WorkflowStepWithValue("run_program", _PAA_Scalar(), Body)
	Assert(Seen[1] is Map, "a step carries its own program, stored in no slot")
	AssertTrue(Seen[2])
	AssertTrue(_ProgramActions_Admitted(Seen[1]), "the step's value ends with its dispatch and stays captured")
}
_PAA_Test("a workflow step runs the program it carries", _PAA_WorkflowStep)

_PAA_StoredAction(Directory) {
	for Vector in [
		[Map(), "chord", "p", ""],
		[Map("mod_combos", 5), "chord", "p", ""],
		[Map("mod_combos", Map()), "chord", "p", ""],
		[Map("mod_combos", Map("config", 5)), "chord", "p", ""],
		[Map("mod_combos", Map("config", Map())), "chord", "p", ""],
		[Map("mod_combos", Map("config", Map("p", 5))), "chord", "p", ""],
		[Map("mod_combos", Map("config", Map("p", Map()))), "chord", "p", ""],
		[Map("mod_combos", Map("config", Map("p", Map("combo", "x")))), "chord", "p", "x"],
		[Map("gestures", Map("s", "g")), "gestures", "s", "g"],
		[Map("gestures", 5), "gestures", "s", ""],
		[Map(), "gestures", "s", ""],
		[Map("gestures", Map()), "gestures", "s", ""],
		[Map("shortcuts", Map("keyboard", Map("s", "k"))), "keyboard", "s", "k"],
		[Map("shortcuts", Map()), "keyboard", "s", ""],
		[Map(), "keyboard", "s", ""]
	]
		AssertEqual(Vector[4], _ProgramActions_StoredAction(Vector[1], Vector[2], Vector[3]),
			"vector " . A_Index)
}
_PAA_Test("the stored action of a slot is read where it is kept", _PAA_StoredAction)

; The availability answer and the combination lookup of a driver that lacks one
; dependency, in a child holding only the others.
_PAA_PartialDriver(Directory) {
	global _DriverDir
	Owner := _DriverProductionFileForSymbol("ProgramActions_Run", _DriverDir)
	Names := ["ShellRunner_SpawnTreeOwned", "FSReadUtf8Exact", "TOML_ParseDocument", "ProgramParameterParse"]
	for Missing in ["", Names*] {
		Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n#Include " . Owner . "`n"
		for Name in Names
			if Name != Missing
				Source .= Name . "(*) => 0`n"
		Source .= "WorkflowStepIsBinding(*) => false`n"
		; An exit code of 2 says available; 1 more says a combination was found.
		Source .= 'ExitApp((ProgramActions_Available() ? 2 : 0)'
			. ' + (_ProgramActions_BindingAction("combination__x") == "" ? 0 : 1))`n'
		Script := Directory . "\partial_" . A_Index . ".ahk"
		FileAppend(Source, Script, "UTF-8")
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"')
		AssertEqual(Missing == "" ? 2 : 0, Code, "every dependency is required: " . Missing)
	}
}
_PAA_Test("programs need every dependency of their owner", _PAA_PartialDriver)
