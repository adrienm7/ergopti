; tests/unit/ai/menu/test_off_variant_compiled_selection.ahk

; ==============================================================================
; MODULE: AI-Off Compiled Selection Tests
; DESCRIPTION:
; A compiled driver chooses between ErgoptiPlus.exe and ErgoptiPlus_ai_off.exe
; at each launch: the reload successor, the login shortcut and the off exe's
; switches. The off exe runs only when the configuration wants it, a snapshot
; serves the start and it stands beside the full exe with the same version;
; the login shortcut follows the choice under its own name. Real files and
; shortcuts in a temporary folder only; nothing is launched.
; ==============================================================================

#Requires AutoHotkey v2.0

_AiOffExe_Fixture() {
	Directory := A_Temp . "\ergopti-ai-off-exe-" . ProcessExist() . "-" . A_TickCount
	DirCreate(Directory)
	; A_Temp can hold an 8.3 segment (RUNNER~1) while a shortcut reports its
	; target in long form; the fixture names its files the way Windows reads them back.
	Directory := FSResolveDirectoryPath(Directory)
	Full := Directory . "\Ergopti download (1).exe"
	FileAppend("full", Full)
	return { dir: Directory, full: Full, off: Directory . "\" . Identifiers.App.EXE_AI_OFF }
}

_AiOffExe_ChoosesTheOffExeOnlyWhenItServes() {
	F := _AiOffExe_Fixture()
	Versions := Map()
	VersionFn := (Path) => Versions[Path]
	try {
		AssertEqual(F.off, AiOffVariant_OffExePath(F.full), "the twin sits beside a renamed full exe")
		Versions[F.full] := "1.1.4.0"
		AssertEqual(F.full, AiOffVariant_ChooseExe(F.full, true, true, VersionFn),
			"no off exe beside the full one: the full exe starts")
		FileAppend("off", F.off)
		Versions[F.off] := "1.1.4.0"
		AssertEqual(F.off, AiOffVariant_ChooseExe(F.full, true, true, VersionFn),
			"wanted, served and of the same version: the off exe starts")
		AssertEqual(F.full, AiOffVariant_ChooseExe(F.full, false, true, VersionFn),
			"the AI or the agent on: the full exe starts")
		AssertEqual(F.full, AiOffVariant_ChooseExe(F.full, true, false, VersionFn),
			"no snapshot for this start: the full exe starts and writes one")
		Versions[F.off] := "1.1.3.0"
		AssertEqual(F.full, AiOffVariant_ChooseExe(F.full, true, true, VersionFn),
			"an off exe of another version (an update replaced the full one): the full exe starts")
	} finally {
		DirDelete(F.dir, true)
	}
}
Test("AI-off compiled: the launch names the off exe only when it serves "
	. "(ai-off-compiled-selection)", _AiOffExe_ChoosesTheOffExeOnlyWhenItServes)

_AiOffExe_LoginShortcutFollows() {
	F := _AiOffExe_Fixture()
	FileAppend("off", F.off)
	Startup := F.dir . "\startup"
	DirCreate(Startup)
	Link := Startup . "\ErgoptiPlus.lnk"
	try {
		ToFull := StartupLaunchCommand(false, F.full, A_AhkPath, [F.full, F.off])
		ToOff := StartupLaunchCommand(false, F.off, A_AhkPath, [F.full, F.off])
		AssertTrue(SetStartupFolder(true, Startup, ToFull))
		AssertEqual(1, StartupOwnedShortcuts(Startup, ToOff).Length,
			"a shortcut to the full exe is still ours once the off exe is chosen")
		AssertEqual(1, StartupFolderFollowCommand(Startup, ToOff))
		FileGetShortcut(Link, &Target, , &Arguments)
		AssertEqual(StrLower(F.off), StrLower(Target), "the shortcut starts the chosen exe")
		AssertEqual("", Arguments)
		AssertEqual(0, StartupFolderFollowCommand(Startup, ToOff), "a settled shortcut is left alone")
		AssertEqual(1, StartupFolderFollowCommand(Startup, ToFull), "and it comes back with the AI")
		FileGetShortcut(Link, &Target)
		AssertEqual(StrLower(F.full), StrLower(Target))
		; A shortcut of another program is never retargeted.
		Foreign := Startup . "\Other.lnk"
		FileCreateShortcut(A_AhkPath, Foreign, Startup)
		AssertEqual(1, StartupFolderFollowCommand(Startup, ToOff), "only the owned link moves")
		FileGetShortcut(Foreign, &Target)
		AssertEqual(StrLower(A_AhkPath), StrLower(Target))
		AssertTrue(SetStartupFolder(false, Startup, ToOff))
		AssertFalse(FileExist(Link), "disabling removes the link whichever exe it names")
	} finally {
		DirDelete(F.dir, true)
	}
}
Test("AI-off compiled: the login shortcut follows the chosen exe under its name "
	. "(ai-off-compiled-selection)", _AiOffExe_LoginShortcutFollows)

; Every successor of a compiled driver runs the exe the selection names: the
; reload lends this window that exe's title first, since /restart closes only
; the instance titled with its own exe (a reload into the other exe otherwise
; waited on the mutex and gave up), and the updater replaces the full exe even
; while its twin runs, never the twin with the full release asset.
_AiOffExe_SuccessorsFollowTheSelection() {
	Launch := _DriverFuncBody("LifecycleLaunchSuccessor")
	Assert(Launch != "", "LifecycleLaunchSuccessor must exist")
	Title := InStr(Launch, "AiOffVariant_AdoptLaunchTitle(Target)")
	Run := InStr(Launch, "ReloadSuccessorCommand(A_IsCompiled,")
	AssertTrue(InStr(Launch, "AiOffVariant_LaunchExe()") > 0, "the reload asks the selection")
	AssertTrue(Title > 0 && Run > Title, "the title is lent before the successor starts")
	AssertTrue(InStr(SubStr(Launch, Run, 80), "Target)") > 0, "the successor runs the chosen exe")
	Refused := _DriverFuncBody("_ReloadPreservingSuspendRefused")
	Assert(Refused != "", "_ReloadPreservingSuspendRefused must exist")
	AssertTrue(InStr(Refused, "AiOffVariant_RestoreTitle()") > 0, "a refused reload takes its title back")
	Install := _DriverFuncBody("Updater_DownloadAndInstall")
	Assert(Install != "", "Updater_DownloadAndInstall must exist")
	AssertTrue(InStr(Install, "CurrentExe := AiOffVariant_FullExePath()") > 0,
		"the update replaces the full exe")
	AssertEqual(A_ScriptFullPath, AiOffVariant_LaunchExe(), "a source run relaunches its script")
	AssertEqual(A_ScriptFullPath, AiOffVariant_FullExePath())
}
Test("AI-off compiled: the reload and the update follow the selection "
	. "(ai-off-compiled-selection)", _AiOffExe_SuccessorsFollowTheSelection)
