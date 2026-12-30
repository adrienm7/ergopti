; tests/unit/core/lifecycle/engine/test_bundle_paths_and_sweep.ahk

; ==============================================================================
; MODULE: Bundle Path, Failure And Sweep Tests
; DESCRIPTION:
; Where the bundle is extracted, the exact extractor command, what an install
; that fails at each stage answers and leaves, which workspace names the sweep
; owns and what it reports. The transaction that succeeds is in
; test_bundle_workspace_sweep.ahk, the asset checks in
; test_bundle_skip_validation.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; A folder of its own, in its long form.
_BPS_Folder() {
	Root := A_Temp . "\lifecycle_bundle_paths_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Root)
	Loop Files, Root, "D"
		return A_LoopFileFullPath
}

; What Body threw, as « Type: message », "" when it returned.
_BPS_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_BPS_TheLocalFolder() {
	Saved := [EnvGet("LOCALAPPDATA"), EnvGet("USERPROFILE")]
	try {
		for Row in [["D:\local", "C:\Users\u", "D:\local"], ["", "C:\Users\u", "C:\Users\u\AppData\Local"], ["", "", ""]] {
			EnvSet("LOCALAPPDATA", Row[1]), EnvSet("USERPROFILE", Row[2])
			AssertEqual(Row[3], ResolveLocalAppDataDir())
			AssertEqual(Row[3] == "" ? "" : Row[3] . "\" . AppDirsWindowsSupportRelative() . "\bundle", _Bundle_ResolveDir())
		}
	} finally EnvSet("LOCALAPPDATA", Saved[1]), EnvSet("USERPROFILE", Saved[2])
}
Test("bundle: it lies in the user's local folder, found two ways (bundle-paths)", _BPS_TheLocalFolder)

_BPS_TheCommand() {
	AssertEqual(A_WinDir . "\System32\tar.exe", _Bundle_TarPath())
	AssertEqual('"' . A_WinDir . '\System32\tar.exe" -x -f "C:\a b\z.zip" -C "D:\to"', _Bundle_BuildUnzipCommand("C:\a b\z.zip", "D:\to"))
	for Row in [["", "D:\to", ""], ["C:\z.zip", "", ""], ["C:\z.zip", "D:\to\", "D:\to\"], ['C:\z".zip', "D:\to", 'C:\z".zip'],
			["C:\z.zip", 'D:\t"o', 'D:\t"o'], ["C:\z\", "D:\to", "C:\z\"]]
		AssertEqual("ValueError: Bundle extraction path cannot be quoted: " . Row[3], _BPS_Thrown(_Bundle_BuildUnzipCommand.Bind(Row[1], Row[2])))
	AssertEqual(0, _Bundle_Unzip("", "D:\to"), "a path that cannot be quoted extracts nothing")
}
Test("bundle: the extractor receives two quoted paths or none (bundle-paths)", _BPS_TheCommand)

_BPS_TheMarker() {
	global BUNDLE_VERSION, BUNDLE_COMMIT
	Root := _BPS_Folder(), Saved := [BUNDLE_VERSION, BUNDLE_COMMIT]
	try {
		AssertEqual("", _Bundle_ReadMarker(Root), "no marker, no build")
		FileAppend("`r`n 1.2.3`nabc `t`n", Root . "\.bundle-version", "UTF-8-RAW")
		AssertEqual("1.2.3`nabc", _Bundle_ReadMarker(Root))
		Held := FileOpen(Root . "\.bundle-version", "r-rwd")
		AssertEqual("", _Bundle_ReadMarker(Root), "a marker nobody can read names no build")
		Held.Close()
		BUNDLE_VERSION := "1.2.3", BUNDLE_COMMIT := "abc"
		AssertEqual("1.2.3`nabc", _Bundle_BuildMarker())
		AssertEqual(1, _Bundle_WriteMarker(Root))
		AssertEqual("1.2.3`nabc", FileRead(Root . "\.bundle-version", "UTF-8"))
	} finally {
		BUNDLE_VERSION := Saved[1], BUNDLE_COMMIT := Saved[2]
		DirDelete(Root, true)
	}
}
Test("bundle: the marker holds the version and the commit (bundle-paths)", _BPS_TheMarker)

_BPS_OnlyABuildIsReused() {
	global BUNDLE_VERSION, BUNDLE_COMMIT
	Saved := [BUNDLE_VERSION, BUNDLE_COMMIT]
	_Bundle_Admit.DefineProp("Call", {call: (*) => "admitted"})
	try {
		for Row in [["1.2.3", "abc", "admitted"], ["__" . "BUNDLE_VERSION" . "__", "abc", 0], ["1.2.3", "__" . "BUNDLE_COMMIT" . "__", 0], ["", "abc", 0]] {
			BUNDLE_VERSION := Row[1], BUNDLE_COMMIT := Row[2]
			AssertEqual(Row[3], _Bundle_LiveTreeCanSkip("B:", _Bundle_BuildMarker(), []), "build " . A_Index)
		}
	} finally {
		_Bundle_Admit.DeleteProp("Call")
		BUNDLE_VERSION := Saved[1], BUNDLE_COMMIT := Saved[2]
	}
}
Test("bundle: only a build with a version and a commit is reused (bundle-paths)", _BPS_OnlyABuildIsReused)

; Installs over a bundle that works and returns what the install answered. Prepare
; fills the workspace's archive and answers the inventory to verify it against;
; Release lets go of what it held, before the folders are read back.
_BPS_Install(Prepare, Release := () => 0) {
	global _BundleRetryRoots
	SavedRetry := _BundleRetryRoots, _BundleRetryRoots := []
	Root := _BWS_Root()
	try {
		Workspace := _Bundle_AcquireWorkspace(Root . "\bundle")
		try Failure := _Bundle_InstallArchive(Root . "\bundle", Workspace, Prepare.Call(Root, Workspace["zip"]))
		finally Release.Call()
		AssertEqual("old", FileRead(Root . "\bundle\static\old.bin"), "the bundle that worked is still there")
		AssertFalse(FileExist(Root . "\bundle\.bundle-version"), "and is not taken for the new one")
		AssertEqual(0, _BWS_WorkspaceCount(Root), "the workspace is gone")
		AssertEqual(0, _BundleRetryRoots.Length)
		return Failure
	} finally {
		_BundleRetryRoots := SavedRetry
		DirDelete(Root, true)
	}
}

_BPS_WrongInventory() => [["asset.bin", 1, "0000000000000000000000000000000000000000000000000000000000000000"]]

_BPS_AnUnreadableArchive() {
	AssertEqual(A_WinDir . "\System32\tar.exe is missing or returned non-zero (Windows 10 version 1803 or later is required).",
		_BPS_Install((Root, Zip) => (FileAppend("no archive", Zip, "UTF-8-RAW"), _BPS_WrongInventory())))
}
Test("bundle: an archive that cannot be read keeps the bundle and says why (bundle-install-failures)", _BPS_AnUnreadableArchive)

_BPS_AnArchiveThatIsNotTheBuild() {
	if !FileExist(_Bundle_TarPath())
		TestNotExecuted("this host has no System32\tar.exe to build and read an archive (Windows 10 version 1803 or later)")
	AssertEqual("staging verification.",
		_BPS_Install((Root, Zip) => (FileCopy(_BWS_Archive(Root)["zip"], Zip), _BPS_WrongInventory())))
	Held := 0
	Prepare(Root, Zip) {
		Archive := _BWS_Archive(Root)
		FileCopy(Archive["zip"], Zip)
		Held := FileOpen(Root . "\bundle\static\old.bin", "r-d")
		return Archive["inventory"]
	}
	Failure := _BPS_Install(Prepare, () => IsObject(Held) ? Held.Close() : 0)
	AssertEqual(1, InStr(Failure, "could not preserve current bundle: "), Failure)
}
Test("bundle: an archive that is not this build, or a bundle in use, installs nothing (bundle-install-failures)",
	_BPS_AnArchiveThatIsNotTheBuild)

_BPS_OnlyADriverKeepsItsWorkspace() {
	AssertEqual(1, _Bundle_WorkspaceOwnerAlive(PLC_CurrentProcessIdStrict()), "this executable")
	AssertEqual(0, _Bundle_WorkspaceOwnerAlive(4000000000), "no such process")
	Run('"' . A_ComSpec . '" /d /c pause', , "Hide", &OtherPid)
	try AssertEqual(0, _Bundle_WorkspaceOwnerAlive(OtherPid), "a process id reused by another program")
	finally {
		ProcessClose(OtherPid)
		ProcessWaitClose(OtherPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
	}
}
Test("bundle: only a running driver keeps its workspace (bundle-sweep-ownership)", _BPS_OnlyADriverKeepsItsWorkspace)

_BPS_TheSweepReadsNames() {
	Root := _BPS_Folder()
	Bundle := Root . "\bun.dle"
	Current := PLC_CurrentProcessIdStrict()
	try {
		for Name in ["bun.dle.workspace-4000000000-1", "bun.dle.workspace-04000000000-1", "bun.dle.workspace-4000000000-x",
				"bun.dle.workspace-40000000000-1", "bunXdle.workspace-4000000000-2", "bun.dle.workspace-4000000000-1-1",
				"bun.dle.workspace-" . Current . "-5", "bun.dle.workspace-" . Current . "-6"]
			DirCreate(Root . "\" . Name)
		FileAppend("a file", Root . "\bun.dle.workspace-4000000000-9", "UTF-8-RAW")
		Result := _Bundle_SweepStaleWorkspaces(Bundle, Current, [Root . "\BUN.DLE.workspace-" . Current . "-6"])
		AssertEqual(3, Result.Count)
		AssertEqual(2, Result["removed"], "the dead owner's, and this process's retired one")
		AssertEqual(1, Result["kept"], "this process's other one is in use")
		AssertEqual(0, Result["failed"].Length)
		AssertFalse(DirExist(Root . "\bun.dle.workspace-4000000000-1"))
		AssertFalse(DirExist(Root . "\bun.dle.workspace-" . Current . "-6"))
		Left := 0
		Loop Files Root . "\*", "FD"
			Left += 1
		AssertEqual(7, Left, "a name that is no workspace of this bundle is never touched")
	} finally DirDelete(Root, true)
}
Test("bundle: the sweep removes exact workspace names only (bundle-sweep-ownership)", _BPS_TheSweepReadsNames)

_BPS_ARefusalNamesItsFolder() {
	Root := _BPS_Folder()
	Path := Root . "\bundle.workspace-4000000000-1"
	DirCreate(Path)
	Held := FileOpen(Path . "\mapped.dll", "w-d")
	try {
		Result := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict())
		AssertEqual(0, Result["removed"])
		AssertEqual(1, Result["failed"].Length)
		AssertEqual(1, InStr(Result["failed"][1], Path . ": "), Result["failed"][1])
	} finally {
		Held.Close()
		DirDelete(Root, true)
	}
}
Test("bundle: a workspace that cannot be deleted is named with its reason (bundle-sweep-ownership)", _BPS_ARefusalNamesItsFolder)

_BPS_TwoPasses() {
	global _BundleDir, _BundleRetryRoots, _BundleBootSweep, _LOGGER_DEDUP_KEY
	Saved := [_BundleDir, _BundleRetryRoots, _BundleBootSweep]
	Root := _BPS_Folder(), Lines := []
	Mine := Root . "\bundle.workspace-" . PLC_CurrentProcessIdStrict() . "-1"
	try {
		DirCreate(Root . "\bundle.workspace-4000000000-1"), DirCreate(Root . "\bundle.workspace-4000000000-2")
		DirCreate(Mine)
		_BundleRetryRoots := [Mine]
		_Bundle_SweepAtBoot(Root . "\bundle")
		AssertEqual(3, _BundleBootSweep["removed"])
		AssertEqual(0, _BundleRetryRoots.Length, "a retired workspace is tried once per pass")
		DirCreate(Root . "\bundle.workspace-4000000000-3")
		DirCreate(Mine . "0")
		DirCreate(Mine . "1")
		_BundleDir := Root . "\bundle", _BundleRetryRoots := [Mine . "0"]
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_Bundle_DeferredSweep()
		AssertEqual(1, Lines.Length)
		AssertContains(Lines[1], "Stale bundle workspaces removed: 3 at boot, 2 after boot; 1 kept for a running owner.")
		AssertEqual(0, _BundleRetryRoots.Length)
		DirCreate(Root . "\bundle.workspace-4000000000-4")
		Held := FileOpen(Root . "\bundle.workspace-4000000000-4\a.dll", "w-d")
		_BundleBootSweep := ""
		try _Bundle_DeferredSweep()
		finally Held.Close()
		AssertEqual(3, Lines.Length)
		AssertContains(Lines[2], "Stale bundle workspace could not be removed; retried next boot: " . Root . "\bundle.workspace-4000000000-4: ")
		AssertContains(Lines[3], "Stale bundle workspaces removed: 0 at boot, 0 after boot; 1 kept for a running owner.")
	} finally {
		LoggerClearTestSink()
		_BundleDir := Saved[1], _BundleRetryRoots := Saved[2], _BundleBootSweep := Saved[3]
		DirDelete(Root, true)
	}
}
Test("bundle: the second sweep reports both passes (bundle-sweep-report)", _BPS_TwoPasses)

_BPS_AFailureEndsTheBoot() {
	Said := []
	Ports := Map("log", (Severity, Source, Text) => Said.Push(Severity . " " . Source . " " . Text),
		"show", (Text) => Said.Push(Text), "exit", (Code) => Said.Push("exit " . Code))
	_Bundle_Fail("archive", "no space left", OSError(112), Ports)
	_Bundle_Fail("installation", "commit", Error("plain"), Ports)
	Tail := "); terminating without registering any hook."
	for Index, Expected in ["ERROR Bundle The files of this build could not be installed (stage=archive, error=112" . Tail,
			"Bundle extraction failed (archive): no space left", "exit 1",
			"ERROR Bundle The files of this build could not be installed (stage=installation, error=0" . Tail,
			"Bundle extraction failed (installation): commit", "exit 1"]
		AssertEqual(Expected, Said[Index])
	AssertEqual(6, Said.Length)
}
Test("bundle: a boot without its files logs, tells, then ends (bundle-install-failures)", _BPS_AFailureEndsTheBoot)

_BPS_ASourceRunHasNoBundle() {
	global _BundleDir
	AssertEqual("", _BundleDir)
	Bundle_Init()
	AssertEqual("", _BundleDir, "a source run reads its own tree")
}
Test("bundle: a source run extracts nothing (bundle-paths)", _BPS_ASourceRunHasNoBundle)

; Each row of the inventory names one file below the bundle, its size and digest.
_BPS_AnInventoryRowIsStrict() {
	static EMPTY_DIGEST := "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	static ABC_DIGEST := "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	Root := _BPS_Folder()
	try {
		DirCreate(Root . "\sub")
		FileAppend("", Root . "\empty.bin", "UTF-8-RAW")
		FileAppend("abc", Root . "\sub\abc.bin", "UTF-8-RAW")
		Abc := ["sub/abc.bin", 3, ABC_DIGEST], Nothing := ["empty.bin", 0, EMPTY_DIGEST]
		AssertEqual(1, _Bundle_VerifyStaging(Root, [Abc, Nothing]), "an empty asset is an asset")
		for Row in [["sub/abc.bin", 3], ["sub/abc.bin", 3, ABC_DIGEST, 1], ["", 0, EMPTY_DIGEST], [5, 3, ABC_DIGEST], ["sub\abc.bin", 3, ABC_DIGEST],
				["/sub/abc.bin", 3, ABC_DIGEST], ["./sub/abc.bin", 3, ABC_DIGEST], ["sub/../sub/abc.bin", 3, ABC_DIGEST], ["sub//abc.bin", 3, ABC_DIGEST],
				["sub/abc.bin:x", 3, ABC_DIGEST], ["sub/abc.bin`n", 3, ABC_DIGEST], ["sub/abc.bin", 3.0, ABC_DIGEST], ["sub/abc.bin", 4, ABC_DIGEST],
				["sub/abc.bin", 3, StrUpper(ABC_DIGEST)], ["sub/abc.bin", 3, EMPTY_DIGEST], ["sub/absent.bin", 3, ABC_DIGEST], 0]
			AssertEqual(0, _Bundle_VerifyStaging(Root, [Nothing, Row]), "row " . A_Index)
		AssertEqual(0, _Bundle_VerifyStaging(Root, [Abc, ["SUB/abc.bin", 3, ABC_DIGEST]]), "Windows names one file in either case")
		AssertEqual(0, _Bundle_VerifyStaging(Root, []))
		AssertEqual(0, _Bundle_VerifyStaging(Root . "\absent", [Abc]))
		AssertEqual(0, _Bundle_VerifyStaging(Root), "an uncompiled build has no inventory to trust")
	} finally DirDelete(Root, true)
}
Test("bundle: an inventory names each file once, below the bundle (bundle-asset-rows)", _BPS_AnInventoryRowIsStrict)
