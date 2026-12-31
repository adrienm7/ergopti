; tests/unit/layouts/engine/registry/test_composer_host.ahk

; ==============================================================================
; MODULE: Layout Composer Host Tests (Windows)
; DESCRIPTION:
; The composed layout (packages/layout/editor/docs/layout-composer.md) is installed under the reserved
; id `composed` and emulated like any registry layout. These tests replay the
; shared composer corpus (common/tests/corpus/layouts/composer) through the
; real emulation, pin that registry layouts still type every chord from their
; Command level, and drive the host's open, save and remove with injected
; collaborators and a scratch configuration folder.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LCH_CorpusDir() => _SharedDir . "\tests\corpus\layouts\composer\"

_LCH_Text() => FileRead(_LCH_CorpusDir() . "_generated\composed.keylayout", "UTF-8-RAW")

_LCH_Declaration() => FileRead(_LCH_CorpusDir() . "composition.json", "UTF-8-RAW")

_LCH_TempDir() {
	Dir := A_Temp . "\ergopti_composer_host_" . A_TickCount . "_" . Random(1000, 9999) . "\"
	DirCreate(Dir)
	return Dir
}

; Collaborators that record every call and settle the way the real ones do.
_LCH_Deps(Dir, Log, Selected := "") {
	State := {Selected: Selected}
	return Map(
		"config_dir", Dir,
		"local_dir", LayoutRegistry_LocalDir(Dir),
		"push", (Name, Payload) => Log.Push(Map("push", Name, "payload", Payload)),
		"selected", () => State.Selected,
		"select_settled", (Id, OnDone) => (Log.Push(Map("call", "select " . Id)), OnDone.Call(true), true),
		"after", (Id, Action, OnDone) => (Log.Push(Map("call", "after " . Id . " " . Action)),
			OnDone.Call(true), 1),
		; No keyboard layout DLL is registered: the page state never reads the machine.
		"registry", Map("reg_read", (*) => "", "reg_subkeys", (*) => []),
		"state", State
	)
}

_LCH_Pushed(Log, Name) {
	Index := Log.Length
	while (Index > 0) {
		if Log[Index].Has("push") && Log[Index]["push"] == Name
			return Log[Index]["payload"]
		Index -= 1
	}
	return 0
}

_LCH_Calls(Log) {
	Calls := ""
	for Item in Log
		if Item.Has("call")
			Calls .= (Calls != "" ? "; " : "") . Item["call"]
	return Calls
}





; =================================
; =================================
; ======= 2/ Shared corpus ========
; =================================
; =================================

Test("layout composer: the shared corpus types and chords what the composition says (layout-composer)",
	() => _KLT_WithEmulation(_LCH_CorpusCase))

_LCH_CorpusCase() {
	Corpus := JsonParse(FileRead(_LCH_CorpusDir() . "vectors.json", "UTF-8"))
	AssertEqual(LayoutRegistry_Composer()["id"], Corpus["layout"], "the corpus names the composer id")
	KeylayoutEmulation_Load(Corpus["layout"], _LCH_Text(), Corpus["convention"], LayoutRegistry_Keycodes())
	Prefixes := Map("meta", "#", "ctrl", "^", "alt", "!")
	Replayed := 0
	Failures := []
	for Vector in Corpus["vectors"] {
		KeylayoutEmulation_ResetDeadKey()
		Replayed += 1
		if Vector.Has("press") {
			Typed := ""
			for Press in Vector["press"]
				Typed .= _KLT_Press(Press)
			if Typed !== Vector["types"]
				Failures.Push(Vector["id"] . " typed [" . Typed . "] instead of [" . Vector["types"] . "]")
		} else {
			Sent := KeylayoutEmulation_ShortcutChar(Vector["shortcut"], Prefixes[Vector["modifier"]])
			if Sent !== Vector["sends"]
				Failures.Push(Vector["id"] . " sent [" . Sent . "] instead of [" . Vector["sends"] . "]")
		}
	}
	Assert(Replayed >= 12, "the corpus must hold at least 12 vectors")
	AssertEqual(0, Failures.Length, _KLT_Join(Failures))
}

