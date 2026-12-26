; tests/unit/core/lifecycle/engine/test_bundle_boots.ahk

; ==============================================================================
; MODULE: Boots Of A Compiled Build
; DESCRIPTION:
; The boots of a build that ships its files (bundle_boot_body.ahk): which one
; installs them, which one trusts them, and what the user and the log are told when
; they cannot be installed. A line is where the build runs and what its folder
; holds, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk
#Include %A_LineFile%\..\..\..\..\..\unit\core\fs\scratch_folder.ahk

; Texts several lines share.
class BundleBootPiece {
	static Archive := " install(build\static_bundle.zip,LOCAL\App\bundle.workspace-PID-TICK\archive.zip,0)"
	static Extract := ' extractor extract("WINDOWS\System32\tar.exe" -x -f "LOCAL\App\bundle.workspace-PID-TICK\archive.zip" -C "LOCAL\App\bundle.workspace-PID-TICK\staging",Hide)'
	static Refused := " boot-log(ERROR,Bundle,The files of this build could not be installed (stage="
	static Unhooked := "); terminating without registering any hook.)"
	static Whole := " with bundle bundle\.bundle-verified bundle\.bundle-version bundle\sub bundle\sub\a.txt |"
	static Ended := "the program ended on LOCAL\App\bundle swept 0"
	static Other := " debug<[bundle] Detached worker found another build's bundle — exiting without extraction.> exit(0)"
	static Extracted := " debug<[bundle] Extracted bundle version '1.2.3' to LOCAL\App\bundle>"
}

; Boot after boot, on the same folder.
_BundleBoot_Boots() {
	P := BundleBootPiece
	return ["from source", "booted on none swept 0 with |",
		"stamps of a source run", "__BUNDLE_VERSION__,__BUNDLE_COMMIT__",
		"without its archive", P.Ended . " with |" . P.Archive . P.Refused . "archive, error=0" . P.Unhooked . " box(Bundle extraction failed (archive): no archive,,Icon!) exit(1)",
		"with an extractor that fails", P.Ended . " with |" . P.Archive . P.Extract . P.Refused . "installation, error=0" . P.Unhooked . " box(Bundle extraction failed (installation): WINDOWS\System32\tar.exe is missing or returned non-zero (Windows 10 version 1803 or later is required).,,Icon!) exit(1)",
		"without an extractor", P.Ended . " with |" . P.Archive . " extractor debug<[bundle] Unzip refused: WINDOWS\System32\tar.exe is missing>" . P.Refused . "installation, error=0" . P.Unhooked . " box(Bundle extraction failed (installation): WINDOWS\System32\tar.exe is missing or returned non-zero (Windows 10 version 1803 or later is required).,,Icon!) exit(1)",
		"a worker first", P.Ended . " with |" . P.Other,
		"first boot", "booted on LOCAL\App\bundle swept 1 with bundle bundle\.bundle-version bundle\sub bundle\sub\a.txt |" . P.Archive . P.Extract . P.Extracted . " debug<[bundle] No receipt was kept: the next launch verifies the files again.> sweep-later",
		"second boot", "booted on LOCAL\App\bundle swept 1 with bundle bundle\.bundle-version bundle\sub bundle\sub\a.txt | debug<[bundle] No receipt was kept: the next launch verifies the files again.> debug<[bundle] Marker matches '1.2.3' — skipping extraction.> sweep-later",
		"a worker", "booted on LOCAL\App\bundle swept 0 with bundle bundle\.bundle-version bundle\sub bundle\sub\a.txt |",
		"a damaged file", "booted on LOCAL\App\bundle swept 1" . P.Whole . " debug<[bundle] Marker matches but the live tree failed verification — rebuilding.>" . P.Archive . P.Extract . P.Extracted . " sweep-later",
		"a repaired build", "booted on LOCAL\App\bundle swept 1" . P.Whole . " debug<[bundle] Marker matches '1.2.3' — skipping extraction.> sweep-later",
		"another build", P.Ended . P.Whole . P.Archive . P.Extract . P.Refused . "installation, error=0" . P.Unhooked . " box(Bundle extraction failed (installation): WINDOWS\System32\tar.exe is missing or returned non-zero (Windows 10 version 1803 or later is required).,,Icon!) exit(1)",
		"a worker of another build", P.Ended . P.Whole . P.Other,
		"another build again", "booted on LOCAL\App\bundle swept 1" . P.Whole . P.Archive . P.Extract . P.Extracted . " sweep-later",
		"an archive with other bytes", P.Ended . P.Whole . P.Archive . P.Extract . P.Refused . "installation, error=0" . P.Unhooked . " box(Bundle extraction failed (installation): staging verification.,,Icon!) exit(1)",
		"a folder that cannot be made", "the program ended on LOCAL\file\App\bundle swept 0" . P.Whole . P.Refused . "workspace, error=3" . P.Unhooked . " box(Bundle extraction failed (workspace): (3),,Icon!) exit(1)",
		"no folder at all", "the program ended on none swept 0" . P.Whole . P.Refused . "folder, error=0" . P.Unhooked . " box(Bundle extraction failed (folder): could not resolve the Local AppData directory.,,Icon!) exit(1)",
		"the failure is not logged", "raised Error the program ended |" . P.Refused . "stage, error=5" . P.Unhooked . " debug<[bundle] The failure could not be logged: no log> box(Bundle extraction failed (stage): detail,,Icon!) exit(1)",
		"second sweep", "asked | arm(_Bundle_DeferredSweep,ui.bundle_deferred_sweep_ms)",
		"second sweep refused", "asked | arm(_Bundle_DeferredSweep,ui.bundle_deferred_sweep_ms) W<The second sweep of stale bundle workspaces could not be armed; it runs next boot.>",
		"no second sweep", "asked |"]
}

_BundleBoot_In(Folder) {
	Expected := _BundleBoot_Boots()
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\bundle_boot_body.ahk", '"' . Folder . '"'))
}
_BundleBoot_All() => CoreScratchFolder(_BundleBoot_In)
Test("bundle: a build installs its files once, repairs them, and ends its boot when it cannot (bundle-boots)", _BundleBoot_All)
