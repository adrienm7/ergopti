; unit/layouts/layout_manager/test_composer_reads_behaviour.ahk

; ==============================================================================
; MODULE: Layout Composer Read and Refusal Tests (Windows)
; DESCRIPTION:
; Which shipped layouts the composer offers, how its stored files and refusals
; read, and what its production collaborators are. The log helpers here serve the
; other composer report tests.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The log lines Fn writes, one per line, without touching the suite's logger.
_LCM_Logged(Fn) {
	global _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED
	State := _TLOG_CaptureLoggerState()
	Sink := _LOGGER_TEST_SINK, Repeat := _LOGGER_REPEAT_ENABLED
	Lines := []
	_ResetLogger()
	_LOGGER_REPEAT_ENABLED := false
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Fn.Call()
	finally {
		_LOGGER_TEST_SINK := Sink
		_LOGGER_REPEAT_ENABLED := Repeat
		_TLOG_RestoreLoggerState(State)
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_LCM_AssertLine(Logged, Level, Text, Tag := "LayoutComposer") {
	AssertContains(Logged, "[" . Level . "] [" . Tag . "] " . Text, Level . " " . Text)
}

_LCM_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return "accepted"
}

_LCM_What(Fn) {
	try Fn.Call()
	catch as Err
		return Err.What
	return "accepted"
}





; ======================================
; ======================================
; ======= 2/ The offered sources =======
; ======================================
; ======================================

; A shipped registry of this test's own: one Windows layout, the reserved id, a
; download-only layout, a layout of other systems and one without its file.
_LCM_Registry(Root) {
	global _StaticDir
	_StaticDir := Root . "static"
	DirCreate(_StaticDir)
	Folder := LayoutRegistry_BundledDir()
	Text := _KLT_LayoutText("ergol")
	Entries := []
	for Id in ["ergol", "composed", "fetched", "elsewhere", "lost"] {
		Entry := _KLT_Entry("ergol").Clone()
		Entry.Delete("extension")
		Entry["id"] := Id, Entry["file"] := Id . "/" . Id . ".keylayout"
		if Id == "fetched"
			Entry["distribution"] := "download"
		if Id == "elsewhere"
			Entry["platforms"] := ["macos", "linux"]
		if Id != "lost"
			_LCB_Write(Folder . Id . "\" . Id . ".keylayout", Text)
		Entries.Push(Entry)
	}
	_LCB_Write(Folder . LayoutRegistry_Settings()["index_file"],
		_LayoutCatalogueJson(Map("schema_version", 1, "layouts", Entries)))
}

_LCM_WithRegistry(Fn) {
	global _StaticDir
	Saved := _StaticDir
	Dir := _LCH_TempDir()
	try Fn.Call(Dir)
	finally {
		_StaticDir := Saved
		DirDelete(Dir, true)
	}
}

_LCM_ShippedOffer(Dir) {
	_LCM_Registry(Dir)
	Offered := []
	Logged := _LCM_Logged(() => Offered.Push(LayoutComposer_Sources(LayoutRegistry_LocalDir(Dir))*))
	AssertEqual(1, Offered.Length, "only the shipped Windows layout with its file is offered")
	AssertEqual("ergol", Offered[1]["id"])
	_LCM_AssertLine(Logged, "WARNING", "The shipped 'lost' layout is not offered as a source: ")
}
Test("layout composer behavior: a shipped layout is offered only when Windows can read it from the bundle",
	() => _LCM_WithRegistry(_LCM_ShippedOffer))

_LCM_NoShippedIndex(Dir) {
	global _StaticDir
	_StaticDir := Dir . "static"
	LocalDir := LayoutRegistry_LocalDir(Dir)
	AssertEqual(0, LayoutComposer_Sources(LocalDir).Length, "nothing shipped and nothing installed")
	_LCB_InstallLocal(LocalDir, "ergol")
	AssertEqual("ergol", LayoutComposer_Sources(LocalDir)[1]["id"], "installed layouts stay sources")
}
Test("layout composer behavior: without a shipped index the installed layouts are still offered",
	() => _LCM_WithRegistry(_LCM_NoShippedIndex))

_LCM_UnreadableInstalled(Dir) {
	LocalDir := LayoutRegistry_LocalDir(Dir)
	_LCB_InstallLocal(LocalDir, "ergol")
	FileAppend(" ", LocalDir . "ergol.keylayout", "UTF-8-RAW")
	Logged := _LCM_Logged(() => LayoutComposer_Sources(LocalDir, Dir . "none\"))
	_LCM_AssertLine(Logged, "WARNING", "The installed 'ergol' layout is not offered as a source: ")
	_LCB_Write(LocalDir . LayoutRegistry_Settings()["installed_file"], "{broken")
	Logged := _LCM_Logged(() => LayoutComposer_Sources(LocalDir, Dir . "none\"))
	_LCM_AssertLine(Logged, "WARNING", "The installed layouts are not offered as sources: ")
}
Test("layout composer behavior: each installed layout left out of the sources is logged",
	() => _LCB_InTempDir(_LCM_UnreadableInstalled))

_LCM_OpenedDeclaration(Dir) {
	_LCB_Write(LayoutComposer_DeclarationPath(Dir), '{"stored":1}')
	Log := []
	LayoutComposer_Handle("composer_open", Map(), _LCH_Deps(Dir, Log))
	AssertEqual('{"stored":1}', _LCH_Pushed(Log, "composerData")["declaration"], "the page reopens what was stored")
	_LCB_Write(LayoutComposer_DeclarationPath(Dir), _LCB_PadTo("{}", 65537))
	Logged := _LCM_Logged(() => LayoutComposer_Handle("composer_open", Map(), _LCH_Deps(Dir, [])))
	_LCM_AssertLine(Logged, "ERROR", "The composer could not be opened: ")
}
Test("layout composer behavior: opening sends the stored composition and logs one it cannot read",
	() => _LCB_InTempDir(_LCM_OpenedDeclaration))





; ============================================
; ============================================
; ======= 3/ Refusals and stored files =======
; ============================================
; ============================================

_LCM_UnreadableMessages(Dir) {
	Path := LayoutComposer_DeclarationPath(Dir)
	_LCB_Write(Path, _LCB_PadTo("{}", 65537))
	AssertEqual("Cannot read the stored composition " . Path . " (unreadable or larger than its bound).",
		_LCM_Message(() => LayoutComposer_ReadDeclaration(Dir)))
	Keylayout := _LCS_Composer(Dir, "keylayout_file")
	_LCB_Write(Keylayout, _LCS_Keylayout())
	AssertEqual("The stored composed layout " . Keylayout . " or its source is unreadable.",
		_LCM_Message(() => LayoutComposer_ReadComposed(Dir)))
	Table := _LCS_Composer(Dir, "emulation_file")
	_LCB_Write(Table, _LCB_PadTo("{}", 262145))
	AssertEqual("The stored emulation table " . Table . " is unreadable or larger than its bound.",
		_LCM_Message(() => LayoutComposer_ReadEmulation(Dir)))
	_LCB_Write(Table, "{broken")
	AssertEqual("The stored emulation table " . Table . " is not JSON.",
		_LCM_Message(() => LayoutComposer_ReadEmulation(Dir)))
}
Test("layout composer behavior: each unreadable stored file is named in full by its own message",
	() => _LCB_InTempDir(_LCM_UnreadableMessages))

; An error names the function that refused, which is what the crash report shows.
_LCM_RefusalOrigins() {
	Document := TOML_ParseDocument(_LCS_Source())
	AssertEqual("LayoutComposer_Check", _LCM_What(() => LayoutComposer_Check(5, "")))
	AssertEqual("LayoutComposer_CheckSource", _LCM_What(() => LayoutComposer_CheckSource(5, "")))
	AssertEqual("LayoutComposer_CheckEmulation", _LCM_What(() => LayoutComposer_CheckEmulation(5, Document)))
	AssertEqual("LayoutComposer_CheckNative", _LCM_What(() => LayoutComposer_CheckNative(Map(), Document)))
	AssertEqual("LayoutComposer_Failure", _LCM_What(() => LayoutComposer_Failure("unheard")))
	AssertEqual("Unknown layout composer failure.", _LCM_Message(() => LayoutComposer_Failure("unheard")))
}
Test("layout composer behavior: every refusal is attributed to the check that raised it", _LCM_RefusalOrigins)

_LCM_MissingFields() {
	Declaration := StrReplace(_LCH_Declaration(), '"name"', '"unnamed"')
	_LCB_AssertRefused("The layout name is empty, too long or holds control characters.",
		() => LayoutComposer_Check(Declaration, _LCH_Text()), "a composition without a name")
	_LCB_AssertRefused("The DLL name is not a keyboard layout DLL name.",
		() => LayoutComposer_CheckNative(Map(), TOML_ParseDocument(_LCS_Source())), "a message without a DLL name")
	; Only the upper-case declaration is an entity; the same letters in a comment are not.
	Commented := StrReplace(_LCS_Keylayout(), "<keyboard", "<!-- <!entity --><keyboard", , , 1)
	AssertEqual("accepted", _LCB_Refusal(() => LayoutComposer_CheckSource(_LCS_Source(), Commented)))
}
Test("layout composer behavior: a missing name or DLL name is refused and only a real entity is one", _LCM_MissingFields)





; ===========================================
; ===========================================
; ======= 4/ Production collaborators =======
; ===========================================
; ===========================================

_LCM_Defaults() {
	global _ConfigDir
	Deps := _LayoutComposer_Deps(0)
	AssertEqual(_ConfigDir, Deps["config_dir"])
	AssertEqual(LayoutRegistry_LocalDir(_ConfigDir), Deps["local_dir"])
	for Key, Production in Map("push", _LayMgrWeb_Push, "selected", KeylayoutEmulation_SelectedId,
			"select_settled", LayoutManager_SelectSettled, "after", _LayMgrWeb_After,
			"emulate_settled", LayoutManager_EmulateSettled, "base_enabled", _LayoutComposer_BaseEnabled,
			"elevate", LayoutInstallElevate, "activate", LayoutInstallActivate)
		AssertTrue(Deps[Key] == Production, Key . " is the production collaborator")
	AssertEqual(AppFoldersRoot() . "layout_composer\dll\", Deps["staging_root"])
	AssertEqual(KbdRegister_SelfEnv()["executable"], Deps["self_env"]["executable"])
	Given := _LayoutComposer_Deps(Map("config_dir", "given"))
	AssertEqual("given", Given["config_dir"], "an injected collaborator wins")
}
Test("layout composer behavior: every collaborator not injected is the production one", _LCM_Defaults)

_LCM_ResultBound(Dir) {
	Read := _LayoutComposer_Deps(0)["read_text"]
	Path := Dir . "result.json"
	_LCB_Write(Path, _LCB_PadTo("{}", 65536))
	AssertEqual(65536, StrLen(Read.Call(Path)), "the largest result of the elevated helper")
	_LCB_Write(Path, _LCB_PadTo("{}", 65537))
	AssertFalse(Read.Call(Path) is String, "one byte more is not read")
}
Test("layout composer behavior: the elevated helper's result is read up to 64 KiB",
	() => _LCB_InTempDir(_LCM_ResultBound))
