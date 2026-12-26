; tests/unit/core/lifecycle/engine/steps/test_bundle_archive_held.ahk

; ==============================================================================
; MODULE: A Bundle Archive Somebody Still Holds
; DESCRIPTION:
; A program that looks at the archive just written, such as a virus scanner, keeps
; it from being deleted. Its files are already extracted by then: the installation
; goes on, and the workspace left behind waits for the next sweep.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\fs\scratch_folder.ahk

_BundleArchiveHeld_Installs(Folder) {
	global _BundleRetryRoots
	Live := Folder . "\bundle", Retries := _BundleRetryRoots, _BundleRetryRoots := []
	Workspace := _Bundle_AcquireWorkspace(Live, 1, 2)
	FileAppend("alpha", Workspace["staging"] . "\a.txt", "UTF-8-RAW"), FileAppend("archive", Workspace["zip"])
	; The extractor of Windows is not what this test is about.
	_Bundle_Unzip.DefineProp("Call", {call: (*) => true})
	Holder := FileOpen(Workspace["zip"], "r -d")
	try {
		AssertEqual("", _Bundle_InstallArchive(Live, Workspace, [["a.txt", 5, _CryptoSha256Cng("alpha")]]), "the installation goes on")
		AssertEqual("alpha", FileRead(Live . "\a.txt"), "the new files are in place")
		AssertEqual(1, _BundleRetryRoots.Length, "the workspace waits for the sweep")
		AssertEqual(Workspace["root"], _BundleRetryRoots[1])
	} finally {
		Holder.Close(), _Bundle_Unzip.DeleteProp("Call"), _BundleRetryRoots := Retries
	}
}
Test("bundle: an archive held by another program does not stop its installation (bundle-archive-held)", CoreScratchFolder.Bind(_BundleArchiveHeld_Installs))