Test("layout composer: a registry layout still sends every chord from its Command level (layout-composer)",
	() => _KLT_WithEmulation(_LCH_RegistryChordsCase))

_LCH_RegistryChordsCase() {
	for Id in ["ergopti", "ergol"] {
		_KLT_Load(Id)
		for Sc in ["SC010", "SC011", "SC012", "SC018", "SC01E"] {
			Win := KeylayoutEmulation_ShortcutChar(Sc, "#")
			AssertEqual(Win, KeylayoutEmulation_ShortcutChar(Sc), Id . " " . Sc . ": Win is the default")
			AssertEqual(Win, KeylayoutEmulation_ShortcutChar(Sc, "^"), Id . " " . Sc . ": Ctrl")
			AssertEqual(Win, KeylayoutEmulation_ShortcutChar(Sc, "^+"), Id . " " . Sc . ": Ctrl+Shift")
			AssertEqual(Win, KeylayoutEmulation_ShortcutChar(Sc, "!"), Id . " " . Sc . ": Alt")
		}
	}
}





; ===========================
; ===========================
; ======= 3/ Checking =======
; ===========================
; ===========================

Test("layout composer: the host refuses what the emulation could not read (layout-composer)",
	_LCH_CheckCase)

_LCH_CheckCase() {
	Text := _LCH_Text()
	Declaration := _LCH_Declaration()
	Checked := LayoutComposer_Check(Declaration, Text)
	Entry := Checked["entry"]
	AssertEqual("composed", Entry["id"])
	AssertEqual("Composer Corpus", Entry["name"])
	AssertEqual(StrPut(Text, "UTF-8") - 1, Entry["size"])
	AssertEqual(CryptoSha256(Text), Entry["sha256"])
	AssertEqual("iso", Entry["keycode_convention"])

	Refused(Label, Declaration2, Text2) {
		try LayoutComposer_Check(Declaration2, Text2)
		catch as Err {
			AssertEqual("invalid", Err.Extra, Label . ": the failure code")
			return
		}
		Assert(false, Label . " must be refused")
	}
	Refused("not text", 5, Text)
	Refused("not JSON", "{ nope", Text)
	Refused("unknown schema", StrReplace(Declaration, '"schema_version": 1', '"schema_version": 9'), Text)
	Refused("unknown convention", StrReplace(Declaration, '"iso"', '"jis"'), Text)
	Refused("renamed", StrReplace(Declaration, "Composer Corpus", "Other"), Text)
	Refused("not a composer product", Declaration, _KLT_LayoutText("ergol"))
	Refused("undefined action", Declaration, StrReplace(Text, 'action="azerty__dead_diaeresis"', 'action="missing"', , , 1))
	Refused("oversized", Declaration, Text . Format("{:" . LayoutRegistry_Settings()["max_file_bytes"] . "}", ""))
}





; =====================================
; =====================================
; ======= 4/ Open, save, remove =======
; =====================================
; =====================================

Test("layout composer: open sends the verified sources and no composer layout (layout-composer)",
	_LCH_OpenCase)

_LCH_OpenCase() {
	Dir := _LCH_TempDir()
	try {
		Log := []
		AssertTrue(LayoutComposer_Handle("composer_open", Map(), _LCH_Deps(Dir, Log)))
		Data := _LCH_Pushed(Log, "composerData")
		Assert(Data is Map, "composerData is pushed")
		AssertEqual("windows", Data["platform"])
		AssertEqual("full", Data["shortcuts"])
		AssertEqual(0, Data["active"])
		Ids := Map()
		for Source in Data["sources"] {
			Ids[Source["id"]] := Source
			AssertEqual(_KLT_Entry(Source["id"])["keycode_convention"], Source["convention"])
		}
		for Id in ["ergol", "ergopti", "ergopti_plus"]
			Assert(Ids.Has(Id), Id . " is offered as a source")
		AssertFalse(Ids.Has("composed"), "the composition is not its own source")
		AssertEqual(_KLT_LayoutText("ergol"), Ids["ergol"]["text"], "the verified file is sent unchanged")
	} finally DirDelete(Dir, true)
}

