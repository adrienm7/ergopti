; unit/layouts/layout_manager/test_composer_actions_behaviour.ahk

; ==============================================================================
; MODULE: Layout Composer Action Tests (Windows)
; DESCRIPTION:
; What the page is told when a composition or a source is saved, emulated or
; removed, and which step a failure stops at: the store, the installer, the
; elevated helper, the selection or the reload. The helpers are those of
; test_composer_behaviour.ahk; nothing is elevated and nothing is reloaded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ The composition =======
; ==================================
; ==================================

_LCB_HandleRefusals(Dir) {
	Log := []
	Deps := _LCH_Deps(Dir, Log)
	Deps["emulate_settled"] := (*) => Log.Push(Map("call", "emulate"))
	Composition := _LCB_CompositionPayload()
	Both := _LCB_CompositionPayload(), Both["source"] := _LCS_Source()
	NoLayout := _LCB_CompositionPayload(), NoLayout.Delete("keylayout")
	Table := _LCB_CompositionPayload(), Table["emulation"] := "{}"
	BadTable := _LCS_Payload(), BadTable["emulation"] := Map()
	for Sample in [["composer_save", Both, "both forms"], ["composer_save", NoLayout, "no layout"],
			["composer_save", Table, "a table beside a composition"], ["composer_save", BadTable, "a table that is no text"],
			["composer_emulate", Composition, "an emulation without its source"]]
		AssertFalse(LayoutComposer_Handle(Sample[1], Sample[2], Deps), Sample[3])
	AssertEqual(0, Log.Length, "a refused message answers and calls nothing")
	AssertFalse(DirExist(LayoutRegistry_ComposerDir(Dir)), "and stores nothing")
}
Test("layout composer behaviour: a save must carry exactly one form, its layout and a table only beside a source",
	() => _LCB_InTempDir(_LCB_HandleRefusals))

_LCB_Open(Dir) {
	Log := []
	AssertTrue(LayoutComposer_Handle("composer_open", Map(), _LCH_Deps(Dir, Log, "composed")))
	AssertEqual(1, _LCH_Pushed(Log, "composerData")["active"], "the composed layout is the one in use")
	_LCB_Write(LayoutComposer_DeclarationPath(Dir), _LCB_PadTo("{}", 65537))
	Log := []
	AssertTrue(LayoutComposer_Handle("composer_open", Map(), _LCH_Deps(Dir, Log)))
	AssertEqual(0, _LCH_Pushed(Log, "composerData"), "an unreadable composition opens no page data")
	AssertEqual("0/invalid/0", _LCB_Outcome(Log))
	AssertEqual("composer_open", _LCH_Pushed(Log, "composerResult")["action"])
	AssertContains(_LCB_Detail(Log), "Cannot read the stored composition")
}
Test("layout composer behaviour: opening tells whether the composition is in use and reports an unreadable one",
	() => _LCB_InTempDir(_LCB_Open))

