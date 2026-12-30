; tests/unit/layouts/engine/keylayout/test_catalogue_install_behaviour.ahk

; ==============================================================================
; MODULE: Catalogue Install And Registry Behavior
; DESCRIPTION:
; When a layout is installed, from the shipped copy or a download, what a
; refusal leaves on disk, and how a local copy is verified before it is read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include catalogue_behaviour_support.ahk





; =====================================
; =====================================
; ======= 1/ Install, uninstall =======
; =====================================
; =====================================

_CRB_OneOperation() {
	_LayoutCatalogueRelease()
	try {
		AssertEqual(0, LayoutCatalogue_Busy())
		AssertTrue(_LayoutCatalogueAcquire("a", "install"))
		AssertFalse(_LayoutCatalogueAcquire("b", "uninstall"), "one operation at a time")
		AssertEqual("a", LayoutCatalogue_Busy()["id"], "the refused one takes nothing")
		AssertEqual("install", LayoutCatalogue_Busy()["action"])
		_LayoutCatalogueRelease()
		AssertEqual(0, LayoutCatalogue_Busy())
		AssertTrue(_LayoutCatalogueAcquire("b", "uninstall"))
	} finally _LayoutCatalogueRelease()
}
Test("layout catalogue behavior: the operation slot holds one layout", _CRB_OneOperation)

_CRB_InstallLocal(Dir) {
	Text := "<keyboard/>é", Calls := []
	Install(Entry, Content := "<keyboard/>é") {
		Calls.Length := 0
		LayoutCatalogue_InstallLocal(Entry, Dir, Content, _CRB_Recorder(Calls))
		AssertEqual(1, Calls.Length, "told once")
		return Calls[1]
	}
	Done := Install(_CRB_Entry("composed", Text))
	AssertTrue(Done[1])
	AssertEqual("composer", Done[2]["source"])
	AssertEqual("composed", Done[2]["entry"]["id"])
	AssertEqual(Text, _CRB_Read(Dir . "composed.keylayout"))
	AssertEqual("1.0", LayoutCatalogue_ReadInstalled(Dir)["composed"]["version"])
	AssertEqual(0, LayoutCatalogue_Busy(), "the slot is free again")
	Stored := LayoutRegistry_ReadLocal("composed", Dir)
	AssertEqual(Text, Stored["Text"])
	AssertEqual("composed", Stored["Entry"]["id"])
	for Broken in [0, Map(), _CRB_Entry("Bad")]
		AssertEqual("unknown_layout", Install(Broken)[2])
	Refused := Install(_CRB_Entry("other", Text), Text . "x")
	AssertFalse(Refused[1])
	AssertEqual("invalid", Refused[2])
	AssertFalse(FileExist(Dir . "other.keylayout"), "a file its entry does not describe is not written")
	AssertEqual(0, LayoutCatalogue_Busy())
	_LayoutCatalogueAcquire("a", "install")
	AssertEqual("busy", Install(_CRB_Entry("other", Text))[2])
	AssertEqual("a", LayoutCatalogue_Busy()["id"], "a refusal frees no other operation")
	_LayoutCatalogueRelease()
	_CRB_Write(Dir . "installed.json", "{")
	AssertEqual("record_failed", Install(_CRB_Entry("other", Text))[2])
	AssertFalse(FileExist(Dir . "other.keylayout"), "nothing is written under a damaged record")
	AssertEqual(0, LayoutCatalogue_Busy())
}
Test("layout catalogue behavior: a composed layout is verified, copied and recorded", () => _CRB_WithDir(_CRB_InstallLocal))

_CRB_Uninstall(Dir) {
	LayoutCatalogue_WriteInstalled(Dir, Map("a", _CRB_Entry("a"), "b", _CRB_Entry("b")))
	_CRB_Write(Dir . "a.keylayout", "x"), _CRB_Write(Dir . "c.keylayout", "x")
	for Id in ["c", "Bad"]
		AssertEqual("not_installed", LayoutCatalogue_Uninstall(Id, Dir)["code"], Id)
	AssertTrue(FileExist(Dir . "c.keylayout"), "an unrecorded file is not ours")
	_LayoutCatalogueAcquire("b", "install")
	Busy := LayoutCatalogue_Uninstall("a", Dir)
	AssertFalse(Busy["ok"])
	AssertEqual("busy", Busy["code"])
	AssertTrue(FileExist(Dir . "a.keylayout"))
	AssertEqual("b", LayoutCatalogue_Busy()["id"])
	_LayoutCatalogueRelease()
	AssertTrue(LayoutCatalogue_Uninstall("a", Dir)["ok"])
	AssertFalse(FileExist(Dir . "a.keylayout"))
	Left := LayoutCatalogue_ReadInstalled(Dir)
	AssertTrue(Left.Has("b") && Left.Count == 1, "only its own row goes")
	AssertEqual(0, LayoutCatalogue_Busy())
	DirCreate(Dir . "b.keylayout")
	Kept := LayoutCatalogue_Uninstall("b", Dir)
	AssertFalse(Kept["ok"])
	AssertEqual("write_failed", Kept["code"], "a copy that cannot be deleted")
	AssertTrue(LayoutCatalogue_ReadInstalled(Dir).Has("b"), "keeps its row")
	AssertEqual(0, LayoutCatalogue_Busy())
	_CRB_Write(Dir . "installed.json", "{")
	Damaged := LayoutCatalogue_Uninstall("b", Dir)
	AssertFalse(Damaged["ok"])
	AssertEqual("record_failed", Damaged["code"])
}
Test("layout catalogue behavior: uninstalling removes the copy, then its row", () => _CRB_WithDir(_CRB_Uninstall))

