; tests/unit/settings/engine/io/test_io_script_commands.ahk

; ==============================================================================
; MODULE: What the script chords read, run, write and show
; DESCRIPTION:
; Reading the chords from the configuration, giving a taken key back when its
; action may no longer run, the words a refused scope leaves in the log, and
; the four menu rows with the picker they open.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body(Scope) with the script chords of a fresh driver, their labels, the
; keys they give back and private action parameters.
_TISC_Case(Name, Body) {
	Run() {
		global SCRIPT_SHORTCUT_FALLBACKS, GestureActionParameters, ScriptShortcutPausedChords
		Scope := _MNU_Scope()
		Fallbacks := IsSet(SCRIPT_SHORTCUT_FALLBACKS) ? SCRIPT_SHORTCUT_FALLBACKS : unset
		Parameters := IsSet(GestureActionParameters) ? GestureActionParameters : unset
		Paused := ScriptShortcutPausedChords
		try {
			SCRIPT_SHORTCUT_FALLBACKS := Map("script_altgr_enter", "{Enter}", "script_altgr_escape", "{Escape}")
			GestureActionParameters := Map(), ScriptShortcutPausedChords := 0
			_SCSM_WithState(true, () => Body.Call(Scope))
		} finally {
			Scope.Restore()
			SCRIPT_SHORTCUT_FALLBACKS := IsSet(Fallbacks) ? Fallbacks : unset
			GestureActionParameters := IsSet(Parameters) ? Parameters : unset
			ScriptShortcutPausedChords := Paused
		}
	}
	Test("io script commands: " . Name, Run)
}

; Runs Body(Fixture) with ConfigurationFile on a private file.
_TISC_WithFile(Body) {
	global ConfigurationFile
	Fixture := _ScopeOwnerFixture()
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	try {
		ConfigurationFile := Fixture.path
		Body.Call(Fixture)
	} finally {
		ConfigurationFile := IsSet(Saved) ? Saved : unset
		_ScopeOwnerCleanup(Fixture)
	}
}

; Replaces the assignment owner, which reads its arguments by reference.
_TISC_StubAssignment(Scope, Seen, Accepted) {
	Assign(This, &Assignments, Domain, Section, Slot, Action, *) {
		Seen.Push(Domain . "/" . Section . "/" . Slot . "=" . Action)
		return Accepted
	}
	Scope.StubRaw(GestureAssignConfiguredAction, Assign)
}





; ==============================================
; ==============================================
; ======= 2/ Reading and running a chord =======
; ==============================================
; ==============================================

_TISC_Reading(Scope) {
	global _IniCache, ScriptShortcutAssignments, ScriptShortcutChordsOn, ScriptShortcutChordsRead
	SavedCache := _IniCache, SavedRead := IsSet(ScriptShortcutChordsRead) ? ScriptShortcutChordsRead : unset
	Section := ConfigKey.SHORTCUTS_SCRIPT_CONTROL
	; The boot speaks for the switch alone, and here it admits no stored value: the
	; raw one, which is no Boolean, must not be read in its place.
	Boot(This, Cache, Asked, Key, &Value) {
		if (Asked != Section || Key != "chords_enabled")
			return false
		Value := "_"
		return true
	}
	Scope.StubRaw(ConfigTomlTryReadBootValue, Boot)
	try {
		_IniCache := Map(Section, Map("chords_enabled", "outdated", "script_altgr_enter", "script_quit"))
		Before := ScriptShortcutAssignments["script_altgr_escape"]
		Log := _TIFW_Logged(ReadScriptShortcutsConfig)
		AssertTrue(ScriptShortcutChordsOn, "the switch stays as it was")
		AssertEqual("script_quit", ScriptShortcutAssignments["script_altgr_enter"])
		AssertEqual(Before, ScriptShortcutAssignments["script_altgr_escape"])
		AssertEqual("", Log, "a slot the file leaves out is no fault")
	} finally {
		_IniCache := SavedCache
		ScriptShortcutChordsRead := IsSet(SavedRead) ? SavedRead : unset
	}
}
_TISC_Case("the switch follows the boot's word and absent slots stay quiet", _TISC_Reading)

