; tests/unit/keyboard/engine/tap_hold/test_writer_stage.ahk

; ==============================================================================
; MODULE: Tap-Hold File Staging
; DESCRIPTION:
; How tap_hold.toml is replaced: the private stage, its cleanup, the atomic
; rename and the publication that follows. Each step that fails leaves the
; user's file as it was, or says that a reload is needed when it did not.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Transaction =======
; ==============================
; ==============================

global _THWR_ABSENT := Map("source_present", 0, "source_content", "")

; The arguments of one persistence transaction, each replaceable by a case.
_THWR_Transaction(Target, Owner) {
	global TapHold
	Content(Path, Data) {
		Witness := _THWR_ABSENT.Clone()
		Witness["path"] := Path, Witness["content"] := "# image`n"
		return Witness
	}
	return { data: _THWR_State(), owner: Owner, path: Target, start: TapHold,
		write: (*) => 1, replace: (*) => 1, delete: (*) => 1, authorize: 0, content: Content }
}
_THWR_Persist(Given) {
	return _TH_WriteTapHoldToml(Given.data, Given.owner, Given.path, Given.start,
		Given.write, Given.replace, Given.delete, Given.authorize, Given.content)
}

; Runs Body(Target, Owner) with the file owned by the test.
_THWR_Persisting(Body) {
	return _THWR_In((Target) => _THWR_Owning(Target, (Owner) => Body.Call(Target, Owner)))
}

_THWR_TransactionArguments(Target, Owner) {
	Line := "Refusing an incomplete tap-hold persistence transaction."
	Cases := Map("no data", { data: 5 }, "no owner", { owner: 0 }, "another file", { path: Target . ".other" })
	for Label, Change in Cases {
		Given := _THWR_Transaction(Target, Owner)
		for Name, Value in Change.OwnProps()
			Given.%Name% := Value
		_THWR_Refuses(Label, Line, _THWR_Persist.Bind(Given))
	}
	; Even an owner of any path has to name a file.
	Given := _THWR_Transaction(Target, Owner)
	for Path in ["", 5] {
		Given.path := Path
		_THWR_Refuses("a path of " . Type(Path), Line, _THWR_Persist.Bind(Given), [[_ConfigWriteLeaseOwns, (*) => 1]])
	}
	Given := _THWR_Transaction(Target, Owner)
	Given.data := Map("keys", 5)
	_THWR_Refuses("keys that are no table", "Refusing malformed tap-hold state; keys must be a Map.", _THWR_Persist.Bind(Given))
}
Test("tap-hold stage: a transaction without its data, its file or its owner is refused",
	() => _THWR_Persisting(_THWR_TransactionArguments))

_THWR_Witness(Target, Fields*) {
	Witness := Map("path", Target, "source_present", 0, "source_content", "", "content", "# image`n")
	loop Fields.Length // 2
		Witness[Fields[A_Index * 2 - 1]] := Fields[A_Index * 2]
	return Witness
}

_THWR_WitnessIsStrict(Target, Owner) {
	Bare := _THWR_Witness(Target)
	Bare.Delete("content")
	Staged := []
	for Witness in [5, 0, Bare, _THWR_Witness(Target, "content", 5), _THWR_Witness(Target, "path", Target . ".other"),
			_THWR_Witness(Target, "source_present", 1), _THWR_Witness(Target, "source_present", 2),
			_THWR_Witness(Target, "source_content", 5)] {
		Given := _THWR_Transaction(Target, Owner)
		Given.content := _THWR_Say.Bind(Witness)
		Given.write := (Path, *) => (Staged.Push(Path), 1)
		_THWR_Refuses("source record " . A_Index, "", _THWR_Persist.Bind(Given))
	}
	AssertEqual(0, Staged.Length, "an image without its exact source is never staged")
	Given.content := _THWR_Fail.Bind("the document is closed")
	_THWR_Refuses("the image cannot be built", "Preparing the tap-hold file failed: the document is closed.",
		_THWR_Persist.Bind(Given))
}
Test("tap-hold stage: an image is written only with the exact source it was built from",
	() => _THWR_Persisting(_THWR_WitnessIsStrict))

