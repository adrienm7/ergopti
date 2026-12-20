; tests/support/core/native_a11y_reader.ahk

; ==============================================================================
; MODULE: Native Accessibility Tree Reader (child process)
; DESCRIPTION:
; Reads native windows of another process through UI Automation, the way a
; screen reader does: Narrator reads UI Automation, NVDA and JAWS read the
; MSAA view of a Win32 control, which UI Automation hands over as its
; LegacyIAccessible pattern. Both are read here for every window handle asked.
;
; Why a child process: a UI Automation or MSAA call from the thread that owns
; the windows waits for that same thread to answer (comctl32 v6 controls answer
; through UI Automation's marshalling), so the test thread hangs; measured
; 2026-12-07, both UIA.ElementFromHandle and AccessibleObjectFromWindow plus
; accName. Out of process, the test thread pumps its messages while it waits
; and answers like any application, and the read is what an assistive
; technology gets.
;
; Protocol, in the folder given as the first argument: this child writes
; "ready" once UI Automation is loaded, then answers each "req-N.txt" (one
; window handle per line, N = 1, 2, …) with "res-N.txt", both published by a
; rename so a name that exists is a complete file. It ends on a "stop" file,
; or when the parent process (second argument) has gone.
; One line per handle, fields separated by tabs: handle, "ok" or the error,
; UIA name, UIA control type, UIA enabled, UIA keyboard focus, UIA keyboard
; focusable, toggle state
; (-1 without the Toggle pattern), selected (-1 without SelectionItem), MSAA
; name, MSAA role, MSAA state. Control characters in names become spaces.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn All, StdOut
; The vendored UIA.ahk shadows globals and reads unset ones on purpose.
#Warn VarUnset, Off
#Warn LocalSameAsGlobal, Off
; Reading must not turn on the system-wide screen reader flag, which other
; programs (and the driver's own preview) read.
global IUIAutomationActivateScreenReader := 0
#Include ../../../vendor/UIA.ahk

if (A_Args.Length != 2 || !DirExist(A_Args[1]) || !IsInteger(A_Args[2])) {
	FileAppend("usage: native_a11y_reader.ahk <folder> <parent pid>`n", "**")
	ExitApp(2)
}
global _NAR_Dir := A_Args[1]
global _NAR_Parent := Integer(A_Args[2])

; Publishes Text as Name in the folder: written aside, then renamed.
_NAR_Publish(Name, Text) {
	Temp := _NAR_Dir . "\" . Name . ".tmp"
	FileAppend(Text, Temp, "UTF-8-RAW")
	FileMove(Temp, _NAR_Dir . "\" . Name)
}

_NAR_Clean(Value) {
	return RegExReplace(String(Value), "[\x00-\x1F]", " ")
}

; One handle's line.
_NAR_Read(Hwnd) {
	static ToggleAvailable := 30041, ToggleState := 30086, SelectionAvailable := 30036, Selected := 30079
	static Focusable := 30009
	try {
		El := UIA.ElementFromHandle(Hwnd, , 0)
		Toggle := El.GetPropertyValue(ToggleAvailable) ? El.GetPropertyValue(ToggleState) : -1
		IsSelected := El.GetPropertyValue(SelectionAvailable) ? (El.GetPropertyValue(Selected) ? 1 : 0) : -1
		Legacy := El.LegacyIAccessiblePattern
		Fields := [Hwnd, "ok", El.Name, El.Type, El.IsEnabled ? 1 : 0, El.HasKeyboardFocus ? 1 : 0,
			El.GetPropertyValue(Focusable) ? 1 : 0, Toggle,
			IsSelected, Legacy.Name, Legacy.Role, Legacy.State]
	} catch Error as Err {
		Fields := [Hwnd, "error: " . Err.Message, "", 0, 0, 0, 0, -1, -1, "", 0, 0]
	}
	Line := ""
	for Field in Fields
		Line .= (A_Index > 1 ? "`t" : "") . _NAR_Clean(Field)
	return Line
}

; A runtime error would wait on a dialog nobody sees: it ends the reader, and
; the parent reports the "error" file it publishes.
_NAR_Fail(Err, *) {
	_NAR_Publish("error", Err.Message . " (line " . Err.Line . ")")
	ExitApp(1)
}
OnError(_NAR_Fail)

; Reading a member of the class is what initialises UI Automation.
global _NAR_Any := UIA.TrueCondition
_NAR_Publish("ready", "ready")
Sequence := 1
loop {
	if FileExist(_NAR_Dir . "\stop") || !ProcessExist(_NAR_Parent)
		ExitApp(0)
	Request := _NAR_Dir . "\req-" . Sequence . ".txt"
	if !FileExist(Request) {
		Sleep(5)
		continue
	}
	; A scanner may hold the request just renamed into place: retry the read.
	Asked := ""
	loop 200 {
		try {
			Asked := FileRead(Request, "UTF-8")
			break
		} catch OSError {
			Sleep(5)
		}
	}
	Answer := ""
	loop parse, Asked, "`n", "`r" {
		if (A_LoopField != "")
			Answer .= _NAR_Read(Integer(A_LoopField)) . "`n"
	}
	_NAR_Publish("res-" . Sequence . ".txt", Answer)
	Sequence += 1
}
