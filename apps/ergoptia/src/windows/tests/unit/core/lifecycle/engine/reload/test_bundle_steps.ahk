; tests/unit/core/lifecycle/engine/reload/test_bundle_steps.ahk

; ==============================================================================
; MODULE: Steps Of A Bundle Installation
; DESCRIPTION:
; An archive installed, the previous files put back, the workspaces retired and swept,
; with each move, removal and process refused in turn (bundle_steps_body.ahk). A line
; is what is given and what is owed, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk
#Include %A_LineFile%\..\..\..\..\..\..\unit\core\fs\scratch_folder.ahk

; Texts several lines share.
class bundleStepsPiece {
	static Tar := "WINDOWS\System32\tar.exe"
	static NoTar := " is missing or returned non-zero (Windows 10 version 1803 or later is required).>"
	static Settled := " owned 0 retry |"
	static Marked := " write(W:\staging\.bundle-version,__BUNDLE_VERSION__\n__BUNDLE_COMMIT__)"
	static Staged := " unlink(W:\archive.zip) folder(W:\staging)"
	static Extracted := '" -x -f "W:\archive.zip" -C "W:\staging",Hide)'
	static Later := "debug<[bundle] Workspace retirement deferred for W:: "
	static Others := "remove(HOME\bundle.workspace-"
	static Asked := " myself image(4)"
	static Failed := "ERROR,Bundle,The files of this build could not be installed (stage=stage, error="
	static Ended := "); terminating without registering any hook.)"
	static Box := "box(Bundle extraction failed (stage): detail,,Icon!)"
}