_LCB_SaveFailures(Dir) {
	Save(Overrides, Payload := 0) {
		Log := []
		Deps := _LCH_Deps(Dir, Log)
		Deps["install_local"] := (Entry, LocalDir, Text, OnDone) => Log.Push(Map("call", "install " . Entry["id"]))
		for Key, Value in Overrides
			Deps[Key] := Value
		LayoutComposer_Handle("composer_save", Payload is Map ? Payload : _LCB_CompositionPayload(), Deps)
		return Log
	}
	Log := Save(Map("write_text", (*) => _LCB_Raise("disk full")))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("disk full", _LCB_Detail(Log))
	AssertEqual("", _LCH_Calls(Log), "a composition that was not stored installs nothing")
	; The files of the source form would reopen stale beside the composition.
	Stale := _LCS_Composer(Dir, "emulation_file")
	_LCB_Write(Stale, "{}")
	Log := Save(Map("delete", (Path) => false))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("cannot delete " . Stale, _LCB_Detail(Log))
	AssertEqual("", _LCH_Calls(Log))
	; The layouts folder cannot be created over a file.
	Blocked := Dir . "blocked"
	_LCB_Write(Blocked, "x")
	Log := Save(Map("local_dir", Blocked . "\layouts\"))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("", _LCH_Calls(Log))
	Log := Save(Map("install_local", (Entry, LocalDir, Text, OnDone) => OnDone.Call(false, "record_failed", "no record")))
	AssertEqual("0/record_failed/0", _LCB_Outcome(Log), "the installer's own code")
	AssertEqual("no record", _LCB_Detail(Log))
}
Test("layout composer behaviour: a composition that cannot be stored or installed reports why and stops there",
	() => _LCB_InTempDir(_LCB_SaveFailures))

_LCB_SaveReplacesSource(Dir) {
	for Field in ["source_file", "emulation_file", "keylayout_file"]
		_LCB_Write(_LCS_Composer(Dir, Field), "old")
	Log := [], Installs := []
	Deps := _LCH_Deps(Dir, Log)
	Deps["install_local"] := (Entry, LocalDir, Text, OnDone) => (Installs.Push([Entry["id"], LocalDir, Text]), OnDone.Call(true))
	LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(), Deps)
	AssertEqual("1//0", _LCB_Outcome(Log))
	for Field in ["source_file", "emulation_file", "keylayout_file"]
		AssertFalse(FileExist(_LCS_Composer(Dir, Field)), Field . " of the other form is removed")
	AssertEqual(_LCH_Declaration(), LayoutComposer_ReadDeclaration(Dir))
	AssertEqual(1, Installs.Length)
	AssertEqual("composed", Installs[1][1])
	AssertEqual(Dir . "layouts\", Installs[1][2])
	AssertEqual(_LCH_Text(), Installs[1][3])
}
Test("layout composer behaviour: saving a composition removes the stored source it replaces",
	() => _LCB_InTempDir(_LCB_SaveReplacesSource))

_LCB_SaveUse(Dir) {
	Save(Use, Selected, Overrides) {
		Log := []
		Deps := _LCH_Deps(Dir, Log, Selected)
		Deps["install_local"] := (Entry, LocalDir, Text, OnDone) => OnDone.Call(true)
		for Key, Value in Overrides
			Deps[Key] := Value
		LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(Use), Deps)
		return Log
	}
	Log := Save(1, "", Map("select_settled", (*) => _LCB_Raise("locked")))
	AssertEqual("0/use_failed/0", _LCB_Outcome(Log))
	AssertEqual("the layout could not be selected", _LCB_Detail(Log))
	Log := Save(1, "", Map("select_settled", (Id, OnDone) => OnDone.Call(false, "refused later")))
	AssertEqual("0/use_failed/0", _LCB_Outcome(Log))
	AssertEqual("refused later", _LCB_Detail(Log))
	; The layout in use reloads whether or not the page asked to use it.
	Log := Save(0, "composed", Map())
	AssertEqual("1//1", _LCB_Outcome(Log))
	AssertEqual("after composed install", _LCH_Calls(Log))
	for After in [(*) => _LCB_Raise("locked"), (*) => 0, (*) => 2, (*) => ""] {
		Log := Save(0, "composed", Map("after", After))
		AssertEqual("0/use_failed/0", _LCB_Outcome(Log), "a reload that did not start")
		AssertEqual("the driver could not reload", _LCB_Detail(Log))
	}
	Log := Save(0, "composed", Map("after", (Id, Action, OnDone) => (OnDone.Call(false, "handoff refused"), 0)))
	AssertEqual("0/use_failed/0", _LCB_Outcome(Log), "a refusal reported twice is published once")
	AssertEqual("handoff refused", _LCB_Detail(Log), "with its first reason")
}
Test("layout composer behaviour: using a saved composition reports the selection's or the reload's own outcome",
	() => _LCB_InTempDir(_LCB_SaveUse))

_LCB_RemoveFailures(Dir) {
	LocalDir := LayoutRegistry_LocalDir(Dir)
	LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(), _LCH_Deps(Dir, []))
	Remove(Overrides, Selected := "") {
		Log := []
		Deps := _LCH_Deps(Dir, Log, Selected)
		for Key, Value in Overrides
			Deps[Key] := Value
		AssertTrue(LayoutComposer_Handle("composer_remove", Map(), Deps))
		AssertEqual("composer_remove", _LCH_Pushed(Log, "composerResult")["action"])
		return Log
	}
	Path := LayoutComposer_DeclarationPath(Dir)
	Log := Remove(Map("uninstall", (Id, Folder) => Map("ok", false, "code", "busy", "detail", Id . " in " . Folder)))
	AssertEqual("0/busy/0", _LCB_Outcome(Log))
	AssertEqual("composed in " . LocalDir, _LCB_Detail(Log))
	AssertTrue(FileExist(Path), "a layout still installed keeps its composition")
	Log := Remove(Map("uninstall", (*) => Map("ok", true), "delete", (Target) => false))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("cannot delete " . Path, _LCB_Detail(Log))
	Record := LocalDir . LayoutRegistry_Settings()["installed_file"]
	Saved := FileRead(Record, "UTF-8-RAW")
	_LCB_Write(Record, "{broken")
	Log := Remove(Map())
	AssertEqual("0/record_failed/0", _LCB_Outcome(Log))
	AssertTrue(FileExist(Path), "an unreadable record removes nothing")
	_LCB_Write(Record, Saved)
	; In use: the reload without the layout is the outcome.
	Log := Remove(Map(), "composed")
	AssertEqual("1//0", _LCB_Outcome(Log), "a removed layout is no longer used")
	AssertFalse(FileExist(Path))
	for After in [(*) => _LCB_Raise("locked"), (*) => 0, (*) => ""] {
		Log := Remove(Map("after", After), "composed")
		AssertEqual("0/use_failed/0", _LCB_Outcome(Log))
		AssertEqual("the driver could not reload", _LCB_Detail(Log))
	}
}
Test("layout composer behaviour: a removal stops at the first failure and reports it",
	() => _LCB_InTempDir(_LCB_RemoveFailures))





