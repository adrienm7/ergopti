; tests/unit/modules/updater/test_updater_twin_plan.ahk

; ==============================================================================
; MODULE: Updater AI-off Twin Tests
; DESCRIPTION:
; The AI-off exe travels with the full exe through an update (step 6c of
; docs/design/windows-ai-parse-split.md): the install plans it from the
; release, the staging owner allocates and transfers its staged file, the
; staging worker's twin step never fails the update, and the swap receives it.
; The swap's own install, retire and rollback paths are in
; test_updater_swap_transaction.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_UTWIN_Release(WithTwin) {
	global UPDATER_GITHUB_WEB_ROOT, UPDATER_GH_OWNER, UPDATER_GH_REPO
	Tag := "v9.8.7"
	Root := UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO . "/releases/download/" . Tag . "/"
	Assets := '{"name":"ErgoptiPlus.exe","browser_download_url":"' . Root . 'ErgoptiPlus.exe","digest":"sha256:'
		. StrReplace(Format("{:64}", ""), " ", "a") . '","size":524288}'
	if WithTwin
		Assets .= ',{"name":"' . Identifiers.App.EXE_AI_OFF . '","browser_download_url":"' . Root
			. Identifiers.App.EXE_AI_OFF . '","digest":"sha256:' . StrReplace(Format("{:64}", ""), " ", "b")
			. '","size":600000}'
	return {RawJson: '{"assets":[' . Assets . ']}', Tag: Tag}
}

_UTWIN_PlanFollowsTheRelease() {
	Full := "C:\Apps\Ergopti\ErgoptiPlus (1).exe"
	Expected := "C:\Apps\Ergopti\" . Identifiers.App.EXE_AI_OFF
	Calls := []
	Allow := (Name, Asset, Release, Request) => (Calls.Push(Name), true)
	Plan := _Updater_NewTwinPlan(_UTWIN_Release(true), Identifiers.App.EXE, Full, false, 0, Allow)
	AssertEqual(Expected, Plan.Exe, "the twin is the canonical off exe beside the full exe, even a renamed one")
	AssertEqual(StrReplace(Format("{:64}", ""), " ", "b"), Plan.Digest)
	AssertEqual(600000, Plan.Size)
	AssertTrue(InStr(Plan.Url, "/" . Identifiers.App.EXE_AI_OFF) > 0, "the twin's own authenticated URL")
	AssertEqual(1, Calls.Length, "the twin's signature is checked like the full exe's")
	AssertEqual(Identifiers.App.EXE_AI_OFF, Calls[1])
	AssertEqual("", Plan.Staged, "the caller names the staged file in its staging folder")

	Refuse := (Name, Asset, Release, Request) => false
	for Row in [[_UTWIN_Release(true), Refuse, false, Identifiers.App.EXE],
			[_UTWIN_Release(false), Allow, false, Identifiers.App.EXE],
			[_UTWIN_Release(true), Allow, true, Identifiers.App.EXE],
			[_UTWIN_Release(true), Allow, false, "Other.exe"]] {
		Plan := _Updater_NewTwinPlan(Row[1], Row[4], Full, Row[3], 0, Row[2])
		AssertEqual("", Plan.Url, "a refused, missing or feed twin installs nothing (case " . A_Index . ")")
		AssertEqual(Expected, Plan.Exe, "the swap still retires the stale twin (case " . A_Index . ")")
	}
}
Test("updater twin: the plan follows the release and its signature (ai-off-twin-plan)", _UTWIN_PlanFollowsTheRelease)

_UTWIN_SwapArguments() {
	AssertEqual(0, _Updater_SwapTwinArgs(0).Length, "no twin leaves the swap's twin alone")
	Args := _Updater_SwapTwinArgs({Exe: "C:\A\twin.exe", Staged: "", Digest: ""})
	AssertEqual("-TwinExe|C:\A\twin.exe", Args[1] . "|" . Args[2])
	AssertEqual(2, Args.Length, "a release without twin only names the twin to retire")
	Args := _Updater_SwapTwinArgs({Exe: "C:\A\twin.exe", Staged: "C:\S\new_twin.exe", Digest: "abc"})
	AssertEqual(6, Args.Length)
	AssertEqual("-NewTwin|C:\S\new_twin.exe|-TwinSha256|abc", Args[3] . "|" . Args[4] . "|" . Args[5] . "|" . Args[6])
	Script := FileRead(_Updater_SwapWorkerPath(), "UTF-8")
	AssertContains(Script, '[string]$TwinExe="",[string]$NewTwin="",[string]$TwinSha256=""',
		"the swap worker declares the named twin parameters it receives")
}
Test("updater twin: the swap receives the twin by name (ai-off-twin-plan)", _UTWIN_SwapArguments)

