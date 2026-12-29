; tests/fixtures/settings/migration_first_moments_child.ahk

; ==============================================================================
; MODULE: Config Migration First Moments
; DESCRIPTION:
; What a process does the first time it migrates happens once: a private child
; holds the real module beside stand-ins for the files, and reports the cache
; it opens for the registry and the first two stages it publishes through.
; ==============================================================================

#Requires AutoHotkey v2.0
#Warn VarUnset, Off
#Include ..\..\..\settings\engine\migration\migrate.ahk

global _SharedDir := "S:", _MFM_Stages := ""

AppFoldersCacheDir() => "C:\cache\"
FSResolveAbsolutePath(Path) => Path
_FSNativeAdmissionAccepted(Admission) => true
_TOML_InvalidateParseCache(Path) => 0
FSWriteReplaceOwned(Path, Text, Suffix, &Detail, StageFn, BeforeFn, Admission, Replace, &Publication) {
	global _MFM_Stages
	Publication := { renamed: true, durable: true }
	_MFM_Stages .= StrReplace(Suffix, A_ScriptHwnd, "HWND") . " "
	return 1
}
_MFM_Load(Self, Path, CachePath) => Map("current", Path . " " . CachePath)

ConfigRegistryCacheLoad.DefineProp("Call", { Call: _MFM_Load })
Registry := ConfigMigrateShippedRegistry()
_ConfigMigratePublish("C:\x\config.toml", "new", "old")
_ConfigMigratePublish("C:\x\config.toml", "new", "old")
FileAppend("registry: " . Registry["current"] . "`nstages: " . _MFM_Stages . "`n", A_Args[1], "UTF-8")
ExitApp()
