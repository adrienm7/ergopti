; tests/unit/layouts/engine/keylayout/test_layout_extension_behaviour.ahk

; ==============================================================================
; MODULE: Layout Extension Behaviour
; DESCRIPTION:
; The files an extension inventory may name, and the verification of each one
; before any is staged.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include catalogue_behaviour_support.ahk





; =============================
; =============================
; ======= 1/ Extensions =======
; =============================
; =============================

_CRB_File(Path, Text := "x", Folder := "a") => Map("path", Path, "file", Folder . "/" . Path, "size", _CRB_Bytes(Text),
	"sha256", CryptoSha256(Text))

; A layout "a" with an extension "pack": its manifest, keylayout and Files.
_CRB_Extended(Files*) {
	return _CRB_Entry("a", "<keyboard/>", "extension", Map("id", "pack", "sha256", CryptoSha256("pack"),
		"files", [_CRB_File("manifest.toml", "m"), _CRB_File("a.keylayout", "<keyboard/>"), Files*]))
}

_CRB_ExtensionProblems() {
	AssertEqual("", LayoutExtension_Problem(_CRB_Extended()))
	for Path in ["hotstrings/a-b_1.toml", "shortcuts/menu.ahk", "shortcuts/menu.lua", "LICENCE", "READ_ME-2.txt"]
		AssertEqual("", LayoutExtension_Problem(_CRB_Extended(_CRB_File(Path))), Path)
	AssertEqual("", LayoutExtension_Problem(_CRB_Extended(_CRB_File("LICENCE", , "pack"))), "or in the extension's folder")
	for Path in ["hotstrings/A.toml", "hotstrings/../a.toml", "hotstrings/a.txt", "shortcuts/menu.exe", "shortcuts/other.bat",
			"licence", "LICENCE.md", "b.keylayout", "x/manifest.toml", "manifest.toml", ""]
		AssertContains(LayoutExtension_Problem(_CRB_Extended(_CRB_File(Path))), "invalid or duplicate", Path)
	for Row in [["size", -1], ["size", "1"], ["sha256", "abc"], ["sha256", Format("{:U}", CryptoSha256("x"))]] {
		Item := _CRB_File("LICENCE"), Item[Row[1]] := Row[2]
		AssertContains(LayoutExtension_Problem(_CRB_Extended(Item)), "invalid or duplicate", Row[1] . " " . Row[2])
	}
	Empty := _CRB_File("LICENCE"), Empty["size"] := 0
	AssertEqual("", LayoutExtension_Problem(_CRB_Extended(Empty)), "an empty file is a file")
	AssertContains(LayoutExtension_Problem(_CRB_Extended(_CRB_File("LICENCE", , "other"))), "outside its registry folder")
	AssertEqual("invalid layout extension file", LayoutExtension_Problem(_CRB_Extended("LICENCE")))
	for Broken in [0, Map(), _CRB_Entry("Bad")]
		AssertEqual("invalid layout id", LayoutExtension_Problem(Broken))
	for Row in [["id", "Pack"], ["id", ""], ["sha256", "abc"], ["files", 0]] {
		Entry := _CRB_Extended(), Entry["extension"][Row[1]] := Row[2]
		AssertEqual("invalid layout extension inventory", LayoutExtension_Problem(Entry), Row[1])
	}
	AssertEqual("invalid layout extension inventory", LayoutExtension_Problem(_CRB_Entry("a")))
	for Position in [1, 2] {
		Entry := _CRB_Extended(), Entry["extension"]["files"].RemoveAt(Position)
		AssertContains(LayoutExtension_Problem(Entry), "missing its manifest or keylayout")
	}
	Big := _CRB_File("LICENCE")
	Big["size"] := LayoutRegistry_Settings()["max_file_bytes"] - 1 - _CRB_Bytes("<keyboard/>")
	AssertEqual("", LayoutExtension_Problem(_CRB_Extended(Big)), "the files together reach the bound")
	Big["size"] += 1
	AssertContains(LayoutExtension_Problem(_CRB_Extended(Big)), "exceeds the download bound")
}
Test("layout extension behaviour: an inventory names only the files an extension may hold", _CRB_ExtensionProblems)