_UTWIN_StagedOwnerTransfersTheTwin() {
	global _VendorDir, _SharedDir, UPDATER_MIN_EXE_SIZE_BYTES
	Parent := RTrim(_SR_AcquireCaptureDirectory(), "\")
	Paths := {NewExe: Parent . "\staged.exe", SwapScript: Parent . "\swap.ps1", NewTwin: Parent . "\twin.exe"}
	Staged := _UpdaterStagedArtifactRetirement(Paths)
	Transport := 0
	try {
		AssertTrue(Staged.AcquireExclusive(), "the parent allocates the twin with the exe and the swap")
		AssertEqual(3, Staged.Files.Count)
		AssertTrue(Staged.Validate(), "three retained identities validate")
		Twin := {Exe: Parent . "\" . Identifiers.App.EXE_AI_OFF, Staged: Paths.NewTwin,
			Url: "https://example.invalid/twin.exe", Digest: StrReplace(Format("{:64}", ""), " ", "b"), Size: 600000}
		Transport := _Updater_BuildStagingTransport(_Updater_StagingWorkerPath(), _Updater_SwapWorkerPath(),
			"https://example.invalid/full.exe", StrReplace(Format("{:64}", ""), " ", "a"),
			Paths.NewExe, Paths.SwapScript, Parent . "\existing.exe", UPDATER_MIN_EXE_SIZE_BYTES,
			5000, _VendorDir . "\ergopti_updater_download.ps1", 30000, A_TickCount,
			_SharedDir . "\core\network\data\proxy_policy.json", _SharedDir . "\updater\data\defaults.json", 524288, Twin)
		_Updater_BindStagedArtifactTransport(Transport, Staged)
		for Suffix, Value in Map("_NEW_TWIN", Paths.NewTwin, "_TWIN_URL", Twin.Url, "_TWIN_DIGEST", Twin.Digest,
				"_TWIN_SIZE", "600000", "_STAGED_TWIN_ID", Staged.Identity(Staged.Files["NewTwin"]))
			AssertEqual(Value, EnvGet(Transport.Prefix . Suffix), "the worker inherits " . Suffix)
	} finally {
		_Updater_ClearStagingTransport(Transport)
		AssertTrue(Staged.Retire(), "the parent retires the twin with its other staged files")
		AssertFalse(FileExist(Paths.NewTwin), "no staged twin survives retirement")
		DirDelete(Parent)
	}
	AssertEqual("", EnvGet(Transport.Prefix . "_TWIN_URL"), "the twin's inputs leave the parent environment")
}
Test("updater twin: the staging owner allocates and transfers the twin (ai-off-twin-plan)", _UTWIN_StagedOwnerTransfersTheTwin)

_UTWIN_StagingStepNeverFailsTheUpdate() {
	Directory := RTrim(_SR_AcquireCaptureDirectory(), "\")
	try {
		Args := [_Updater_PowerShellPath(), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
			"-File", A_ScriptDir . "\fixtures\updater_staging_twin.ps1",
			"-WorkerSourcePath", _Updater_StagingWorkerPath(), "-Directory", Directory]
		Command := ""
		for Arg in Args
			Command .= (Command == "" ? "" : " ") . _Updater_QuoteCreateProcessArg(Arg)
		AssertEqual(0, RunWait(Command, , "Hide"),
			"the real twin step verifies a good twin, skips a bad one and keeps retained debt fatal")
	} finally DirDelete(Directory, true)
}
Test("updater twin: the staging twin step never fails the update (ai-off-twin-plan)", _UTWIN_StagingStepNeverFailsTheUpdate)
