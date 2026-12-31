; tests/unit/core/fs/edges/test_same_texts_and_flushes.ahk

; ==============================================================================
; MODULE: Same Texts, Forced Files
; DESCRIPTION:
; Two small promises of the file adapter: two texts are the same to their last
; character, and a file nobody writes any more reaches the disk as it is.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\scratch_folder.ahk

_TSTF_SameTexts() {
	Lost := (End) => "a" . Chr(0) . End
	for Row in [["", "", true], ["abcd", "abcd", true], ["abcd", "abce", false], ["abcd", "abc", false], ["a", "A", false], ["", "a", false],
		[Lost("bcdef"), Lost("bcdef"), true], [Lost("bcdef"), Lost("bcdeg"), false], ["a", Lost(""), false]] {
		AssertEqual(Row[3], !!FSSameText(Row[1], Row[2]), "row " . A_Index)
		AssertEqual(Row[3], !!FSSameText(Row[2], Row[1]), "row " . A_Index . ", the other way")
	}
}
Test("file system: two texts are the same to their last character (same-texts)", _TSTF_SameTexts)

_TSTF_Flushes(Folder) {
	CoreWriteHex(Folder . "\kept", "6100ff")
	AssertEqual(true, FSFlushPath(Folder . "\kept"))
	AssertEqual("6100ff", CoreFileHex(Folder . "\kept"), "its bytes stay")
	AssertEqual(0, FSFlushPath(Folder . "\none\kept"), "a file that cannot be opened")
	FileDelete(Folder . "\kept")
	AssertEqual("", CoreFolderNames(Folder), "nothing is left open or made")
}
Test("file system: a file is forced to the disk as it is (forced-files)", () => CoreScratchFolder(_TSTF_Flushes))