Test("layout composer: save stores the declaration and installs a verified composed layout (layout-composer)",
	_LCH_SaveCase)

_LCH_SaveCase() {
	Dir := _LCH_TempDir()
	try {
		Log := []
		Deps := _LCH_Deps(Dir, Log)
		Payload := Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(), "use", 0)
		AssertTrue(LayoutComposer_Handle("composer_save", Payload, Deps))
		Result := _LCH_Pushed(Log, "composerResult")
		AssertEqual(1, Result["ok"], "saved: " . (Result.Has("detail") ? Result["detail"] : ""))
		AssertEqual(0, Result["used"])
		AssertEqual("", _LCH_Calls(Log), "not selected without use")
		LocalDir := LayoutRegistry_LocalDir(Dir)
		Copy := LayoutRegistry_ReadLocal("composed", LocalDir)
		AssertEqual(_LCH_Text(), Copy["Text"], "the verified copy is the compiled file")
		AssertEqual(_LCH_Declaration(), LayoutComposer_ReadDeclaration(Dir), "the declaration is stored as sent")
		AssertEqual(1, _LCH_Pushed(Log, "updateState")["installed"].Has("composed") ? 1 : 0)

		; Use selects it; a layout in use reloads instead of reselecting.
		Log2 := []
		LayoutComposer_Handle("composer_save", Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(),
			"use", 1), _LCH_Deps(Dir, Log2))
		AssertEqual("select composed", _LCH_Calls(Log2))
		AssertEqual(1, _LCH_Pushed(Log2, "composerResult")["used"])
		Log3 := []
		LayoutComposer_Handle("composer_save", Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(),
			"use", 1), _LCH_Deps(Dir, Log3, "composed"))
		AssertEqual("after composed install", _LCH_Calls(Log3))
	} finally DirDelete(Dir, true)
}

Test("layout composer: a refused save writes nothing and says why (layout-composer)", _LCH_RefusedSaveCase)

; Regression (AHK-003 / WI-002): a pending selection is only a launch
; acceptance. The composer publishes "used" when the reload commits, and a
; refusal that follows the launch becomes a failed result, never used=true.
Test("layout composer: save-and-use publishes used only at the terminal selection outcome (WI-002)",
	_LCH_UseWaitsForTerminal)

_LCH_UseWaitsForTerminal() {
	for Outcome in ["commit", "refuse"] {
		Dir := _LCH_TempDir()
		try {
			Log := [], Pending := {Done: 0}
			Deps := _LCH_Deps(Dir, Log)
			Deps["select_settled"] := (Id, OnDone) => (Pending.Done := OnDone, true)
			LayoutComposer_Handle("composer_save", Map("declaration", _LCH_Declaration(),
				"keylayout", _LCH_Text(), "use", 1), Deps)
			AssertEqual(0, _LCH_Pushed(Log, "composerResult"), "launch acceptance alone publishes no result")
			if Outcome == "commit"
				Pending.Done.Call(true)
			else
				Pending.Done.Call(false, "the driver refused the layout handoff")
			Result := _LCH_Pushed(Log, "composerResult")
			AssertEqual(Outcome == "commit" ? 1 : 0, Result["ok"])
			AssertEqual(Outcome == "commit" ? 1 : 0, Result["used"], "used follows the terminal outcome")
		} finally DirDelete(Dir, true)
	}
}

