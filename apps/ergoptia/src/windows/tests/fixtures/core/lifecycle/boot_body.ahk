; tests/fixtures/core/lifecycle/boot_body.ahk

; ==============================================================================
; MODULE: Boot Block Over Stand-ins
; DESCRIPTION:
; Runs the first statements of the driver once, over stand-ins that write down
; every call, and tells the calls and the variables they leave. Arguments: the
; report file, then what this boot is like, as « call=answer » words where a call
; may raise.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

Words := A_Args.Length > 1 ? A_Args[2] : "", Said := Map()
for Word in StrSplit(Words, " ")
	Pair := StrSplit(Word, "="), Said[Pair[1]] := Pair.Length < 2 ? "" : Pair[2] == "raise" ? Error("no " . Pair[1]) : Pair[2]
Story.Reset(Said), Story.Tidy := (Text) => StrReplace(Text, A_ScriptDir, "HERE")
_DriverStartupSmokeDir := Said.Get("smoke", ""), _AppIdentityProcessError := Said.Get("identity", ""), _ImgDir := "IMG"
; Each stand-in is one call, named after what it does.
DevSource_UsesInstalledPaths() => Story.Ask("installed", 0)
AppFoldersPathsFile() => "APP\paths.toml"
AppFoldersDefaultConfigDir() => "APP\config\"
AppDirsWindowsLogsRelative() => "logs"
AppDirsLogsOverrideKey() => "LogsDirPath"
LoggerDefaultLogsDir() => "APP\logs\"
LegacyFolderMigrationRun(Path) => Story.Ask("folders", "report", Path)
LegacyFolderMigrationStopOnFailure(Report) => Story.Ask("stop", 1, Report)
LegacyFolderMigrationWarnClones(Report) => Story.Ask("clones", 1, Report)
ConfigTransitionRecoverAtBootOrThrow(Path) => Story.Ask("recover", 1, Path)
ReloadHandover_KeepLocator(Path) => Story.Ask("locator", 1, Path)
ConfigBackup_Recover(ConfigDir) => Story.Ask("undo cut restore", 1, ConfigDir)
ReloadHandover_KeepFiles(ConfigDir, LogsDir) => Story.Ask("files", 1, ConfigDir . "," . LogsDir)
ReadPathsToml(Path) => (Story.Ask("paths", 1, Path), Said.Has("logs") ? Map("LogsDirPath", Said["logs"]) : Map())
ConfigTransitionSelectBootConfigDir(Overrides, Usual) => Story.Ask("select", Usual)
LoggerResolveLogsDir(Override, Usual) => (Story.Ask("resolve", 1, Override . "," . Usual), Override == "" ? Usual : Override)
DirExist(Path) => Story.Ask("dir", 1, Path) ? "D" : ""
FileExist(Path) => Story.Ask("file", 1, Path) ? "A" : ""
FSEnsureDirectoryStrict(Path) => Story.Ask("ensure", 1, Path)
FSWrite(Path, Text) => Story.Ask("write", 1, Path . ",<" . Text . ">")
HotstringsConfigLoadSharedDefaults() => Story.Ask("defaults", 1)
TimingsLoadShared() => Story.Ask("timings", 1)
ReloadTakeOver_Own(Work) => (Story.Say("own(" . Work.Name . ")"), InStr(Work.Name, "Identity") ? Work.Call() : 0)
Bundle_ArmDeferredSweep() => 0
Bundle_ArmDeferredCheck() => 0
LoggerLoadTimings() => Story.Ask("logger-timings", 1)
HotPath_LoadTimings() => Story.Ask("path-timings", 1)
KeystatsWalkerLoadTimings() => Story.Ask("walker-timings", 1)
TapHoldsLoadTimings() => Story.Ask("hold-timings", 1)
_SIHO_ScalarEndKeys() => Story.Ask("end-keys", 1)
LLMApiLoadTimings() => Story.Ask("model-timings", 1)
LLM_Ollama_LoadDefaults() => Story.Ask("models", 1)
HotstringsConfigInit(Path) => Story.Ask("hotstrings", 1, Path)
WrapSymbols_Init(Path) => Story.Ask("wrap", 1, Path)
HotstringsGetWordDelimiters() => "words"
HotstringsGetConsumedDelimiters() => "consumed"
TooltipDequeueInit() => Story.Ask("tooltip", 1)
TrayApplyStateIcon(Paused, Icon) => Story.Ask("icon", 1, Paused . "," . Icon)
AppIdentity_RegisterDriver(Icon) => Story.Ask("register", 1, Icon)
AppIdentity_Id() => "ID"
; What the block left, told when this script ends, however it ends.
Told(Ending) {
	Text := ""
	for Name in ["NumberOfRepetitions", "ActivitySimulation", "OneShotShiftEnabled", "LAST_SENT_KEY_TIME_MAX_AGE_MS", "LAST_SENT_KEY_TIME_PRUNE_AT", "_PathsFile", "_DefaultLogsDir", "_LegacyFolderReport", "_DefaultConfigDir", "_ConfigDir", "_LogsDir",
			"_AhkSubDir", "ConfigurationFile", "HSE_WORD_TERMINATORS", "HSE_CONSUMED_DELIMITERS", "_LogoDir", "IconPath", "IconPathDisabled", "_PersonalTomlBootstrap"]
		Text .= " " . Name . "=" . (IsSet(%Name%) ? %Name% : "unset")
	Text .= " " . Type(RemappedList) . RemappedList.Count . Type(LastSentCharacterKeyTime) . LastSentCharacterKeyTime.Count
	FileAppend("left:" . (Story.Tidy)(Text) . "`n" . "calls: " . Ending . " |" . (Story.Tidy)(Story.Trace) . "`n", A_Args[1], "UTF-8-RAW")
}
OnError((Err, *) => (Told("raised " . Err.Message), ExitApp(1)), -1)
#Include ..\..\..\..\core\lifecycle\engine\boot.ahk
Told("booted")
ExitApp(0)