_CRB_InstallDecisions(Dir) {
	Calls := []
	Decide(Outcome) {
		Calls.Length := 0
		_LayoutCatalogueOnInstallIndex("a", Dir, 0, 0, "", _CRB_Recorder(Calls), Outcome)
		AssertEqual(1, Calls.Length)
		AssertFalse(Calls[1][1])
		return Calls[1]
	}
	NoIndex := Decide(Map("index", 0, "error", Map("code", "offline", "detail", "cable", "kind", "offline")))
	AssertEqual("download_failed", NoIndex[2])
	AssertEqual("cable", NoIndex[3])
	AssertEqual("offline", NoIndex[4])
	AssertEqual("no registry index", Decide(Map("index", 0, "error", 0))[3])
	Unknown := Decide(Map("index", _CRB_Index(_CRB_Entry("b"))))
	AssertEqual("unknown_layout", Unknown[2])
	AssertContains(Unknown[3], "'a'")
	Bare := _CRB_Entry("a"), Bare.Delete("platforms")
	for Entry in [Bare, _CRB_Entry("a", , "platforms", "windows"), _CRB_Entry("a", , "platforms", []),
			_CRB_Entry("a", , "platforms", ["macos", "linux"])]
		AssertEqual("unsupported_platform", Decide(Map("index", _CRB_Index(Entry)))[2], "platforms " . A_Index)
}
Test("layout catalogue behavior: a layout is installed only when listed for Windows", () => _CRB_WithDir(_CRB_InstallDecisions))

_CRB_ShippedCopy(Dir) {
	Text := "<keyboard/>", Entry := _CRB_Entry("a", Text), Shipped := Dir . "shipped\"
	_CRB_Write(Shipped . "a\a.keylayout", Text)
	Install(ShippedEntry) {
		Calls := [], Urls := []
		_LayoutCatalogueOnInstallIndex("a", Dir, _CRB_Serving(Map(LayoutRegistry_RawUrl("a/a.keylayout"), Text), Urls),
			ShippedEntry is Map ? _CRB_Index(ShippedEntry) : 0, Shipped, _CRB_Recorder(Calls), Map("index", _CRB_Index(Entry)))
		AssertEqual(1, Calls.Length)
		return {Call: Calls[1], Urls: Urls}
	}
	Same := Install(_CRB_Entry("a", Text))
	AssertEqual("bundled", Same.Call[2]["source"])
	AssertEqual(0, Same.Urls.Length, "the shipped file is the one the index describes")
	Older := [0, _CRB_Entry("b", Text), _CRB_Entry("a", Text, "size", 1), _CRB_Entry("a", Text, "sha256", CryptoSha256("old")),
		_CRB_Entry("a", Text, "file", "a/old.keylayout")]
	for ShippedEntry in Older {
		Result := Install(ShippedEntry)
		AssertTrue(Result.Call[1], "shipped entry " . A_Index)
		AssertEqual("network", Result.Call[2]["source"], "shipped entry " . A_Index)
		AssertEqual(1, Result.Urls.Length)
	}
	_CRB_Write(Shipped . "a\a.keylayout", "<Keyboard/>")
	Damaged := Install(_CRB_Entry("a", Text))
	AssertFalse(Damaged.Call[1])
	AssertEqual("download_failed", Damaged.Call[2])
	AssertContains(Damaged.Call[3], "the shipped copy is damaged")
	AssertEqual(Text, _CRB_Read(Dir . "a.keylayout"), "the installed copy is untouched")
	FileDelete(Shipped . "a\a.keylayout")
	AssertEqual("network", Install(_CRB_Entry("a", Text)).Call[2]["source"], "a shipped file that is gone is downloaded")
}
Test("layout catalogue behavior: the shipped copy stands for a download only when identical", () => _CRB_WithDir(_CRB_ShippedCopy))





; ===========================
; ===========================
; ======= 2/ Registry =======
; ===========================
; ===========================

