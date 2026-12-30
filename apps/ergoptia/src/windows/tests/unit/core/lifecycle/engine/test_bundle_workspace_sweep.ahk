; apps/ergoptia/src/windows/tests/unit/core/lifecycle/engine/test_bundle_workspace_sweep.ahk

; ==============================================================================
; MODULE: Compiled-bundle workspace leak regression
; DESCRIPTION:
; In the field, about 1,900 ``bundle.workspace-<pid>-<tick>`` folders holding a
; whole bundle each (79 GB) piled up next to the extracted bundle. The release
; stamp had broken the fast path, so every launch and every detached worker
; re-extracted; the retired rollback still held images a running driver had
; mapped, its deletion threw, and the worker's error net exited silently. These
; tests drive the real transaction and sweep on real directories.
; ==============================================================================

#Requires AutoHotkey v2.0

; A PID that no process can hold: Windows PIDs stay far below it.
global _BWS_DEAD_PID := 4000000000

_BWS_Root() {
	Root := A_Temp . "\ergopti_bundle_sweep_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Root . "\bundle\static")
	FileAppend("old", Root . "\bundle\static\old.bin", "UTF-8-RAW")
	return Root
}

_BWS_Workspace(Root, Pid, Tick := 1) {
	Path := Root . "\bundle.workspace-" . Pid . "-" . Tick
	DirCreate(Path . "\rollback\static")
	FileAppend("leaked", Path . "\rollback\static\old.bin", "UTF-8-RAW")
	return Path
}

; Builds a real ZIP the system tar extracts, with the inventory of its bytes.
_BWS_Archive(Root) {
	Source := Root . "\source"
	DirCreate(Source . "\static")
	FileAppend("new runtime", Source . "\static\asset.bin", "UTF-8-RAW")
	Zip := Root . "\fixture.zip"
	ExitCode := RunWait('"' . _Bundle_TarPath() . '" -a -c -f "' . Zip . '" -C "' . Source . '" static', , "Hide")
	AssertEqual(0, ExitCode, "the fixture archive must be built by the system tar")
	return Map("zip", Zip, "inventory",
		[["static/asset.bin", 11, _CryptoSha256Cng(FileRead(Source . "\static\asset.bin", "RAW"))]])
}

_BWS_WorkspaceCount(Root) {
	Count := 0
	Loop Files Root . "\bundle.workspace-*", "D"
		Count += 1
	return Count
}

; Maps a DLL as an image, as a running driver maps the bundle's vendor DLLs:
; the folder can still be renamed, but the file cannot be deleted.
_BWS_MapImage(Path) {
	FileCopy(A_WinDir . "\System32\version.dll", Path)
	; LOAD_LIBRARY_AS_IMAGE_RESOURCE maps the image without running its code.
	Module := DllCall("kernel32\LoadLibraryExW", "WStr", Path, "Ptr", 0, "UInt", 0x20, "Ptr")
	Assert(Module != 0, "the fixture image must map: " . A_LastError)
	return Module
}

_BWS_DeadOwnerWorkspaceIsSwept() {
	Root := _BWS_Root()
	try {
		Leaked := _BWS_Workspace(Root, _BWS_DEAD_PID)
		Foreign := Root . "\bundle.workspace-notapid"
		DirCreate(Foreign)
		Result := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict())
		AssertFalse(DirExist(Leaked), "a workspace whose owner is dead must be reclaimed")
		AssertEqual(1, Result["removed"], "exactly the dead owner's workspace is removed")
		AssertEqual(0, Result["failed"].Length, "an unlocked workspace deletes cleanly")
		Assert(DirExist(Foreign), "a sibling that is not a workspace name is never touched")
		Assert(FileExist(Root . "\bundle\static\old.bin"), "the live bundle is never touched")
	} finally DirDelete(Root, true)
}
Test("bundle: a leaked workspace of a dead process is swept at boot (bundle-workspace-sweep)",
	_BWS_DeadOwnerWorkspaceIsSwept)

