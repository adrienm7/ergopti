; tests/unit/hotstrings/engine/catalogue/terminators/test_terminator_record_publication.ahk

; ==============================================================================
; MODULE: Publication of the User's Own Delimiters
; DESCRIPTION:
; An edit of a delimiter takes the configuration for itself, writes it and
; reloads. What each step is asked, what the receipt says when one of them is
; refused, and when the configuration is given back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ A recorded desk =======
; ==================================
; ==================================

; Edits a delimiter while every step around the plan is recorded. Answers gives a
; step another answer (an Error is thrown), Options changes the options given.
_HTRP_Edit(Answers := Map(), Options := Map(), Operation := unset) {
	global _HTRE_ONE
	Run := { Steps: [], Receipt: 0, Success: 0, Refused: 0, Target: 0, Fault: "", Bundle: { Name: "bundle" }, Answers: Answers }
	Path := Options.Get("path", A_ScriptFullPath)
	Given := Map("path", Path, "locator", "paths", "port", "port", "reload", Reload)
	for Name, Value in Options
		Given[Name] := Value
	Ok(Kind) => Map("status", "ok", "kind", Kind)
	Acquired := Ok("bundle_acquired"), Acquired["bundle"] := Run.Bundle
	Shown(Value) => Value == Run.Bundle ? "bundle" : Value is Array ? "[" . _HUI_Join(Shown2(Value), ", ") . "]" : IsObject(Value) ? "<" . Type(Value) . ">"
		: Value == Path ? "file" : Value == _HTRE_ONE ? "source" : Value
	Shown2(Values) {
		Texts := []
		for Value in Values
			Texts.Push(Shown(Value))
		return Texts
	}
	Answer(Name, Default) {
		Value := Run.Answers.Get(Name, Default)
		if Value is Error
			throw Value
		return Value
	}
	Step(Name, Default, Args*) {
		Run.Steps.Push(Name . "(" . _HUI_Join(Shown2(Args), ", ") . ")")
		return Answer(Name, Default)
	}
	Reload(Success, Bundle, Refused) {
		Run.Success := Success, Run.Refused := Refused
		return Step("reload", 1, Bundle)
	}
	Commit(Locator, Targets, Rest*) {
		Run.Target := Targets[1]
		return Step("commit", Ok("committed_new"), Locator, Rest*)
	}
	Fakes := [[TOML_WriteRefusal, Step.Bind("refusal", "")], [ConfigTransitionAcquireLifecycleBundle, Step.Bind("acquire", Acquired)],
		[ConfigTransitionLogFailure, Step.Bind("failure", false)], [ConfigTransitionRollbackOwned, Step.Bind("rollback", Ok("absent"))],
		[ConfigTransitionRetainBarrier, Step.Bind("retain", true)], [_ConfigWriteTerminalRelease, Step.Bind("release", true)],
		[_ConfigWriteLeaseSelectOwner, Step.Bind("owner", {})], [FSReadUtf8Exact, Step.Bind("read", _HTRE_ONE)],
		[ConfigTransitionExpectedOld, Step.Bind("expect", Map("hash", "h"))], [ConfigTransitionCommitOwned, Commit],
		[LoggerError, (Module, Words, Values*) => Run.Steps.Push("log(" . _HUI_Join(Values) . ")")]]
	; The callbacks of the reload run later: With keeps the desk for them.
	Run.With := (Body) => _HUI_With(Fakes, Body)
	Asked := IsSet(Operation) ? Operation : Map("mode", "add", "record", _HTRE_Record("two", "§"))
	try Run.Receipt := _HUI_With(Fakes, () => HotstringsTerminatorRecordsEdit(Asked, Given))
	catch as Err
		Run.Fault := Type(Err) . ": " . Err.Message
	return Run
}

; The steps of a run since the last look, without the ones every edit starts with.
_HTRP_Steps(Run) {
	Text := StrReplace(_HUI_Join(Run.Steps, " "), "refusal(file) acquire(paths, [file], port, 0, 0) read(file) expect(1, source, port)", "...")
	Run.Steps := []
	return Text
}

; What a receipt says, a detail by its kind.
_HTRP_Said(Receipt) {
	Text := ""
	for Name, Value in Receipt
		Text .= (Text == "" ? "" : " ") . Name . "=" . (Value is Map ? Value["kind"] : Value)
	return Text
}





; ====================================
; ====================================
; ======= 2/ An edit that ends =======
; ====================================
; ====================================

