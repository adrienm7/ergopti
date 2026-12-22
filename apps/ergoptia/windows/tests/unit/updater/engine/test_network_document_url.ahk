; tests/unit/updater/engine/test_network_document_url.ahk

; ==============================================================================
; MODULE: Network Document Page
; DESCRIPTION:
; Replays _shared/updater/data/network_document_vectors.json against the AHK
; port: the page Configuration > Network opens, on the installed version's tag.
; The Lua drivers replay the same file.
; ==============================================================================

#Requires AutoHotkey v2.0

_TND_Url() {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\updater\data\network_document_vectors.json", "UTF-8"))["document_url"]
	AssertTrue(Vectors.Length >= 5, "the shared vectors must load")
	Root := RegExReplace(Updater_ReleasesPageUrl(), "/releases$")
	for Vector in Vectors {
		Url := Updater_NetworkDocumentUrl(Vector["identity"])
		Expected := StrReplace(StrReplace(Vector["expected"], "{root}", Root), "{docs}", RepoPaths.Ids["docs"])
		AssertEqual(Expected, Url, Vector["id"])
		AssertTrue(_Updater_IsAllowedManualUrl(Url), Vector["id"] . " may be opened")
	}
}
Test("updater: the network document opens on the installed version's tag (network-document-url)", _TND_Url)