_BWS_LiveOwnerWorkspaceIsKept() {
	Root := _BWS_Root()
	Script := Root . "\owner.ahk"
	FileAppend("#NoTrayIcon`nSleep(60000)`n", Script, "UTF-8")
	Run('"' . A_AhkPath . '" /force "' . Script . '"', , "Hide", &OwnerPid)
	try {
		Live := _BWS_Workspace(Root, OwnerPid)
		Own := _BWS_Workspace(Root, PLC_CurrentProcessIdStrict())
		Result := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict())
		Assert(DirExist(Live), "a workspace owned by a running driver process must be kept")
		Assert(DirExist(Own), "this process's own workspace is kept unless it was retired")
		AssertEqual(2, Result["kept"], "both live owners are reported as kept")
		ProcessClose(OwnerPid)
		ProcessWaitClose(OwnerPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
		_Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict(), [Own])
		AssertFalse(DirExist(Live), "once its owner exits, the workspace is reclaimed")
		AssertFalse(DirExist(Own), "a retired workspace of this process is reclaimed on retry")
	} finally {
		if ProcessExist(OwnerPid) == OwnerPid
			ProcessClose(OwnerPid)
		DirDelete(Root, true)
	}
}
Test("bundle: a running owner's workspace survives the sweep (bundle-workspace-live-owner)",
	_BWS_LiveOwnerWorkspaceIsKept)

; A runner's temp folder is an 8.3 name (RUNNER~1) that Loop Files answers long,
; so a retired root must match whatever spelling its caller used.
_BWS_RetiredRootMatchesAnySpelling() {
	Root := _BWS_Root()
	try {
		Own := _BWS_Workspace(Root, PLC_CurrentProcessIdStrict())
		Spelled := Root . "\bundle\..\" . _Bundle_BaseName(Own)
		Result := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict(), [Spelled])
		AssertEqual(1, Result["removed"], "a retired workspace is reclaimed whatever spelling its root came in")
		AssertFalse(DirExist(Own), "the retired workspace is gone")
	} finally DirDelete(Root, true)
}
Test("bundle: a retired root matches whatever its caller's spelling (bundle-workspace-short-names)",
	_BWS_RetiredRootMatchesAnySpelling)

_BWS_HappyPathLeavesNothing() {
	global _BundleRetryRoots
	Root := _BWS_Root()
	try {
		Archive := _BWS_Archive(Root)
		Workspace := _Bundle_AcquireWorkspace(Root . "\bundle")
		FileCopy(Archive["zip"], Workspace["zip"])
		AssertEqual("", _Bundle_InstallArchive(Root . "\bundle", Workspace, Archive["inventory"]),
			"a valid archive installs")
		AssertEqual("new runtime", FileRead(Root . "\bundle\static\asset.bin"), "the new tree is live")
		AssertFalse(FileExist(Root . "\bundle\static\old.bin"), "the previous tree is retired")
		AssertEqual(0, _BWS_WorkspaceCount(Root), "a re-extraction leaves no workspace behind")
		AssertEqual(0, _BundleRetryRoots.Length, "nothing is queued for a retry")
	} finally {
		_BundleRetryRoots := []
		DirDelete(Root, true)
	}
}
Test("bundle: a successful extraction leaves no workspace (bundle-workspace-happy-path)",
	_BWS_HappyPathLeavesNothing)

_BWS_LockedRollbackIsRetried() {
	global _BundleRetryRoots
	Root := _BWS_Root()
	Module := 0
	try {
		Archive := _BWS_Archive(Root)
		Module := _BWS_MapImage(Root . "\bundle\static\mapped.dll")
		Workspace := _Bundle_AcquireWorkspace(Root . "\bundle")
		FileCopy(Archive["zip"], Workspace["zip"])
		; Before the fix the refused deletion threw out of the boot after commit.
		AssertEqual("", _Bundle_InstallArchive(Root . "\bundle", Workspace, Archive["inventory"]),
			"a rollback a running driver still maps must not fail the install")
		AssertEqual("new runtime", FileRead(Root . "\bundle\static\asset.bin"), "the commit stands")
		Assert(DirExist(Workspace["root"]), "the fixture really refuses the deletion")
		AssertEqual(1, _BundleRetryRoots.Length, "the refused workspace is queued for a retry")
		Locked := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict(), _BundleRetryRoots)
		AssertEqual(1, Locked["failed"].Length, "a still-mapped workspace is reported, not hidden")
		Assert(DirExist(Workspace["root"]), "a refused retry keeps the workspace for the next pass")
		DllCall("kernel32\FreeLibrary", "Ptr", Module)
		Module := 0
		Freed := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict(), _BundleRetryRoots)
		AssertEqual(1, Freed["removed"], "the retry reclaims the workspace once the image is released")
		AssertEqual(0, _BWS_WorkspaceCount(Root), "no workspace remains: the leak is not permanent")
	} finally {
		if Module
			DllCall("kernel32\FreeLibrary", "Ptr", Module)
		_BundleRetryRoots := []
		DirDelete(Root, true)
	}
}
Test("bundle: a locked rollback is retried instead of leaking (bundle-workspace-locked-rollback)",
	_BWS_LockedRollbackIsRetried)

