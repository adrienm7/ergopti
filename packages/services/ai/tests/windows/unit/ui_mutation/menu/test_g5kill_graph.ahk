; tests/unit/ai/ui_mutation/menu/test_g5kill_graph.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu_main reduced include graph
; DESCRIPTION:
; What ai/ui/menu/menu_main.ahk does where the suite's own process cannot show
; it: a manifest with a single Windows settings row (the layout is cached for a
; whole process), and a graph that loads no model selector page. The production
; module is loaded into a fresh child process for each.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Child processes ========
; ===================================
; ===================================

; Runs Body in a child that includes the production module, and returns what
; the child wrote: its result, or "error: <message>". The folder is never one a
; stopped run left.
_G5K_Child(Name, Body) {
	Dir := A_Temp . "\ergopti_menu_g5kill_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
		. "_" . Random(1000, 999999) . "_" . Name
	Script := Dir . "\child.ahk", Receipt := Dir . "\receipt.txt"
	DirCreate(Dir)
	try {
		Include := "#Include " . _DriverProductionFileForSymbol("LLM_Menu_BuildSubmenu")
		Harness := '#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n'
			. 'try FileAppend(Run_(), A_Args[1], "UTF-8")`n'
			. 'catch as Err`n`tFileAppend("error: " Err.Message, A_Args[1], "UTF-8")`n'
			. 'ExitApp()`n'
		FileAppend(Harness . Body . "`n" . Include . "`n", Script, "UTF-8")
		Exit := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" "' . Receipt . '"', Dir)
		AssertEqual(0, Exit, "the child ran")
		return FileRead(Receipt, "UTF-8")
	} finally DirDelete(Dir, true)
}

_G5K_SingleRowLayout() {
	Body := "
(
Run_() {
	Out := ""
	for Row in _LLM_MenuLayout_Rows()
		Out .= Row["id"] "=" Row["disabled_when_off"] ";"
	return Out
}
LoggerWarn(Args*) {
}
_MR_IsForAhk(Entry) => true
_MR_Get(Obj, Key, Default := "") => Obj.Has(Key) ? Obj[Key] : Default
_MR_GetMenuDef(Key) => [Map("id", "only", "disabled_when_off", false)]
)"
	AssertEqual("only=0;", _G5K_Child("single", Body), "one declared row is a layout, not a fallback")
}
Test("menu g5kill: a manifest with a single settings row is used as declared", _G5K_SingleRowLayout)

_G5K_NoSelectorPage() {
	Body := "
(
Run_() {
	global _LLM_Menu := Map("backend", "api")
	Rows := _LLM_Menu_EmitRow(Menu(), "llm_model", false)
	return Rows.Length "|" Rows[1]["ready"]
}
_LLM_Menu_FireHealthProbe(Args*) {
}
_LLM_Menu_FireInstalledTagsProbe(Args*) {
}
_LLM_Menu_ModelDisplayText() => "m"
_LLM_Menu_ModelCaptionText() => "m"
_LLM_Menu_IsThinkingModel(Model) => false
LLM_ModelSelectorCaption(Backend, Text) => Text
MenuRenderer_CommandRow(Key, Id, Commands, Getters) => Map("ready", Getters["llm_model_selector_ready"].Call())
)"
	AssertEqual("1|0", _G5K_Child("page", Body),
		"without the selector page the row is built, grayed, and refreshes nothing")
}
Test("menu g5kill: a graph without the selector page draws a grayed button", _G5K_NoSelectorPage)
