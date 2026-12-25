; tests/unit/core/ui/windows/test_native_font_sizes.ahk

; ==============================================================================
; MODULE: Native Font Size Tests
; DESCRIPTION:
; How a window's font options follow the « Make text bigger » scale: which
; words are sizes, how they round, and what reaches the control.
; ==============================================================================

#Requires AutoHotkey v2.0

_NFS_Options() {
	for Row in [
		["s10", 100, "s10"], ["s10", 125, "s13"], ["s10.4", 100, "s10"], ["s10.5", 200, "s21"],
		["bold s9 norm s11", 200, "bold s18 norm s22"], ["s10 s10", 110, "s11 s11"], ["bold`ts10", 200, "bold`ts20"],
		["s0", 200, "s1"], ["s0.2", 100, "s1"], ["strike s8", 150, "strike s12"], ["xs10 s10x", 200, "xs10 s10x"],
		["", 200, ""], ["cs10", 200, "cs10"], ["s10 cBlue", 150, "s15 cBlue"]
	]
		AssertEqual(Row[3], Gui_FontOptions(Row[1], Row[2]), "<" . Row[1] . "> at " . Row[2] . " %")
	for Scale in [99, 0, -100, "150", 150.0] {
		Told := "unset"
		try Gui_FontOptions("s10", Scale)
		catch ValueError as Err
			Told := Err.Extra
		AssertEqual(Scale . "", Told . "", "a scale that is no percentage of at least 100 is refused")
	}
	AssertEqual("s" . Round(10 * A11ySystem_TextScalePercent() / 100), Gui_FontOptions("s10"), "the system's scale by default")
}
Test("native fonts: every size of the options is scaled, and nothing else (native-font-sizes)", _NFS_Options)

_NFS_Target() {
	Calls := []
	Target := { SetFont: (This, Arguments*) => Calls.Push(Arguments) }
	Size := "s" . Round(10 * A11ySystem_TextScalePercent() / 100)
	Gui_SetFont(Target, "s10 bold")
	Gui_SetFont(Target, "s10", "Segoe UI")
	AssertEqual(1, Calls[1].Length, "without a face the current one is kept")
	AssertEqual(Size . " bold", Calls[1][1])
	AssertEqual(Size . "|Segoe UI", ArrayJoin(Calls[2], "|"))
}
Test("native fonts: the scaled options reach the control (native-font-sizes)", _NFS_Target)