_BWS_StampedIdentityEnablesFastPath() {
	AssertTrue(_Bundle_IsStamped("1.4.0", "BUNDLE_VERSION"), "a stamped version is an identity")
	AssertFalse(_Bundle_IsStamped("__" . "BUNDLE_VERSION" . "__", "BUNDLE_VERSION"),
		"the placeholder is no identity")
	AssertFalse(_Bundle_IsStamped("", "BUNDLE_COMMIT"), "an empty stamp is no identity")
}
Test("bundle: a stamped build recognises its own identity (bundle-stamp-fast-path)",
	_BWS_StampedIdentityEnablesFastPath)

; A worker runs while its driver maps the bundle: it must never swap the tree.
_BWS_WorkerNeverExtracts() {
	Body := _DriverFuncBody("Bundle_Init")
	Assert(Body != "", "Bundle_Init must exist")
	Assert(InStr(Body, "ReadOnly := IsSet(_DriverIsDetachedWorker) && _DriverIsDetachedWorker"),
		"Bundle_Init must read the entry point's worker flag")
	ReadOnlyPos := InStr(Body, "if ReadOnly {")
	AcquirePos := InStr(Body, "_Bundle_AcquireWorkspace(BundleDir)")
	Assert(ReadOnlyPos > 0 and AcquirePos > ReadOnlyPos,
		"the read-only worker branch must return or exit before any workspace is acquired")
	; Read through the production census, which holds the entry point, so a
	; move of this test or of the entry file cannot break the check.
	AssertContains(_DriverSourceConcat(), "`nglobal _DriverIsDetachedWorker := ",
		"the entry point must resolve the worker flag Bundle_Init reads")
}
Test("bundle: a detached worker never re-extracts under its driver (bundle-worker-read-only)",
	_BWS_WorkerNeverExtracts)

; A linked workspace leads elsewhere: nothing behind it belongs to the driver.
_BWS_LinkedWorkspaceIsLeft() {
	Root := _BWS_Root(), Foreign := Root . "\foreign", Link := Root . "\bundle.workspace-" . _BWS_DEAD_PID . "-1"
	try {
		DirCreate(Foreign)
		FileAppend("mine", Foreign . "\keep.txt", "UTF-8-RAW")
		; Wine answers a success without making a link, so the link itself is looked at.
		DllCall("kernel32\CreateSymbolicLinkW", "Str", Link, "Str", Foreign, "UInt", 0x3, "UChar")
		if !FSIsReparsePoint(Link)
			TestNotExecuted("This host makes no symbolic link for this user; enable the developer mode of Windows.")
		Result := _Bundle_SweepStaleWorkspaces(Root . "\bundle", PLC_CurrentProcessIdStrict())
		AssertEqual(0, Result["removed"])
		AssertEqual(1, Result["failed"].Length)
		AssertContains(Result["failed"][1], "reparse point left untouched")
		AssertEqual("mine", FileRead(Foreign . "\keep.txt"), "what the link leads to is never emptied")
	} finally {
		if DirExist(Link)
			DirDelete(Link)
		DirDelete(Root, true)
	}
}
Test("bundle sweep: a linked workspace is reported and left alone", _BWS_LinkedWorkspaceIsLeft)
