; tests/unit/core/fs/edges/test_owned_publication_detail.ahk

; ==============================================================================
; MODULE: Detail Of A Completed Owned Publication
; DESCRIPTION:
; FSWriteReplaceOwned says why it refused through Detail. A publication that
; completes says nothing there, whatever the variable of its caller held from
; an earlier refusal: a stale reason beside a success misleads the log.
; ==============================================================================

#Requires AutoHotkey v2.0

_TOPD_CompletedSaysNothing() {
	Dir := A_Temp . "\test_owned_publication_detail_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Dir)
	Path := Dir . "\settings.toml"
	try {
		FileAppend("old", Path, "UTF-8-RAW")
		Detail := "an earlier refusal"
		AssertTrue(FSWriteReplaceOwned(Path, "new", ".stage", &Detail), "the publication completes")
		AssertEqual("", Detail, "a completed publication leaves no reason")
		AssertEqual("new", FileRead(Path, "UTF-8-RAW"), "the text is published")
	} finally DirDelete(Dir, true)
}
Test("owned publication: a completed one leaves no reason behind (owned-publication-detail)",
	_TOPD_CompletedSaysNothing)
