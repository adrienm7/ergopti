; tests/unit/keyboard/engine/keys/key_file_support.ahk

; ==============================================================================
; MODULE: A Key File Pressed In A Child Script
; DESCRIPTION:
; Runs the hotkeys of one key file (keyboard/engine/keys/*.ahk) without hooking a
; keyboard. The child script holds the file as it stands, each hotkey it creates
; recorded with its code and its criterion, beside the recorders
; of fixtures/keyboard/key_file_world.ahk. A press then picks the variant
; AutoHotkey would fire and answers what the key did.
;
; FEATURES & RATIONALE:
; 1. A case is data: a setup, the presses, the expected trace. The world file
;    documents the vocabulary of the setup and of the trace.
; 2. One child judges all the cases of a test, so a case costs no process.
; 3. Nothing is kept between two calls: each call runs the file as it is then.
; ==============================================================================

#Requires AutoHotkey v2.0

; Calls the file's own functions that create its hotkeys, which the recorders list.
; @param Source {String} Text of the key file.
; @returns {String} The same code, a key remapped to another one played as one step.
_KFS_Unhook(Source) {
	Out := RegExReplace(Source, '\(SetKeyDelay\(-1\), Send\("\{Blind\}\{(\w+) \w+\}"\)\)', "KeyFileRemap('$1')")
	Calls := "", Position := 1, Count := 0
	while Position := RegExMatch(Out, "m)^(\w+Hotkeys)\(\) \{$", &Creator, Position)
		Calls .= Creator[1] . "()`n", Position += Creator.Len, Count += 1
	AssertTrue(Count > 0 || !InStr(Source, "CreatedHotkeys("), "a key file with hotkeys creates them in a function")
	return Out . "`n" . Calls
}

; Puts the generated files a source includes in its place, so that their hotkeys
; are turned into functions too.
_KFS_Generated(Source) {
	while RegExMatch(Source, "m`n)^#Include %A_LineFile%(?:\\\.\.)+\\_generated\\(\w+\.ahk)$", &Include)
		Source := StrReplace(Source, Include[0], FileRead(_DriverDir . "\_generated\" . Include[1], "UTF-8"))
	return Source
}

; The common recorders, less those of the functions the key file itself defines.
_KFS_World(Source) {
	World := FileRead(A_ScriptDir . "\fixtures\keyboard\key_file_world.ahk", "UTF-8"), Position := 1
	while Position := RegExMatch(World, "m`n)^(\w+)\(.*\) => .*$", &Recorder, Position) {
		if RegExMatch(Source, "m`n)^" . Recorder[1] . "\(")
			World := StrReplace(World, Recorder[0], "")
		else
			Position += Recorder.Len
	}
	return World
}

; Keeps the functions of a file that create its hotkeys: a whole module loads
; collaborators no key needs. A file included by its full path stays: none is
; written in a shipped source, so it belongs to the tool that measures it.
KeyFileOnlyHotkeys(Source) {
	Kept := "", Creating := false
	Loop Parse, Source, "`n", "`r" {
		if RegExMatch(A_LoopField, "^\w+Hotkeys\(\) \{$")
			Creating := true
		if Creating || RegExMatch(A_LoopField, "^#Include [A-Za-z]:")
			Kept .= A_LoopField . "`n"
		if (A_LoopField == "}")
			Creating := false
	}
	return Kept
}

; Presses the keys of each case in a child script holding one key file.
; @param Symbol {String} A function only that key file defines. For a file that
;   defines none, a function of a file beside it, then its name
;   (« NavLayer_BuildTable/nav_layer.ahk »).
; @param Cases {Array} Arrays holding a case's name, setup, presses and trace.
; @param Extra {String} Another file of fixtures/keyboard, for what only this key calls.
; @param Keep {Func} Keep(Source) gives the part of the file to run; the whole by default.
KeyFileExpect(Symbol, Cases, Extra := "", Keep := 0) {
	Traces := KeyFileRun(Symbol, Cases, Extra, Keep)
	Wrong := ""
	for Index, Row in Cases
		if !(Traces[Index] == Row[4])
			Wrong .= " | « " . Row[1] . " »: expected <" . Row[4] . ">, got <" . Traces[Index] . ">"
	AssertEqual("", Wrong, "the key must do what each case names")
}

_KFS_Complete(State, Code, Output, ErrorText) {
	State.Calls += 1, State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
}

; @returns {Array} The trace of each case, in order.
KeyFileRun(Symbol, Cases, Extra := "", Keep := 0) {
	Owner := StrSplit(Symbol, "/")
	KeyFile := _DriverProductionFileForSymbol(Owner[1])
	if (Owner.Length > 1)
		KeyFile .= "\..\" . Owner[2]
	Source := _KFS_Generated(FileRead(KeyFile, "UTF-8"))
	if Keep
		Source := Keep.Call(Source)
	Directory := A_Temp . "\key_file_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Lines := ""
	for Row in Cases
		Lines .= Row[2] . "`t" . Row[3] . "`n"
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
		. _KFS_World(Source) . "`n"
		. (Extra == "" ? "" : "#Include " . A_ScriptDir . "\fixtures\keyboard\" . Extra . "`n")
		. _KFS_Unhook(Source)
		. "`nKeyFilePlay(A_Args[1])`n"
	State := {Calls: 0, Code: -1, Output: "", ErrorText: ""}, Handle := 0
	DirCreate(Directory)
	try {
		FileAppend(Code, Directory . "\key.ahk", "UTF-8")
		FileAppend(Lines, Directory . "\cases.txt", "UTF-8-RAW")
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut=UTF-8", Directory . "\key.ahk", Directory . "\cases.txt"], _KFS_Complete.Bind(State))
		AssertTrue(Handle.start(), "the key child must start")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10) ; host-bound: poll interval while the child process runs
		}
	} finally {
		if IsObject(Handle)
			Handle.terminate()
		DirDelete(Directory, true)
	}
	AssertEqual("0", State.Code . State.ErrorText, "the key child must run: " . State.Output)
	Traces := StrSplit(RTrim(State.Output, "`r`n"), "`n", "`r")
	AssertEqual(Cases.Length, Traces.Length, "each case must leave one trace: " . State.Output)
	return Traces
}
