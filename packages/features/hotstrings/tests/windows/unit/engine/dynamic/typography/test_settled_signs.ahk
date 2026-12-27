; tests/unit/hotstrings/engine/dynamic/typography/test_settled_signs.ahk

; ==============================================================================
; MODULE: Typography, A Sign Is Not Taken Back Late
; DESCRIPTION:
; A sign takes its no-break space provisionally: the next key may give the typed
; text back. When a later key changes nothing, because its place was undone or
; because it stands in code, the sign before it is settled and keeps its space.
; The screens are those of the shared Lua rules and of the browser port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Settled signs =======
; ================================
; ================================

; Types each text of Rows (typed, screen) with the French rules. « _ » stands for the
; no-break space and « ~ » for the narrow one.
_TSS_Types(Rows) {
	Data := _TypographyJson("\hotstrings\data\typography.json")
	for Row in Rows
		AssertExact(Row[2], StrReplace(StrReplace(_TypographyReplay(Data, Row[1], Map()), Chr(0xA0), "_"), Chr(0x202F), "~"), Row[1])
}

; The closing quote is undone, erased with the sign, then both are typed again.
_TSS_UndonePlace() {
	Undo := "⌫⌫⌫⌫"
	_TSS_Types([['"mot !"' . Undo . ' !"a', '«_mot~!"a'], ['"mot!"' . Undo . '!"a', '«_mot~!"a'],
		['"mot ?"' . Undo . ' ?"é', '«_mot~?"é'], ['"mot !"' . Undo . ' !")a', '«_mot~!")a']])
}
Test("typography: a quote left as typed settles the sign before it (typography-settled-signs)", _TSS_UndonePlace)

; The straight quote makes what follows it code, where « takes no space.
_TSS_InCode() {
	_TSS_Types([['mot :"«é', 'mot_:"«é'], ['mot:"«é', 'mot_:"«é'], ['il dit :"«a»', 'il dit_:"«a»']])
}
Test("typography: a mark left as typed in code settles the sign before it (typography-settled-signs)", _TSS_InCode)
