; tests/fixtures/metrics/reader/studio_format_body.ahk

; ==============================================================================
; MODULE: Studio Saved Read Child
; DESCRIPTION:
; Asks for the saved read's name in a process that never read it: a contract
; that does not give it is refused each time, a good one is read once.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/reader/ngrams.ahk

class KLReadConst {
	static MAX_NGRAM_ROWS := 10
}

global _SharedDir := "D:\shared"
global Named := 0

FSRead(Path) => Called("read", Path)
JsonParse(Text) => Map("schema", 2, "source", "s", "families", [], "codes", [], "final_field", "final", "snapshot", Named)
KLR_CacheDir(Folder) => Folder . "cache\"

Ask() {
	Child.answers["read"] := "{}"
	try return KLR_StudioSnapshotPath("D:\m")
	catch Error as Err
		return RegExReplace(Err.Message, "\w+ Studio ", "Studio ")
}

Case_Name() {
	global Named
	for Value in ["saved.json", Map(), Map("file", "saved.json"), Map("format", "f"), Map("file", "", "format", "f"), Map("file", "saved.json", "format", "")] {
		Named := Value
		Same("The Studio n-gram contract does not name its saved read.", Ask(), "contract " . A_Index)
	}
	Calls()
	Named := Map("file", "saved.json", "format", "f")
	Same("D:\m\cache\saved.json", Ask())
	Same("read D:\shared\metrics\data\studio_ngrams.json", Calls())
	Same("D:\m\cache\saved.json", Ask())
	Same("", Calls(), "the name is read once")
}

Child_RunCases(() => 0, Case_Name)
