; tests/unit/settings/engine/scope/test_scope_build_refusals.ahk

; ==============================================================================
; MODULE: Scope Commit Refusals
; DESCRIPTION:
; Every step at which a scoped change is refused before or after its write: the
; sentence in the log, the receipt, and the configuration file left as it was.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body with the scope's log collected; answers the joined lines.
_SBR_Logged(Body) {
	Text := ""
	Collect(Fixture, Seams, Held) {
		Lines := []
		Seams.Logs(Lines)
		Body.Call(Fixture, Seams, Held)
		for Line in Lines
			Text .= Line . "`n"
	}
	_SCR_Run(Collect)
	return Text
}

; A change refused while it is built: nothing is written nor backed up.
_SBR_Refused(Prepare, Sentence) {
	Check(Fixture, Seams, Held) {
		Owner := Prepare.Call(Fixture, Seams)
		Receipt := _SCR_Commit(Fixture, IsObject(Owner) ? Owner : 0)
		AssertEqual("refused", Receipt["status"], Sentence)
		AssertEqual(Fixture.source, FSReadUtf8Exact(Fixture.path), "the file is untouched")
		if !InStr(Sentence, "backup")
			AssertFalse(FileExist(Receipt["backup"]), "no backup of a change never made: " . Sentence)
	}
	Log := _SBR_Logged(Check)
	AssertContains(Log, "ERROR|Config|Could not persist the scoped configuration: ")
	AssertContains(Log, Sentence)
}

; An additional file "extra.toml" whose image the test chooses.
_SBR_Extra(Fixture, Changes := unset, Path := unset) {
	Own := Fixture.directory . "\extra.toml"
	AssertTrue(FSWriteDurable(Own, "a = 1`n") != 0)
	Image := Map("status", "ok", "kind", "rendered", "content", "a = 2`n",
		"source_content", FSReadUtf8Exact(Own), "source_present", true)
	if IsSet(Changes) && Changes is Map {
		for Key, Value in Changes
			Image[Key] := Value
	} else if IsSet(Changes)
		Image := Changes
	Candidate := { path: IsSet(Path) ? Path : Own, image: Image }
	return { paths: [Own], Build: (*) => [Candidate] }
}





; ================================
; ================================
; ======= 2/ Own candidate =======
; ================================
; ================================

_SBR_Stubbed(Target, Answer, Fixture, Seams) {
	Seams.Stub(Target, (*) => Answer)
}

_SBR_OwnCandidate() {
	for Answer in [0, Map("status", "error", "kind", "rendered"), Map("status", "ok", "kind", "other")]
		_SBR_Refused(_SBR_Stubbed.Bind(TOML_BuildConfigUpdatedContent, Answer),
			"The scoped configuration source could not be admitted.")
	for Answer in [Map("status", "error", "kind", "rendered"), Map("status", "ok", "kind", "other")]
		_SBR_Refused(_SBR_StubSecondBuild.Bind(Answer),
			"The scoped configuration image could not be rendered.")
	_SBR_Refused(_SBR_Stubbed.Bind(ConfigTransitionExpectedOld, 0),
		"The scoped configuration precondition could not be established.")
}
; The first finished image is the source the scope reads, the second its result.
_SBR_StubSecondBuild(Answer, Fixture, Seams) {
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Calls := { count: 0 }
	Seams.Stub(_TOML_FinalizeBuildResult, (Args*) => ++Calls.count == 2 ? Answer
		: Native(_TOML_FinalizeBuildResult, Args*))
}
Test("scope refusal: a source or an image that cannot be used is named", _SBR_OwnCandidate)

_SBR_BadLiveOwner(Fixture, Seams) {
	Fixture.options["live"] := (*) => "no swap"
}
_SBR_BadBackup(Answer, Fixture, Seams) {
	Fixture.options["backup"] := (*) => Answer
}
_SBR_LateSteps() {
	_SBR_Refused(_SBR_BadLiveOwner, "The live scope owner returned no memory swap.")
	for Answer in [0, "1", 1]
		_SBR_Refused(_SBR_BadBackup.Bind(Answer),
			"The exclusive scoped backup could not be created and verified.")
}
Test("scope refusal: a missing swap or backup is named", _SBR_LateSteps)





; ===================================
; ===================================
; ======= 3/ Additional files =======
; ===================================
; ===================================

_SBR_ExtraWith(Changes, Fixture, Seams) => _SBR_Extra(Fixture, Changes)
_SBR_ExtraElsewhere(Fixture, Seams) => _SBR_Extra(Fixture, , Fixture.directory . "\stray.toml")

_SBR_ExtraCandidates() {
	_SBR_Refused(_SBR_ExtraElsewhere, "A scoped file candidate has no admitted owner.")
	for Changes in ["text", Map("status", "error"), Map("kind", "other")]
		_SBR_Refused(_SBR_ExtraWith.Bind(Changes), "A scoped file candidate could not be rendered.")
	for Force in ["1", 2, -1]
		_SBR_Refused(_SBR_ExtraWith.Bind(Map("force_target", Force)),
			"A scoped source precondition must be an explicit Boolean.")
	_SBR_Refused(_SBR_ExtraWith.Bind(Map("source_present", 2)),
		"An additional scoped file precondition could not be established.")
}
Test("scope refusal: an unusable additional file is named", _SBR_ExtraCandidates)

_SBR_JournalWith(Target, Answer, Fixture, Seams) {
	Seams.Stub(Target, (*) => Answer)
	return _SBR_Extra(Fixture)
}
_SBR_JournalRefusals() {
	_SBR_Refused(_SBR_JournalWith.Bind(_ConfigTransitionBuildPreparedRecord,
		_ConfigTransitionResult("fatal", "too_many")),
		"The complete scoped cohort cannot enter the journal: too_many")
	_SBR_Refused(_SBR_JournalWith.Bind(_ConfigTransitionSerialize, false),
		"The complete scoped cohort exceeds the journal format.")
}
Test("scope refusal: a change the journal cannot hold is named", _SBR_JournalRefusals)

; An additional file that does not change is neither backed up nor written,
; unless its owner forces it into the change.
_SBR_UnchangedExtra(Changes, Backups, Fixture, Seams, Held) {
	Owner := _SBR_Extra(Fixture, Changes)
	Fixture.options["reload"] := _SCR_KeepingReload.Bind(Held)
	Receipt := _SCR_Commit(Fixture, Owner)
	AssertEqual("pending", Receipt["status"])
	AssertEqual(Backups, Receipt["backups"].Length)
	AssertEqual(Receipt["backup"], Receipt["backups"][1], "the configuration comes first")
	AssertEqual(Changes.Has("content") ? "a = 1`n" : "a = 2`n",
		FSReadUtf8Exact(Fixture.directory . "\extra.toml"))
}
Test("scope files: an unchanged file stays out of the change",
	_SCR_Run.Bind(_SBR_UnchangedExtra.Bind(Map("content", "a = 1`n"), 1)))
Test("scope files: an unchanged file its owner forces is backed up",
	_SCR_Run.Bind(_SBR_UnchangedExtra.Bind(Map("content", "a = 1`n", "force_target", 1), 2)))
Test("scope files: a changed file is backed up and written",
	_SCR_Run.Bind(_SBR_UnchangedExtra.Bind(Map(), 2)))