_LCH_RefusedSaveCase() {
	Dir := _LCH_TempDir()
	try {
		Log := []
		LayoutComposer_Handle("composer_save", Map("declaration", _LCH_Declaration(),
			"keylayout", StrReplace(_LCH_Text(), "Composer Corpus", "Other"), "use", 1), _LCH_Deps(Dir, Log))
		Result := _LCH_Pushed(Log, "composerResult")
		AssertEqual(0, Result["ok"])
		AssertEqual("invalid", Result["code"])
		AssertFalse(FileExist(LayoutComposer_DeclarationPath(Dir)), "no declaration is stored")
		AssertFalse(FileExist(LayoutRegistry_LocalDir(Dir) . "composed.keylayout"), "no layout is installed")
		AssertEqual("", _LCH_Calls(Log))
		AssertFalse(LayoutComposer_Handle("composer_save", Map(), _LCH_Deps(Dir, [])), "a save without its files")
	} finally DirDelete(Dir, true)
}

Test("layout composer: remove uninstalls the layout, deletes the declaration and leaves the selection (layout-composer)",
	_LCH_RemoveCase)

_LCH_RemoveCase() {
	Dir := _LCH_TempDir()
	try {
		Payload := Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(), "use", 0)
		LayoutComposer_Handle("composer_save", Payload, _LCH_Deps(Dir, []))
		Log := []
		LayoutComposer_Handle("composer_remove", Map(), _LCH_Deps(Dir, Log))
		AssertEqual(1, _LCH_Pushed(Log, "composerResult")["ok"])
		AssertFalse(FileExist(LayoutComposer_DeclarationPath(Dir)))
		AssertFalse(LayoutCatalogue_ReadInstalled(LayoutRegistry_LocalDir(Dir)).Has("composed"))
		AssertEqual("", _LCH_Calls(Log), "not selected: no reload")

		LayoutComposer_Handle("composer_save", Payload, _LCH_Deps(Dir, []))
		Log2 := []
		LayoutComposer_Handle("composer_remove", Map(), _LCH_Deps(Dir, Log2, "composed"))
		AssertEqual("after composed uninstall", _LCH_Calls(Log2), "selected: the choice stays and the driver reloads")
	} finally DirDelete(Dir, true)
}

Test("layout composer: boot never downloads the composed layout (layout-composer)",
	() => _KLT_WithEmulation(_LCH_BootCase))

_LCH_ReadNothing(Id, LocalDir) {
	throw Error("not installed")
}

_LCH_BootCase() {
	Log := []
	KeylayoutEmulation_Unload()
	_KLT_WithLayoutFeatures(Map("emulated_layout", "composed"), () =>
		AssertFalse(KeylayoutEmulation_Boot("C:\cfg\", Map(
			"keycodes", LayoutRegistry_Keycodes,
			"register", (*) => Log.Push("register"),
			"read_local", _LCH_ReadNothing,
			"install", (*) => Log.Push("install")))))
	AssertEqual("register", _KLT_Join(Log), "registered, never installed from the registry")
}


#Include %A_ScriptDir%/support/layouts/schema_kind_fixtures.ahk

; Keep the shipped composition and real compiled keylayout as positive peers;
; only the schema member token changes, including decoded duplicate identity.
_LCH_SchemaSourceKind(Fixture) {
	Declaration := _LCH_Declaration()
	Keylayout := _LCH_Text()
	Members := JsonObjectMemberSpans(Declaration)
	AssertTrue(Members.Has("schema_version"), "the genuine composer fixture declares its schema")
	Span := Members["schema_version"]
	Candidate := SubStr(Declaration, 1, Span["member_start"] - 1) . Fixture.Members
		. SubStr(Declaration, Span["member_start"] + Span["member_length"])
	AssertTrue(JsonParse(Candidate) is Map, "the altered composition must remain valid actual JSON")
	Rejected := false
	try Checked := LayoutComposer_Check(Candidate, Keylayout)
	catch as Err {
		Rejected := true
		AssertEqual(LAYOUT_COMPOSER_FAILURE_INVALID, Err.Extra)
		AssertEqual("The composition has an unknown schema version.", Err.Message,
			"composition refusal must belong to the actual schema gate")
	}
	AssertEqual(Fixture.Refused, Rejected,
		"native composition admission must preserve schema source kind: " . Fixture.Label)
	if !Fixture.Refused {
		AssertTrue(Checked is Map)
		AssertEqual("composed", Checked["entry"]["id"])
		AssertEqual("Composer Corpus", Checked["entry"]["name"])
		AssertEqual(CryptoSha256(Keylayout), Checked["entry"]["sha256"])
	}
}

