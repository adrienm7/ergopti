; tests/unit/layouts/layout_manager/test_kbd_register_arguments_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Registration Arguments Behavior
; DESCRIPTION:
; The elevated entry runs the arguments it is given rather than its own command
; line, and skips the invocation flag in the first place only.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Arguments =======
; ============================
; ============================

; Runs the entry on a list of arguments, from a script whose folder is Directory:
; the entry ends the process, and a relative staging folder is looked up there.
_KRAB_Main(Directory, ArgumentList) {
	SplitPath(KbdRegister_SelfEnv()["entry"], , &Folder)
	Script := Directory . "\given.ahk"
	Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`nOnError((*) => ExitApp(9))`n" . 'LoggerError(Args*) => ""`n'
		. "#Include " . Folder . "\..\..\..\core\text\engine\json.ahk`n"
		. "#Include " . Folder . "\..\..\..\core\crypto\crypto.ahk`n"
		. "#Include " . Folder . "\kbd_register_core.ahk`n"
		. "KbdRegister_Main(" . ArgumentList . ")`n"
	FileAppend(Source, Script, "UTF-8")
	return RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"', Directory, "Hide")
}

_KRAB_Refused(ArgumentList, Staging, Reason) {
	Directory := A_Temp . "\kbd_arguments_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Directory . "\" . Staging)
	try {
		AssertEqual(1, _KRAB_Main(Directory, ArgumentList), "a staging folder without a request fails")
		AssertContains(FileRead(Directory . "\" . Staging . "\result.json", "UTF-8"), '"code":"install_failed"', Reason)
	} finally DirDelete(Directory, true)
}

Test("kbd register arguments: the given arguments replace the command line", () => _KRAB_Refused(
	'["--kbd-register", "install", A_ScriptDir "\staging"]', "staging",
	"the given arguments ran, not the empty command line"))
; A staging folder that happens to be named like the flag is still the folder.
Test("kbd register arguments: a later word equal to the flag is kept", () => _KRAB_Refused(
	'["install", "--kbd-register"]', "--kbd-register", "only the leading flag is skipped"))