; ==================================
; ==================================
; ======= 2/ The source form =======
; ==================================
; ==================================

_LCB_SourceSave(Dir, Options := 0, Overrides := 0, Payload := 0, Machine := 0) {
	Log := []
	Deps := _LCS_Deps(Dir, Log, Machine ? Machine : _KBR_Machine(), Options)
	if Overrides is Map
		for Key, Value in Overrides
			Deps[Key] := Value
	AssertTrue(LayoutComposer_Handle("composer_save", Payload ? Payload : _LCS_Payload(), Deps))
	return Log
}

_LCB_SourceStoreFailures(Dir) {
	Log := _LCB_SourceSave(Dir, , Map("write_text", (*) => _LCB_Raise("disk full")))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("disk full", _LCB_Detail(Log))
	AssertEqual("", _LCH_Calls(Log), "a source that was not stored is not registered")
	_LCB_Write(LayoutComposer_DeclarationPath(Dir), "{}")
	Log := _LCB_SourceSave(Dir, , Map("delete", (Path) => false))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("cannot delete " . LayoutComposer_DeclarationPath(Dir), _LCB_Detail(Log))
	AssertEqual("", _LCH_Calls(Log))
	Log := _LCB_SourceSave(Dir, , Map("write_bytes", (*) => _LCB_Raise("stage full")))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("stage full", _LCB_Detail(Log))
	AssertEqual("", _LCH_Calls(Log), "images that were not staged raise no prompt")
	Refused := _LCS_Payload(), Refused["dll_name"] := "kbdother"
	Log := _LCB_SourceSave(Dir, , , Refused)
	AssertEqual("0/invalid/0", _LCB_Outcome(Log))
	AssertEqual("The DLL is not the one the source's exports.windows names.", _LCB_Detail(Log))
}
Test("layout composer behaviour: a source that cannot be checked, stored or staged is never registered",
	() => _LCB_InTempDir(_LCB_SourceStoreFailures))

