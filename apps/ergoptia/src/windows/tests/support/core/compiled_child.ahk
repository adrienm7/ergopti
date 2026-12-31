; tests/support/core/compiled_child.ahk

; ==============================================================================
; MODULE: Compiled Child Runner
; DESCRIPTION:
; Runs a script the way a released build runs: embedded in a copy of the
; interpreter, where A_IsCompiled is true. No compiler is needed, the interpreter
; reads its script from the resource a compiler would write.
; ==============================================================================

#Requires AutoHotkey v2.0

; One text from a script and the files it includes, each once, as a compiler writes it.
_CompiledChildText(Path, Included := Map()) {
	loop files, Path
		Path := A_LoopFileFullPath
	if Included.Has(Path)
		return ""
	Included[Path] := true
	Text := FileRead(Path, "UTF-8")
	SplitPath(Path, , &Folder)
	Out := ""
	loop parse, Text, "`n", "`r" {
		if RegExMatch(A_LoopField, "^#Include (?:%A_LineFile%\\\.\.\\)?(.+)$", &Match)
			Out .= _CompiledChildText((Match[1] ~= "^\w:\\" ? "" : Folder . "\") . Match[1], Included)
		else
			Out .= A_LoopField . "`n"
	}
	return Out
}

; Copies the interpreter to Program with Text as its embedded script.
_CompiledChildBuild(Program, Text) {
	static RT_RCDATA := 10, SCRIPT_RESOURCE := 1, LANGUAGE := 0x409
	FileCopy(A_AhkPath, Program)
	Bytes := Buffer(StrPut(Text, "UTF-8"), 0)
	StrPut(Text, Bytes, "UTF-8")
	Update := DllCall("BeginUpdateResourceW", "Str", Program, "Int", false, "Ptr")
	if !Update
		throw OSError(A_LastError, "BeginUpdateResourceW")
	if !DllCall("UpdateResourceW", "Ptr", Update, "Ptr", RT_RCDATA, "Ptr", SCRIPT_RESOURCE, "UShort", LANGUAGE,
			"Ptr", Bytes, "UInt", Bytes.Size - 1, "Int")
		throw OSError(A_LastError, "UpdateResourceW")
	if !DllCall("EndUpdateResourceW", "Ptr", Update, "Int", false, "Int")
		throw OSError(A_LastError, "EndUpdateResourceW")
}

; Runs one scenario of a platform child fixture as a compiled build.
; @param Fixture {String} The part of the fixture's file name after "platform_child_".
; @param Scenario {String} The fixture's scenario.
; @returns {String} The lines the child wrote, without its closing "done".
CompiledChildRun(Fixture, Scenario) {
	Base := A_Temp . "\compiled-child-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . "-" . Random(1000, 9999)
	Program := Base . ".exe", Output := Base . ".txt", Quote := Chr(34), Pid := 0
	try {
		_CompiledChildBuild(Program, _CompiledChildText(A_LineFile . "\..\..\..\fixtures\platform_child_" . Fixture))
		Run(Quote . Program . Quote . " " . Quote . Output . Quote . " " . Scenario, A_Temp, "Hide", &Pid)
		if ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) {
			ProcessClose(Pid)
			throw Error("The compiled scenario " . Scenario . " did not end in time.")
		}
		Text := FileExist(Output) ? FileRead(Output, "UTF-8") : ""
	} finally {
		for Path in [Program, Output]
			if FileExist(Path)
				FileDelete(Path)
	}
	if SubStr(Text, -5) != "done`n"
		throw Error("The compiled scenario " . Scenario . " did not finish: <" . Text . ">")
	return SubStr(Text, 1, -5)
}
