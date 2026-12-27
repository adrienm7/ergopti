; tests/unit/hotstrings/engine/expander/test_probe_worker_half_emoji.ahk

; ==============================================================================
; MODULE: UI Automation Probe Worker, A Text Cut In An Emoji
; DESCRIPTION:
; An application may hand over a text that begins or ends in the middle of an
; emoji, one of its two UTF-16 units. The worker's answer is read all the same and
; its text is kept unit for unit.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Half an emoji =======
; ================================
; ================================

; The units of a text, which a message could not show.
_HUE_Units(Text) {
	Units := ""
	loop StrLen(Text)
		Units .= Format("{:04X} ", Ord(SubStr(Text, A_Index, 1)))
	return RTrim(Units)
}

_HUE_Read() {
	High := Chr(0xD83D), Low := Chr(0xDE00)
	for Row in [[High, "D83D"], [Low, "DE00"], ["a" . High, "0061 D83D"], [Low . "a", "DE00 0061"], [High . "`n" . Low, "D83D 000A DE00"], [Low . High, "DE00 D83D"]] {
		Read := UIASW_ParsePayload("ok`n1`n2`n" . Row[1])
		AssertTrue(Read is Map, Row[2] . ": the answer is read")
		AssertExact("ok|1|2|" . Row[2], _HUI_Join([Read["Status"], Read["Hwnd"], Read["Control"], _HUE_Units(Read["Text"])]))
	}
}
Test("probe worker: a selection cut in an emoji is read whole (probe-worker-half-emoji)", _HUE_Read)

_HUE_Refused() {
	Half := Chr(0xD83D)
	for Payload in [Half, Half . "`n1`n2`na", "ok" . Half . "`n1`n2`na", "ok`n1" . Half . "`n2`na", "ok`n1`n" . Half . "`na", "ok`n1`n2" . Half]
		AssertExact("0", UIASW_ParsePayload(Payload) . "", "row " . A_Index)
}
Test("probe worker: half an emoji in place of a field is no answer (probe-worker-half-emoji)", _HUE_Refused)
