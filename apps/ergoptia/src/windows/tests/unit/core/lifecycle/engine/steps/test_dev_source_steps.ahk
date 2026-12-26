; tests/unit/core/lifecycle/engine/steps/test_dev_source_steps.ahk

; ==============================================================================
; MODULE: Source Of A Developer
; DESCRIPTION:
; The clone a driver runs from, its Git folder, then its files watched and the reload
; once they settle (dev_source_body.ahk). A line is what is given, the state after each
; tick, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk
#Include %A_LineFile%\..\..\..\..\..\..\unit\core\fs\scratch_folder.ahk

; Texts several lines share.
class __DSSPiece {
	static Watched := "watch(HOME\tree,1,27) timer(_DevSourceWatcherTick,1000) I<Developer source watcher started on HOME\tree (4 file(s)); Git operations are read in "
	static Held := "S<Holding the reload while a Git operation rewrites the tree (index.lock)…>"
	static Four := " / - files 4 burst "
	static Stop := "I<Developer source watcher stopped.>"
}

; The clone and its Git folder.
___DSS_Clone() {
	return ["name, a number", "raised Error identifiers.json names no dev_source.environment |",
		"name, absent", "raised UnsetItemError Item has no value. at Given [dev_source] |",
		"name, empty", "raised Error identifiers.json names no dev_source.environment |",
		"name, whole", "DEV |",
		"clone, installed", "- |",
		"clone, derived", "HOME\clone |",
		"clone, derived in slashes", "HOME\clone |",
		"clone, derived in capitals", "HOME\clone |",
		"clone, elsewhere", "- |",
		"clone, without Git", "- |",
		"clone, without its shared folder", "- |",
		"clone, its declaration a folder", "- |",
		"clone, named", "C:\dev |",
		"clone, named beside", "raised ValueError The developer root is not a plain absolute clone path: dev |",
		"clone, named by a drive", "raised ValueError The developer root is not a plain absolute clone path: C:\ |",
		"clone, named by one slash", "raised ValueError The developer root is not a plain absolute clone path: \dev |",
		"clone, named elsewhere", "raised ValueError The developer root names the clone C:\dev, but this driver runs from C:\other\DRIVER |",
		"clone, named in another case", "c:\DEV |",
		"clone, named in slashes", "C:\dev |",
		"clone, named on a server", "\\host\dev |",
		"clone, named with an end", "raised ValueError The developer root is not a plain absolute clone path: C:\dev\ |",
		"origin of none", "- |",
		"origin named", "the developer variable |",
		"origin derived", "the script location |",
		"Git folder", "HOME\clone\.git |",
		"no Git folder", "- |",
		"Git file without folder", "raised Error The .git file of the developer clone names no gitdir: HOME\clone\.git |",
		"Git file to nowhere", "raised Error The gitdir of the developer clone does not exist: C:\nowhere\at\all |",
		"Git file", "HOME\work |",
		"Git file in slashes", "HOME\work |",
		"Git file beside", "HOME\clone\..\work |",
		"Git file to a file", "raised Error The gitdir of the developer clone does not exist: HOME\clone\..\work\HEAD |",
		"no operation", "- |",
		"operation nowhere", "- |",
		"operation nowhere, with every file there", "- |",
		"operation index.lock", "index.lock |",
		"operation MERGE_HEAD", "MERGE_HEAD |",
		"operation CHERRY_PICK_HEAD", "CHERRY_PICK_HEAD |",
		"operation REVERT_HEAD", "REVERT_HEAD |",
		"operation rebase-merge\head-name", "rebase-merge\head-name |",
		"operation rebase-apply\head-name", "rebase-apply\head-name |",
		"files", "4 HOME\tree\core\a.ahk HOME\tree\core\deep\b.ahk HOME\tree\core\tests\d.ahk HOME\tree\main.ahk |",
		"files of nowhere", "0 |",
		"changes", "b d c |",
		"no change", "- |",
		"installed paths, not local", "1 | local",
		"root", "- | local environment(DEV)",
		"root again", "| |",
		"installed paths", "0 | local"]
}