; An archive installed.
_bundleSteps_Install() {
	P := bundleStepsPiece
	return ["install", "<>" . P.Settled . " extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(W:\staging,B:,0) remove(W:,1)",
		"install without extractor1", "<" . P.Tar . P.NoTar . P.Settled . " debug<[bundle] Unzip refused: " . P.Tar . " is missing> folder(W:\rollback) remove(W:,1)",
		"install without extract1", "<>" . P.Settled . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(W:\staging,B:,0) remove(W:,1)",
		"install without unlink1", "<>" . P.Settled . " folder(W:\staging) shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(W:\staging,B:,0) remove(W:,1)",
		"install without folder1", "<staging verification.>" . P.Settled . " folder(W:\rollback) remove(W:,1)",
		"install without shipped1", "<staging verification.>" . P.Settled . " folder(W:\rollback) remove(W:,1)",
		"install without write1", "<staging verification.>" . P.Settled . " debug<[bundle] WriteMarker failed: the complete build identity was not written.> folder(W:\rollback) remove(W:,1)",
		"install without folder2", "<>" . P.Settled . " move(W:\staging,B:,0) remove(W:,1)",
		"install without move1", "<>" . P.Settled . " remove(W:,1)",
		"install without remove1", "<>" . P.Settled,
		"install without extractor1 raising", "raised Error no extractor1 |",
		"install without extract1 raising", "<" . P.Tar . P.NoTar . P.Settled . " debug<[bundle] Unzip refused: no extract1> folder(W:\rollback) remove(W:,1)",
		"install without unlink1 raising", "<>" . P.Settled . " debug<[bundle] The archive stays until the workspace goes: no unlink1> folder(W:\staging) shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(W:\staging,B:,0) remove(W:,1)",
		"install without folder1 raising", "raised Error no folder1 |",
		"install without shipped1 raising", "<staging verification.>" . P.Settled . " debug<[bundle] Asset verification failed: no shipped1> folder(W:\rollback) remove(W:,1)",
		"install without write1 raising", "raised Error no write1 |",
		"install without folder2 raising", "raised Error no folder2 |",
		"install without move1 raising", "<commit: no move1>" . P.Settled . " folder(W:\rollback) folder(W:\rollback) remove(W:,1)",
		"install without remove1 raising", "<> owned 1 retry W: | " . P.Later . "no remove1>",
		"install over another", "<>" . P.Settled . " extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) move(W:\staging,B:,0) remove(W:,1)",
		"install over another without extractor1", "<" . P.Tar . P.NoTar . P.Settled . " debug<[bundle] Unzip refused: " . P.Tar . " is missing> folder(W:\rollback) remove(W:,1)",
		"install over another without extract1", "<>" . P.Settled . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) move(W:\staging,B:,0) remove(W:,1)",
		"install over another without unlink1", "<>" . P.Settled . " folder(W:\staging) shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) move(W:\staging,B:,0) remove(W:,1)",
		"install over another without folder1", "<staging verification.>" . P.Settled . " folder(W:\rollback) remove(W:,1)",
		"install over another without shipped1", "<staging verification.>" . P.Settled . " folder(W:\rollback) remove(W:,1)",
		"install over another without write1", "<staging verification.>" . P.Settled . " debug<[bundle] WriteMarker failed: the complete build identity was not written.> folder(W:\rollback) remove(W:,1)",
		"install over another without folder2", "<>" . P.Settled . " move(W:\staging,B:,0) remove(W:,1)",
		"install over another without move1", "<>" . P.Settled . " move(W:\staging,B:,0) remove(W:,1)",
		"install over another without move2", "<>" . P.Settled . " remove(W:,1)",
		"install over another without remove1", "<>" . P.Settled,
		"install over another without extractor1 raising", "raised Error no extractor1 |",
		"install over another without extract1 raising", "<" . P.Tar . P.NoTar . P.Settled . " debug<[bundle] Unzip refused: no extract1> folder(W:\rollback) remove(W:,1)",
		"install over another without unlink1 raising", "<>" . P.Settled . " debug<[bundle] The archive stays until the workspace goes: no unlink1> folder(W:\staging) shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) move(W:\staging,B:,0) remove(W:,1)",
		"install over another without folder1 raising", "raised Error no folder1 |",
		"install over another without shipped1 raising", "<staging verification.>" . P.Settled . " debug<[bundle] Asset verification failed: no shipped1> folder(W:\rollback) remove(W:,1)",
		"install over another without write1 raising", "raised Error no write1 |",
		"install over another without folder2 raising", "raised Error no folder2 |",
		"install over another without move1 raising", "<could not preserve current bundle: no move1>" . P.Settled . " folder(W:\rollback) remove(W:,1)",
		"install over another without move2 raising", "<commit: no move2>" . P.Settled . " folder(W:\rollback) folder(W:\rollback) remove(W:,1)",
		"install over another without remove1 raising", "<> owned 1 retry W: | " . P.Later . "no remove1>",
		"install over another, the move refused, its files kept", "<commit: busy> owned 1 retry W: | extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) move(W:\staging,B:,0) folder(W:\rollback) move(W:\rollback,B:,0) folder(W:\rollback) " . P.Later . "Bundle recovery bytes must be restored before cleanup: W:\rollback>",
		"install over another, both moves refused", "raised Error Bundle restoration failed; recovery bytes retained at W:\rollback at _Bundle_RestoreRollback [still busy] | extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) move(W:\staging,B:,0) folder(W:\rollback) move(W:\rollback,B:,0)",
		"install, the move and the removal refused", "<commit: busy> owned 1 retry W: | extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(W:\staging,B:,0) folder(W:\rollback) folder(W:\rollback) remove(W:,1) " . P.Later . "held>",
		"install over another, the first move and the removal refused", "<could not preserve current bundle: busy> owned 1 retry W: | extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " shipped(W:\staging,a.dll)" . P.Marked . " folder(B:) move(B:,W:\rollback,0) folder(W:\rollback) remove(W:,1) " . P.Later . "held>",
		"install without staging", "<staging verification.>" . P.Settled . " extractor(" . P.Tar . ') extract("' . P.Tar . P.Extracted . P.Staged . " folder(W:\rollback) remove(W:,1)"]
}

