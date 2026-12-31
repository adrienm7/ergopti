; tests/unit/core/lifecycle/engine/test_boot_block.ahk

; ==============================================================================
; MODULE: Boot Block
; DESCRIPTION:
; The first statements of the driver, over stand-ins of all they call
; (boot_body.ahk): the order in which folders are named, moved, recovered and
; read, what the boot leaves in its variables, and which refusals it survives.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several boots share.
class BootBlockPiece {
	static Fixed := "NumberOfRepetitions=1 ActivitySimulation=0 OneShotShiftEnabled=0 LAST_SENT_KEY_TIME_MAX_AGE_MS=60000 LAST_SENT_KEY_TIME_PRUNE_AT=150 "
	static Drawn := " _LogoDir=IMG\logo IconPath=IMG\logo\logo_simple.ico IconPathDisabled=IMG\logo\logo_simple_disabled.ico"
	static Loaded := " defaults timings own(Bundle_ArmDeferredSweep) own(Bundle_ArmDeferredCheck) logger-timings path-timings walker-timings hold-timings end-keys model-timings models"
	static Icon := " tooltip icon(0,IMG\logo\logo_simple.ico)"
	static Named := " own(_DriverRegisterIdentity) register(IMG\logo\logo_simple.ico)"
}

; What the boot is like, the variables it leaves and the calls it makes.
_BootBlock_Boots() {
	P := BootBlockPiece
	return [
		; The usual boot.
		["",
			P.Fixed . "_PathsFile=HERE\_generated\paths.toml _DefaultLogsDir=APP\logs\ _LegacyFolderReport=report _DefaultConfigDir=APP\config\ _ConfigDir=APP\config\ _LogsDir=APP\logs\ _AhkSubDir=autohotkey\ ConfigurationFile=APP\config\autohotkey\config.toml HSE_WORD_TERMINATORS=words HSE_CONSUMED_DELIMITERS=consumed" . P.Drawn . " _PersonalTomlBootstrap=APP\config\hotstrings\personal_hotstrings.toml Map0Map0",
			"booted | installed folders(HERE\_generated\paths.toml) stop(report) clones(report) recover(HERE\_generated\paths.toml) locator(HERE\_generated\paths.toml) paths(HERE\_generated\paths.toml) select dir(APP\config\) resolve(,APP\logs\) undo cut restore(APP\config\) files(APP\config\,APP\logs\)" . P.Loaded . " hotstrings(APP\config\hotstrings_config.toml) wrap(APP\config\)" . P.Icon . P.Named . " I<Application identity 'ID' registered with its name and icon.> ensure(APP\config\autohotkey\) ensure(APP\config\hotstrings) file(APP\config\hotstrings\personal_hotstrings.toml)"],
		; An isolated profile leaves the folders and the registry of the user alone.
		["smoke=S:\iso",
			P.Fixed . "_PathsFile=S:\iso\paths.toml _DefaultLogsDir=S:\iso\logs\ _LegacyFolderReport= _DefaultConfigDir=S:\iso\config\ _ConfigDir=S:\iso\config\ _LogsDir=S:\iso\logs\ _AhkSubDir=autohotkey\ ConfigurationFile=S:\iso\config\autohotkey\config.toml HSE_WORD_TERMINATORS=words HSE_CONSUMED_DELIMITERS=consumed" . P.Drawn . " _PersonalTomlBootstrap=S:\iso\config\hotstrings\personal_hotstrings.toml Map0Map0",
			"booted | recover(S:\iso\paths.toml) locator(S:\iso\paths.toml) paths(S:\iso\paths.toml) select dir(S:\iso\config\) resolve(,S:\iso\logs\) undo cut restore(S:\iso\config\) files(S:\iso\config\,S:\iso\logs\)" . P.Loaded . " hotstrings(S:\iso\config\hotstrings_config.toml) wrap(S:\iso\config\)" . P.Icon . " I<Isolated profile: the application identity is not registered.> ensure(S:\iso\config\autohotkey\) ensure(S:\iso\config\hotstrings) file(S:\iso\config\hotstrings\personal_hotstrings.toml)"],
		; Every step that may fail does: each one is told and the boot goes on.
		["installed1=1 select1=X:/c logs=L: dir1=0 ensure1=raise ensure2=raise ensure3=raise file1=0 write1=0 register1=raise identity=5",
			P.Fixed . "_PathsFile=APP\paths.toml _DefaultLogsDir=APP\logs\ _LegacyFolderReport=report _DefaultConfigDir=APP\config\ _ConfigDir=X:/c\ _LogsDir=L: _AhkSubDir=autohotkey\ ConfigurationFile=X:/c\autohotkey\config.toml HSE_WORD_TERMINATORS=words HSE_CONSUMED_DELIMITERS=consumed" . P.Drawn . " _PersonalTomlBootstrap=X:/c\hotstrings\personal_hotstrings.toml Map0Map0",
			"booted | installed folders(APP\paths.toml) stop(report) clones(report) recover(APP\paths.toml) locator(APP\paths.toml) paths(APP\paths.toml) select dir(X:/c\) ensure(X:/c\) E<Configuration directory 'X:/c\' could not be created: no ensure1.> resolve(L:,APP\logs\) undo cut restore(X:/c\) files(X:/c\,L:)" . P.Loaded . " hotstrings(X:/c\hotstrings_config.toml) wrap(X:/c\)" . P.Icon . " E<The application identity of this process was refused: 5. Windows names its notifications after the executable.>" . P.Named . " E<The application identity could not be registered: no register1. Windows names the notifications after the executable.> ensure(X:/c\autohotkey\) E<Configuration subfolder 'X:/c\autohotkey\' could not be created: no ensure2.> ensure(X:/c\hotstrings) E<Configuration subfolder 'X:/c\hotstrings' could not be created: no ensure3.> file(X:/c\hotstrings\personal_hotstrings.toml) write(X:/c\hotstrings\personal_hotstrings.toml,<>) E<Personal hotstrings file 'X:/c\hotstrings\personal_hotstrings.toml' could not be created.>"],
		; A folder that ends with a slash, a personal file to make, an identity already known.
		["select1=X:/c/ file1=0 register1=0",
			P.Fixed . "_PathsFile=HERE\_generated\paths.toml _DefaultLogsDir=APP\logs\ _LegacyFolderReport=report _DefaultConfigDir=APP\config\ _ConfigDir=X:/c/ _LogsDir=APP\logs\ _AhkSubDir=autohotkey\ ConfigurationFile=X:/c/autohotkey\config.toml HSE_WORD_TERMINATORS=words HSE_CONSUMED_DELIMITERS=consumed" . P.Drawn . " _PersonalTomlBootstrap=X:/c/hotstrings\personal_hotstrings.toml Map0Map0",
			"booted | installed folders(HERE\_generated\paths.toml) stop(report) clones(report) recover(HERE\_generated\paths.toml) locator(HERE\_generated\paths.toml) paths(HERE\_generated\paths.toml) select dir(X:/c/) resolve(,APP\logs\) undo cut restore(X:/c/) files(X:/c/,APP\logs\)" . P.Loaded . " hotstrings(X:/c/hotstrings_config.toml) wrap(X:/c/)" . P.Icon . P.Named . " ensure(X:/c/autohotkey\) ensure(X:/c/hotstrings) file(X:/c/hotstrings\personal_hotstrings.toml) write(X:/c/hotstrings\personal_hotstrings.toml,<>)"],
		; Without the shared defaults there is no boot.
		["models1=0",
			P.Fixed . "_PathsFile=HERE\_generated\paths.toml _DefaultLogsDir=APP\logs\ _LegacyFolderReport=report _DefaultConfigDir=APP\config\ _ConfigDir=APP\config\ _LogsDir=APP\logs\ _AhkSubDir=autohotkey\ ConfigurationFile=APP\config\autohotkey\config.toml HSE_WORD_TERMINATORS=unset HSE_CONSUMED_DELIMITERS=unset _LogoDir=unset IconPath=unset IconPathDisabled=unset _PersonalTomlBootstrap=unset Map0Map0",
			"raised Shared Ollama defaults are missing or invalid. | installed folders(HERE\_generated\paths.toml) stop(report) clones(report) recover(HERE\_generated\paths.toml) locator(HERE\_generated\paths.toml) paths(HERE\_generated\paths.toml) select dir(APP\config\) resolve(,APP\logs\) undo cut restore(APP\config\) files(APP\config\,APP\logs\)" . P.Loaded]
	]
}

_BootBlock_Case(Words, Left, Calls) {
	AssertChildReport(["left", Left, "calls", Calls], TestReportOfChild("fixtures\core\lifecycle\boot_body.ahk", '"' . Words . '"'))
}
_BootBlock_All() {
	for Row in _BootBlock_Boots()
		_BootBlock_Case(Row*)
}
Test("boot: the folders are named and recovered before the first file is read (boot-block)", _BootBlock_All)
