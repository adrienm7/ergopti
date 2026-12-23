; tests/meta/core/lifecycle/engine/test_bundle_upgrade_transaction.ahk
#Requires AutoHotkey v2.0

_BUT_StagesBeforeReplacingLiveBundle() {
	InitBody := _DriverFuncBody("Bundle_Init")
	Body := _DriverFuncBody("_Bundle_InstallArchive")
	Assert(InitBody != "" and Body != "", "Bundle_Init and its install transaction must exist")
	Assert(InStr(InitBody, "Workspace := _Bundle_AcquireWorkspace(BundleDir)")
		< InStr(InitBody, "_Bundle_InstallArchive(BundleDir, Workspace)"),
		"Bundle_Init must acquire its workspace before the install transaction")
	Assert(InStr(InitBody, "DirDelete(BundleDir, true)") = 0,
		"Bundle_Init must never delete the live bundle")
	StagePos := 1
	UnzipPos := InStr(Body, "_Bundle_Unzip(TmpZip, StagingDir)")
	VerifyPos := InStr(Body, "_Bundle_VerifyStaging(StagingDir,")
	PreservePos := InStr(Body, "DirMove(BundleDir, RollbackDir")
	CommitPos := InStr(Body, "DirMove(StagingDir, BundleDir")
	Assert(StagePos > 0 and UnzipPos > StagePos and VerifyPos > UnzipPos and PreservePos > VerifyPos and CommitPos > PreservePos,
		"Bundle_Init must stage, verify, preserve the live bundle, then commit the replacement in that order")
	Assert(InStr(Body, "DirDelete(BundleDir, true)") = 0,
		"Bundle_Init must never delete the live bundle before staged replacement verification")
	Assert(InStr(Body, "_Bundle_RestoreRollback(Workspace, BundleDir)") > CommitPos,
		"a failed staging commit must restore the preserved live bundle")
}
Test("bundle: upgrade stages and rolls back before replacing live runtime (bundle-upgrade-transaction)", _BUT_StagesBeforeReplacingLiveBundle)

_BUT_MatchingMarkerValidatesLiveTree() {
	Body := _DriverFuncBody("Bundle_Init")
	Assert(Body != "", "Bundle_Init must exist")
	Assert(InStr(Body, "_Bundle_LiveTreeCanSkip(BundleDir, Existing)") > 0,
		"the marker fast path must delegate to the behaviourally tested live-tree verifier")
	Assert(InStr(Body, 'Existing != "" and Existing == BUNDLE_VERSION) {') == 0,
		"marker equality alone must never return early from compiled-bundle bootstrap")
}
Test("AHK-005: Bundle_Init verifies the live tree before its marker fast path",
	_BUT_MatchingMarkerValidatesLiveTree)

; The allocator belongs to the bootstrap domain; native authority stays in adapters.
_BUT_WorkspaceRoutesNativeAuthority() {
	Body := _DriverFuncBody("_Bundle_AcquireWorkspace")
	DirectoryBody := _DriverFuncBody("FSCreateDirectoryExclusiveStrict")
	ProcessBody := _DriverFuncBody("PLC_CurrentProcessIdStrict")
	Assert(Body != "" && DirectoryBody != "" && ProcessBody != "", "allocator and both adapter owners must be readable")
	AssertFalse(InStr(Body, "DllCall("), "bundle allocation cannot invoke the OS directly")
	AssertContains(Body, "PLC_CurrentProcessIdStrict()", "the native identity must come from its strict adapter owner")
	AssertContains(Body, "FSCreateDirectoryExclusiveStrict(Root)", "exclusive acquisition must come from the filesystem owner")
	AssertContains(DirectoryBody, "CreateDirectoryW", "the directory adapter performs real native exclusive creation")
	AssertContains(ProcessBody, "GetCurrentProcessId", "the process adapter resolves real native identity")
}
Test("bundle: native workspace authority belongs to adapters (bundle-adapter-routing)", _BUT_WorkspaceRoutesNativeAuthority)