_CRB_Ids() {
	for Id in ["a", "ergol", "z9_x"]
		AssertTrue(LayoutRegistry_IsValidId(Id), Id)
	for Id in ["", "A", "9a", "_a", "a-b", "a.b", "../a", "aé", 7, 0, Map()]
		AssertFalse(LayoutRegistry_IsValidId(Id), Id is Map ? "a map" : Id)
}
Test("layout registry behavior: an id is a lower-case file name", _CRB_Ids)

_CRB_Folders() {
	AssertEqual("C:\conf\layouts\", LayoutRegistry_LocalDir("C:\conf\"))
	AssertEqual("C:\conf\layout_composer\", LayoutRegistry_ComposerDir("C:\conf\"))
	AssertTrue(FileExist(LayoutRegistry_BundledDir() . "index.json"), "the shipped registry holds its index")
	AssertFalse(InStr(LayoutRegistry_BundledDir(), "/"), "in Windows separators")
	Url := LayoutRegistry_RawUrlIn("static", "a/b.txt")
	AssertTrue(RegExMatch(Url, "^https://raw\.githubusercontent\.com/[^/{}]+/[^/{}]+/[^/{}]+/static/a/b\.txt$"), Url)
	AssertEqual(StrReplace(Url, "static/", RepoPaths.Ids[LayoutRegistry_Settings()["folder_id"]] . "/"), LayoutRegistry_RawUrl("a/b.txt"))
	AssertContains(_CRB_Caught(() => _LayoutRegistryReadJson("none\none.json")).Message, "none\none.json")
	AssertEqual("ValueError", Type(_CRB_Caught(() => _LayoutRegistryReadKeycodes(""))))
	AssertContains(_CRB_Caught(() => _LayoutRegistryReadKeycodes("Z:\none")).Message, "Z:\none\layouts\data\mac_keycodes.json")
}
Test("layout registry behavior: folders and addresses come from the shared settings", _CRB_Folders)

_CRB_Verification() {
	Text := "é", Entry := _CRB_Entry("a", Text)
	AssertEqual(2, Entry["size"])
	AssertEqual(0, _CRB_Caught(() => LayoutRegistry_Verify(Entry, Text)))
	Err := _CRB_AssertRefused("'a' has 3 bytes instead of 2", () => LayoutRegistry_Verify(Entry, "éx"), "another size")
	_CRB_AssertRefused("'a' does not match its registry checksum", () => LayoutRegistry_Verify(Entry, "è"), "the same size")
	Entry.Delete("size")
	AssertEqual(0, _CRB_Caught(() => LayoutRegistry_Verify(Entry, Text)))
	_CRB_AssertRefused("checksum", () => LayoutRegistry_Verify(Entry, "éx"), "without a size")
}
Test("layout registry behavior: a layout is its size in bytes and its checksum", _CRB_Verification)

_CRB_LocalReads(Dir) {
	AssertEqual("ValueError", Type(_CRB_Caught(() => LayoutRegistry_ReadLocal("../a", Dir))))
	AssertEqual("ValueError", Type(_CRB_Caught(() => LayoutRegistry_ReadBundled("../a", Dir))))
	_CRB_AssertRefused("'a' is not installed", () => LayoutRegistry_ReadLocal("a", Dir), "no row")
	LayoutCatalogue_WriteInstalled(Dir, Map("a", _CRB_Entry("a", "text")))
	_CRB_AssertRefused("'a' layout is missing", () => LayoutRegistry_ReadLocal("a", Dir), "no file")
	_CRB_Write(Dir . "a.keylayout", "Text")
	_CRB_AssertRefused("checksum", () => LayoutRegistry_ReadLocal("a", Dir), "an edited file")
	_CRB_AssertRefused("Cannot read", () => _LayoutRegistryReadText(Dir . "none"), "a missing text")
	_CRB_Write(Dir . "index.json", '{"layouts":[{"id":"a","file":"a/a.keylayout","size":4,"sha256":"' . CryptoSha256("text") . '"}]}')
	_CRB_Write(Dir . "a\a.keylayout", "text")
	Read := LayoutRegistry_ReadBundled("a", Dir)
	AssertEqual("text", Read["Text"])
	AssertEqual("a", Read["Entry"]["id"])
	_CRB_Write(Dir . "a\a.keylayout", "tex_")
	_CRB_AssertRefused("checksum", () => LayoutRegistry_ReadBundled("a", Dir), "a damaged shipped file")
	_CRB_Write(Dir . "b.keylayout", "text")
	_CRB_AssertRefused("unexpected path: b.keylayout",
		() => LayoutRegistry_ReadBundled("a", Dir, _CRB_Index(_CRB_Entry("a", "text", "file", "b.keylayout"))), "a file elsewhere")
}
Test("layout registry behavior: a layout is read only where and as recorded", () => _CRB_WithDir(_CRB_LocalReads))
