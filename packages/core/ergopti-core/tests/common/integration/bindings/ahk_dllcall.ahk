; packages/core/ergopti-core/tests/common/integration/bindings/ahk_dllcall.ahk

; ==============================================================================
; MODULE: Sums core through DllCall (Windows driver)
; DESCRIPTION:
; Replays sum_vectors.json through the core's Windows adapter, the one the
; Windows driver includes, and times one call per key. ahk_wine.cjs runs it
; behind a wrapper that includes the driver's JSON codec and the adapter first.
;
; USAGE: AutoHotkey64.exe ahk_dllcall.ahk <ergopti_core.dll> <sum_vectors.json> <report file>
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon

ROUNDS := 20000

Sums := ErgoptiCoreSums(A_Args[1])
Report := A_Args[3]
SumOf(Text, Separator, &Found) => Sums.Sum(Text, Separator, &Found)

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