; The list of the archive, row by row.
_bundleSteps_Lists() {
	return ["list", "1 | folder(S:) shipped(S:,a.dll)",
		"list of nothing", "0 | folder(S:)",
		"list that is none", "0 | folder(S:)",
		"list of no folder", "0 | folder(S:)",
		"list left out", "0 | folder(S:)",
		"list of a file that raises", "0 | folder(S:) shipped(S:,a.dll) debug<[bundle] Asset verification failed: no>",
		"list row of a backslash", "0 | folder(S:)",
		"list row of a capital digest", "0 | folder(S:)",
		"list row of a dot file", "1 | folder(S:) shipped(S:,.a/..b)",
		"list row of a drive", "0 | folder(S:)",
		"list row of a line end", "0 | folder(S:)",
		"list row of a long digest", "0 | folder(S:)",
		"list row of a negative size", "0 | folder(S:)",
		"list row of a number for a name", "0 | folder(S:)",
		"list row of a parent", "0 | folder(S:)",
		"list row of a parent inside", "0 | folder(S:)",
		"list row of a parent last", "0 | folder(S:)",
		"list row of a return", "0 | folder(S:)",
		"list row of a root", "0 | folder(S:)",
		"list row of a short digest", "0 | folder(S:)",
		"list row of a size in letters", "0 | folder(S:)",
		"list row of an empty file", "1 | folder(S:) shipped(S:,a)",
		"list row of an empty folder", "0 | folder(S:)",
		"list row of itself", "0 | folder(S:)",
		"list row of itself last", "0 | folder(S:)",
		"list row of no digest", "0 | folder(S:)",
		"list row of no name", "0 | folder(S:)",
		"list row of one long", "0 | folder(S:)",
		"list row of one short", "0 | folder(S:)",
		"list row of three dots", "1 | folder(S:) shipped(S:,a/.../b)",
		"list row that is none", "0 | folder(S:)",
		"list with the same name", "0 | folder(S:) shipped(S:,a)",
		"list with two names", "1 | folder(S:) shipped(S:,a) shipped(S:,b)",
		"list with a file changed", "0 | folder(S:) shipped(S:,a) shipped(S:,b)"]
}

; A workspace reserved, cleaned, restored and retired.
_bundleSteps_Workspaces() {
	P := bundleStepsPiece
	return ["reserve", "B:.workspace-4-7 B:.workspace-4-7\staging B:.workspace-4-7\rollback B:.workspace-4-7\archive.zip 1 | myself reserve(B:.workspace-4-7) make(B:.workspace-4-7\staging)",
		"reserve without myself1", "B:.workspace-0-7 B:.workspace-0-7\staging B:.workspace-0-7\rollback B:.workspace-0-7\archive.zip 1 | reserve(B:.workspace-0-7) make(B:.workspace-0-7\staging)",
		"reserve without reserve1", "B:.workspace-4-7 B:.workspace-4-7\staging B:.workspace-4-7\rollback B:.workspace-4-7\archive.zip 1 | make(B:.workspace-4-7\staging)",
		"reserve without make1", "B:.workspace-4-7 B:.workspace-4-7\staging B:.workspace-4-7\rollback B:.workspace-4-7\archive.zip 1 |",
		"reserve without myself1 raising", "raised Error no myself1 |",
		"reserve without reserve1 raising", "raised Error no reserve1 |",
		"reserve without make1 raising", "raised Error no make1 | folder(B:.workspace-4-7\rollback) remove(B:.workspace-4-7,1)",
		"reserve for another", "B:.workspace-9-7 B:.workspace-9-7\staging B:.workspace-9-7\rollback B:.workspace-9-7\archive.zip 1 | reserve(B:.workspace-9-7) make(B:.workspace-9-7\staging)",
		"reserve, the folder and its removal refused", "raised Error Bundle workspace setup failed: full; cleanup failed with ownership retained: held | myself reserve(B:.workspace-4-7) make(B:.workspace-4-7\staging) folder(B:.workspace-4-7\rollback) remove(B:.workspace-4-7,1)",
		"reserve now", "B:.workspace-4-NOW B:.workspace-4-NOW\staging B:.workspace-4-NOW\rollback B:.workspace-4-NOW\archive.zip 1 | myself reserve(B:.workspace-4-NOW) make(B:.workspace-4-NOW\staging)",
		"clean a workspace of nobody", "raised Error Bundle cleanup requires an acquired workspace. |",
		"restore a workspace of nobody", "raised Error Bundle restoration requires an acquired workspace. |",
		"clean an empty workspace", "raised Error Bundle cleanup requires an acquired workspace. |",
		"restore an empty workspace", "raised Error Bundle restoration requires an acquired workspace. |",
		"clean nobody", "raised Error Bundle cleanup requires an acquired workspace. |",
		"restore nobody", "raised Error Bundle restoration requires an acquired workspace. |",
		"clean", "owned 0 | folder(W:\rollback) remove(W:,1)",
		"clean before the files are back", "raised Error Bundle recovery bytes must be restored before cleanup: W:\rollback | folder(W:\rollback)",
		"clean once committed", "owned 0 | remove(W:,1)",
		"restore nothing", "restored | folder(W:\rollback)",
		"restore", "restored | folder(W:\rollback) move(W:\rollback,B:,0)",
		"restore refused", "Bundle restoration failed; recovery bytes retained at W:\rollback because busy | folder(W:\rollback) move(W:\rollback,B:,0)",
		"retire", "1 retry | folder(W:\rollback) remove(W:,1)",
		"retire without folder1", "1 retry | remove(W:,1)",
		"retire without remove1", "1 retry |",
		"retire without folder1 raising", "0 retry W: | " . P.Later . "no folder1>",
		"retire without remove1 raising", "0 retry W: | " . P.Later . "no remove1>",
		"retire before the files are back", "0 retry W: | folder(W:\rollback) " . P.Later . "Bundle recovery bytes must be restored before cleanup: W:\rollback>",
		"retire once committed", "1 retry | remove(W:,1)"]
}