_THWR_EmptyModel(Target, Owner) {
	Given := _THWR_Transaction(Target, Owner)
	Given.data := Map()
	Heard := _THWR_Listen(_THWR_Persist.Bind(Given))
	AssertEqual(1, Heard.result, "a model with no key is a valid one")
	AssertEqual("Persisting tap-hold config to '" . Target . "' (keys=0, inherit_defaults=unset).`n"
		. "tap_hold.toml rewritten (0 key(s)).", _THWR_Lines(Heard.debugs))
	Given := _THWR_Transaction(Target, Owner)
	Given.data := _THWR_State(false)
	Heard := _THWR_Listen(_THWR_Persist.Bind(Given))
	AssertEqual("Persisting tap-hold config to '" . Target . "' (keys=1, inherit_defaults=false).",
		Heard.debugs[1])
}
Test("tap-hold stage: the log counts the keys written and says whether defaults are inherited",
	() => _THWR_Persisting(_THWR_EmptyModel))





; =======================================
; =======================================
; ======= 2/ Failures and cleanup =======
; =======================================
; =======================================

; One failing step: the line it logs, and what the stage and the live map become.
_THWR_FailingStep(Target, Owner, Label, Line, Change, Cleaned, Pairs := []) {
	global TapHold
	Before := TapHold
	Given := _THWR_Transaction(Target, Owner)
	Stages := [], Deleted := []
	Given.write := (Path, *) => (Stages.Push(Path), 1)
	Given.delete := (Path) => (Deleted.Push(Path), 1)
	Change.Call(Given, Stages)
	_THWR_Refuses(Label, Format(Line, Target), _THWR_Persist.Bind(Given), Pairs)
	AssertEqual(2, Stages.Length, "one stage for each of the two callers")
	Assert(Stages[1] != Stages[2], "no stage name is used twice")
	AssertEqual(Cleaned ? _THWR_Lines(Stages) : "", _THWR_Lines(Deleted), Label . " leaves no stage of its own")
	Assert(TapHold == Before, Label . " publishes nothing")
}

_THWR_StepFailures(Target, Owner) {
	Intact := " The previous contents are intact."
	Stage(Answer) => (Given, Stages) => Given.write := (Path, *) => (Stages.Push(Path), Answer.Call())
	for Answer in [0, 2, "1", ""]
		_THWR_FailingStep(Target, Owner, "staging answers " . Type(Answer) . " " . Answer,
			"Writing staging file for '{1}' was refused." . Intact, Stage(_THWR_Say.Bind(Answer)), true)
	_THWR_FailingStep(Target, Owner, "staging throws", "Writing staging file for '{1}' failed: disk full." . Intact,
		Stage(_THWR_Fail.Bind("disk full")), true)
	Authorize(Fn) => (Given, Stages) => Given.authorize := Fn
	_THWR_FailingStep(Target, Owner, "the authorization refuses",
		"Authorization before publishing '{1}' was refused." . Intact, Authorize((*) => 0), true)
	_THWR_FailingStep(Target, Owner, "the authorization throws",
		"Authorization before publishing '{1}' failed: window closed." . Intact, Authorize(_THWR_Fail.Bind("window closed")), true)
	_THWR_FailingStep(Target, Owner, "the authorization is not strict",
		"Authorization before publishing '{1}' was refused." . Intact, Authorize(0), true,
		[[_TH_AuthorizeTapHoldCommit, (*) => "1"]])
	Replace(Fn) => (Given, Stages) => Given.replace := Fn
	for Answer in [0, 2, "1", ""]
		_THWR_FailingStep(Target, Owner, "the rename answers " . Type(Answer) . " " . Answer,
			"Atomic replacement of '{1}' was refused." . Intact, Replace(_THWR_Say.Bind(Answer)), true)
	_THWR_FailingStep(Target, Owner, "the rename throws", "Atomic replacement of '{1}' failed: sharing violation." . Intact,
		Replace(_THWR_Fail.Bind("sharing violation")), true)
	; Publication fails after the rename: the stage is the file now.
	Durable := "Tap-hold state became durable at '{1}', but live publication "
	Same(Given, Stages) => 0
	for Answer in [0, 2, "1"]
		_THWR_FailingStep(Target, Owner, "publication answers " . Type(Answer) . " " . Answer,
			Durable . "was refused. Reload is required.", Same, false,
			[[_TH_PublishTapHoldCandidate, _THWR_Say.Bind(Answer)]])
	_THWR_FailingStep(Target, Owner, "publication throws", Durable . "failed: no gate. Reload is required.", Same, false,
		[[_TH_PublishTapHoldCandidate, _THWR_Fail.Bind("no gate")]])
}
Test("tap-hold stage: a failed step says which one, removes its stage and publishes nothing",
	() => _THWR_Persisting(_THWR_StepFailures))

