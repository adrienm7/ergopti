; tests/unit/ai/menu/test_ai_graph_start.ahk

; ==============================================================================
; MODULE: AI Graph Start (Windows)
; DESCRIPTION:
; The shared defaults are read before the prediction engine and the menu copy
; them, and the boot profile tells when.
; The graph runs in a private child, with a note in place of each module.
;
; ROOT CAUSE ENCODED:
; A state map filled before the defaults are read starts on nothing, and the
; first prediction runs without its model, its count or its delay.
; ==============================================================================

#Requires AutoHotkey v2.0

; The graph's own text, each module replaced by a note when it holds a landmark.
; Its modules are named from its folder: a file given by a whole path is no module.
_LAGS_Graph() {
	File := _DriverProductionFileForSymbol("AiGraph_IsOff")
	SplitPath(File, , &Folder)
	Text := ""
	for Line in StrSplit(FileRead(File, "UTF-8"), "`n", "`r") {
		if !RegExMatch(Line, "^#Include (?![A-Za-z]:)(.+)$", &Found) {
			Text .= Line . "`n"
			continue
		}
		Module := FileRead(Folder . "\" . Found[1], "UTF-8")
		for Landmark, Note in Map("`nglobal _LLM_Engine :=", "the engine state", "`nglobal _LLM_Menu :=", "the menu state")
			if InStr(Module, Landmark, true)
				Text .= '_LOCH_Note("' . Note . '")`n'
	}
	return Text
}

_LAGS_Order() {
	Folder := A_Temp . "\ai_graph_start_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	FSCreateDirectoryExclusiveStrict(Folder)
	try {
		FileAppend(_LAGS_Graph(), Folder . "\graph.ahk", "UTF-8")
		_LOCH_Verdict("order", Folder . "\graph.ahk", "ai_graph_start_body.ahk")
		AssertTrue(FileExist(Folder . "\graph.ahk") != "", "the child read this copy")
	} finally DirDelete(Folder, true)
}
Test("AI graph: the shared defaults are read before the engine and the menu start", _LAGS_Order)
