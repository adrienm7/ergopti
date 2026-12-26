; tests/support/updater/native_rules.ahk

; ==============================================================================
; MODULE: Native Call Rules
; DESCRIPTION:
; Lets a test answer some of the system's calls itself, such as a close Windows
; refuses or a file it says is about to go away. Every other call stays the real
; one, so the files and their handles are real too.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Fn while Rule(Name, Arguments) sees each native call first. Name is the
; function without its library; an Integer it returns is the call's answer.
; @param Rule {Func}
; @param Fn {Func}
; @returns {Any} What Fn returned.
NativeRules_With(Rule, Fn) {
	Native := Func.Prototype.Call
	Answer(This, Arguments*) {
		Result := Rule.Call(NativeRules_Name(Arguments[1]), Arguments)
		if Result is Integer
			return Result
		return Native.Call(This, Arguments*)
	}
	DllCall.DefineProp("Call", {Call: Answer})
	try return Fn.Call()
	finally DllCall.DeleteProp("Call")
}

; The name of a native function: the interpreter has already replaced the names
; written in the source by the address of each function.
NativeRules_Name(Target) {
	static Names := 0
	if Target is String
		return RegExReplace(Target, "^.*\\")
	if !IsObject(Names) {
		Names := Map()
		for Library, Functions in Map("kernel32", ["CreateFileW", "CreateDirectoryW", "CloseHandle",
			"GetFileInformationByHandle", "GetFileInformationByHandleEx", "SetFileInformationByHandle"], "ole32", ["CoCreateGuid"]) {
			Module := Func.Prototype.Call.Call(DllCall, "LoadLibraryW", "Str", Library, "Ptr")
			for Name in Functions
				Names[Func.Prototype.Call.Call(DllCall, "GetProcAddress", "Ptr", Module, "AStr", Name, "Ptr")] := Name
		}
	}
	return Names.Get(Target, "")
}

; A rule refusing the call Name the Nth time it is made, with a Windows error.
NativeRules_Refuse(Name, Nth := 1, ErrorCode := 5, Answer := 0) {
	Count := 0
	Rule(Called, Arguments) {
		if Called != Name || ++Count != Nth
			return ""
		A_LastError := ErrorCode
		return Answer
	}
	return Rule
}

; Whether a native handle is still open.
NativeRules_Open(Handle) => Handle != 0 && DllCall("GetHandleInformation", "Ptr", Handle, "UInt*", 0, "Int") != 0