; The workspaces others left.
_bundleSteps_Sweeps() {
	P := bundleStepsPiece
	return ["owner", "0 | process(9) image(9)" . P.Asked,
		"owner without process1", "0 |",
		"owner without image1", "0 |" . P.Asked,
		"owner without myself1", "1 | image(0)",
		"owner without image2", "0 |",
		"owner without process1 raising", "raised Error no process1 |",
		"owner without image1 raising", "1 |",
		"owner without myself1 raising", "0 |",
		"owner without image2 raising", "0 |",
		"owner whose image is itself", "1 | process(9) image(9)" . P.Asked,
		"owner whose image is the driver", "1 | process(9) image(9)" . P.Asked,
		"owner whose image is the former driver", "1 | process(9) image(9)" . P.Asked,
		"owner whose image has no name", "0 | process(9) image(9)" . P.Asked,
		"owner whose number is another", "0 | process(9)",
		"owner called mutated", "0 | process(9) image(9)" . P.Asked,
		"sweep without a process list", "removed 0 kept 0 failed <HOME\bundle.workspace-*: no process list> | debug<[bundle] Stale workspace kept for a later pass: HOME\bundle.workspace-*: no process list>",
		"sweep", "removed 4 kept 1 failed  | process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1)",
		"sweep with an owner alive", "removed 3 kept 2 failed  | process(10) image(10)" . P.Asked . " process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1)",
		"sweep of its own", "removed 5 kept 0 failed  | process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) " . P.Others . "4-2,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1)",
		"sweep of a name without a folder", "removed 5 kept 0 failed  | process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) " . P.Others . "4-2,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1)",
		"sweep refused", "removed 2 kept 1 failed <HOME\bundle.workspace-10-3: held><HOME\bundle.workspace-11-4: held too> | process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1) debug<[bundle] Stale workspace kept for a later pass: HOME\bundle.workspace-10-3: held> debug<[bundle] Stale workspace kept for a later pass: HOME\bundle.workspace-11-4: held too>",
		"later sweep", "left 0 | myself process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) " . P.Others . "4-2,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1) I<Stale bundle workspaces removed: 5 at boot, 5 after boot; 0 kept for a running owner.>",
		"later sweep without a first", "left 0 | myself process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) " . P.Others . "4-2,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1) I<Stale bundle workspaces removed: 0 at boot, 5 after boot; 0 kept for a running owner.>",
		"later sweep refused", "left 0 | myself process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) " . P.Others . "4-2,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1) debug<[bundle] Stale workspace kept for a later pass: HOME\bundle.workspace-10-3: held> W<Stale bundle workspace could not be removed; retried next boot: HOME\bundle.workspace-10-3: held.> I<Stale bundle workspaces removed: 5 at boot, 4 after boot; 0 kept for a running owner.>",
		"sweep at boot", "left 0 removed 5 | myself process(10) image(10)" . P.Asked . " " . P.Others . "10-3,1) process(11) image(11)" . P.Asked . " " . P.Others . "11-4,1) process(15) image(15)" . P.Asked . " remove(HOME\BUNDLE.WORKSPACE-15-1,1) " . P.Others . "4-2,1) process(9) image(9)" . P.Asked . " " . P.Others . "9-1,1)"]
}