_CRB_AcquireExtension(Dir) {
	Entry := _CRB_Extended(_CRB_File("hotstrings/h.toml", "é"), _CRB_File("LICENCE", "l"))
	Shipped := Dir . "shipped\", Folder := Dir . "local\"
	DirCreate(Folder)
	_CRB_Write(Shipped . "a\manifest.toml", "m"), _CRB_Write(Shipped . "a\hotstrings\h.toml", "old")
	Urls := [], Calls := []
	Hotstrings := LayoutRegistry_RawUrl("a/hotstrings/h.toml"), Licence := LayoutRegistry_RawUrl("a/LICENCE")
	Served := Map(Hotstrings, "é")
	Acquire(Text := "<keyboard/>") {
		Calls.Length := 0, Urls.Length := 0
		LayoutExtension_Acquire(Entry, Folder, Shipped, _CRB_Serving(Served, Urls), Text, _CRB_Recorder(Calls))
		AssertEqual(1, Calls.Length, "told once")
		return Calls[1]
	}
	Root := Folder . "extensions\a\" . CryptoSha256("pack") . "\"
	Missing := Acquire()
	AssertFalse(Missing[1])
	AssertContains(Missing[2], "Extension download failed: 404")
	AssertEqual(2, Urls.Length, "the shipped manifest is taken, an outdated or missing file is asked for")
	AssertEqual(Hotstrings, Urls[1])
	AssertEqual(Licence, Urls[2])
	AssertFalse(DirExist(Root), "nothing is staged before every file is there")
	Served[Licence] := "L"
	AssertContains(Acquire()[2], "mismatch: LICENCE", "a served file is verified")
	Served[Licence] := "l"
	AssertContains(Acquire("<Keyboard/>")[2], "does not match its inventory")
	AssertEqual(0, Urls.Length, "a wrong layout stops the acquisition")
	AssertTrue(Acquire()[1])
	for Path, Text in Map("manifest.toml", "m", "a.keylayout", "<keyboard/>", "hotstrings\h.toml", "é", "LICENCE", "l")
		AssertEqual(Text, _CRB_Read(Root . "pack\" . Path), Path)
	AssertTrue(Acquire()[1], "the same content is staged again without a change")
	_CRB_Write(Root . "pack\LICENCE", "edited")
	Changed := Acquire()
	AssertFalse(Changed[1])
	AssertContains(Changed[2], "content changed: LICENCE")
	AssertEqual("edited", _CRB_Read(Root . "pack\LICENCE"), "a published generation is never rewritten")
	Entry["extension"]["id"] := "Bad"
	AssertEqual("invalid layout extension inventory", Acquire()[2])
	AssertEqual(0, Urls.Length)
}
Test("layout extension behaviour: every file is verified before one is staged", () => _CRB_WithDir(_CRB_AcquireExtension))

_CRB_ExtensionLateAnswers() {
	Calls := []
	State := Map("finished", false, "position", 2, "done", _CRB_Recorder(Calls))
	Item := _CRB_File("LICENCE")
	_LayoutExtensionDownloaded(State, Item, 1, 0, "", "late", 0)
	AssertEqual(0, Calls.Length, "an answer for an earlier file is ignored")
	_LayoutExtensionDownloaded(State, Item, 2, 0, "", "cable", 0)
	AssertEqual(1, Calls.Length)
	AssertContains(Calls[1][2], "failed: 0 cable")
	_LayoutExtensionDownloaded(State, Item, 2, 0, "", "again", 0)
	_LayoutExtensionFinish(State, true)
	_LayoutExtensionNext(State)
	AssertEqual(1, Calls.Length, "an ended acquisition stays ended")
	AssertEqual(2, State["position"])
}
Test("layout extension behaviour: only the answer awaited counts", _CRB_ExtensionLateAnswers)

_CRB_ExtensionRoots(Dir) {
	AssertEqual(0, LayoutExtension_Roots(Dir).Length)
	LayoutCatalogue_WriteInstalled(Dir, Map("a", _CRB_Extended(), "b", _CRB_Entry("b")))
	Roots := LayoutExtension_Roots(Dir)
	AssertEqual(1, Roots.Length, "a layout without an extension has no root")
	AssertEqual(Dir . "extensions\a\" . CryptoSha256("pack") . "\", Roots[1])
}
Test("layout extension behaviour: only recorded generations are scanned", () => _CRB_WithDir(_CRB_ExtensionRoots))
