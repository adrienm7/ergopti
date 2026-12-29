; tests/unit/shortcuts/engine/system_native/test_sysa3_inputs.ahk

; ==============================================================================
; MODULE: Window and Explorer answers at their edges (Windows)
; DESCRIPTION:
; What the centering geometry and the Explorer lookups answer for inputs their
; contracts allow: a screen origin that is not a whole number, and a foreground
; window that is not an Explorer folder.
; ==============================================================================

#Requires AutoHotkey v2.0

; A window that exactly fills the free area, or is larger, starts at its origin:
; no slack means no offset, and the result is floored from the origin alone.
_SysA3_CenterWithoutSlack() {
	Area := { X: 0.5, Y: 0.5, W: 100, H: 80 }
	for Size in [[100, 80], [140, 120]] {
		Rect := GestureWindowCentered(Area, Size[1], Size[2])
		AssertEqual(0, Rect.X, "width " . Size[1])
		AssertEqual(0, Rect.Y, "height " . Size[2])
	}
}
Test("window placement: a window with no room to spare stays at the origin (sysa3-inputs)", _SysA3_CenterWithoutSlack)

_SysA3_NotAnExplorerFolder() {
	Fake := _SysActionsFake()
	for Active in ["", { Hwnd: 1, Pid: 2, Class: "Notepad" }]
		AssertEqual("", _GestureSysActiveExplorer(Fake, Active), "no Shell.Application window is named")
	Fake.Active := { Hwnd: 1, Pid: 2, Class: "Progman" }
	Desktop := _GestureSysActiveFolder(Fake)
	AssertEqual(A_Desktop, Desktop.Folder)
	AssertEqual("", Desktop.Window, "the desktop has no folder window to select in")
}
Test("system actions: only an Explorer folder window is ever named (sysa3-inputs)", _SysA3_NotAnExplorerFolder)
