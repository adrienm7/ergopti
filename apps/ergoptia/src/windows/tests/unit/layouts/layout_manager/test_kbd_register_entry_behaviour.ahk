; tests/unit/layouts/layout_manager/test_kbd_register_entry_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Layout Registration Entry Behaviour
; DESCRIPTION:
; How the elevated registration is started again, the uninstall command it
; records, and the entry script run as its own process: an unknown command and
; a staging folder without a request both fail without touching the system.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Starting it again =======
; ====================================
; ====================================

_LKRE_SelfEnv() {
	Env := KbdRegister_SelfEnv()
	AssertEqual(false, !!Env["compiled"])
	AssertEqual(A_AhkPath, Env["executable"], "the source driver runs it with its own AutoHotkey")
	SplitPath(Env["entry"], &Name)
	AssertEqual("kbd_register.ahk", Name)
	AssertTrue(FileExist(Env["entry"]) != "", "the entry is next to the core")
}
Test("layout registration entry: the source driver restarts the entry next to the core", _LKRE_SelfEnv)

_LKRE_UninstallCommand() {
	View := A_RegView
	try {
		Ports := KbdRegister_SystemPorts()
		Command := Ports["uninstall_command"].Call("kbd_sample.dll")
		Env := KbdRegister_SelfEnv()
		AssertEqual('"' . A_AhkPath . '" ', SubStr(Command, 1, StrLen(A_AhkPath) + 3))
		AssertContains(Command, Env["entry"])
		AssertContains(Command, "uninstall")
		AssertContains(Command, "kbd_sample.dll")
	} finally SetRegView(View)
}
Test("layout registration entry: the uninstall entry starts the registration again", _LKRE_UninstallCommand)





; ==============================
; ==============================
; ======= 2/ The process =======
; ==============================
; ==============================

_LKRE_Run(Arguments) {
	Env := KbdRegister_SelfEnv()
	return RunWait('"' . Env["executable"] . '" /ErrorStdOut "' . Env["entry"] . '" ' . Arguments, , "Hide")
}

_LKRE_Process() {
	Directory := A_Temp . "\kbd_entry_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Directory)
	try {
		AssertEqual(1, _LKRE_Run("bogus"), "an unknown command fails")
		AssertEqual(1, _LKRE_Run('bogus install "' . Directory . '"'), "only the invocation flag is skipped")
		AssertEqual("", FileExist(Directory . "\result.json"))
		Flag := KbdRegister_Constant("invocation_flag")
		AssertEqual(1, _LKRE_Run(Flag . ' install "' . Directory . '"'))
		AssertContains(FileRead(Directory . "\result.json", "UTF-8"), '"code":"install_failed"',
			"the flag of the compiled driver is skipped and the refusal reaches the staging folder")
		FileDelete(Directory . "\result.json")
		AssertEqual(1, _LKRE_Run('install "' . Directory . '"'))
		AssertContains(FileRead(Directory . "\result.json", "UTF-8"), '"ok":false')
	} finally DirDelete(Directory, true)
}
Test("layout registration entry: the process runs the command after its invocation flag", _LKRE_Process)