_TISC_Running(Scope) {
	global ScriptShortcutAssignments
	Ran := [], Sent := []
	Scope.Stub(GestureInvokeAction, (Action, Binding) => Ran.Push(Action . "@" . Binding))
	Scope.Stub(TextSender_SendBatch, (Keys, *) => Sent.Push(Keys))
	ScriptShortcutAssignments["script_altgr_enter"] := "tab_next"
	AssertEqual("", _TIFW_Logged(() => RunScriptShortcutAction("script_altgr_enter")))
	AssertEqual("tab_next@script__script_altgr_enter", _TIOK_Joined(Ran), "the action runs with the slot's own parameters")
	AssertEqual(0, Sent.Length, "a chord that runs types nothing")
	ScriptShortcutAssignments["script_altgr_escape"] := "none"
	Log := _TIFW_Logged(() => RunScriptShortcutAction("script_altgr_escape"))
	AssertEqual("{Escape}", _TIOK_Joined(Sent), "a chord taken for nothing gives its key back")
	AssertEqual(1, Ran.Length)
	AssertContains(Log, "Script slot 'script_altgr_escape' no longer runs 'none' (paused or AI off since the press); "
		. "sending its key instead.")
	_TIPC_Refused(ScriptShortcutSlotRunsAction.Bind("script_altgr_tab", false), ValueError,
		"Unknown script shortcut slot.", "ScriptShortcutSlotRunsAction", "script_altgr_tab")
}
_TISC_Case("a chord runs its action or gives its key back", _TISC_Running)

; Without them, a user who paused from the tray has no keyboard way back.
_TISC_WhilePaused(Scope) {
	global ScriptShortcutAssignments
	for Action in ["script_pause_toggle", "script_reload", "script_quit", "open_personal_shortcuts"] {
		ScriptShortcutAssignments["script_altgr_enter"] := Action
		AssertTrue(ScriptShortcutSlotRunsAction("script_altgr_enter", true), Action . " answers while paused")
	}
}
_TISC_Case("the four management actions answer while paused", _TISC_WhilePaused)





; ===================================
; ===================================
; ======= 3/ Changing a chord =======
; ===================================
; ===================================

_TISC_Assigning(Scope) {
	Seen := [], Rebuilds := []
	Rebuild := () => (Rebuilds.Push(1), 1)
	_TISC_StubAssignment(Scope, Seen, true)
	Log := _TIFW_Logged(() => AssertTrue(SetScriptShortcutAction("script_altgr_enter", "tab_next", Rebuild)))
	AssertEqual("script/" . ConfigKey.SHORTCUTS_SCRIPT_CONTROL . "/script_altgr_enter=tab_next", Seen[1])
	AssertContains(Log, "Script slot 'script_altgr_enter' runs 'tab_next' from now on, without a reload.")
	AssertEqual(1, Rebuilds.Length)
	_TISC_StubAssignment(Scope, Seen, false)
	Log := _TIFW_Logged(() => AssertFalse(SetScriptShortcutAction("script_altgr_enter", "gone", Rebuild)))
	AssertEqual("", Log, "a refused choice announces nothing")
	AssertEqual(1, Rebuilds.Length, "nor does it rebuild the menu")
}
_TISC_Case("a chosen action is saved for the script domain", _TISC_Assigning)

_TISC_MenuFollows(Scope) {
	AssertEqual("", _TIFW_Logged(() => ScriptShortcutsMenuFollow(() => 1)), "a rebuilt menu says nothing")
	Refused(Answer) {
		Log := _TIFW_Logged(() => AssertTrue(ScriptShortcutsMenuFollow(() => Answer)))
		AssertContains(Log, "[Shortcuts] The setting changed live, but the tray rebuild was refused",
			"the line names whose change it was")
	}
	for Answer in [0, 2, "1"]
		Refused(Answer)
}
_TISC_Case("only an acknowledged rebuild counts", _TISC_MenuFollows)

