; tests/fixtures/core/com_reference_callbacks_body.ahk

; ==============================================================================
; MODULE: COM Reference Callbacks Body
; DESCRIPTION:
; A process at its thread ceiling: threads are nested until AutoHotkey opens no
; more, then COM takes and gives back a reference of each library's handler, as a
; browser or an application does. A lost AddRef frees an object still in use.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn All, Off
#Include ../../../vendor/WebView2.ahk
#Include ../../../vendor/UIA.ahk

global Depth := 0, Nested := CallbackCreate(Nest), Handlers := Map(
	"WebView2", WebView2.Handler((*) => 0),
	"UIA", UIA.CreateEventHandler((*) => 0))

Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
References(Object) => (ObjAddRef(ObjPtr(Object)), ObjRelease(ObjPtr(Object)))

; Every thread the ceiling lets in; the call it refuses returns at once.
Nest() {
	global Depth
	Reached := Depth += 1
	DllCall(Nested, "UInt")
	if Depth == Reached
		for Name, Handler in Handlers
			Say(Name . " at the ceiling", Counted(Handler))
	return 0
}

; The references before, after an AddRef and after its Release.
Counted(Handler) {
	Table := NumGet(Handler.Ptr, 0, "Ptr"), Before := References(Handler)
	DllCall(NumGet(Table, A_PtrSize, "Ptr"), "Ptr", Handler.Ptr, "UInt")
	Taken := References(Handler) - Before
	if Taken > 0
		DllCall(NumGet(Table, 2 * A_PtrSize, "Ptr"), "Ptr", Handler.Ptr, "UInt")
	return Taken . " taken, " . (References(Handler) - Before) . " kept"
}

for Name, Handler in Handlers
	Say(Name . " alone", Counted(Handler))
DllCall(Nested, "UInt")
Say("threads", Depth > 1 && Depth < 64 ? "at the default ceiling" : Depth)
ExitApp(0)
