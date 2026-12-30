; tests/fixtures/platform_child_raw_input_hub.ahk

; ==============================================================================
; MODULE: Raw Input Hub Fixture
; DESCRIPTION:
; Loads raw_input.ahk and raw_input_hub.ahk over recorders for user32 and the
; message registration, so the hub's own registration and handlers are driven.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\raw_input.ahk
#Include %A_LineFile%\..\..\..\platform\system\raw_input_hub.ahk

global TOUCHPAD_HID := {page_digitizer: 13}
global State := Map("register", 1, "usages", Map(100, 5, 200, 4, 300, 0), "payload", "", "raise", "")
global Handlers := Map()

DllCall(Name, A*) {
	global State
	switch Name {
		case "User32\RegisterRawInputDevices":
			Device := A[2], Hwnd := NumGet(Device, 8, "Ptr")
			Out("register " . NumGet(Device, 0, "UShort") . " " . NumGet(Device, 2, "UShort") . " "
				. NumGet(Device, 4, "UInt") . " " . (Hwnd == A_ScriptHwnd ? "own" : Hwnd))
			return State["register"]
		case "User32\GetRawInputDeviceInfoW":
			Out("describe " . A[2])
			NumPut("UInt", 2, A[6], 4)
			NumPut("UShort", 13, "UShort", State["usages"][A[2]], A[6], 20)
			return 32
	}
	throw Error("Unexpected native call " . Name)
}
OnMessage(Msg, Handler, Count) {
	global Handlers
	Out(Format("listen 0x{:X} {}", Msg, Count))
	Handlers[Msg] := Handler
}
LoggerError(Source, Text, Args*) {
	Line := "error " . Source . " " . Text
	Out(Line . " | " . Args[1] . " of " . Args.Length)
}

class ReaderA {
}
class ReaderB {
}
class ReaderC {
}

; Subscribers of one collection are served in no promised order, so what they
; hear is written sorted.
global Heard := ""
Hear(Line) {
	global Heard
	Heard .= Line . "`n"
}
Flush() {
	global Heard
	for Line in StrSplit(Sort(RTrim(Heard, "`n")), "`n")
		Out(Line)
	Heard := ""
}
Subscriber(Name) => [(Payload) => Hear(Name . " input " . Payload.device), (Handle) => Hear(Name . " removed " . Handle)]
Add(Usage, Reader, Name) {
	Pair := Subscriber(Name)
	RawInputHub.Subscribe(Usage, Reader, Pair[1], Pair[2])
}
Attempt(Fn) {
	try Fn.Call()
	catch Error as Err
		Out(Type(Err) . (Err is OSError ? "" : " " . Err.Message))
}

Subscriptions() {
	global State
	Attempt(() => RawInputHub.Subscribe(5, ReaderA, "", (*) => 0))
	Attempt(() => RawInputHub.Subscribe(5, ReaderA, (*) => 0, ""))
	Add(5, ReaderA, "a")
	Add(5, ReaderB, "b")
	Add(4, ReaderA, "pen")
	Attempt(() => Add(5, ReaderB, "again"))
	Out(RawInputHub.Unsubscribe(9, ReaderA))
	Out(RawInputHub.Unsubscribe(5, ReaderC))
	Out(RawInputHub.Unsubscribe(5, ReaderA))
	Out(RawInputHub.Unsubscribe(5, ReaderB))
	Out(RawInputHub.Unsubscribe(5, ReaderB))
	State["register"] := 0
	A_LastError := 0
	Out(RawInputHub.Unsubscribe(4, ReaderA))
	Attempt(() => Add(5, ReaderA, "refused"))
	State["register"] := 1
	Add(5, ReaderA, "a")
}
Delivery() {
	global State, Handlers
	Add(5, ReaderA, "a")
	Add(5, ReaderB, "b")
	Add(4, ReaderA, "pen")
	Out("---")
	for Device in [100, 100, 200, 300] {
		Out("deliver " . Device)
		RawInputHub.Deliver({device: Device})
		Flush()
	}
	Out("removed 100")
	RawInputHub.Removed(100)
	Flush()
	Out("removed 999")
	RawInputHub.Removed(999)
	Flush()
	RawInputHub.Deliver({device: 100})
	Flush()
	Out("change")
	Handlers[0xFE].Call(1, 100, 0xFE, 0)
	Handlers[0xFE].Call(2, 200, 0xFE, 0)
	Flush()
}
; Every subscriber ends its own subscription from the callback it is in.
Leaving() {
	Join(Usage, Reader, Name, LeaveOnInput) {
		Input(Payload) {
			Hear(Name . " input")
			if LeaveOnInput
				RawInputHub.Unsubscribe(Usage, Reader)
		}
		Removed(Handle) {
			Hear(Name . " removed")
			RawInputHub.Unsubscribe(Usage, Reader)
		}
		RawInputHub.Subscribe(Usage, Reader, Input, Removed)
	}
	for Reader in [ReaderA, ReaderB, ReaderC]
		Join(5, Reader, Reader.Prototype.__Class, true)
	RawInputHub.Deliver({device: 100})
	Flush()
	for Usage in [4, 5] {
		for Reader in [ReaderA, ReaderB, ReaderC]
			Join(Usage, Reader, Usage . Reader.Prototype.__Class, false)
	}
	RawInputHub.Removed(100)
	Flush()
}
Failures() {
	Broken(Message) {
		throw Error(Message)
	}
	Message := ""
	RawInputHub.Subscribe(5, ReaderA, (Payload) => Broken(Message), (*) => 0)
	Add(5, ReaderB, "b")
	Out("---")
	RawInputHub.Deliver({device: 100}), Flush()
	Message := "first"
	RawInputHub.Deliver({device: 100}), Flush()
	RawInputHub.Deliver({device: 100}), Flush()
	Message := "second"
	RawInputHub.Deliver({device: 100}), Flush()
	Message := "first"
	RawInputHub.Deliver({device: 100}), Flush()
}
Messages() {
	global State, Handlers
	RawInputReceiver.Prototype.DefineProp("Read", {Call: Read})
	Read(This, LParam) {
		Out("read " . LParam)
		if State["raise"] != ""
			throw Error(State["raise"])
		return State["payload"]
	}
	Add(5, ReaderA, "a")
	Out("---")
	OnInput := Handlers[0xFF]
	OnInput.Call(0, 11, 0xFF, 0)
	State["payload"] := {device: 100}
	OnInput.Call(0, 12, 0xFF, 0)
	Flush()
	Suspend(true)
	OnInput.Call(0, 13, 0xFF, 0)
	Suspend(false)
	State["raise"] := "unreadable"
	OnInput.Call(0, 14, 0xFF, 0)
	State["raise"] := ""
	RawInputHub.Unsubscribe(5, ReaderA)
	OnInput.Call(0, 15, 0xFF, 0)
}

ChildMain(Map("subscriptions", Subscriptions, "delivery", Delivery, "leaving", Leaving, "failures", Failures,
	"messages", Messages))
