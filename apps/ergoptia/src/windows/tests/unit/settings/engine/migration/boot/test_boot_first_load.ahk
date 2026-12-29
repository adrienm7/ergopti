; tests/unit/settings/engine/migration/boot/test_boot_first_load.ahk

; ==============================================================================
; MODULE: Config Boot First Registry Load
; DESCRIPTION:
; The first request of a process loads the shipped registry. What becomes of a
; config.toml when another request runs during that load, or when the registry
; file cannot be read yet. Each case has a process and a folder of its own, so
; nothing of it stays in the suite.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs one scenario of the child over a private copy of the registry, and
; compares its report. Both configuration files must come out as they were.
_MBL_Child(Scenario, ExpectedOf) {
	Dir := _CMG_NewDir(), Names := ["first.toml", "second.toml"]
	Registry := Dir . "\settings\data\config_schema\migrations.toml"
	try {
		_MBL_CopyRegistry(Registry)
		DirCreate(Dir . "\cache")
		for Name in Names
			AssertTrue(FSWriteDurable(Dir . "\" . Name, _MJM_Current()))
		Report := TestReportOfChild("fixtures\settings\config_boot_first_load_child.ahk",
			Chr(34) . Dir . Chr(34) . " " . Scenario)
		AssertChildReport(ExpectedOf(Registry), Report)
		for Name in Names
			AssertTrue(FSUtf8ExactMatches(Dir . "\" . Name, _MJM_Current()), Name . " is untouched")
	} finally DirDelete(Dir, true)
}

_MBL_CopyRegistry(Registry) {
	SplitPath(Registry, , &Folder)
	DirCreate(Folder)
	FileCopy(ConfigMigrateRegistryPath(), Registry)
}

; The second file was admitted with a registry the first load then replaced: its
; boot must not migrate it, and nothing may write it in this session.
_MBL_RequestDuringTheLoad() {
	_MBL_Child("overlap", (*) => [
		"second prepared", "current/1/",
		"first prepared", "current/1/",
		"second booted", "failed/1/the actual registry owner changed before native boot migration",
		"second refusal", "the actual registry owner changed before native boot migration",
		"second writes", "0",
		"first booted", "current/0/",
		"first writes", "1"])
}
Test("config boot first load: a file admitted while the registry loads is refused at its boot (boot-first-load-overlap)",
	_MBL_RequestDuringTheLoad)

; A file refused for want of a registry has none to compare with, even once the
; registry can be read again.
_MBL_RegistryHeldAtFirst() {
	_MBL_Child("held", (Registry) => [
		"held", "0",
		"refusal", "The authoritative migration registry could not be read: " . Registry,
		"released", "0",
		"compares", "0",
		"compare owners", "0"])
}
Test("config boot first load: a file refused while the registry was held compares nothing later (boot-first-load-held)",
	_MBL_RegistryHeldAtFirst)
