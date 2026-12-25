; tests/unit/layouts/layout_manager/test_exact_names_behaviour.ahk

; ==============================================================================
; MODULE: Exact Layout Names Behaviour Tests (Windows)
; DESCRIPTION:
; A name, digest or link that ends with a line break is not that name. PCRE's $
; also matches before a final line feed, so every rule that validates a whole
; value must match its very end (trailing-newline-2026-12-24). The Lua and
; JavaScript copies of these rules refuse the line break already.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================
; ==========================================
; ======= 1/ Registry and extensions =======
; ==========================================
; ==========================================

_LXN_RegistryId() {
	AssertTrue(LayoutRegistry_IsValidId("ergol"))
	AssertFalse(LayoutRegistry_IsValidId("ergol`n"), "a registry id is also a file name")
}
Test("exact layout names: a registry id has no final line break (trailing-newline-2026-12-24)", _LXN_RegistryId)

_LXN_Extension() {
	AssertEqual("", LayoutExtension_Problem(_CRB_Extended()))
	for Field in ["id", "sha256"] {
		Entry := _CRB_Extended()
		Entry["extension"][Field] .= "`n"
		AssertEqual("invalid layout extension inventory", LayoutExtension_Problem(Entry), Field)
	}
	for Path in ["hotstrings/a.toml", "shortcuts/menu.ahk", "LICENCE", "LICENCE.txt"]
		AssertContains(LayoutExtension_Problem(_CRB_Extended(_CRB_File(Path . "`n"))), "invalid or duplicate", Path)
	Item := _CRB_File("LICENCE")
	Item["sha256"] .= "`n"
	AssertContains(LayoutExtension_Problem(_CRB_Extended(Item)), "invalid or duplicate", "a file's digest")
}
Test("exact layout names: an extension inventory has no final line break (trailing-newline-2026-12-24)", _LXN_Extension)

_LXN_GameReference() {
	AssertTrue(GameChatVision_ValidRef(_GCVB_Ref()))
	AssertFalse(GameChatVision_ValidRef(_GCVB_Ref(Map("image", "game.exe.png`n"))))
}
Test("exact layout names: a game's reference image has no final line break (trailing-newline-2026-12-24)", _LXN_GameReference)

_LXN_ShortcutLetter() {
	global Features
	Saved := Features
	try {
		Features := Map("shortcuts", Map("mine", Map("letter", "e"), "broken", Map("letter", "e`n")))
		AssertEqual("e", AccentedShortcutTargetLetter("mine"))
		AssertEqual("", AccentedShortcutTargetLetter("broken"))
	} finally Features := Saved
}
Test("exact layout names: a shortcut's letter has no final line break (trailing-newline-2026-12-24)", _LXN_ShortcutLetter)





; =========================================
; =========================================
; ======= 2/ Windows of the layouts =======
; =========================================
; =========================================

_LXN_KeyboardDll() {
	State := _KBR_Machine()
	AssertEqual("", KbdRegister_CheckRequest(_KBR_Request(State)))
	for Field in ["dll", "lcid"] {
		Request := _KBR_Request(State)
		Request[Field] .= "`n"
		Assert(KbdRegister_CheckRequest(Request) != "", "the elevated run refuses a line break in " . Field)
	}
	Request := _KBR_Request(State)
	Request["sha256"]["x64"] .= "`n"
	AssertEqual("the x64 image has no digest", KbdRegister_CheckRequest(Request))
}
Test("exact layout names: a DLL registration has no final line break (trailing-newline-2026-12-24)", _LXN_KeyboardDll)

_LXN_StepValue() {
	AssertEqual("code_1", ComposerCheck_SanitizeValue("code_1"))
	AssertEqual("redacted", ComposerCheck_SanitizeValue("code_1`n"), "the evidence record is one line")
}
Test("exact layout names: a step value that ends its line is redacted (trailing-newline-2026-12-24)", _LXN_StepValue)

_LXN_Links() {
	Opened := []
	Deps := _LEW_Deps([], "open_url", (Url) => (Opened.Push(Url), true))
	Open := (Url) => LayoutEditorWindow_HandleMessage(Map("action", "open_link", "url", Url), Deps)
	AssertTrue(Open("https://a.test/"))
	AssertFalse(Open("https://a.test/`n"), "a Studio link")
	AssertEqual(1, Opened.Length, "the refused link never reaches the browser")
	_LMI_WithPage(_LXN_Homepage)
}
_LXN_Homepage(Dir, Log, Deps) {
	for Row in [["https://mine.test", 1], ["https://mine.test`n", 0]] {
		LayoutCatalogue_WriteInstalled(Dir, Map("mine", Map("id", "mine", "name", "Mine", "version", "1.0.0",
			"sha256", _LSB_Repeat("a", 64), "homepage", Row[1])))
		AssertEqual(Row[2], LayoutManager_HandleMessage(Map("action", "open_homepage", "id", "mine"), Deps) ? 1 : 0, "homepage #" . A_Index)
	}
}
Test("exact layout names: a link opened in the browser has no final line break (trailing-newline-2026-12-24)", _LXN_Links)

_LXN_RefusesStudio(Field) {
	AssertThrows(() => _LSB_SmallStudio(Map(Field, _LSB_Defaults()["studio"][Field] . "`n")), "the studio " . Field)
}

_LXN_RefusesSource(Field) {
	AssertThrows(() => _LSB_Small(Map(Field, _LSB_Defaults()["source"][Field] . "`n")), "the source " . Field)
}

_LXN_StoredNames() {
	Source := SourceStore_SharedSettings(), Studio := StudioStore_SharedSettings()
	AssertEqual("", SourceStore_Check(Source, Map("filename", "a.toml", "text", "x")))
	AssertEqual("the file name is not a plain lowercase name", SourceStore_Check(Source, Map("filename", "a.toml`n", "text", "x")))
	AssertEqual("the download name is not a plain file name",
		SourceStore_CheckExport(Source, Map("filename", "a.zip`n", "data", "QQ=="), &Bytes))
	AssertTrue(StudioStore_ValidId(Studio, "user_a"))
	AssertFalse(StudioStore_ValidId(Studio, "user_a`n"), "the shared pattern is held to the end of the id")
	for Field in ["corpus_prefix", "setup_stub_file", "file"]
		_LXN_RefusesStudio(Field)
	for Field in ["folder", "nav_file", "compiled_suffix", "compiled_format"]
		_LXN_RefusesSource(Field)
}
Test("exact layout names: a stored file or layout has no final line break (trailing-newline-2026-12-24)", _LXN_StoredNames)
