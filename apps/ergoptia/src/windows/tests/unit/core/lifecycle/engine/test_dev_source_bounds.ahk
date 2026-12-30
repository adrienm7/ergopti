; tests/unit/core/lifecycle/engine/test_dev_source_bounds.ahk

; ==============================================================================
; MODULE: Developer Source Bound Tests (Windows)
; DESCRIPTION:
; Which roots and gitdirs the developer mode refuses and with which words, what
; counts as a change, how large a burst is still one save, and what a Git
; operation that lasts is reported as. The reload of a saved file is in
; test_dev_source.ahk, whose scratch trees and clock these tests use.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, as « Type: message », "" when it returned.
_DSB_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Runs Body(Lines) with the log captured.
_DSB_Logged(Body) {
	global _LOGGER_DEDUP_KEY
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Lines)
	finally LoggerClearTestSink()
}

_DSB_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}

_DSB_ARootIsPlainAndAbsolute() {
	Driver := "\" . StrReplace(RepoPaths.Ids["ergoptia.windows"], "/", "\")
	for Root in ["C:\clone", "\\server\share\clone"]
		AssertEqual(Root, DevSource_ResolveRoot(Root, Root . Driver, 1))
	for Root in ["clone", "\clone", "C:clone", "C:\clone\", "C:/clone/"]
		AssertEqual("ValueError: The developer root is not a plain absolute clone path: " . Root,
			_DSB_Thrown(DevSource_ResolveRoot.Bind(Root, "C:\clone" . Driver, 1)))
	AssertEqual("ValueError: The developer root names the clone C:\other, but this driver runs from C:\clone" . Driver,
		_DSB_Thrown(DevSource_ResolveRoot.Bind("C:\other", "C:\clone" . Driver, 1)))
	AssertEqual("", DevSource_ResolveRoot("clone", "C:\clone" . Driver, 0), "an installed build does not even read it")
}
Test("dev source: a developer root is a plain absolute path (dev-source-bounds)", _DSB_ARootIsPlainAndAbsolute)

_DSB_TheVariableIsNamed() {
	Folder := A_Temp . "\lifecycle_dev_names_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder . "\core\text\data")
	Path := Folder . "\core\text\data\identifiers.json"
	try {
		for Row in [['{"dev_source":{"environment":"MY_ROOT"}}', ""], ['{"dev_source":{"environment":""}}', "Error: identifiers.json names no dev_source.environment"],
				['{"dev_source":{"environment":5}}', "Error: identifiers.json names no dev_source.environment"]] {
			FileOpen(Path, "w", "UTF-8-RAW").Write(Row[1])
			AssertEqual(Row[2], _DSB_Thrown(DevSource_EnvironmentName.Bind(Folder)))
			if Row[2] == ""
				AssertEqual("MY_ROOT", DevSource_EnvironmentName(Folder))
		}
	} finally DirDelete(Folder, true)
}
Test("dev source: the variable's name comes from the shared identifiers (dev-source-bounds)", _DSB_TheVariableIsNamed)

_DSB_AnIdentifiersFolderIsNoFile() {
	Clone := _DST_Clone(), File := Clone . "\" . StrReplace(RepoPaths.Ids["ergoptia.shared"], "/", "\") . "\core\text\data\identifiers.json"
	try {
		Driver := Clone . "\" . StrReplace(RepoPaths.Ids["ergoptia.windows"], "/", "\")
		AssertEqual(Clone, DevSource_DeriveRoot(Driver))
		AssertEqual(Clone, DevSource_DeriveRoot(Clone . StrUpper(SubStr(Driver, StrLen(Clone) + 1))), "Windows names have no case")
		AssertEqual("", DevSource_DeriveRoot(Driver . "\core"), "only the driver's own folder")
		FileDelete(File)
		DirCreate(File)
		AssertEqual("", DevSource_DeriveRoot(Driver), "a folder of that name is not this repository")
	} finally DirDelete(Clone, true)
}
Test("dev source: a clone is known by its identifiers file (dev-source-bounds)", _DSB_AnIdentifiersFolderIsNoFile)

_DSB_AGitFileIsFollowed() {
	Clone := _DST_Clone("none")
	try {
		DirCreate(Clone . "\elsewhere\wt"), DirCreate(Clone . "\élan\wt")
		for Row in [["gitdir: elsewhere/wt", Clone . "\elsewhere\wt"], ["gitdir: élan/wt", Clone . "\élan\wt"], ["# note`r`ngitdir:`t" . StrReplace(Clone, "\", "/") . "/elsewhere/wt `r`n", Clone . "\elsewhere\wt"],
				["gitdir: " . StrReplace(SubStr(Clone, 3), "\", "/") . "/elsewhere/wt", Clone . "\elsewhere\wt"]] {
			FileOpen(Clone . "\.git", "w", "UTF-8-RAW").Write(Row[1])
			AssertEqual(Row[2], DevSource_GitDir(Clone))
		}
		FileOpen(Clone . "\.git", "w", "UTF-8-RAW").Write("nothing")
		AssertEqual("Error: The .git file of the developer clone names no gitdir: " . Clone . "\.git", _DSB_Thrown(DevSource_GitDir.Bind(Clone)))
		FileAppend("", Clone . "\plain")
		FileOpen(Clone . "\.git", "w", "UTF-8-RAW").Write("gitdir: plain")
		AssertEqual("Error: The gitdir of the developer clone does not exist: " . Clone . "\plain", _DSB_Thrown(DevSource_GitDir.Bind(Clone)),
			"a file is no gitdir")
	} finally DirDelete(Clone, true)
}
Test("dev source: a worktree's .git file leads to its gitdir (dev-source-bounds)", _DSB_AGitFileIsFollowed)

_DSB_WhatChanged() {
	for Row in [[Map(), Map(), ""], [Map("a", "1|2"), Map("a", "1|2"), ""], [Map("a", "1|2"), Map("a", "1|3"), "a"],
			[Map("a", "1|2"), Map("a", "2|2"), "a"], [Map("a", "x"), Map(), "a"], [Map(), Map("a", "x"), "a"],
			[Map("a", "x", "b", "y", "c", "z"), Map("b", "y", "c", "w", "d", "v"), "c,d,a"]]
		AssertEqual(Row[3], _RTP_Join(DevSource_SnapshotChanges(Row[1], Row[2])), "row " . A_Index)
}
Test("dev source: an added, removed or rewritten file is a change (dev-source-bounds)", _DSB_WhatChanged)

_DSB_ABurstUpToTheThreshold(Lines) {
	global _DST_Reloads, _DST_Arms, _DevSourceWatcher
	_DST_Reloads := 0, _DST_Arms := []
	Root := _DST_Tree()
	try {
		AssertEqual("Error: The developer source watcher needs the clone's gitdir: " . Root . "\absent",
			_DSB_Thrown(DevSourceWatcher_Start.Bind(Root, Root . "\absent", _DST_Reload, _DST_Arm, _DST_Now)))
		AssertEqual(0, _DevSourceWatcher, "a refused start leaves no watcher")
		_DevSourceWatcherTick()
		DevSourceWatcher_Start(Root, "", _DST_Reload, _DST_Arm, _DST_Now)
		AssertEqual(1, _DSB_Count(Lines, "Developer source watcher started on " . Root . " (2 file(s)); Git operations are read in no gitdir (the tree has no .git)."))
		Threshold := TimingsGet("ui", "dev_source_bulk_threshold")
		loop Threshold
			FileAppend("; source`n", Root . "\infra\burst_" . A_Index . ".ahk", "UTF-8")
		_DST_Poll()
		_DST_Poll()
		AssertEqual(1, _DST_Reloads, "a burst of the threshold itself is one ordinary save")
		AssertEqual(1, _DSB_Count(Lines, Threshold . " saved source files settled across the tree (first "))
		FileAppend("; more`n", Root . "\infra\a.ahk", "UTF-8")
		_DST_Poll()
		_DST_Poll()
		AssertEqual(2, _DST_Reloads)
		AssertEqual(1, _DSB_Count(Lines, "Saved source " . Root . "\infra\a.ahk settled; reloading the driver."))
	} finally {
		DevSourceWatcher_Stop()
		DirDelete(Root, true)
	}
	AssertEqual(1, _DSB_Count(Lines, "Developer source watcher stopped."))
	AssertEqual("1000,0", _RTP_Join(_DST_Arms), "one poll a second, then none")
	DevSourceWatcher_Stop()
	AssertEqual(1, _DSB_Count(Lines, "Developer source watcher stopped."), "a second stop does nothing")
}
Test("dev source: a burst waits only past the threshold (dev-source-bounds)", () => _DSB_Logged(_DSB_ABurstUpToTheThreshold))

_DSB_AGitHoldIsPaired(Lines) {
	Folder := A_Temp . "\lifecycle_git_hold_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	Watcher := Map("git_dir", Folder, "git_hold", "", "git_hold_since", 0, "git_hold_reported", false, "last_change", 5)
	ReportMs := TimingsGet("ui", "dev_source_git_hold_report_ms")
	try {
		AssertEqual(1, _DevSourceGitSettled(Watcher, 1000), "no operation, no hold")
		AssertEqual(0, Lines.Length)
		FileAppend("", Folder . "\MERGE_HEAD")
		for Row in [[1000, 0], [1000 + ReportMs - 1, 0], [1000 + ReportMs, 1], [1000 + ReportMs + 5000, 1]] {
			AssertEqual(0, _DevSourceGitSettled(Watcher, Row[1]))
			AssertEqual(1, _DSB_Count(Lines, "Holding the reload while a Git operation rewrites the tree (MERGE_HEAD)…"), "the hold is said once")
			AssertEqual(Row[2], _DSB_Count(Lines, "A Git operation has held the reload for " . ReportMs . " ms (MERGE_HEAD in " . Folder . ")"),
				"a hold is reported on its bound, once: " . Row[1])
		}
		AssertEqual(5, Watcher["last_change"])
		FileDelete(Folder . "\MERGE_HEAD")
		AssertEqual(0, _DevSourceGitSettled(Watcher, 9000), "the end restarts the quiet time")
		AssertEqual(9000, Watcher["last_change"])
		AssertEqual("", Watcher["git_hold"])
		AssertEqual(1, _DSB_Count(Lines, "The Git operation ended after 8000 ms; the reload waits for the tree to settle."))
		AssertEqual(1, _DevSourceGitSettled(Watcher, 9001))
		FileAppend("", Folder . "\MERGE_HEAD")
		_DevSourceGitSettled(Watcher, 10000)
		AssertEqual(0, Watcher["git_hold_reported"], "a second operation has a report of its own")
		AssertEqual(10000, Watcher["git_hold_since"])
	} finally DirDelete(Folder, true)
}
Test("dev source: a Git operation that lasts is reported once (dev-source-bounds)", () => _DSB_Logged(_DSB_AGitHoldIsPaired))
