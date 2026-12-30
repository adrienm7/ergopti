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
			Out .= Criterion . "(ThisHotkey) {`nreturn " . Open . "`n}`n", Open := ""
		} else if RegExMatch(Line, "^#HotIf(.*)$", &Condition) {
			if (Trim(Condition[1]) == "(")
				Open := "("
			else if (Trim(Condition[1]) == "")
				Criterion := "KeyFileAlways"
			else {
				Count += 1, Criterion := "_KFS_Criterion" . Count
				Out .= Criterion . "(ThisHotkey) {`nreturn " . Condition[1] . "`n}`n"
			}
		} else if RegExMatch(Line, "^(" . Name . ")::\s*(.*)$", &Declared) {
			Body := RegExReplace(Declared[2], "\s+;.*$")
			Remap := RegExMatch(Body, "^[A-Za-z]+$") && Body != "return"
			; AutoHotkey turns a remap into a wildcard pair: a bare hotkey outranks it.
			Pending.Push([(Remap ? "*" : "") . Declared[1], Criterion])
			if (Body == "" || SubStr(Body, 1, 1) == ";")
				continue
			Handler := _KFS_Handler(Pending, &Adds)
			if (Body == "{")
				Out .= Handler . "(ThisHotkey) {`n"
			else if Remap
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

; Keeps the one-line hotkeys of a file and their criteria: a whole module loads
; collaborators no key needs. A file included by its full path stays: none is
; written in a shipped source, so it belongs to the tool that measures it.
KeyFileOnlyHotkeys(Source) {
	Kept := ""
	Loop Parse, Source, "`n", "`r"
		if RegExMatch(A_LoopField, "^(?:#HotIf\b|#Include [A-Za-z]:|[~$*^!+#<>]*[A-Za-z0-9]+::\s*\S)")
			Kept .= A_LoopField . "`n"
	return Kept
}

; Presses the keys of each case in a child script holding one key file.
; @param Symbol {String} A function only that key file defines. For a file that
;   defines none, a function of a file beside it, then its name
;   (« NavLayer_BuildTable/nav_layer.ahk »).
; @param Cases {Array} Arrays holding a case's name, setup, presses and trace.
; @param Extra {String} Another file of fixtures/keyboard, for what only this key calls.
; @param Keep {Func} Keep(Source) gives the part of the file to run; the whole by default.
KeyFileExpect(Symbol, Cases, Extra := "", Keep := (Source) => Source) {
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
KeyFileRun(Symbol, Cases, Extra := "", Keep := (Source) => Source) {
	Owner := StrSplit(Symbol, "/")
	KeyFile := _DriverProductionFileForSymbol(Owner[1])
	if (Owner.Length > 1)
		KeyFile .= "\..\" . Owner[2]
	Source := Keep.Call(_KFS_Generated(FileRead(KeyFile, "UTF-8")))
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
