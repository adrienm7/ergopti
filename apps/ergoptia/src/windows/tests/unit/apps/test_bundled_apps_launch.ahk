; tests/unit/apps/test_bundled_apps_launch.ahk

; ==============================================================================
; MODULE: Bundled App Launch Tests
; DESCRIPTION:
; What one click on an Applications row leaves behind: the Send To drop target
; with its command, and a log that says the app opened.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Launch =======
; =========================
; =========================

_BAL_Launch() {
	Env := Map("compiled", false, "script_path", "C:\E\Ergoptia.ahk", "ahk_path", "C:\AHK\AutoHotkey64.exe",
		"entry", "C:\E\bundled_app_entry.ahk", "locales_dir", "C:\S\data\locales", "locale", "fr")
	Shortcuts := []
	Lines := _OBLOG_Capture(() => BundledApps_Launch(BUNDLED_APPS[2], Env, (*) => 0,
		(Path, Fields) => Shortcuts.Push(Fields)))
	AssertEqual("C:\AHK\AutoHotkey64.exe", Shortcuts[1]["target"], "the drop target starts the interpreter")
	AssertEqual(1, _OBLOG_Count(Lines, "Bundled app 'Encryptor' opened."), "the opening is confirmed in the log")
}
Test("bundled apps: a launch writes a runnable drop target and logs that the app opened", _BAL_Launch)