_HTRP_Published() {
	Run := _HTRP_Edit()
	AssertExact("... commit(paths, bundle, port) reload(bundle)", _HTRP_Steps(Run), "the configuration stays taken until the reload ends")
	AssertExact("detail=committed_new status=pending", _HTRP_Said(Run.Receipt))
	AssertExact(A_ScriptFullPath, Run.Target["path"])
	AssertExact("h", Run.Target["expected_old"]["hash"], "the file must still be the one that was read")
	AssertEqual(2, TOML_ParseDocument(Run.Target["new_content"])["hotstrings"]["terminators"].Length)
	Run.Answers["owner"] := false
	AssertTrue(Run.With.Call(() => Run.Success.Call()) == false, "a configuration taken back confirms nothing")
	AssertExact("pending", Run.Receipt["status"])
	Run.Answers.Delete("owner")
	AssertTrue(Run.With.Call(() => Run.Success.Call()) == true)
	AssertExact("committed", Run.Receipt["status"])
	AssertExact("owner(bundle, file) owner(bundle, file)", _HTRP_Steps(Run))
	AssertTrue(Run.With.Call(() => Run.Success.Call()) == false, "an edit is confirmed once")
	Run.With.Call(() => Run.Refused.Call("late"))
	AssertExact("", _HTRP_Steps(Run), "a refusal after the end undoes nothing")
	AssertExact("committed", Run.Receipt["status"])
}
Test("delimiter publication: an edit is written, reloaded, then confirmed once (terminator-record-publication)", _HTRP_Published)

_HTRP_NoFileYet() {
	Run := _HTRP_Edit(, Map("path", A_Temp . "\no_configuration_" . A_ScriptHwnd . ".toml"))
	AssertExact("refusal(file) acquire(paths, [file], port, 0, 0) expect(0, , port) commit(paths, bundle, port) reload(bundle)", _HTRP_Steps(Run),
		"a configuration that does not exist is not read")
	AssertExact("pending", Run.Receipt["status"])
	AssertEqual(1, TOML_ParseDocument(Run.Target["new_content"])["hotstrings"]["terminators"].Length)
}
Test("delimiter publication: the first delimiter makes the configuration (terminator-record-publication)", _HTRP_NoFileYet)

_HTRP_RefusedReload() {
	Run := _HTRP_Edit()
	_HTRP_Steps(Run)
	Run.With.Call(() => Run.Refused.Call("closed"))
	AssertExact("rollback(paths, bundle, port) release(bundle)", _HTRP_Steps(Run), "the old file comes back and is free again")
	AssertExact("detail=absent status=refused", _HTRP_Said(Run.Receipt))
	Run := _HTRP_Edit(Map("rollback", Map("status", "retry", "kind", "locked")))
	_HTRP_Steps(Run)
	Run.With.Call(() => Run.Refused.Call("closed"))
	AssertExact("rollback(paths, bundle, port) retain(bundle) failure(HotstringsConfig, <Map>)", _HTRP_Steps(Run), "a file not put back stays taken")
	AssertExact("detail=locked status=recovery_required", _HTRP_Said(Run.Receipt))
	Run := _HTRP_Edit(Map("rollback", Map("status", "retry", "kind", "locked"), "retain", OSError(5, , "retain")))
	_HTRP_Steps(Run)
	AssertContains(_EXP_Answer(() => Run.With.Call(() => Run.Refused.Call("closed"))), "OSError", "the fault itself is told")
	AssertExact("rollback(paths, bundle, port) retain(bundle)", _HTRP_Steps(Run), "and the file is not freed")
}
Test("delimiter publication: a refused reload puts the file back (terminator-record-publication)", _HTRP_RefusedReload)





; =====================================
; =====================================
; ======= 3/ An edit that stops =======
; =====================================
; =====================================

_HTRP_BeforeTheFile() {
	Run := _HTRP_Edit(Map("refusal", "held"))
	AssertExact("refusal(file) log()", _HTRP_Steps(Run))
	AssertExact("error=source_write_refused status=refused", _HTRP_Said(Run.Receipt))
	Run := _HTRP_Edit(, , Map("mode", "remove", "key", "one", "admission", {}))
	AssertExact("refusal(file)", _HTRP_Steps(Run), "a row that changed takes nothing")
	AssertExact("status=refused", _HTRP_Said(Run.Receipt))
	Run := _HTRP_Edit(Map("acquire", Map("status", "retry", "kind", "busy")))
	AssertExact("refusal(file) acquire(paths, [file], port, 0, 0) failure(HotstringsConfig, <Map>)", _HTRP_Steps(Run))
	AssertExact("detail=busy status=refused", _HTRP_Said(Run.Receipt))
	Run := _HTRP_Edit(, Map("reload", 5))
	AssertExact("TypeError: Terminator editing requires a callable reload owner.", Run.Fault)
	AssertExact("TypeError: Terminator record edits require owner options.", _EXP_Answer(() => HotstringsTerminatorRecordsEdit(Map(), 5)))
}
Test("delimiter publication: an edit refused early leaves the file alone (terminator-record-publication)", _HTRP_BeforeTheFile)