_TISC_Switching(Scope) {
	global ScriptShortcutChordsOn
	Scope.Stub(NotifyFeature, (*) => 0)
	_TISC_WithFile(Body)
	Body(Fixture) {
		global ScriptShortcutChordsOn
		AssertTrue(SetScriptShortcutChordsOn(false, , () => 1), "the driver's own file is the default target")
		AssertEqual(0, TOML_ParseFreshFile(Fixture.path)[ConfigKey.SHORTCUTS_SCRIPT_CONTROL]["chords_enabled"])
		AssertFalse(ScriptShortcutChordsOn)
		Scope.Stub(ConfigReportPersistenceFailure, (Context, *) => (Told.Push(Context), 0))
		Told := []
		AssertFalse(SetScriptShortcutChordsOn(true, Fixture.directory, () => 1))
		AssertEqual("the script chords switch", _TIOK_Joined(Told), "the refusal names the change")
		AssertFalse(ScriptShortcutChordsOn, "a refused write moves nothing")
	}
	AssertTrue(_ScriptShortcutChordsOnPublish(true), "the lease is told that memory followed")
	AssertTrue(ScriptShortcutChordsOn)
}
_TISC_Case("the switch writes the driver's file and names a refusal", _TISC_Switching)





; =========================================
; =========================================
; ======= 4/ Restoring and clearing =======
; =========================================
; =========================================

_TISC_ScopeRefusals(Scope) {
	Section := ConfigKey.SHORTCUTS_SCRIPT_CONTROL
	_TIPC_Refused(() => ScriptShortcutScopeRows("reset"), ValueError, "Unknown script shortcut scope mode.",
		"ScriptShortcutScopeRows", "reset")
	for Row in [
		["rows", TypeError, "The script scope has no rows to apply.", ""],
		[[{ Section: "action_parameters", Key: "a", Value: 1 }], ValueError,
			"A script scope row may only remove a parameter.", "a"],
		[[{ Section: "gestures", Key: "chords_enabled", Value: 1 }], ValueError,
			"A script scope row left its section.", "gestures"],
		[[{ Section: Section, Key: "script_altgr_tab", Value: "none" }], ValueError,
			"Unknown script shortcut slot.", "script_altgr_tab"]
	]
		_TIPC_Refused(ScriptShortcutScopeCandidate.Bind(Row[1]), Row[2], Row[3], "ScriptShortcutScopeCandidate", Row[4])
	AssertTrue(_ScriptShortcutScopeSwap(ScriptShortcutScopeCandidate([])), "the lease is told that memory followed")
	for Value in [0, 1]
		AssertEqual(Value, ScriptShortcutScopeCandidate([{ Section: Section, Key: "chords_enabled", Value: Value }])["on"],
			"the switch of the chords follows its row")
}
_TISC_Case("a scope row that does not belong is refused by name", _TISC_ScopeRefusals)

; Every way a backup may lie: the scope then writes nothing.
_TISC_BackupRefusals(Scope) {
	Words := "The exclusive script chords scope backup could not be created and verified."
	Exact(Answer) {
		Write(Path, Text) {
			FileOpen(Path, "w", "UTF-8-RAW").Write(Text)
			return Answer
		}
		return Write
	}
	_TISC_WithFile(Body)
	Body(Fixture) {
		Plan := (Stamp, Backup) => _ScriptShortcutScopePlan("clear", Fixture.path, Stamp, Backup)
		_TIPC_Refused(() => Plan("text", Exact("1")), Error, Words, "_ScriptShortcutScopePlan")
		_TIPC_Refused(() => Plan("zero", Exact(0)), Error, Words, "_ScriptShortcutScopePlan")
		_TIPC_Refused(() => Plan("lie", (*) => 1), Error, Words, "_ScriptShortcutScopePlan")
		AssertTrue(Plan("true", Exact(1)).updates.Length > 0, "an exact backup admits the rows")
		Copied := ["nothing"]
		try _ScriptShortcutScopePlan("clear", Fixture.directory . "\absent.toml", "absent",
			(Path, Text) => (Copied[1] := Text, 0))
		AssertEqual("", Copied[1], "an absent file is backed up as an empty one")
		Scope.Stub(FSReadUtf8Exact, (*) => 0)
		_TIPC_Refused(() => Plan("unread", Exact(1)), Error, "The script chords scope could not read its source.",
			"_ScriptShortcutScopePlan")
	}
}
_TISC_Case("a scope without its exact backup is refused", _TISC_BackupRefusals)

