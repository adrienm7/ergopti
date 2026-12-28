; tests/fixtures/platform_child_accessibility_signatures.ahk

; ==============================================================================
; MODULE: System Accessibility Signature Fixture
; DESCRIPTION:
; Loads accessibility.ahk over recorders that write the native signature of each
; user32, ole32 and annotation call, and what a refused annotation names.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\accessibility.ahk

global State := Map("window", 640, "guid", 0, "spi", 1)

; The odd arguments of a call are the types Windows reads the even ones as.
Types(A) {
	Line := ""
	loop (A.Length + 1) // 2
		Line .= (A_Index > 1 ? "," : "") . A[A_Index * 2 - 1]
	return Line
}

DllCall(Name, A*) {
	global State
	Short := RegExReplace(Name, "^.*\\")
	Out(Short . "(" . Types(A) . ")")
	switch Short {
		case "IsWindow":
			return A[2] == State["window"]
		case "CLSIDFromString":
			return State["guid"]
		case "SystemParametersInfoW":
			return State["spi"]
		default:
			return 0
	}
}

; The annotation service is a COM object no test may create here.
ComObject.DefineProp("Call", {Call: (Self, A*) => (Out("ComObject " . A.Length), "services")})

ComCall(Slot, Services, A*) {
	Out("annotate(" . Types(A) . ") of " . A.Length . " structures " . A[8].Size
		. (A[9] == "Ptr" ? " " . A[10].Size : ""))
}

LoggerWarn(Source, Text, Args*) {
}

Signatures() {
	A11ySystem_HighContrastOn()
	A11ySystem_ScreenReaderOn()
	_A11ySystem_SetScreenReader(true)
	A11ySystem_SysColorHex(23)
	_A11ySystem_SetHwndProp(640, A11Y_PROPID_ACC_NAME, "name")
	_A11ySystem_SetHwndProp(640, A11Y_LIVE_SETTING_PROPERTY, 1)
	A11ySystem_Announce(640, "text")
}

Refuse(Hwnd) {
	try _A11ySystem_SetHwndProp(Hwnd, A11Y_PROPID_ACC_NAME, "name"), Out("accepted")
	catch Error as Err
		Out(Type(Err) . " " . Err.Message . " | " . Err.What . " | " . Err.Extra)
}

Refusals() {
	global State
	Refuse(641)
	State["guid"] := 1
	Refuse(640)
}

; A reader that was off is turned on, and only a written setting is put back.
Held() {
	Holder := A11yUiaAnnouncement(() => false, (On) => Out("write " . On))
	Holder := 0
	Holder := A11yUiaAnnouncement(() => true, (On) => Out("write " . On))
	Holder := 0
	try A11yUiaAnnouncement(() => Refuse(641) . Missing(), (On) => Out("write " . On))
	catch Error
		Out("unread")
}

Missing() {
	throw Error("unreadable")
}

ChildMain(Map("signatures", Signatures, "refusals", Refusals, "held", Held))
