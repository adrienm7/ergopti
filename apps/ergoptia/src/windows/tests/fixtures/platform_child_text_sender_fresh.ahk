; tests/fixtures/platform_child_text_sender_fresh.ahk

; ==============================================================================
; MODULE: Fresh Text Sender Fixture
; DESCRIPTION:
; Loads text_sender.ahk alone: how many pastes a driver that just started counts,
; which numbers the first one in the diagnostic records.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\input\text_sender.ahk

ChildMain(Map("fresh", () => Out("pastes " . _TEXT_CLIPBOARD_GENERATION)))