_TISC_Applying(Scope) {
	_TISC_WithFile(Body)
	Body(Fixture) {
		global _TIOC_Notices
		_TIOC_Notices := [], Backups := []
		Refuse := (Path, *) => (Backups.Push(Path), 0)
		Log := _TIFW_Logged(() => AssertFalse(ScriptShortcutsApplyScope("clear",
			Map("path", Fixture.path, "backup", Refuse, "notify", _TIOC_Notify, "rebuild", () => 1))))
		AssertContains(Log, "Could not persist the script chords scope 'clear': ")
		AssertEqual(1, _TIOC_Notices.Length, "the user is told once")
		AssertTrue(RegExMatch(Backups[1], "\D\d{8}-\d{6}-\d+\D"), "the backup is dated: " . Backups[1])
		Log := _TIFW_Logged(() => AssertTrue(ScriptShortcutsApplyScope("clear", Map("rebuild", () => 1))))
		AssertTrue(RegExMatch(Log, "Script chords scope 'clear' live in \d+\.\d ms, without a reload\."), Log)
	}
}
_TISC_Case("a scope dates its backup, names its refusal and tells its success", _TISC_Applying)





; ============================
; ============================
; ======= 5/ Menu rows =======
; ============================
; ============================

_TISC_Rows(Scope) {
	global ScriptShortcutAssignments, GestureActionParameters
	ScriptShortcutAssignments := Map("script_altgr_enter", "open_url", "script_altgr_backspace", "gone",
		"script_altgr_delete", "none")
	GestureActionParameters := Map("script__script_altgr_enter__open_url", "https://script.test")
	Opened := []
	Scope.Stub(ScriptShortcutOpenPicker, (Slot) => (Opened.Push(Slot), "opened"))
	Rows := ScriptShortcutRows()
	AssertEqual(4, Rows.Length)
	AssertContains(Rows[1]["label"], "[https://script.test]", "the row shows the slot's own parameter")
	Name := (Slot) => t(SCRIPT_SHORTCUT_LABELS[Slot])
	AssertEqual(LabelValue(Name("script_altgr_backspace"), t("dialog.action_picker.disabled")), Rows[2]["label"])
	Empty := GestureActionDisplayLabel("none")
	AssertEqual(LabelValue(Name("script_altgr_delete"), Empty), Rows[3]["label"])
	AssertEqual(LabelValue(Name("script_altgr_escape"), Empty), Rows[4]["label"])
	AssertEqual("opened", Rows[3]["action"].Call("label", 3, 0))
	AssertEqual("script_altgr_delete", _TIOK_Joined(Opened), "each row opens its own slot")
}
_TISC_Case("each row names its slot's action and opens its picker", _TISC_Rows)

; No action and an unknown one read alike in the shipped languages: two texts of
; the test's own tell which one the row asked for.
_TISC_EmptyRow(Scope) {
	global ScriptShortcutAssignments
	Scope.Stub(t, (Key, *) => Key == "common.label_value" ? "{1}: {2}" : "<" . Key . ">")
	ScriptShortcutAssignments := Map("script_altgr_enter", "none", "script_altgr_delete", "gone")
	Value := (Row) => RegExReplace(Row["label"], "^.*: ")
	Rows := ScriptShortcutRows()
	AssertEqual("<sg_actions.none>", Value(Rows[1]))
	AssertEqual(Value(Rows[1]), Value(Rows[2]), "a slot without a record is an empty one")
	AssertEqual("<dialog.action_picker.disabled>", Value(Rows[3]))
}
_TISC_Case("a slot without a record reads as one without an action", _TISC_EmptyRow)

_TISC_Picker(Scope) {
	global ScriptShortcutAssignments
	Scope.Record(ShowActionPicker, "picker", "shown")
	Scope.Record(SetScriptShortcutAction, "set", true)
	ScriptShortcutAssignments := Map("script_altgr_enter", "script_quit")
	AssertEqual("shown", ScriptShortcutOpenPicker("script_altgr_enter"))
	Call := Scope.Calls[1]
	AssertEqual(t(SCRIPT_SHORTCUT_LABELS["script_altgr_enter"]), Call[2])
	AssertEqual("script_quit", Call[3])
	AssertFalse(Call[5], "a chord has no native action to offer")
	AssertEqual("script__script_altgr_enter", Call[6])
	Call[4].Call("tab_next")
	AssertEqual("script_altgr_enter=tab_next", Scope.Calls[2][2] . "=" . Scope.Calls[2][3], "the choice goes to the slot")
	ScriptShortcutOpenPicker("script_altgr_delete")
	AssertEqual("none", Scope.Calls[3][3], "an unset slot opens on no action")
}
_TISC_Case("the picker opens on the slot's action and saves its choice", _TISC_Picker)
