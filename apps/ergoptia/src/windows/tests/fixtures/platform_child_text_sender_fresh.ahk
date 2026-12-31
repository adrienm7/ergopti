; tests/fixtures/platform_child_text_sender_fresh.ahk

; ==============================================================================
; MODULE: Fresh Text Sender Fixture
; DESCRIPTION:
; Loads text_sender.ahk alone: how many pastes a driver that just started counts,
; which numbers the first one in the diagnostic records.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\input\text_sender.ahk


; What an output primitive asked of AutoHotkey, with the send mode of that moment.
SendText(Text) => Out("SendText " . Text)
Send(Keys) => Out("Send " . Keys . " in " . A_SendMode . " mode")
SendEvent(Keys) => Out("SendEvent " . Keys)
GetKeyState(Name, Mode := "") => (Out("GetKeyState " . Name), 1)
InputHook.DefineProp("Call", { Call: (Kind, Options) => (Out("InputHook " . Options), "a hook") })

Primitives() {
	SendMode("Event")
	_AHK_SendText.Call("a")
	_AHK_SendBatch.Call("{b}")
	_AHK_SendBatch.Call("{b}{d}")
	Out("mode " . A_SendMode)
	_AHK_SendEvent.Call("{c}")
	Out("factory " . _AHK_InputHookFactory.Call("L1 I1"))
	Out("down " . _TextSenderKeyIsDown.Call("LShift"))
}

; The hotstring layer owns the foreground application: without it only the length counts.
Alone() {
	Out("host " . _TextSenderHostTakesTextByPaste())
	for Text in ["short", "a`nb", Format("{:0" . TEXT_CLIPBOARD_THRESHOLD . "}", 0), Format("{:0" . TEXT_CLIPBOARD_THRESHOLD + 1 . "}", 0)]
		Out("pastes " . _TextSenderPastesText(Text))
}

ChildMain(Map("fresh", () => Out("pastes " . _TEXT_CLIPBOARD_GENERATION), "primitives", Primitives, "alone", Alone))