; An installed composition would win over the stored source at the next boot.
_LCB_SourceReplacesComposition(Dir) {
	LayoutComposer_Handle("composer_save", _LCB_CompositionPayload(), _LCH_Deps(Dir, []))
	LocalDir := LayoutRegistry_LocalDir(Dir)
	Log := _LCB_SourceSave(Dir, , Map("uninstall", (*) => Map("ok", false, "code", "busy", "detail", "still running")))
	AssertEqual("0/busy/0", _LCB_Outcome(Log))
	AssertEqual("still running", _LCB_Detail(Log))
	Log := _LCB_SourceSave(Dir, , Map("uninstall", (*) => Map("ok", false)))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log), "a failure without its code")
	AssertEqual("the replaced composition was not uninstalled", _LCB_Detail(Log))
	AssertTrue(LayoutCatalogue_ReadInstalled(LocalDir).Has("composed"))
	AssertEqual("1//1", _LCB_Outcome(_LCB_SourceSave(Dir)))
	AssertFalse(LayoutCatalogue_ReadInstalled(LocalDir).Has("composed"), "the composition is uninstalled")
	; A source saved without a table leaves no table of the previous text.
	AssertTrue(FileExist(_LCS_Composer(Dir, "emulation_file")))
	Payload := _LCS_Payload(), Payload.Delete("emulation")
	AssertEqual("1//1", _LCB_Outcome(_LCB_SourceSave(Dir, , , Payload)))
	AssertFalse(FileExist(_LCS_Composer(Dir, "emulation_file")), "the stale table is removed")
	AssertTrue(FileExist(_LCS_Composer(Dir, "source_file")))
}
Test("layout composer behaviour: a stored source replaces the composition and any table of an older text",
	() => _LCB_InTempDir(_LCB_SourceReplacesComposition))

_LCB_SourceUse(Dir) {
	Payload := _LCS_Payload(), Payload["use"] := 0
	Log := _LCB_SourceSave(Dir, , , Payload)
	AssertEqual("1//0", _LCB_Outcome(Log), "installed, not used")
	AssertFalse(InStr(_LCH_Calls(Log), "activate"), "the keyboard is not switched")
	Log := _LCB_SourceSave(Dir, Map("activated", false))
	AssertEqual("0/use_failed/0", _LCB_Outcome(Log))
	AssertContains(_LCB_Detail(Log), "Windows did not load the keyboard layout a002040c")
	; Emulated too: the reload that reads the new files decides the outcome.
	Log := _LCB_SourceSave(Dir, Map("selected", "composed"))
	AssertEqual("1//1", _LCB_Outcome(Log))
	AssertContains(_LCH_Calls(Log), "after composed install")
	AssertEqual("1//0", _LCB_Outcome(_LCB_SourceSave(Dir, Map("selected", "composed"), , Payload)), "reloaded, not switched to")
	Log := _LCB_SourceSave(Dir, Map("selected", "composed"),
		Map("after", (Id, Action, OnDone) => (OnDone.Call(false, "handoff refused"), 0)))
	AssertEqual("0/use_failed/0", _LCB_Outcome(Log))
	AssertEqual("handoff refused", _LCB_Detail(Log))
	for After in [(*) => _LCB_Raise("locked"), (*) => 0, (*) => ""] {
		Log := _LCB_SourceSave(Dir, Map("selected", "composed"), Map("after", After))
		AssertEqual("0/use_failed/0", _LCB_Outcome(Log))
		AssertEqual("the driver could not reload", _LCB_Detail(Log))
	}
}
Test("layout composer behaviour: an installed source is switched to only when asked and reloads an emulated one",
	() => _LCB_InTempDir(_LCB_SourceUse))

_LCB_Emulate(Dir) {
	Emulate(Options := 0, Overrides := 0) {
		Log := []
		Deps := _LCS_Deps(Dir, Log, _KBR_Machine(), Options)
		if Overrides is Map
			for Key, Value in Overrides
				Deps[Key] := Value
		AssertTrue(LayoutComposer_Handle("composer_emulate", _LCS_Payload(), Deps))
		return Log
	}
	Log := Emulate(, Map("write_text", (*) => _LCB_Raise("disk full")))
	AssertEqual("0/write_failed/0", _LCB_Outcome(Log))
	AssertEqual("", _LCH_Calls(Log), "a source that was not stored is not selected")
	Log := Emulate(, Map("emulate_settled", (*) => _LCB_Raise("locked")))
	AssertEqual("0/emulate_not_saved/0", _LCB_Outcome(Log))
	AssertEqual("the layout emulation settings were not saved", _LCB_Detail(Log))
	Log := Emulate(, Map("emulate_settled", (Id, OnDone) => (OnDone.Call(true), OnDone.Call(false, "late"))))
	AssertEqual("1//1", _LCB_Outcome(Log), "the first outcome is the one published")
	; Selected with the base layer off: the selection is written again, not only reloaded.
	AssertEqual("emulate composed", _LCH_Calls(Emulate(Map("selected", "composed", "base", false))))
	AssertEqual("emulate composed", _LCH_Calls(Emulate(Map("selected", "ergol", "base", true))))
	; A refusal after the selection returned comes from the reload.
	Pending := {Done: 0}
	Log := Emulate(, Map("emulate_settled", (Id, OnDone) => Pending.Done := OnDone))
	AssertEqual(0, _LCH_Pushed(Log, "composerResult"), "a started selection is not yet an outcome")
	Pending.Done.Call(false, "handoff refused")
	AssertEqual("0/emulate_failed/0", _LCB_Outcome(Log))
	AssertEqual("handoff refused", _LCB_Detail(Log))
	for After in [(*) => _LCB_Raise("locked"), (*) => 0, (*) => ""] {
		Log := Emulate(Map("selected", "composed"), Map("after", After))
		AssertEqual("0/emulate_failed/0", _LCB_Outcome(Log))
		AssertEqual("the driver could not reload", _LCB_Detail(Log))
	}
}
Test("layout composer behaviour: an emulation tells an unsaved selection from a refused reload",
	() => _LCB_InTempDir(_LCB_Emulate))