; The extractor, and a boot that failed.
_bundleSteps_Commands() {
	P := bundleStepsPiece
	return ["command 1", '"' . P.Tar . '" -x -f "Z:\a.zip" -C "D:\d" |',
		"command 2", "raised ValueError Bundle extraction path cannot be quoted:  |",
		"command 3", "raised ValueError Bundle extraction path cannot be quoted:  |",
		"command 4", 'raised ValueError Bundle extraction path cannot be quoted: Z:\a".zip |',
		"command 5", "raised ValueError Bundle extraction path cannot be quoted: D:\ |",
		"command 6", "raised ValueError Bundle extraction path cannot be quoted: Z:\a\ |",
		"extract", "1 | extractor(" . P.Tar . ') extract("' . P.Tar . '" -x -f "Z:\a.zip" -C "D:\d",Hide)',
		"extract without extractor1", "0 | debug<[bundle] Unzip refused: " . P.Tar . " is missing>",
		"extract without extract1", "1 |",
		"extract without extractor1 answering Integer 1", '1 | extract("' . P.Tar . '" -x -f "Z:\a.zip" -C "D:\d",Hide)',
		"extract without extract1 answering Integer 1", "0 |",
		"extract without extractor1 raising", "raised Error no extractor1 |",
		"extract without extract1 raising", "0 | debug<[bundle] Unzip refused: no extract1>",
		"extract nowhere", "0 | extractor(" . P.Tar . ") debug<[bundle] Unzip refused: Bundle extraction path cannot be quoted: >",
		"fail", "went on | boot-log(" . P.Failed . "5" . P.Ended . " " . P.Box . " exit(1)",
		"fail without boot-log1", "went on | " . P.Box . " exit(1)",
		"fail without box1", "went on | exit(1)",
		"fail without exit1", "went on |",
		"fail without boot-log1 raising", "went on | debug<[bundle] The failure could not be logged: no boot-log1> " . P.Box . " exit(1)",
		"fail without box1 raising", "raised Error no box1 |",
		"fail without exit1 raising", "raised Error no exit1 |",
		"fail without an error", "went on | boot-log(" . P.Failed . "0" . P.Ended . " " . P.Box . " exit(1)",
		"fail for another error", "went on | boot-log(" . P.Failed . "0" . P.Ended . " " . P.Box . " exit(1)",
		"fail by its ports", "went on | own log(" . P.Failed . "6" . P.Ended . " own show(Bundle extraction failed (stage): detail) own exit(1)",
		"fail by its ports without own log1", "went on | own show(Bundle extraction failed (stage): detail) own exit(1)",
		"fail by its ports without own show1", "went on | own exit(1)",
		"fail by its ports without own exit1", "went on |",
		"fail by its ports without own log1 raising", "went on | debug<[bundle] The failure could not be logged: no own log1> own show(Bundle extraction failed (stage): detail) own exit(1)",
		"fail by its ports without own show1 raising", "raised Error no own show1 |",
		"fail by its ports without own exit1 raising", "raised Error no own exit1 |",
		"stamped <> x", "0 |",
		"stamped <__A__> A", "0 |",
		"stamped <__B__> A", "1 |",
		"stamped <1.2> A", "1 |"]
}

_bundleSteps_In(Folder) {
	Expected := _bundleSteps_Install()
	Expected.Push(_bundleSteps_Lists()*)
	Expected.Push(_bundleSteps_Workspaces()*)
	Expected.Push(_bundleSteps_Sweeps()*)
	Expected.Push(_bundleSteps_Commands()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\bundle_steps_body.ahk", '"' . Folder . '"'))
}
_bundleSteps_All() => CoreScratchFolder(_bundleSteps_In)
Test("bundle steps: an installation keeps the previous files until the new ones are in place, whatever is refused (bundle-steps)", _bundleSteps_All)