; The caller of a key delay asked for a receipt, and the key is no table once live.
_THWR_ReceiptCannotBeTaken(Target, Owner) {
	global TapHold
	State := TapHold
	Asked := Map()
	Persist() {
		TapHold := State
		Given := _THWR_Transaction(Target, Owner)
		Given.data := Map("keys", Map("caps_lock", 5))
		Given.content := _THWR_Say.Bind(
			_TH_CaptureDurationContext(_THWR_Witness(Target, "receipt_target", Asked), "caps_lock"))
		return _THWR_Persist(Given)
	}
	_THWR_Refuses("a receipt that cannot be taken", "Tap-hold state became durable at '" . Target
		. "', but live publication failed: The exact published duration owner could not be captured.. Reload is required.", Persist)
	Assert(!Asked.Has("published_context"), "the caller is given no receipt")
}
Test("tap-hold stage: a delay whose receipt cannot be taken asks for a reload",
	() => _THWR_Persisting(_THWR_ReceiptCannotBeTaken))

_THWR_SourceChangedWhileStaging(Target, Owner) {
	Foreign := "# another program's file`n"
	Write(Given, Stages) {
		Given.write := (Path, *) => (Stages.Push(Path), FSWriteDurable(Target, Foreign), 1)
		; Both callers start from an absent file.
		Real := Given.content
		Given.content := (Path, Data) => (FileExist(Target) ? FileDelete(Target) : 0, Real.Call(Path, Data))
	}
	_THWR_FailingStep(Target, Owner, "another program wrote the file",
		"The tap-hold source changed before duration publication.", Write, true)
	Assert(FSUtf8ExactMatches(Target, Foreign), "the other program's file stays")
}
Test("tap-hold stage: a file another program wrote while staging is not replaced",
	() => _THWR_Persisting(_THWR_SourceChangedWhileStaging))

_THWR_PublicationIsOneStep(Target, Owner) {
	Postures := []
	Publish(Self, Args*) {
		Postures.Push(A_IsCritical)
		return _THWR_Real(Self, Args*)
	}
	Given := _THWR_Transaction(Target, Owner)
	_THWR_Answers("a change", 1, "", () => (Given.start := TapHold, _THWR_Persist(Given)),
		[[_TH_PublishTapHoldCandidate, Publish]])
	Assert(Postures[1] != 0 && Postures[2] != 0, "no other thread runs between the map and its caches")
}
Test("tap-hold stage: the running map is replaced without interruption",
	() => _THWR_Persisting(_THWR_PublicationIsOneStep))

_THWR_StageCleanup(Target) {
	Stage := Target . ".stage"
	Refused := "Could not remove rejected staging file '" . Stage . "': "
	; Its caller has already left Critical, so one ordinary call is the whole case.
	Check(Label, Expected, Line, DeleteFn) {
		Heard := _THWR_Listen(() => _TH_CleanupTapHoldStage(Stage, DeleteFn))
		AssertEqual("", Heard.thrown, Label)
		AssertEqual("Integer", Type(Heard.result), Label)
		AssertEqual(Expected, Heard.result, Label)
		AssertEqual(Line, _THWR_Lines(Heard.errors), Label)
	}
	Assert(FSWriteDurable(Stage, "x"))
	Check("the real delete", 1, "", 0)
	Assert(!FileExist(Stage), "the stage is gone")
	Check("a delete that accepts", 1, "", (*) => 1)
	for Answer in [0, 2, "1", ""]
		Check("the delete answers " . Type(Answer) . " " . Answer, 0, Refused . "the delete adapter refused it.",
			_THWR_Say.Bind(Answer))
	Check("the delete throws", 0, Refused . "locked.", _THWR_Fail.Bind("locked"))
}
Test("tap-hold stage: a stage that cannot be removed is told, with the reason",
	() => _THWR_In(_THWR_StageCleanup))





; =================================
; =================================
; ======= 3/ The real files =======
; =================================
; =================================

_THWR_CacheFollowsPublication(Target, Owner) {
	global TapHold, _TomlFileCache, _ParseTomlCache, _ConfigTomlSnapshots
	Caches := [_TomlFileCache, _ParseTomlCache, _ConfigTomlSnapshots]
	for Published in [false, true] {
		for Cache in Caches
			Cache[Target] := "read before the change"
		Given := _THWR_Transaction(Target, Owner)
		Given.start := TapHold
		Pairs := Published ? [] : [[_TH_PublishTapHoldCandidate, (*) => 0]]
		Heard := _THWR_Listen(_THWR_Persist.Bind(Given), Pairs)
		AssertEqual(Published ? 1 : 0, Heard.result)
		for Cache in Caches
			AssertEqual(!Published, Cache.Has(Target) ? true : false, "the readers forget a file exactly when it changed")
	}
}
Test("tap-hold stage: the readers' caches forget the file once the change is live",
	() => _THWR_Persisting(_THWR_CacheFollowsPublication))

