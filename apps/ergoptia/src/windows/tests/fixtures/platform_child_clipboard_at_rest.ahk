; tests/fixtures/platform_child_clipboard_at_rest.ahk

; ==============================================================================
; MODULE: Clipboard At Rest Child
; DESCRIPTION:
; Loads the clipboard adapter in a process of its own and tells its first state,
; which the tests of the suite share and change, then publishes a private text
; while Windows refuses its private formats, which are registered only once.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../clipboard/adapters/clipboard.ahk

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -10000)

LoggerError(Area, Message, Args*) => Say(Area . ": " . Format(Message, Args*))
TickElapsed(Started) => A_TickCount - Started

Say(Line) {
	FileAppend(Line . "`n", A_Args[1], "UTF-8-RAW")
}

; Counts the calls of the names given while Body runs, refusing the ones asked.
Watch(Body, Refused := "") {
	Counts := Map("RegisterClipboardFormatW", 0, "SetClipboardData", 0), Addresses := Map()
	Module := DllCall("GetModuleHandleW", "str", "user32", "ptr")
	for Name in Counts
		Addresses[Name] := DllCall("GetProcAddress", "ptr", Module, "astr", Name, "ptr")
	Native := Func.Prototype.GetOwnPropDesc("Call").Call
	Recorder(Self, Args*) {
		for Name, Address in Addresses {
			if Args[1] == Address || Args[1] = "User32\" . Name {
				Counts[Name] += 1
				if Name == Refused
					return 0
			}
		}
		return Native(Self, Args*)
	}
	DllCall.DefineProp("Call", { Call: Recorder })
	try Answer := Body()
	finally DllCall.DeleteProp("Call")
	return Answer . " " . Counts["RegisterClipboardFormatW"] . " " . Counts["SetClipboardData"]
}

Main() {
	Say("paste " . CB_IsPasteTransactionActive() . ", driver paste " . CB_IsDriverPasteActive() . ", debt "
		. (CBClipboardOwner.restore_debt is Integer ? CBClipboardOwner.restore_debt : "one") . ", may exit "
		. CB_PrepareShutdown())
	CB_ExpectOwnedChange()
	Say("unobserved change " . CB_ConsumeOwnedChange())
	Token := CB_TryBeginOwnedTransaction("child")
	Say("token " . (Token > 0) . ", ended " . CB_EndOwnedTransaction(Token))
	Say("refused " . Watch(() => _CB_WriteTransientText("private"), "RegisterClipboardFormatW"))
	Say("made " . Watch(() => _CB_WriteTransientText("private")))
	Say("again " . Watch(() => _CB_WriteTransientText("private")))
}

Main()
Say("done")
ExitApp(0)
