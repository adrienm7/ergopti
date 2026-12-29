; tests/unit/settings/engine/migration/test_migrate_context_ops.ahk

; ==============================================================================
; MODULE: Config Migration Context Ops Tests
; DESCRIPTION:
; Steps that read a companion file or the shared chord catalogue, then the
; version classification and the delta the writer publishes. Each must refuse
; or leave the model alone rather than guess a setting.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Companions ========
; ==============================
; ==============================

_CMX_Companions(Pairs*) {
	Files := Map()
	loop Pairs.Length // 2
		Files[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	return Map("companions", Files)
}

_CMX_Ok(Content) {
	return Map("status", "ok", "content", Content)
}

_CMX_Condition(Section, Key, Value, File := "") {
	Out := Map("section", Section, "key", Key)
	if Value == "absent"
		Out["absent"] := TOML_Bool(true)
	else
		Out["value"] := Value
	if File != ""
		Out["file"] := File
	return Out
}

_CMX_Fails(Callback, Fragment) {
	try Callback()
	catch as Err {
		AssertContains(Err.Message, Fragment)
		return
	}
	Assert(false, "expected a refusal about " . Fragment)
}

_CMX_CompanionSections() {
	Read := _ConfigMigrateCompanionSections(_CMX_Companions("x.toml", _CMX_Ok("[a]`nk = 1`n")), "x.toml")
	AssertEqual(1, Read["a"]["k"])
	AssertEqual(0, _ConfigMigrateCompanionSections(_CMX_Companions("x.toml", Map("status", "absent")), "x.toml").Count)
	for Context in [0, Map(), Map("companions", 3), _CMX_Companions(), _CMX_Companions("x.toml", "text"),
		_CMX_Companions("y.toml", _CMX_Ok(""))]
		_CMX_Fails(_ConfigMigrateCompanionSections.Bind(Context, "x.toml"), "which the driver did not hand")
	for Companion in [Map("content", ""), Map("status", "error", "content", ""), Map("status", "ok"),
		Map("status", "ok", "content", 7)]
		_CMX_Fails(_ConfigMigrateCompanionSections.Bind(_CMX_Companions("x.toml", Companion), "x.toml"),
			"x.toml could not be read")
}
Test("config migrate context: a companion the step needs must be handed (config-migrate-context-companion)",
	_CMX_CompanionSections)

_CMX_Conditions() {
	Valid := Map("section", "a", "key", "k", "value", 1)
	AssertTrue(_ConfigMigrateIsCondition(Valid))
	AssertTrue(_ConfigMigrateIsCondition(Map("section", "a", "key", "k", "value", 1, "file", "c.toml")))
	AssertTrue(_ConfigMigrateIsCondition(Map("section", "a", "key", "k", "absent", TOML_Bool(true))))
	for Bad in [1, Map("section", "a", "key", "k"), Map("section", "a", "value", 1), Map("key", "k", "value", 1),
		Map("section", "a b", "key", "k", "value", 1), Map("section", "a", "key", "k.j", "value", 1),
		Map("section", "a", "key", "k", "value", []), Map("section", "a", "key", "k", "value", 1, "extra", 1),
		Map("section", "a", "key", "k", "value", 1, "file", "d/c.toml"),
		Map("section", "a", "key", "k", "value", 1, "file", 2),
		Map("section", "a", "key", "k", "absent", TOML_Bool(false)),
		Map("section", "a", "key", "k", "absent", 1),
		Map("section", "a", "key", "k", "absent", TOML_Bool(true), "value", 1)]
		AssertFalse(_ConfigMigrateIsCondition(Bad))
}
Test("config migrate context: a condition names one readable key (config-migrate-context-condition)",
	_CMX_Conditions)

_CMX_Write(Model, When, Context := 0) {
	Op := Map("op", "set_if_absent_when", "section", "t", "key", "k", "value", "new", "when", When)
	_ConfigMigrateApplyOp(Model, Op, Context)
	return Model.Has("t") && Model["t"].Has("k") ? Model["t"]["k"] : "none"
}

_CMX_SetWhen() {
	Model() => Map("a", Map("on", TOML_Bool(true), "n", 3, "list", [1]))
	Held := _CMX_Condition("a", "n", 3)
	AssertEqual("new", _CMX_Write(Model(), [Held, _CMX_Condition("a", "on", TOML_Bool(true))]))
	AssertEqual("none", _CMX_Write(Model(), [Held, _CMX_Condition("a", "on", TOML_Bool(false))]),
		"every condition must hold")
	AssertEqual("none", _CMX_Write(Model(), [_CMX_Condition("a", "n", 4)]))
	AssertEqual("none", _CMX_Write(Model(), [_CMX_Condition("a", "missing", 3)]))
	AssertEqual("none", _CMX_Write(Model(), [_CMX_Condition("zz", "n", 3)]))
	AssertEqual("none", _CMX_Write(Model(), [_CMX_Condition("a", "list", 1)]), "an array witnesses nothing")
	AssertEqual("new", _CMX_Write(Model(), [_CMX_Condition("a", "missing", "absent"), Held]))
	AssertEqual("none", _CMX_Write(Model(), [_CMX_Condition("a", "n", "absent")]))
	Occupied := Map("a", Map("n", 3), "t", Map("k", "kept"))
	AssertEqual("kept", _CMX_Write(Occupied, [Held]), "a value already there is the user's")
}
Test("config migrate context: a conditional default needs every witness (config-migrate-context-when)",
	_CMX_SetWhen)

_CMX_SetWhenFromACompanion() {
	When := [_CMX_Condition("c", "k", 1, "c.toml")]
	AssertEqual("new", _CMX_Write(Map(), When, _CMX_Companions("c.toml", _CMX_Ok("[c]`nk = 1`n"))))
	AssertEqual("none", _CMX_Write(Map(), When, _CMX_Companions("c.toml", _CMX_Ok("[c]`nk = 2`n"))))
	AssertEqual("none", _CMX_Write(Map(), When, _CMX_Companions("c.toml", Map("status", "absent"))))
	AssertEqual("none", _CMX_Write(Map(), When, _CMX_Companions("c.toml", _CMX_Ok("[c]`nk = [`n"))),
		"a malformed companion holds nothing")
	for Context in [0, _CMX_Companions(), _CMX_Companions("c.toml", Map("status", "error", "content", "")),
		_CMX_Companions("c.toml", Map("status", "ok"))]
		AssertThrows(_CMX_Write.Bind(Map(), When, Context), "a companion that cannot be read is never guessed")
}
Test("config migrate context: a companion witness is read, never assumed (config-migrate-context-when-file)",
	_CMX_SetWhenFromACompanion)

_CMX_Import(Model, Companion, Pairs*) {
	Op := Map("op", "import_companion", "file", "c.toml", "section", "s", "to_section", "t")
	loop Pairs.Length // 2
		Op[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
	_ConfigMigrateApplyOp(Model, Op, _CMX_Companions("c.toml", _CMX_Ok(Companion)))
	return Model
}

_CMX_Imports() {
	Companion := "[s]`nk = 1`nj = [2]`n[s.sub]`nk = 3`n[sx]`nk = 4`n"
	Model := _CMX_Import(Map("t", Map("k", 9)), Companion)
	AssertEqual(9, Model["t"]["k"], "a configured value wins")
	AssertEqual(2, Model["t"]["j"][1])
	AssertEqual(3, Model["t.sub"]["k"])
	AssertEqual(2, Model.Count, "a sibling sharing a prefix is not imported")
	One := _CMX_Import(Map(), Companion, "key", "k")
	AssertEqual(1, One["t"]["k"])
	AssertEqual(1, One.Count)
	AssertEqual(1, One["t"].Count)
	AssertEqual(0, _CMX_Import(Map(), Companion, "key", "missing").Count)
	AssertEqual(0, _CMX_Import(Map(), "[other]`nk = 1`n", "key", "k").Count)
}
Test("config migrate context: a companion fills only what the file lacks (config-migrate-context-import)",
	_CMX_Imports)





; ======================================
; ======================================
; ======= 2/ Version and delta =========
; ======================================
; ======================================

_CMX_Class(Model, Unstamped := 1, Oldest := 2, Current := 4) {
	Registry := Map("unstamped", Unstamped, "oldest", Oldest, "current", Current)
	Outcome := ConfigMigrateClassify(Model, Registry, &Version)
	return Outcome . " " . Version
}

_CMX_Classification() {
	Stamped(Version) => Map("_meta", Map("schema_version", Version))
	AssertEqual("current 4", _CMX_Class(Stamped(4)))
	AssertEqual("current 4", _CMX_Class(Stamped(4.0)))
	AssertEqual("migrate 3", _CMX_Class(Stamped(3)))
	AssertEqual("migrate 2", _CMX_Class(Stamped(2)))
	AssertEqual("unsupported 1", _CMX_Class(Stamped(1)))
	AssertEqual("newer 5", _CMX_Class(Stamped(5)))
	for Bad in [0, 1.5, "3", TOML_Bool(true)]
		AssertEqual("invalid", ConfigMigrateClassify(Stamped(Bad), Map("unstamped", 1, "oldest", 1, "current", 4), &Seen))
	AssertEqual("current 4", _CMX_Class(Map()), "a stamp-less file older than the chain is left as it is")
	AssertEqual("migrate 2", _CMX_Class(Map(), 2, 2), "a stamp-less file inside the chain is migrated")
	AssertEqual("migrate 3", _CMX_Class(Map("_meta", Map("other", 1)), 3))
	Registry := Map("unstamped", 1, "oldest", 1, "current", 2)
	AssertEqual("invalid", _ConfigMigrateClassifyDocument(Map("_meta", 2), Registry, &Version))
	AssertEqual("invalid", _ConfigMigrateClassifyDocument(Map("_meta", [Map()]), Registry, &Version))
	AssertEqual(1, Version)
	AssertEqual("current", _ConfigMigrateClassifyDocument(Map("_meta", Map("schema_version", 2)), Registry, &Version))
}
Test("config migrate context: a file's version decides what may touch it (config-migrate-context-classify)",
	_CMX_Classification)

_CMX_Steps() {
	Delete := (Section) => Map("op", "delete", "section", Section)
	Step := (From, Driver, Section) => Map("from", From, "drivers", Map(Driver, true), "ops", [Delete(Section)])
	Registry := Map("current", 4, "steps", [Step(1, "ahk", "a"), Step(2, "ahk", "b"), Step(3, "hs", "c"),
		Step(3, "ahk", "d")])
	Model := Map("a", Map("k", 1), "b", Map("k", 1), "c", Map("k", 1), "d", Map("k", 1))
	Out := ConfigMigrateApplySteps(Model, Registry, "ahk", 2)
	AssertTrue(Out.Has("a"), "a step already applied does not run again")
	AssertFalse(Out.Has("b"))
	AssertTrue(Out.Has("c"), "another driver's step is not ours")
	AssertFalse(Out.Has("d"))
	AssertEqual(4, Out["_meta"]["schema_version"])
}
Test("config migrate context: only this driver's pending steps run, then the stamp (config-migrate-context-steps)",
	_CMX_Steps)

_CMX_Deltas(Before, After) {
	Updates := _ConfigMigrateWriterBatch(Before, After, &Drops)
	Lines := []
	for Update in Updates
		Lines.Push(Update.Section . "." . Update.Key . (Update.HasOwnProp("Delete") ? "-" : "=" . Update.Value))
	for Drop in Drops
		Lines.Push("[" . Drop . "]")
	Text := ""
	for Line in SortArray(Lines)
		Text .= Line . " "
	return RTrim(Text)
}

_CMX_WriterBatch() {
	AssertEqual("", _CMX_Deltas(Map("a", Map("k", 1)), Map("a", Map("k", 1))))
	AssertEqual("a.j=2 a.k=3 b.n=4",
		_CMX_Deltas(Map("a", Map("k", 1)), Map("a", Map("k", 3, "j", 2), "b", Map("n", 4))))
	AssertEqual("a.k-", _CMX_Deltas(Map("a", Map("k", 1, "j", 2)), Map("a", Map("j", 2))))
	AssertEqual("[a.b] [a]", _CMX_Deltas(Map("a", Map("k", 1), "a.b", Map("k", 1)), Map()))
	AssertEqual("a.k-", _CMX_Deltas(Map("a", Map("k", 1), "a.b", Map("j", 2)), Map("a.b", Map("j", 2))),
		"a surviving child keeps the header, only the value goes")
	AssertEqual("a.k-", _CMX_Deltas(Map("a", Map("k", 1)), Map("A", Map())),
		"the writer compares section names without case")
	AssertEqual("[a]", _CMX_Deltas(Map("a", Map("k", 1)), Map("ab", Map())),
		"a sibling sharing a prefix saves nothing")
}
Test("config migrate context: the writer delta deletes values and only dead headers (config-migrate-context-delta)",
	_CMX_WriterBatch)

_CMX_Stamp(Source, Version := 3) {
	return _ConfigMigrateStampCandidate(Source, Version, _ConfigMigrateRecordScan(Source))
}

_CMX_StampOnly() {
	for Sample in [
		["[_meta]`nschema_version = 1 # keep`n[a]`nk = 1`n", "[_meta]`nschema_version = 3 # keep`n[a]`nk = 1`n"],
		['[_meta]`r`n  "schema_version"  =  1`r`n', '[_meta]`r`n  "schema_version"  =  3`r`n'],
		[Chr(0xFEFF) . "[_meta]`nschema_version=1", Chr(0xFEFF) . "[_meta]`nschema_version=3"],
		["[a]`nschema_version = 1`n[_meta]`nschema_version = 1`n",
			"[a]`nschema_version = 1`n[_meta]`nschema_version = 3`n"],
		["[_meta] # head`nother = 1`n", "[_meta] # head`nschema_version = 3`nother = 1`n"],
		["[_meta]", "[_meta]`nschema_version = 3`n"],
		['[a]`nk = [`n  "[_meta]",`n]`n', '[_meta]`nschema_version = 3`n`n[a]`nk = [`n  "[_meta]",`n]`n']
	]
		AssertEqual(Sample[2], _CMX_Stamp(Sample[1]), "stamp of " . Sample[1])
}
Test("config migrate context: a stamp-only migration edits one value (config-migrate-context-stamp)",
	_CMX_StampOnly)

; A bracket in a comment, in a quoted key or below an inline table hid the number
; that follows: a second one was added, and the file was refused as holding a
; duplicate, or its number was written anew without its comment.
_CMX_StampBelowBrackets() {
	for Before in ["[_meta]`n# list = [1,`n", "# old = [`n[_meta]`n", '"k=[" = 1`n[_meta]`n', "'k=[' = 1`n[_meta]`n",
			"[_meta]`nt = { a = [`n  [1],`n] }`n", '[_meta]`nt = [ "]", # ]`n]`n'] {
		AssertEqual(Before . "schema_version = 3 # keep`n", _CMX_Stamp(Before . "schema_version = 1 # keep`n"))
		Registry := Map("current", 3, "unstamped", 1, "oldest", 1,
			"steps", [Map("from", 1, "to", 3, "drivers", Map("ahk", true), "ops", [])])
		Plan := ConfigMigratePlan(Before . "schema_version = 1 # keep`n", Registry, "ahk")
		AssertEqual("migrated", Plan["outcome"], Plan["detail"] . " <> " . Before)
	}
}
Test("config migrate context: brackets before the version never hide it (config-migrate-context-stamp-brackets)",
	_CMX_StampBelowBrackets)
