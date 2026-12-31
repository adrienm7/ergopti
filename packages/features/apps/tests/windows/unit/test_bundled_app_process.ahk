; tests/unit/apps/test_bundled_app_process.ahk

; ==============================================================================
; MODULE: Bundled App Process (Windows)
; DESCRIPTION:
; The process a row of the Applications menu starts, for real: the driver's own
; command runs the entry script, which shows its dialog and ends. An entry that
; only loads would leave the user with a menu row that does nothing.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; Waits for the first titled window of a process and closes it.
; @returns {Object} title and text, or empty ones when the process ended first.
_ABP_FirstWindow(Pid) {
	Seen := { title: "", text: "" }
	Begin := A_TickCount
	while ProcessExist(Pid) && TickElapsed(Begin) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
		for Hwnd in WinGetList("ahk_pid " . Pid) {
			try {
				Title := WinGetTitle("ahk_id " . Hwnd)
				if Title == "" || !DllCall("IsWindowVisible", "Ptr", Hwnd)
					continue
				Text := WinGetText("ahk_id " . Hwnd)
			} catch TargetError
				continue ; the app closed that window since it was listed
			Seen.title := Title, Seen.text := Text
			try WinClose("ahk_id " . Hwnd)
			return Seen
		}
		Sleep(20) ; host-bound: another process opens its window
	}
	return Seen
}

TestBundledAppProcess_Runs() {
	_ABP_Strings()
	Env := BundledApps_Environment()
	; The tests run beside the driver's folder, not in it.
	Env["entry"] := _BAT_EntryPath("bundled_app_entry.ahk")
	Env["locale"] := "en"
	Command := BundledApps_Command(BUNDLED_APPS[2], Env)
	Missing := TestLongTemp() . "\abp_absent_" . A_TickCount . ".pdf"
	Command["args"].Push("--", Missing)
	Pid := BundledAppsNative_Start(Command["executable"], Command["args"])
	try {
		Seen := _ABP_FirstWindow(Pid)
		AssertEqual(WindowTitle(AppText("apps.encryptor.title_encrypt")), Seen.title, "the app answers in its own window")
		AssertContains(Seen.text, Missing, "about the file it was given")
		ProcessWaitClose(Pid, 20) ; host-bound: the app ends once its message is read
		AssertEqual(0, ProcessExist(Pid), "the process ends with its last file")
	} finally {
		if ProcessExist(Pid)
			ProcessClose(Pid)
	}
}
Test("bundled app process: the menu's command opens the app, which then ends (bundled-apps)",
	TestBundledAppProcess_Runs)

; The bytes of a former container prove no password: the wrong one is found while
; decrypting, a failure the app's own process has no log for. It still answers.
TestBundledAppProcess_WrongPassword() {
	_ABP_Strings()
	Env := BundledApps_Environment()
	Env["entry"] := _BAT_EntryPath("bundled_app_entry.ahk")
	Env["locale"] := "en"
	Command := BundledApps_Command(BUNDLED_APPS[2], Env)
	File := TestLongTemp() . "\abp_former_" . A_TickCount . ".enc"
	_EKF_Put(File, _EKF_LEGACY)
	Command["args"].Push("--", File)
	Pid := BundledAppsNative_Start(Command["executable"], Command["args"])
	try {
		Asked := WindowTitle(AppText("apps.encryptor.title_decrypt")) . " ahk_pid " . Pid
		AssertTrue(WinWait(Asked, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0, "the app asks for the password")
		ControlSetText("wrong", "Edit1", Asked)
		ControlSend("{Enter}", "Edit1", Asked)
		AssertTrue(WinWaitClose(Asked, AppText("apps.encryptor.prompt_password"), TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0)
		Seen := _ABP_FirstWindow(Pid)
		AssertContains(Seen.text, AppText("apps.encryptor.err_decrypt_failed"))
		ProcessWaitClose(Pid, 20) ; host-bound: the app ends once its message is read
		AssertEqual(0, ProcessExist(Pid))
	} finally {
		if ProcessExist(Pid)
			ProcessClose(Pid)
		FileDelete(File)
	}
}
Test("bundled app process: a wrong password is answered by a message (bundled-apps)",
	TestBundledAppProcess_WrongPassword)

_ABP_Strings() {
	global _SharedDir
	if !BundledAppStrings.loaded
		BundledAppStrings_Load(_SharedDir . "\core\i18n\data\locales", "en")
}
