; tests/meta/platform/input/test_textsend_clipall.ahk

; ==============================================================================
; MODULE: TextSend never restores a text-only copy
; DESCRIPTION:
; CB_Restore() gives back text only: an image, a file list or formatted text the
; user had copied would be lost. That every format is saved, and comes back, is
; run by the tests of the paste queue; what is read here is that no path of the
; sender takes the text-only door.
; ==============================================================================

#Requires AutoHotkey v2.0

_TSCA_TextSendUsesRestoreAll() {
	Src := _StripFullLineComments(_DriverFileSource("text_sender.ahk"))
	Assert(InStr(Src, "CB_RestoreOwnedAllEventually(") > 0,
		"the sender must restore through the retrying all-format coordinator")
	Assert(!InStr(Src, "CB_Restore("),
		"the sender must not call CB_Restore(), which gives back text only")
}
Test("text_sender: no path restores a text-only copy (textsend-clip-destroys-nontext)", _TSCA_TextSendUsesRestoreAll)
