; tests/fixtures/platform_child_diag_snapshot.ahk

; ==============================================================================
; MODULE: Diagnostic Snapshot Fixture
; DESCRIPTION:
; Loads the diagnostic snapshot over a registry, monitors and driver globals that
; answer, refuse or do not exist yet, so the boot lines can be read whole.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\snapshot.ahk

global Registry := Map("ProductName", "Windows 10 Pro", "CurrentBuildNumber", "26100", "UBR", 42)

RegRead(Key, Name) {
	global Registry
	if (Key != "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" || !Registry.Has(Name))
		throw OSError(2, "RegRead", Name)
	return Registry[Name]
}
EnvGet(Name) => Name = "USERPROFILE" ? "C:\Users\bob" : ""
MonitorGetCount() => 3
Updater_CurrentVersion() => "1.2.3"
I18nGetLocale() => "fr"
KS_ResolveKeyboardLayout() => Layout
LoggerLogsDir() => "C:\Users\bob\logs"
FSRead(Path) => FileRead(Path, "UTF-8")
Logged(Level, Module, Template, Args*) => Out(RegExReplace(Level . " " . Module . " " . Format(Template, Args*), " elevated=\w+"))
LoggerWarn(Args*) => Logged("warn", Args*)
LoggerDebug(Args*) => Logged("debug", Args*)
LoggerInfo(Args*) => Logged("info", Args*)
global Layout := -0x3F7FBF4, BUNDLE_COMMIT := "0123456789abcdef0123456789abcdef01234567"

; ==== Collection Identity ====

global _SharedDir := "shared", _LLM_NavEventOwnerStarted := false, _LLM_NavEventOwnerQuarantined := false
t(Key) => "[" . Key . "]"
FSReadStrict(Path) => Path
JsonParse(Text) => Text
HealthCheck_RedactionContext() => 0
Redact_Apply(Text, Rules, Context) => Text
PLC_CurrentProcessIdentity() => Map("pid", 1, "created_filetime", 2)
class HookDispatcher {
	static _started := false
}

Identity() {
	global BUNDLE_COMMIT
	Tell() {
		try {
			Fields := DiagSnapshot_CollectionIdentity()
			Out("compiled=" . Fields["compiled"] . " source=" . Fields["source_sha"])
		} catch as Err
			Out(Type(Err) . " " . Err.Message)
	}
	Out(SubStr(DiagSnapshot_EarlyLine(), 1, 46))
	BUNDLE_COMMIT := StrUpper(BUNDLE_COMMIT), Tell()
	BUNDLE_COMMIT := "0123", Tell()
	BUNDLE_COMMIT := unset, Tell()
}

Os() {
	global Registry
	Tell() => (Info := DiagSnapshot_OsInfo(), Out(Info["os"] . " / " . StrReplace(Info["os_version"], A_OSVersion, "<own>")))
	Tell()
	Registry.Delete("UBR"), Tell()
	Registry.Delete("CurrentBuildNumber"), Tell()
}

Known() {
	global _ConfigDir := "C:\Users\bob\cfg", LOGGER_MIN_LEVEL := "INFO", Features := Map("a", 1, "b", 0), DriverPid := 77
	Values := DiagSnapshot_Collect(12)
	for Name in DiagSnapshot_Fields()
		if (Name != "elevated")
			Out(Name . "=" . Values[Name])
	Out(RegExReplace(DiagSnapshot_EarlyLine(), " elevated=\w+"))
	Out(RegExReplace(DiagSnapshot_Emit(5), " elevated=\w+"))
}

Early() {
	global Layout := 0
	Values := DiagSnapshot_Collect("")
	for Name in ["keyboard_layout", "config_dir", ConfigLeaf.LOG_LEVEL]
		Out(Name . "=<" . Values[Name] . ">")
	Out("features " . Values.Has("features_enabled"))
	Out(SubStr(DiagSnapshot_EarlyLine(), 1, 31))
}

Commit() {
	global BUNDLE_COMMIT
	Out(DiagSnapshot_ResolveCommit(A_WinDir)["source"])
	BUNDLE_COMMIT := "short"
	Out(DiagSnapshot_ResolveCommit(A_WinDir)["source"])
	BUNDLE_COMMIT := unset
	Out(DiagSnapshot_ResolveCommit(A_WinDir)["source"])
}

ChildMain(Map("os", Os, "known", Known, "early", Early, "commit", Commit, "identity", Identity))