for Fixture in _LayoutSchemaKindFixtures(LAYOUT_COMPOSER_SCHEMA_VERSION)
	Test("layout schema: composition " . Fixture.Label . " retains native kind (layout-schema-kind)",
		_LCH_SchemaSourceKind.Bind(Fixture))


; A prelaunch reload refusal is delivered by the real manager through both its
; completion callback and its Boolean return. One public save owns one result.
_LCH_RefreshRefusal(Selected, Use := false) {
	Dir := _LCH_TempDir()
	try {
		Log := [], Reloads := []
		Id := LayoutRegistry_Composer()["id"]
		Deps := _LCH_Deps(Dir, Log, Selected ? Id : "")
		RefuseReload(*) {
			Reloads.Push(true)
			return false
		}
		Options := Map("local_dir", Deps["local_dir"], "selected", Deps["selected"],
			"packs", () => [], "scan", () => [], "reload", RefuseReload)
		Deps["after"] := (LayoutId, Action, Completed) => _LayMgrWeb_After(LayoutId, Action, Completed, Options)
		AssertTrue(LayoutComposer_Handle("composer_save",
			Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(), "use", Use), Deps))
		AssertEqual(_LCH_Declaration(), LayoutComposer_ReadDeclaration(Dir))
		AssertEqual(_LCH_Text(), LayoutRegistry_ReadLocal(Id, Deps["local_dir"])["Text"])
		AssertEqual(Selected ? 1 : 0, Reloads.Length, "the actual manager reload boundary must be reached only for the selected layout")
		Results := []
		for Row in Log
			if Row.Has("push") && Row["push"] == "composerResult"
				Results.Push(Row["payload"])
		AssertEqual(1, Results.Length, "one save must publish exactly one terminal composer result")
		AssertEqual(Selected ? 0 : 1, Results[1]["ok"])
		if Selected
			AssertEqual(LAYOUT_COMPOSER_FAILURE_USE, Results[1]["code"])
	} finally DirDelete(Dir, true)
}
Test("layout composer: a selected save publishes one result when the real manager refuses reload (composer-refresh-refusal)",
	_LCH_RefreshRefusal.Bind(true))
Test("layout composer: an unselected save does not reload and publishes one successful result (composer-refresh-refusal)",
	_LCH_RefreshRefusal.Bind(false))

Test("layout composer: an already selected save-use publishes one refused result (composer-refresh-refusal)",
	_LCH_RefreshRefusal.Bind(true, true))


_LCH_RemoveReloadRefusalOnce() {
	Dir := _LCH_TempDir()
	try {
		Payload := Map("declaration", _LCH_Declaration(), "keylayout", _LCH_Text(), "use", 0)
		LayoutComposer_Handle("composer_save", Payload, _LCH_Deps(Dir, []))
		Log := []
		Deps := _LCH_Deps(Dir, Log, "composed")
		Deps["after"] := (Id, Action, Done) => (Done.Call(false), Done.Call(false), false)
		AssertTrue(LayoutComposer_Handle("composer_remove", Map(), Deps))
		Counts := Map("composerResult", 0, "updateState", 0)
		for Row in Log
			if Row.Has("push") && Counts.Has(Row["push"])
				Counts[Row["push"]] += 1
		AssertEqual(1, Counts["composerResult"], "one removal owns one terminal result")
		AssertEqual(1, Counts["updateState"], "duplicate refusal signals cannot republish state")
		AssertEqual(0, _LCH_Pushed(Log, "composerResult")["ok"])
	} finally DirDelete(Dir, true)
}
Test("layout composer: removal settles reload refusal once (composer-remove-refusal-once)",
	_LCH_RemoveReloadRefusalOnce)