; The files watched.
___DSS_Watch() {
	P := __DSSPiece
	return ["watch", "watching files 4 burst 0 last 0 held '' since 0 said 0 | " . P.Watched . "HOME\work.>",
		"watch without watch1", "watching files 4 burst 0 last 0 held '' since 0 said 0 | timer(_DevSourceWatcherTick,1000) I<Developer source watcher started on HOME\tree (4 file(s)); Git operations are read in HOME\work.>",
		"watch without watch1 raising", "raised Error no watch1 |",
		"watch without Git", "watching files 4 burst 0 last 0 held '' since 0 said 0 | " . P.Watched . "no gitdir (the tree has no .git).>",
		"watch twice", "raised Error The developer source watcher is already running | " . P.Watched . "HOME\work.>",
		"watch a Git folder gone", "raised Error The developer source watcher needs the clone's gitdir: HOME\gone |",
		"watch a Git file", "raised Error The developer source watcher needs the clone's gitdir: HOME\work\HEAD |",
		"watch by the clock of Windows", "1 |",
		"tick idle", "- |",
		"tick unchanged", P.Four . "0 last 0 held '' since 0 said 0 | changed(notice)",
		"tick for nothing", P.Four . "0 last 0 held '' since 0 said 0 | changed(notice)",
		"saved", P.Four . "1 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0 | changed(notice) changed(notice) I<Saved source HOME\tree\main.ahk settled; reloading the driver.> reload changed(notice)",
		"saved, no notice", P.Four . "0 last 0 held '' since 0 said 0" . P.Four . "0 last 0 held '' since 0 said 0 | changed(notice) changed(notice)",
		"saved, notice once", P.Four . "1 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0 | changed(notice) changed(notice) I<Saved source HOME\tree\main.ahk settled; reloading the driver.> reload changed(notice)",
		"saved twice", P.Four . "1 last 1000 held '' since 0 said 0" . P.Four . "2 last 2000 held '' since 0 said 0" . P.Four . "0 last 2000 held '' since 0 said 0" . P.Four . "0 last 2000 held '' since 0 said 0 | changed(notice) changed(notice) changed(notice) I<2 saved source files settled across the tree (first HOME\tree\core\a.ahk); reloading the driver.> reload changed(notice)",
		"another file", P.Four . "0 last 0 held '' since 0 said 0" . P.Four . "0 last 0 held '' since 0 said 0 | changed(notice) changed(notice)",
		"removed", " / - files 3 burst 1 last 1000 held '' since 0 said 0 / - files 3 burst 0 last 1000 held '' since 0 said 0 | changed(notice) changed(notice) I<Saved source HOME\tree\core\a.ahk settled; reloading the driver.> reload",
		"many saved", P.Four . "3 last 1000 held '' since 0 said 0" . P.Four . "3 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0 | changed(notice) changed(notice) changed(notice) I<3 saved source files settled across the tree (first HOME\tree\core\a.ahk); reloading the driver.> reload changed(notice)",
		"two saved", P.Four . "2 last 1000 held '' since 0 said 0" . P.Four . "0 last 1000 held '' since 0 said 0 | changed(notice) changed(notice) I<2 saved source files settled across the tree (first HOME\tree\core\a.ahk); reloading the driver.> reload",
		"Git at work", P.Four . "1 last 1000 held '' since 0 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 1" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 1" . P.Four . "1 last 3000 held '' since 1100 said 1" . P.Four . "0 last 3000 held '' since 1100 said 1 | changed(notice) changed(notice) " . P.Held . " changed(notice) changed(notice) W<A Git operation has held the reload for 700 ms (index.lock in HOME\work); a stale lock blocks it until removed.> changed(notice) changed(notice) OK<The Git operation ended after 1900 ms; the reload waits for the tree to settle.> changed(notice) I<Saved source HOME\tree\main.ahk settled; reloading the driver.> reload",
		"Git at work again", P.Four . "1 last 1000 held '' since 0 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 1" . P.Four . "1 last 1900 held '' since 1100 said 1" . P.Four . "1 last 1900 held 'index.lock' since 1901 said 0" . P.Four . "1 last 1900 held 'index.lock' since 1901 said 0" . P.Four . "1 last 1900 held 'index.lock' since 1901 said 1" . P.Four . "1 last 2800 held '' since 1901 said 1" . P.Four . "0 last 2800 held '' since 1901 said 1 | changed(notice) changed(notice) " . P.Held . " changed(notice) W<A Git operation has held the reload for 700 ms (index.lock in HOME\work); a stale lock blocks it until removed.> changed(notice) OK<The Git operation ended after 800 ms; the reload waits for the tree to settle.> changed(notice) " . P.Held . " changed(notice) changed(notice) W<A Git operation has held the reload for 799 ms (index.lock in HOME\work); a stale lock blocks it until removed.> changed(notice) OK<The Git operation ended after 899 ms; the reload waits for the tree to settle.> changed(notice) I<Saved source HOME\tree\main.ahk settled; reloading the driver.> reload",
		"Git at work, then another operation", P.Four . "1 last 1000 held '' since 0 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 0" . P.Four . "1 last 1000 held 'index.lock' since 1100 said 0" . P.Four . "1 last 1300 held '' since 1100 said 0 | changed(notice) changed(notice) " . P.Held . " changed(notice) changed(notice) OK<The Git operation ended after 200 ms; the reload waits for the tree to settle.>",
		"Git at work, many saved", P.Four . "3 last 1000 held '' since 0 said 0" . P.Four . "3 last 1000 held 'index.lock' since 1600 said 0" . P.Four . "3 last 1700 held '' since 1600 said 0" . P.Four . "3 last 1700 held '' since 1600 said 0" . P.Four . "0 last 1700 held '' since 1600 said 0 | changed(notice) changed(notice) " . P.Held . " changed(notice) OK<The Git operation ended after 100 ms; the reload waits for the tree to settle.> changed(notice) changed(notice) I<3 saved source files settled across the tree (first HOME\tree\core\a.ahk); reloading the driver.> reload",
		"stop", "- idle | timer(_DevSourceWatcherTick,0) unwatch(notice) " . P.Stop,
		"stop without unwatch1", "- idle | W<Developer source watcher could not close its change notification: Win32 N.> " . P.Stop,
		"stop without unwatch1 raising", "raised Error no unwatch1 |",
		"stop idle", "- |",
		"stop held", "- idle | timer(_DevSourceWatcherTick,0) unwatch(notice) W<Developer source watcher stopped while a Git operation (index.lock) held its reload.> " . P.Stop]
}

___DSS_In(Folder) {
	Expected := ___DSS_Clone()
	Expected.Push(___DSS_Watch()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\dev_source_body.ahk", '"' . Folder . '"'))
}
___DSS_All() => CoreScratchFolder(___DSS_In)
Test("developer source: one save gives one reload, never while Git rewrites the tree (developer-source)", ___DSS_All)
