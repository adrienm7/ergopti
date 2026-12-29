; tests/unit/platform/system/test_raw_input_hub.ahk

; ==============================================================================
; MODULE: Raw Input Hub Tests
; DESCRIPTION:
; What platform/system/raw_input_hub.ahk registers for its subscribers and
; delivers to them: one registration per collection, the message handlers only
; while somebody listens, one device lookup, removals, pause and failures. The
; native boundary is recorded in a child process
; (fixtures/platform_child_raw_input_hub.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_RIH_Listening(Extra*) {
	Lines := ["register 13 5 8448 own", "listen 0xFF 1", "listen 0xFE 1"]
	Lines.Push(Extra*)
	return Lines
}

_RIH_OneRegistrationPerCollection() {
	Refused := "TypeError A raw input subscriber needs its two callbacks."
	PlatformChildExpect("raw_input_hub.ahk", "subscriptions", Refused, Refused, _RIH_Listening("register 13 4 8448 own",
		"Error ReaderB already reads the digitizer collection 5.", "1", "1", "1",
		"register 13 5 1 0", "1", "1",
		"listen 0xFF 0", "listen 0xFE 0", "register 13 4 1 0",
		"error RawInput The digitizer collection {1} could not be released: {2}. | 4 of 2", "0",
		"register 13 5 8448 own", "OSError", "register 13 5 8448 own", "listen 0xFF 1", "listen 0xFE 1")*)
}
Test("raw input hub: a collection is registered for its first reader and released after its last",
	_RIH_OneRegistrationPerCollection)

_RIH_ReportsReachTheirCollection() {
	Both := ["a input 100", "b input 100"]
	Removed(Handle) => ["removed " . Handle, "a removed " . Handle, "b removed " . Handle, "pen removed " . Handle]
	Lines := _RIH_Listening("register 13 4 8448 own", "---", "deliver 100", "describe 100")
	Lines.Push(Both*)
	Lines.Push("deliver 100")
	Lines.Push(Both*)
	Lines.Push("deliver 200", "describe 200", "pen input 200", "deliver 300", "describe 300")
	Lines.Push(Removed(100)*)
	Lines.Push(Removed(999)*)
	Lines.Push("describe 100")
	Lines.Push(Both*)
	Lines.Push("change", "a removed 200", "b removed 200", "pen removed 200")
	PlatformChildExpect("raw_input_hub.ahk", "delivery", Lines*)
}
Test("raw input hub: a report reaches its collection's readers, a removed device reaches all",
	_RIH_ReportsReachTheirCollection)

_RIH_LeavingFromACallbackSkipsNobody() {
	Lines := _RIH_Listening("describe 100", "listen 0xFF 0", "listen 0xFE 0", "register 13 5 1 0",
		"ReaderA input", "ReaderB input", "ReaderC input")
	Lines.Push("register 13 4 8448 own", "listen 0xFF 1",
		"listen 0xFE 1", "register 13 5 8448 own", "register 13 4 1 0", "listen 0xFF 0", "listen 0xFE 0",
		"register 13 5 1 0", "4ReaderA removed", "4ReaderB removed", "4ReaderC removed", "5ReaderA removed",
		"5ReaderB removed", "5ReaderC removed")
	PlatformChildExpect("raw_input_hub.ahk", "leaving", Lines*)
}
Test("raw input hub: a reader leaving from its callback hides no other reader", _RIH_LeavingFromACallbackSkipsNobody)

_RIH_ARefusingReaderIsLoggedOncePerMessage() {
	Refusal(Message) => "error RawInput A digitizer report was refused: {1}. | " . Message . " of 1"
	PlatformChildExpect("raw_input_hub.ahk", "failures", _RIH_Listening("---", "describe 100", Refusal(""), "b input 100",
		Refusal("first"), "b input 100", "b input 100",
		Refusal("second"), "b input 100", Refusal("first"), "b input 100")*)
}
Test("raw input hub: a failing reader is logged once per message and the others still read",
	_RIH_ARefusingReaderIsLoggedOncePerMessage)

_RIH_MessagesAreReadOnlyWhileRunning() {
	PlatformChildExpect("raw_input_hub.ahk", "messages", _RIH_Listening("---", "read 11", "read 12", "describe 100", "a input 100", "read 14",
		"error RawInput A digitizer report was refused: {1}. | unreadable of 1",
		"listen 0xFF 0", "listen 0xFE 0", "register 13 5 1 0")*)
}
Test("raw input hub: WM_INPUT is read once, not while paused or unsubscribed",
	_RIH_MessagesAreReadOnlyWhileRunning)
