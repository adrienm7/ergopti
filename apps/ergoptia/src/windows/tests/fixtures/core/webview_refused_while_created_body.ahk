; tests/fixtures/core/webview_refused_while_created_body.ahk

; ==============================================================================
; MODULE: Browser Refused While It Is Created Body
; DESCRIPTION:
; An environment that refuses a controller as Edge does when the parent window is
; destroyed during the call: the answer comes before the call returns, and messages
; are pumped in between. Says who receives that refusal.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn All, Off
#Include ../../../vendor/Promise.ahk
#Include ../../../vendor/WebView2.ahk

Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
OnError((Err, *) => (Say("nobody listens", Err.Message), 1))

; ICoreWebView2Environment::CreateCoreWebView2Controller, answered with E_ABORT.
Refuse(This, Parent, Handler) {
	DllCall(NumGet(NumGet(Handler, 0, "Ptr"), 3 * A_PtrSize, "Ptr"), "Ptr", Handler, "UInt", 0x80004004, "Ptr", 0, "UInt")
	Sleep(100) ; host-bound: the promise's own timer must run before the call returns
	return 0
}

; What stands for the environments lives to the end, and its references are counted by nobody.
Kept := [], Counted := CallbackCreate((*) => 1, "F", 1)
for Method, Slot in Map("CreateCoreWebView2ControllerAsync", 3, "CreateCoreWebView2ControllerWithOptionsAsync", 21) {
	Table := Buffer(32 * A_PtrSize, 0), Face := Buffer(A_PtrSize)
	Kept.Push(Table, Face)
	loop 3
		NumPut("Ptr", Counted, Table, (A_Index - 1) * A_PtrSize)
	NumPut("Ptr", CallbackCreate(Refuse, , 3), Table, Slot * A_PtrSize)
	if Slot == 21
		NumPut("Ptr", CallbackCreate((This, Parent, Options, Handler) => Refuse(This, Parent, Handler), , 4), Table, Slot * A_PtrSize)
	NumPut("Ptr", Table.Ptr, Face)
	Environment := {base: WebView2.Environment.Prototype}
	Environment.DefineProp("Ptr", {Value: Face.Ptr})
	try {
		(Slot == 3 ? Environment.%Method%(0) : Environment.%Method%(0, 0)).await(3000)
		Say("caller " . Slot, "created")
	} catch as Err
		Say("caller " . Slot, "refused " . Format("{:X}", Err.Number & 0xFFFFFFFF))
}
ExitApp(0)
