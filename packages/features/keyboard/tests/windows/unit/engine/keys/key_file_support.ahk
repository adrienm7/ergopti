; tests/unit/keyboard/engine/keys/key_file_support.ahk

; ==============================================================================
; MODULE: A Key File Pressed In A Child Script
; DESCRIPTION:
; Runs the static hotkeys of one key file (keyboard/engine/keys/*.ahk) without
; hooking a keyboard. The child script holds the file as it stands, each hotkey
; line turned into a function kept with its #HotIf criterion, beside the recorders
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

; Turns the hotkeys of a source into functions and registrations, in file order.
; @param Source {String} Text of the key file.
; @returns {String} The same code, with no hotkey left in it.
_KFS_Unhook(Source) {
	Name := "[~$*^!+#<>]*[A-Za-z0-9]+(?: & ~?[A-Za-z0-9]+)?(?: [Uu]p)?"
	Out := "", Adds := "", Pending := [], Criterion := "KeyFileAlways", Count := 0, Open := ""
	Loop Parse, Source, "`n", "`r" {
		Line := A_LoopField
		if (Open != "") {
			Open .= "`n" . Line
			if (Line != ")")
				continue
			Count += 1, Criterion := "_KFS_Criterion" . Count
			Out .= Criterion . "() {`nreturn " . Open . "`n}`n", Open := ""
		} else if RegExMatch(Line, "^#HotIf(.*)$", &Condition) {
			if (Trim(Condition[1]) == "(")
				Open := "("
			else if (Trim(Condition[1]) == "")
				Criterion := "KeyFileAlways"
			else {
				Count += 1, Criterion := "_KFS_Criterion" . Count
				Out .= Criterion . "() {`nreturn " . Condition[1] . "`n}`n"
			}
		} else if RegExMatch(Line, "^(" . Name . ")::\s*(.*)$", &Hotkey) {
			Pending.Push([Hotkey[1], Criterion])
			Body := RegExReplace(Hotkey[2], "\s+;.*$")
			if (Body == "" || SubStr(Body, 1, 1) == ";")
				continue
			Handler := _KFS_Handler(Pending, &Adds)
			if (Body == "{")
				Out .= Handler . "(ThisHotkey) {`n"
			else if RegExMatch(Body, "^[A-Za-z]+$") && Body != "return"
				Out .= Handler . "(ThisHotkey) {`nKeyFileRemap('" . Body . "')`n}`n"
			else
				Out .= Handler . "(ThisHotkey) {`n" . Body . "`n}`n"
			Pending := []
		} else if (Line == "{" && Pending.Length > 0) {
			Out .= _KFS_Handler(Pending, &Adds) . "(ThisHotkey) {`n"
			Pending := []
		} else
			Out .= Line . "`n"
	}
	return Out . Adds
}

; Registers the waiting hotkey names to one new handler, whose name it returns.
_KFS_Handler(Pending, &Adds) {
	static Count := 0
	Count += 1
	Handler := "_KFS_Handler" . Count
	for Entry in Pending
		Adds .= "KeyFileVariant('" . Entry[1] . "', " . Entry[2] . ", " . Handler . ")`n"
	return Handler
}

; Presses the keys of each case in a child script holding one key file.
; @param Symbol {String} A function only that key file defines.
; @param Cases {Array} Arrays holding a case's name, setup, presses and trace.
; @param Extra {String} Another file of fixtures/keyboard, for what only this key calls.
KeyFileExpect(Symbol, Cases, Extra := "") {
	Traces := KeyFileRun(Symbol, Cases, Extra)
	Wrong := ""
	for Index, Row in Cases
		if !(Traces[Index] == Row[4])
			Wrong .= "`n« " . Row[1] . " »: expected <" . Row[4] . ">, got <" . Traces[Index] . ">"
	AssertEqual("", Wrong, "the key must do what each case names")
}

_KFS_Complete(State, Code, Output, ErrorText) {
	State.Calls += 1, State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
}

; @returns {Array} The trace of each case, in order.
KeyFileRun(Symbol, Cases, Extra := "") {
	World := A_ScriptDir . "\fixtures\keyboard\key_file_world.ahk"
	Directory := A_Temp . "\key_file_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Lines := ""
	for Row in Cases
		Lines .= Row[2] . "`t" . Row[3] . "`n"
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
		. "#Include " . World . "`n"
		. (Extra == "" ? "" : "#Include " . A_ScriptDir . "\fixtures\keyboard\" . Extra . "`n")
		. StrReplace(_KFS_Unhook(FileRead(_DriverProductionFileForSymbol(Symbol), "UTF-8")), "%A_LineFile%\..\..\..\..\_generated", _DriverDir . "\_generated")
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