_LCB_BaseEnabled() {
	global Features
	Saved := Features
	try {
		Features := Map()
		AssertFalse(_LayoutComposer_BaseEnabled(), "no layout features")
		Features := Map("layout", Map())
		AssertFalse(_LayoutComposer_BaseEnabled(), "no choice stored")
		Features := Map("layout", Map("ergopti_base", false))
		AssertFalse(_LayoutComposer_BaseEnabled())
		Features := Map("layout", Map("ergopti_base", true))
		AssertTrue(_LayoutComposer_BaseEnabled())
	} finally Features := Saved
}
Test("layout composer behaviour: the base layer is on only when its switch says so", _LCB_BaseEnabled)





; ====================================
; ====================================
; ======= 3/ The elevated step =======
; ====================================
; ====================================

; One registration whose helper exits with ExitCode after writing Result.
_LCB_Register(Dir, Result, ExitCode := 0, Overrides := 0) {
	Staging := Dir . "stage"
	DirCreate(Staging)
	Seen := []
	Elevate(Command) {
		Seen.Push(Command["arguments"])
		if Result != ""
			_LCB_Write(Staging . "\result.json", Result)
		return ExitCode
	}
	Deps := Map("elevate", Elevate, "delete", FSDelete, "read_text", (Path) => FileRead(Path, "UTF-8"),
		"self_env", Map("compiled", false, "executable", "ahk.exe", "entry", "entry.ahk"))
	if Overrides is Map
		for Key, Value in Overrides
			Deps[Key] := Value
	Outcome := _LayoutComposer_Register(Deps, ["install", "folder"], Staging, "install_failed")
	Outcome["prompts"] := Seen.Length
	return Outcome
}

_LCB_RegisterOutcomes(Dir) {
	Show(Outcome) => (Outcome["ok"] ? "ok" : "failed") . "/" . Outcome["code"] . "/" . Outcome["klid"] . "/" . Outcome["detail"]
	AssertEqual("ok//a001040c/", Show(_LCB_Register(Dir, '{"ok":true,"klid":"a001040c"}')))
	AssertEqual("ok/profile_not_added/a001040c/d",
		Show(_LCB_Register(Dir, '{"ok":true,"code":"profile_not_added","detail":"d","klid":"a001040c"}')),
		"a success keeps its warning")
	AssertEqual("failed/foreign_layout//taken",
		Show(_LCB_Register(Dir, '{"ok":false,"code":"foreign_layout","detail":"taken"}', 1)))
	AssertEqual("failed/install_failed//", Show(_LCB_Register(Dir, '{"ok":false}', 1)), "a failure without a code")
	AssertEqual("failed/install_failed/a001040c/", Show(_LCB_Register(Dir, '{"ok":true,"klid":"a001040c"}', 1)),
		"a helper that exited in failure did not succeed, whatever it wrote")
	NoResult := "the elevated helper exited with 5 and no result"
	for Written in ["{broken", "[1]", '{"code":"x"}']
		AssertEqual("failed/install_failed//" . NoResult, Show(_LCB_Register(Dir, Written, 5)), Written)
	; The result of an earlier registration is never read as this one's.
	_LCB_Write(Dir . "stage\result.json", '{"ok":true,"klid":"a00f040c"}')
	AssertEqual("failed/install_failed//" . NoResult, Show(_LCB_Register(Dir, "", 5)), "a stale result")
	_LCB_Write(Dir . "stage\result.json", '{"ok":true}')
	Kept := _LCB_Register(Dir, "", 0, Map("delete", (Path) => false))
	AssertEqual("failed/install_failed//cannot delete " . Dir . "stage\result.json", Show(Kept))
	AssertEqual(0, Kept["prompts"], "a stale result that stays raises no prompt")
	AssertEqual("failed/elevation_refused//the prompt was cancelled", Show(_LCB_Register(Dir, '{"ok":true}', 1223)))
	AssertEqual("failed/elevation_refused//denied",
		Show(_LCB_Register(Dir, "", 0, Map("elevate", (*) => _LCB_Raise("denied")))))
}
Test("layout composer behaviour: an elevated run succeeds only with its own result and a zero exit code",
	() => _LCB_InTempDir(_LCB_RegisterOutcomes))

