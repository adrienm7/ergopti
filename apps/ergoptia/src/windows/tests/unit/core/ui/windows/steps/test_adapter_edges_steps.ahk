; tests/unit/core/ui/windows/steps/test_adapter_edges_steps.ahk

; ==============================================================================
; MODULE: Small Adapters At Their Edges
; DESCRIPTION:
; What the small adapters of the windows answer before anything was done, when
; Windows says yes and writes nothing, and when somebody comes back in the middle
; of their work (adapter_edges_body.ahk). A line is the answer, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; The lines of a screen that gives Scale real pixels to one of 96 to the inch.
_AdapterEdges_Expected(Scale) {
	Notice := "new +AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound show<Hide AutoSize NoActivate> region 0-0 w300 h60 R"
		. Round(200 * Scale) . "-" . Round(200 * Scale)
	Top := " y" . Round(100 * Scale) . " NoActivate>"
	Cleaned := "0 failed, 0 kept, 0 waiting | read remove unlink"
	return ["scale", Scale . " |",
		"tooltip of a new driver", "0 |",
		"caret nowhere", "0 | caret(Screen)",
		"refinement in the past", "asked | timer(0)",
		"window of nobody", "1 | IsWindow GetWindowThreadProcessId",
		"window of nobody, asked for the first process", "0 | IsWindow GetWindowThreadProcessId",
		"root not found", "1 0 | SHParseDisplayName",
		"path not written", "- | SHGetPathFromIDListW",
		"notice nobody wrote", "- |",
		"notice for no window", "hello | " . Notice . " room 2 show<x1350" . Top,
		"notice for a window half out", "hello | " . Notice . " find(ahk_id 7) room 1 show<x350" . Top,
		"question of a stranger", "asked | new -MinimizeBox show<>",
		"profile whose receipt is there", "raised Private browser profile destination already exists. | CoCreateGuid StringFromGUID2",
		"profile cleaned again meanwhile", Cleaned,
		"profile asked again meanwhile", Cleaned,
		"profile deleted", "deleted | read remove unlink",
		"profile receipted by another", "raised Error Private browser profile retirement receipt is invalid. | read",
		"profile that is a link", "raised Error Private browser profile must not be a reparse point. | read",
		"receipt swept", "0 kept | read unlink",
		"receipt that is a link", "1 kept |"]
}

_AdapterEdges_All() {
	AssertChildReport(_AdapterEdges_Expected(A_ScreenDPI / 96), TestReportOfChild("fixtures\core\ui\adapter_edges_body.ahk"))
}
Test("small adapters: nothing done, nothing written, and somebody back meanwhile (adapter-edges-steps)", _AdapterEdges_All)

; The scale of a new process can be chosen on the disposable desktop of Wine alone: a
; real PC keeps the setting of its user, and shows its own scale in the test above.
_AdapterEdges_Magnified() {
	Desktop := "HKCU\Control Panel\Desktop"
	if !DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandleW", "Str", "ntdll", "Ptr"), "AStr", "wine_get_version", "Ptr")
		TestNotExecuted("The scale of this PC is the choice of its user; the test above shows it.")
	Saved := RegRead(Desktop, "LogPixels", "")
	RegWrite(120, "REG_DWORD", Desktop, "LogPixels")
	try Report := TestReportOfChild("fixtures\core\ui\adapter_edges_body.ahk")
	finally Saved == "" ? RegDelete(Desktop, "LogPixels") : RegWrite(Saved, "REG_DWORD", Desktop, "LogPixels")
	AssertChildReport(_AdapterEdges_Expected(1.25), Report)
}
Test("small adapters: a notice grows with the screen (adapter-edges-steps)", _AdapterEdges_Magnified)
