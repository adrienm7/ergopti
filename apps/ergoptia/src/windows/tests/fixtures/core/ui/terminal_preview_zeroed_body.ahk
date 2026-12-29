; tests/fixtures/core/ui/terminal_preview_zeroed_body.ahk

; ==============================================================================
; MODULE: Zeroed Buffers Of A Terminal Preview
; DESCRIPTION:
; The preview hands the native side a head and a table of units it has zeroed:
; the native side writes only the fields it owns and leaves the reserved bytes
; and flags at the zero the guard requires. A port that does just that must
; give the planned text back. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

global _LLM_NavEventOwnerTerminalRouteOwner := 7
global Seen := Map()
LLM_NavEventOwner_PeekTerminalRoute(Token, Index, Port) => Map("owner", 7, "token", 8, "sequence", 9)
LLM_NavEventOwner_StepTerminalRoute(Snapshot, State) => Map("Output", "ab")
_LLM_NavEventOwnerPortFn(Name, Port) => Port
_LLM_NavEventOwnerNativeRequireOk(Status, What) => Status
_LLM_NavEventOwnerNativeExport(Name) => Name

; Whether every byte of a buffer is zero.
Zeroed(Data) {
	loop Data.Size
		if NumGet(Data, A_Index - 1, "UChar") != 0
			return "dirty"
	return "zeroed"
}

; What a native side that writes only its own fields does.
OwnFields(This, Owner, Token, Sequence, Index, Text, Length, Summary, Units, Capacity) {
	Seen["head"] := Zeroed(Summary), Seen["units"] := Zeroed(Units)
	NumPut("UInt64", Owner, Summary, 0), NumPut("UInt64", Token, Summary, 8)
	NumPut("UInt64", Sequence, Summary, 16), NumPut("UInt64", 11, Summary, 24)
	NumPut("UInt", Length * 2, Summary, 32), NumPut("Int", 1, Summary, 40)
	loop Length * 2 {
		Offset := (A_Index - 1) * 10
		NumPut("UShort", NumGet(Text, ((A_Index - 1) // 2) * 2, "UShort"), Units, Offset + 4)
		NumPut("UChar", 1, Units, Offset + 6)
		if !Mod(A_Index, 2)
			NumPut("UChar", 1, Units, Offset + 7)
	}
	return 0
}

#Include ..\..\..\..\core\ui\adapters\terminal_output_preview.ahk

Report := ""
try {
	Planned := LLM_NavEventOwner_PreviewTerminalOutput(8, 2, "neutral", {Call: OwnFields})
	Letters := ""
	for Unit in Planned["units"]
		Letters .= Chr(Unit["utf16"]) . Unit["key_up"]
	Report .= "preview: " . Planned["unit_count"] . " " . Letters . "`n"
} catch as Err
	Report .= "preview: raised " . Type(Err) . " " . Err.Message . "`n"
Report .= "head: " . Seen.Get("head", "-") . "`n" . "units: " . Seen.Get("units", "-") . "`n"
FileAppend(Report, A_Args[1], "UTF-8")
ExitApp(0)
