; tests/fixtures/metrics/child_harness.ahk

; ==============================================================================
; MODULE: Child Case Harness
; DESCRIPTION:
; What the child scripts of this folder share: recorded doubles, the assertions
; and the report support/metrics/child_cases.ahk reads.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include journal/child_limit.ahk

class Child {
	; The recorded calls and log lines since they were last taken.
	static calls := []
	static logs := []
	; What a double answers, by name: a value, or a function of its arguments.
	static answers := Map()
}

; Records a call as "name arguments" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (!IsSet(Value) ? "unset" : Child_Spell(Value))
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

Child_Spell(Value) {
	if Value is Float
		return Format("{:g}", Value)
	if Value is Func || Value is Surface
		return Value.Name
	return IsObject(Value) ? Type(Value) : Value
}

; A window that writes down what is asked of it; Fails names the method that throws.
class Surface {
	__New(Name, Hwnd := 0) {
		this.DefineProp("Name", {Value: Name}), this.DefineProp("Hwnd", {Value: Hwnd}), this.DefineProp("Fails", {Value: ""})
	}

	__Call(Name, Params) {
		if Name == this.Fails
			throw Error(Name . " refused")
		return Called(this.Name . "." . Name, Params*)
	}

	__Get(Name, Params) {
		return Child.answers.Get(this.Name . "." . Name, "")
	}

	__Set(Name, Params, Value) {
		Called(this.Name . "." . Name . " :=", Value)
	}
}

LoggerDebug(Tag, Message, Values*) => Child_Log("debug", Tag, Message, Values*)
LoggerInfo(Tag, Message, Values*) => Child_Log("info", Tag, Message, Values*)
LoggerStart(Tag, Message, Values*) => Child_Log("start", Tag, Message, Values*)
LoggerDone(Tag, Message, Values*) => Child_Log("done", Tag, Message, Values*)
LoggerSuccess(Tag, Message, Values*) => Child_Log("success", Tag, Message, Values*)
LoggerWarn(Tag, Message, Values*) => Child_Log("warn", Tag, Message, Values*)
LoggerError(Tag, Message, Values*) => Child_Log("error", Tag, Message, Values*)

Child_Log(Level, Tag, Message, Values*) {
	Child.logs.Push(Level . " " . Tag . " " . Format(Message, Values*))
}

Same(Expected, Actual, Message := "values differ") {
	if Expected !== Actual
		throw Error(Message . ": expected <" . Expected . ">, actual <" . Actual . ">")
}

; The calls since the last time, in order.
Calls() {
	return Child_Take(Child.calls)
}

Logs() {
	return Child_Take(Child.logs)
}

Child_Take(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? ", " : "") . Item
	List.Length := 0
	return Text
}

; Runs Body with Critical on, then off: it must come back as it was each time.
KeepsCritical(Body) {
	for Mode in ["On", "Off"] {
		Critical(Mode)
		Before := A_IsCritical
		Body.Call()
		After := A_IsCritical
		Critical("Off")
		Same(Before, After, "Critical " . Mode)
	}
}

; Runs Body while the script is suspended.
Suspended(Body) {
	Suspend(true)
	try return Body.Call()
	finally Suspend(false)
}

; Runs each case after Reset and writes the report to the file named on the command line.
; A child that a change makes endless must not hold the suite: the case it is in is named.
Child_RunCases(Reset, Cases*) {
	Report := "", Running := ""
	; A body whose native calls are doubles has no such clock: it arms a timer of its own.
	if DllCall.IsBuiltIn && CallbackCreate.IsBuiltIn {
		ChildLimit.end := (*) => (FileAppend(Report . "STOPPED " . Running . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(3))
		ChildLimit.Start()
	}
	for Body in Cases {
		Child.calls := [], Child.logs := [], Child.answers := Map(), Running := Body.Name
		ChildLimit.Step()
		Reset.Call()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
	ExitApp(0)
}
