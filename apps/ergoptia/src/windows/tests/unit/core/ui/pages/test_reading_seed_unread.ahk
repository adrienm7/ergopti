; tests/unit/core/ui/pages/test_reading_seed_unread.ahk

; ==============================================================================
; MODULE: The Reading Seed Before The Boot
; DESCRIPTION:
; Before the boot read the reading choices, a page is seeded with the empty
; object without asking the features manifest, which may not be loaded yet
; (reading_seed_unread_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

_readingSeedUnread_Empty() {
	AssertChildReport(["seed", "window.__ergopti_reading={};", "manifest asked", "0"],
		TestReportOfChild("fixtures\core\ui\reading_seed_unread_body.ahk"))
}
Test("reading choices: a page opened before the boot is seeded empty, the manifest unasked (reading-seed-unread)", _readingSeedUnread_Empty)
