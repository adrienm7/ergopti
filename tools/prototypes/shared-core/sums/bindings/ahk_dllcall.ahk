; tools/prototypes/shared-core/sums/bindings/ahk_dllcall.ahk

; ==============================================================================
; MODULE: Sums core through DllCall (Windows driver)
; DESCRIPTION:
; Loads ergopti_core.dll once, takes the address of its entry point once (a
; lookup per call costs more than the call: windows-ahk memory,
; project-native-export-lookup-is-not-for-the-keystroke-path), replays
; sum_vectors.json and times one call per key. ahk_wine.cjs runs it behind a
; wrapper that includes the driver's JSON codec first (JsonParse, JSON_NULL).
;
; USAGE: AutoHotkey64.exe ahk_dllcall.ahk <ergopti_core.dll> <sum_vectors.json> <report file>
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon

ABI_VERSION := 1
CAPACITY := 64
NO_RESULT := -1
ROUNDS := 20000

DllPath := A_Args[1]
Report := A_Args[3]
Module := DllCall("LoadLibraryW", "WStr", DllPath, "Ptr")
if !Module
	throw Error("the core did not load: " DllPath)
AbiVersion := DllCall("GetProcAddress", "Ptr", Module, "AStr", "ergopti_core_abi_version", "Ptr")
SumEntry := DllCall("GetProcAddress", "Ptr", Module, "AStr", "ergopti_sum", "Ptr")
if DllCall(AbiVersion, "UInt") != ABI_VERSION
	throw Error("the core speaks another interface")
Out := Buffer(CAPACITY)

; The result of the sum the text ends with, or "" with Found false.
SumOf(Text, Separator, &Found) {
	global SumEntry, Out, CAPACITY, NO_RESULT
	Length := StrPut(Text, "UTF-8") - 1
	Bytes := Buffer(Length + 1)
	StrPut(Text, Bytes, "UTF-8")
	Written := DllCall(SumEntry, "Ptr", Bytes, "UPtr", Length, "UInt", Ord(Separator), "Ptr", Out, "UPtr", CAPACITY, "Int")
	Found := Written != NO_RESULT
	if Written < NO_RESULT
		throw Error("the core refused the call: " Written)
	return Found ? StrGet(Out, Written, "UTF-8") : ""
}

Lines := []
Vectors := JsonParse(FileRead(A_Args[2], "UTF-8"))["vectors"]
Failures := 0
for Vector in Vectors {
	Got := SumOf(Vector["text"], Vector["separator"], &Found)
	Expected := Vector["expected"]
	IsNull := Expected == JSON_NULL
	if (IsNull && Found) || (!IsNull && (!Found || Got !== Expected)) {
		Failures += 1
		Lines.Push("FAIL " Vector["text"] ": got " (Found ? Got : "null"))
	}
}
Lines.Push(Format("ahk-dllcall: {}/{} vectors pass", Vectors.Length - Failures, Vectors.Length))

DllCall("QueryPerformanceFrequency", "Int64*", &Frequency := 0)
DllCall("QueryPerformanceCounter", "Int64*", &Started := 0)
loop ROUNDS
	SumOf("Il reste 100 - 37,5 = ", ",", &Found)
DllCall("QueryPerformanceCounter", "Int64*", &Ended := 0)
Lines.Push(Format("ahk-dllcall: {:.0f} ns per call", (Ended - Started) / Frequency / ROUNDS * 1e9))

Text := ""
for Line in Lines
	Text .= Line "`n"
FileOpen(Report, "w", "UTF-8-RAW").Write(Text)
ExitApp(Failures == 0 ? 0 : 1)