_LCB_UninstallDll(Dir) {
	Log := [], Machine := _KBR_Machine()
	Deps := _LCS_Deps(Dir, Log, Machine)
	Result := LayoutComposer_UninstallDll(Deps, "kbdsrcfx")
	AssertEqual("/", Result["code"] . "/" . Result["detail"], "nothing installed is nothing to do")
	AssertEqual("", _LCH_Calls(Log), "and raises no prompt")
	LayoutComposer_Handle("composer_save", _LCS_Payload(), Deps)
	Failing := _LCS_Deps(Dir, [], Machine, Map("elevate", (*) => 3))
	Result := LayoutComposer_UninstallDll(Failing, "kbdsrcfx")
	AssertEqual("uninstall_failed", Result["code"])
	AssertEqual("the elevated helper exited with 3 and no result", Result["detail"])
	AssertEqual("installed", KbdRegister_Inspect("kbdsrcfx", Machine.Ports)["state"])
	; The staging folder cannot be created over a file.
	Blocked := _LCS_Deps(Dir, Log, Machine)
	_LCB_Write(Dir . "blocked", "x")
	Blocked["staging_root"] := Dir . "blocked\"
	Log.Length := 0
	AssertEqual("uninstall_failed", LayoutComposer_UninstallDll(Blocked, "kbdsrcfx")["code"])
	AssertEqual("", _LCH_Calls(Log), "no prompt without a folder for the result")
	Result := LayoutComposer_UninstallDll(Deps, "kbdsrcfx")
	AssertEqual("/", Result["code"] . "/" . Result["detail"])
	AssertEqual("new", KbdRegister_Inspect("kbdsrcfx", Machine.Ports)["state"])
}
Test("layout composer behaviour: only a DLL Ergopti registered is uninstalled and a failure keeps its code",
	() => _LCB_InTempDir(_LCB_UninstallDll))

_LCB_StoredDll(Dir) {
	AssertEqual("", _LayoutComposer_StoredDll(Dir), "no source stored")
	Path := _LCS_Composer(Dir, "source_file")
	Store(Text) => (_LCB_Write(Path, Text), _LayoutComposer_StoredDll(Dir))
	AssertEqual("kbdmine", Store('[exports.windows]`ndll_name = "kbdmine"`n'))
	AssertEqual("", Store('[exports.windows]`ndll_name = "../evil"`n'), "a name that is no DLL name")
	AssertEqual("", Store("[exports.windows]`ndll_name = 5`n"))
	AssertEqual("", Store("[exports.windows"), "an unreadable source names no DLL")
	AssertEqual("", Store(_LCB_PadTo('[exports.windows]`ndll_name = "kbdmine"`n#', 262145, "x")), "a source over its bound")
	; Without a DLL there is nothing native to remove.
	Native := _LayoutComposer_UninstallNative(Map("config_dir", Dir))
	AssertEqual("/", Native["code"] . "/" . Native["detail"])
}
Test("layout composer behaviour: the stored source names its DLL only when the name is one",
	() => _LCB_InTempDir(_LCB_StoredDll))
