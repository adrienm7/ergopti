; tests/fixtures/settings/config_boot_first_load_child.ahk

; ==============================================================================
; MODULE: Config Boot First Registry Load
; DESCRIPTION:
; A process loads the shipped registry once, so its first load can only be
; observed in a process that has done nothing yet. This child runs the real boot
; owner over a private registry folder, and reports one of two first loads:
; « overlap » (another request runs while the first one loads) or « held »
; (another program holds the registry file).
; Arguments: the report file, the private folder, the scenario.
; ==============================================================================

#Requires AutoHotkey v2.0
#Warn VarUnset, Off
#Include ..\..\..\core\text\engine\toml\helpers.ahk
#Include ..\..\..\core\text\engine\toml\config_loader.ahk
#Include ..\..\..\_generated\config_keys.ahk
#Include ..\..\..\core\crypto\crypto.ahk
#Include ..\..\..\menu\engine\manifest_reader.ahk
#Include ..\..\..\settings\engine\publication\write_lease.ahk
#Include ..\..\..\settings\engine\migration\transition.ahk
#Include ..\..\..\settings\engine\migration\transition_runtime.ahk
#Include ..\..\..\settings\engine\migration\migrate.ahk

global _SharedDir := A_Args[2]

LoggerStart(*) => 0
LoggerSuccess(*) => 0
LoggerInfo(*) => 0
LoggerWarn(*) => 0
LoggerError(*) => 0
TickElapsed(Start) => A_TickCount - Start
AppFoldersCacheDir() => _SharedDir . "\cache\"
PerfCount(*) => 0
PerfStage_Begin() => 0
PerfStage_End(*) => 0
_ConfigPublicationHasRecoveryDebt(Path) => false

_CFL_Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8")

_CFL_Answer(Result) {
	return Result is Map ? Result["status"] . "/" . Result["read_only"] . "/" . Result.Get("detail", "") : String(Result)
}

; The boot loads its registry for about half a second and can be interrupted: the
; second request runs at that moment, here each time instead of by a timer.
_CFL_Overlap(First, Second) {
	Load(Self, Args*) {
		ConfigRegistryCacheLoad.DeleteProp("Call")
		_CFL_Say("second prepared", _CFL_Answer(ConfigMigrateBoot(Second, "prepare")))
		return ConfigRegistryCacheLoad(Args*)
	}
	ConfigRegistryCacheLoad.DefineProp("Call", { Call: Load })
	_CFL_Say("first prepared", _CFL_Answer(ConfigMigrateBoot(First, "prepare")))
	_CFL_Say("second booted", _CFL_Answer(ConfigMigrateBoot(Second)))
	_CFL_Say("second refusal", TOML_WriteRefusal(Second))
	_CFL_Say("second writes", ConfigSchemaCanPrepareWrite(Second))
	_CFL_Say("first booted", _CFL_Answer(ConfigMigrateBoot(First)))
	_CFL_Say("first writes", ConfigSchemaCanPrepareWrite(First))
}

_CFL_Held(First) {
	Lock := FileOpen(ConfigMigrateRegistryPath(), "r-rwd")
	try _CFL_Say("held", _CFL_Answer(ConfigMigrateBoot(First, "prepare")))
	finally Lock.Close()
	_CFL_Say("refusal", TOML_WriteRefusal(First))
	Before := ConfigMigrateRegistryDeepCompares
	_CFL_Say("released", _CFL_Answer(ConfigMigrateBoot(First, "capture_read")))
	_CFL_Say("compares", ConfigMigrateRegistryDeepCompares - Before)
	_CFL_Say("compare owners", ConfigMigrateDeepCompareOwnersTake().Count)
}

if A_Args[3] == "overlap"
	_CFL_Overlap(_SharedDir . "\first.toml", _SharedDir . "\second.toml")
else
	_CFL_Held(_SharedDir . "\first.toml")
ExitApp()