_HTRP_WithTheFile() {
	Back := " rollback(paths, bundle, port)", Kept := Map("status", "retry", "kind", "other")
	Unread := "The terminator source could not be read exactly.", Unknown := "The terminator source precondition could not be established."
	Run := _HTRP_Edit(Map("read", false))
	AssertExact("refusal(file) acquire(paths, [file], port, 0, 0) read(file)" . Back . " log(" . Unread . ") release(bundle)", _HTRP_Steps(Run))
	AssertExact("detail=absent error=" . Unread . " status=refused", _HTRP_Said(Run.Receipt))
	Run := _HTRP_Edit(Map("expect", false))
	AssertExact("..." . Back . " log(" . Unknown . ") release(bundle)", _HTRP_Steps(Run))
	AssertExact("detail=absent error=" . Unknown . " status=refused", _HTRP_Said(Run.Receipt))
	Written := "... commit(paths, bundle, port)"
	Run := _HTRP_Edit(Map("commit", Kept, "rollback", Map("status", "ok", "kind", "recovered_old")))
	AssertExact(Written . Back . " release(bundle)", _HTRP_Steps(Run))
	AssertExact("detail=recovered_old status=refused", _HTRP_Said(Run.Receipt))
	for Answer in [0, 2, "1", 1.0] {
		Run := _HTRP_Edit(Map("reload", Answer))
		AssertExact(Written . " reload(bundle)" . Back . " release(bundle)", _HTRP_Steps(Run), "a reload that did not start")
		AssertExact("detail=absent status=refused", _HTRP_Said(Run.Receipt))
	}
	Run := _HTRP_Edit(Map("reload", Error("no successor")))
	AssertExact(Written . " reload(bundle)" . Back . " release(bundle)", _HTRP_Steps(Run))
	AssertExact("detail=absent reload_error=no successor status=refused", _HTRP_Said(Run.Receipt))
}
Test("delimiter publication: an edit that stops puts the file back and frees it (terminator-record-publication)", _HTRP_WithTheFile)

_HTRP_NotPutBack() {
	Commit := Map("status", "retry", "kind", "other"), Tail := "... commit(paths, bundle, port) rollback(paths, bundle, port) retain(bundle)"
	Run := _HTRP_Edit(Map("commit", Commit, "rollback", Error("disk gone")))
	AssertExact(Tail . " failure(HotstringsConfig, <Map>)", _HTRP_Steps(Run), "the file stays taken")
	AssertExact("detail=rollback_threw status=recovery_required", _HTRP_Said(Run.Receipt))
	AssertExact("fatal: disk gone", Run.Receipt["detail"]["status"] . ": " . Run.Receipt["detail"]["detail"])
	Run := _HTRP_Edit(Map("commit", Commit, "rollback", Commit, "retain", Error("no barrier")))
	AssertExact("Error: no barrier", Run.Fault)
	AssertExact(Tail . " rollback(paths, bundle, port) retain(bundle) release(bundle)", _HTRP_Steps(Run), "a file that cannot be kept is freed")
}
Test("delimiter publication: a file that cannot be put back waits for a recovery (terminator-record-publication)", _HTRP_NotPutBack)

_HTRP_Defaults() {
	global ConfigurationFile
	Asked := "", Held := -1
	Refuse(Path) {
		Asked := Path, Held := A_IsCritical
		return "held"
	}
	Critical("On")
	try {
		Receipt := _HUI_With([[TOML_WriteRefusal, Refuse], [LoggerError, (*) => 0]], () => HotstringsTerminatorRecordsEdit(Map("mode", "add")))
		After := A_IsCritical
	} finally Critical("Off")
	AssertExact(ConfigurationFile, Asked, "the configuration of the user, when no other is named")
	AssertExact("refused", Receipt["status"])
	AssertEqual(0, Held, "keys are answered while the file is written")
	AssertTrue(After > 0, "and the caller is as it was")
}
Test("delimiter publication: an edit holds no key back (terminator-record-publication)", _HTRP_Defaults)