; Each port is used alone, over the real file system for the others.
_THWR_OnePortAlone(Target) {
	global TapHold
	Content := (Path) => TOML_ParseDocument(FSReadUtf8Exact(Path))["tap_hold"]["keys"]["caps_lock"]["tap_action"]
	Used := []
	Write(Path, Text) {
		Used.Push("write")
		return FSWriteDurable(Path, Text) ? 1 : 0
	}
	Replace(Stage, Path) {
		Used.Push("replace")
		AssertEqual("enter", Content.Call(Stage), "the whole stage exists before the rename")
		return FSAtomicMoveReplace(Stage, Path) ? 1 : 0
	}
	for Row in [["write", [Write, 0, 0]], ["replace", [0, Replace, 0]], ["", [0, 0, (*) => 1]], ["", [0, 0, 0]]] {
		TapHold := _THWR_State(), Used.Length := 0
		if FileExist(Target)
			FileDelete(Target)
		_THWR_Answers("port " . A_Index, 1, "", WriteTapHoldTap.Bind("caps_lock", "enter", Row[2]*))
		AssertEqual(Row[1] == "" ? "" : Row[1] . "`n" . Row[1], _THWR_Lines(Used), "a port given alone is still used")
		AssertEqual("enter", Content.Call(Target), "the file holds the change")
		SplitPath(Target, , &Folder)
		AssertEqual(1, FSListDirectoryStrict(Folder).Length, "no stage is left beside the file")
	}
}
Test("tap-hold stage: a port given alone is used, the file system does the rest",
	() => _THWR_In(_THWR_OnePortAlone))

_THWR_NativePublication(Target) {
	global TapHold
	Before := TapHold
	Refused := "Owned tap-hold publication at '" . Target . "' was refused: "
	_THWR_Refuses("the preflight refuses", Refused . "owned text publication preflight refused.",
		WriteTapHoldTap.Bind("caps_lock", "enter", 0, 0, 0, (*) => 0))
	; The file appears between the last comparison and the rename.
	Foreign := "# another program's file`n", Checks := 0
	Authorize(Self, Args*) {
		if (Mod(++Checks, 2) == 0)
			Assert(FSWriteDurable(Target, Foreign))
		return _THWR_Real(Self, Args*)
	}
	Heard := _THWR_Listen(WriteTapHoldTap.Bind("caps_lock", "enter"), [[_TH_AuthorizeTapHoldCommit, Authorize]])
	AssertEqual(0, Heard.result, "a file that appeared is not replaced")
	AssertEqual(1, Heard.errors.Length)
	AssertEqual(1, InStr(Heard.errors[1], Refused), "the refusal names the file")
	Assert(FSUtf8ExactMatches(Target, Foreign), "the other program's file stays")
	Assert(TapHold == Before, "nothing is live")
	FileDelete(Target)
	; The rename happened but its flush is not confirmed.
	Flush(Self, Handle, Phase) => Phase == "published" ? 0 : _THWR_Real(Self, Handle, Phase)
	Heard := _THWR_Listen(WriteTapHoldTap.Bind("caps_lock", "enter"), [[_FSFlushOwnedText, Flush]])
	AssertEqual(0, Heard.result)
	AssertEqual("Tap-hold file was replaced but durable completion was not acknowledged: published, but published"
		. " text flush was not acknowledged. Reload is required.", _THWR_Lines(Heard.errors))
	Assert(TapHold == Before, "an unconfirmed file is not made live")
}
Test("tap-hold stage: the native rename refuses a file that appeared and tells an unconfirmed one",
	() => _THWR_In(_THWR_NativePublication))

_THWR_CloneIsDeep(Target) {
	Value := Map("list", [1, Map("a", "b"), ["c"]], "name", "x")
	Copy := _TH_CloneData(Value)
	Assert(TOML_SameValue(Value, Copy), "a copy holds the same values")
	Copy["list"][2]["a"] := "changed", Copy["list"][3].Push("d"), Copy["list"].Push(4)
	AssertEqual("b", Value["list"][2]["a"], "a table in a list is copied too")
	AssertEqual(1, Value["list"][3].Length)
	AssertEqual(3, Value["list"].Length, "the original list keeps its length")
}
Test("tap-hold stage: a detached copy shares no table and no list with the original",
	() => _THWR_In(_THWR_CloneIsDeep))
