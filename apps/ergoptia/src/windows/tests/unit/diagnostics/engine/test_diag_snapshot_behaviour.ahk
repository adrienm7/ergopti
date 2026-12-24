; tests/unit/diagnostics/engine/test_diag_snapshot_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostic Snapshot Behaviour (Windows)
; DESCRIPTION:
; Value quoting, home folding, the checked-out commit read from a throwaway
; repository layout, feature counting and the collected boot lines.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Rendering =======
; ============================
; ============================

_DSB_RenderValue() {
	AssertEqual("unknown", DiagSnapshot_RenderValue())
	AssertEqual("unknown", DiagSnapshot_RenderValue(""))
	AssertEqual("0", DiagSnapshot_RenderValue(0))
	AssertEqual("plain", DiagSnapshot_RenderValue("plain"))
	AssertEqual('"a b"', DiagSnapshot_RenderValue("a b"))
	AssertEqual('"a b"', DiagSnapshot_RenderValue("a`tb"))
	AssertEqual('"a  b"', DiagSnapshot_RenderValue("a`r`nb"), "the line stays one line")
	AssertEqual("a'b", DiagSnapshot_RenderValue('a"b'), "a double quote cannot break the quoting")
}
Test("diagnostic snapshot: values are quoted only when they hold a space", _DSB_RenderValue)

_DSB_Format() {
	Line := DiagSnapshot_Format(Map("driver", "windows", "boot_ms", 12, "extra", "ignored"))
	AssertEqual(1, InStr(Line, "Diagnostic snapshot (driver=windows version=unknown commit=unknown "), Line)
	AssertTrue(InStr(Line, " features_enabled=unknown boot_ms=12).") == StrLen(Line) - StrLen(" features_enabled=unknown boot_ms=12).") + 1, Line)
	AssertFalse(InStr(Line, "ignored"), "only the contract's fields are written")
	Empty := DiagSnapshot_Format("not a map")
	AssertEqual(1, InStr(Empty, "Diagnostic snapshot (driver=unknown "), Empty)
	AssertEqual("Diagnostics", DiagSnapshot_Module())
}
Test("diagnostic snapshot: every contract field is written, absent ones as unknown", _DSB_Format)

_DSB_RedactHome() {
	Home := "C:\Users\bob\"
	AssertEqual("~\x", DiagSnapshot_RedactHome("c:\users\BOB\x", Home), "the trailing separator and case do not matter")
	AssertEqual("~/x", DiagSnapshot_RedactHome("C:\Users\bob/x", Home))
	AssertEqual("~", DiagSnapshot_RedactHome("C:\Users\bob", Home))
	AssertEqual("C:\Users\bobby\x", DiagSnapshot_RedactHome("C:\Users\bobby\x", Home), "a sibling folder is not home")
	AssertEqual("D:\x", DiagSnapshot_RedactHome("D:\x", Home))
	AssertEqual("D:\x", DiagSnapshot_RedactHome("D:\x", ""))
	AssertEqual("\x", DiagSnapshot_RedactHome("\x", "\"), "a home of separators only matches nothing")
	AssertEqual("", DiagSnapshot_RedactHome("", Home))
}
Test("diagnostic snapshot: only paths under the profile become ~", _DSB_RedactHome)





; =========================================
; =========================================
; ======= 2/ The Checked-out Commit =======
; =========================================
; =========================================

global _DSB_SHA := "0123456789abcdef0123456789abcdef01234567"

; Writes Files (relative path -> content) in a fresh directory, then runs Body.
_DSB_InTree(Files, Body) {
	Root := A_Temp . "\diag_dsb_" . A_TickCount . "_" . Random(1000, 999999)
	try {
		for Name, Content in Files {
			SplitPath(Root . "\" . Name, , &Dir)
			DirCreate(Dir)
			FileAppend(Content, Root . "\" . Name, "UTF-8-RAW")
		}
		Body.Call(Root)
	} finally {
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

_DSB_Commit(Files, Expected, Start := "", Full := false) {
	_DSB_InTree(Files, (Root) => AssertEqual(Expected, DiagSnapshot_GitCommit(Root . Start, Full)))
}

_DSB_GitHeads() {
	global _DSB_SHA
	Sha := _DSB_SHA
	Short := "012345678"
	_DSB_Commit(Map(".git\HEAD", Sha . "`r`n"), Short)
	_DSB_Commit(Map(".git\HEAD", Sha), Sha, "", true)
	_DSB_Commit(Map(".git\HEAD", Sha, "a\b\f", "x"), Short, "\a\b\")
	_DSB_Commit(Map(".git\HEAD", "garbage"), "")
	_DSB_Commit(Map(".git\HEAD", SubStr(Sha, 1, 39)), "")
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/dev`n", ".git\refs\heads\dev", Sha . "`n"), Short)
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/dev", ".git\refs\heads\dev", Sha), Sha, "", true)
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/dev", ".git\refs\heads\dev", "not a sha"), "")
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/dev"), "")
}
Test("diagnostic snapshot: HEAD is read detached or through its ref", _DSB_GitHeads)

_DSB_GitPacked() {
	global _DSB_SHA
	Other := "fedcba9876543210fedcba9876543210fedcba98"
	Packed := "# pack-refs`n" . Other . " refs/heads/dev-old`n" . _DSB_SHA . " refs/heads/dev`n" . Other . " refs/heads/main`n"
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/dev", ".git\packed-refs", Packed), "012345678")
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/de", ".git\packed-refs", Packed), "")
}
Test("diagnostic snapshot: a packed ref matches its whole name", _DSB_GitPacked)

_DSB_GitWorktrees() {
	global _DSB_SHA
	Files := Map("wt\.git", "gitdir: ../main/.git/worktrees/wt`n",
		"main\.git\worktrees\wt\HEAD", "ref: refs/heads/dev",
		"main\.git\worktrees\wt\commondir", "../..",
		"main\.git\refs\heads\dev", _DSB_SHA)
	_DSB_Commit(Files, "012345678", "\wt")
	_DSB_InTree(Map("gd\HEAD", _DSB_SHA), _DSB_AbsolutePointer)
}

_DSB_AbsolutePointer(Root) {
	DirCreate(Root . "\wt\sub")
	FileAppend("gitdir: " . Root . "\gd", Root . "\wt\.git", "UTF-8-RAW")
	AssertEqual("012345678", DiagSnapshot_GitCommit(Root . "\wt\sub"), "an absolute gitdir pointer is used as written")
}
Test("diagnostic snapshot: a linked worktree follows its gitdir and common directory", _DSB_GitWorktrees)





; ====================================
; ====================================
; ======= 3/ Environment Facts =======
; ====================================
; ====================================

_DSB_CountFeatures() {
	Tree := Map("a", 1, "b", 0, "c", 2, "d", "1", "e", -1, "f", Map("g", true, "h", Map("i", 0, "j", "text")), "k", [1])
	Counts := DiagSnapshot_CountFeatures(Tree)
	AssertEqual(2, Counts["enabled"])
	AssertEqual(4, Counts["total"], "only 0 and 1 integers are switches")
	AssertEqual(0, DiagSnapshot_CountFeatures([1, 1])["total"])
}
Test("diagnostic snapshot: only boolean leaves are counted as features", _DSB_CountFeatures)

_DSB_Architecture() {
	for Row in [[0, "x86"], [5, "arm"], [6, "ia64"], [9, "x64"], [12, "arm64"]]
		AssertEqual(Row[2], DiagSnapshot_NativeArchitecture(_DSB_Writer(Row[1])))
	AssertThrows(DiagSnapshot_NativeArchitecture.Bind(_DSB_Writer(1)), "an unknown architecture is not guessed")
}

_DSB_Writer(Code) {
	return (Info) => NumPut("UShort", Code, Info, 0)
}
Test("diagnostic snapshot: the processor architecture is read from SYSTEM_INFO", _DSB_Architecture)

_DSB_Probe() {
	return DiagCallerName(-1)
}

_DSB_Outer() {
	return _DSB_Inner()
}

_DSB_Inner() {
	return DiagCallerName(-2)
}

_DSB_Callers() {
	AssertEqual("_DSB_Probe", _DSB_Probe())
	AssertEqual("_DSB_Outer", _DSB_Outer())
}
Test("diagnostic snapshot: the caller name is the requested stack frame", _DSB_Callers)

_DSB_ResidentRow() {
	Preconditions := ["a"]
	Row := _DiagSnapshot_ResidentRow("ai", ["x", "y"], Preconditions)
	AssertEqual("ai", Row["id"])
	AssertEqual("UNRUN", Row["status"])
	AssertEqual("unexecuted", Row["scope"])
	AssertEqual("resident_owner_unavailable", Row["reason"])
	AssertEqual(-1, Row["values"]["x"])
	AssertEqual(-1, Row["values"]["y"])
	AssertEqual(2, Row["values"].Count)
	AssertEqual(0, Row["duration_ms"])
	AssertFalse(Row["scenario_qualified"])
	AssertEqual(0, Row["errors"].Length)
	Preconditions.Push("b")
	AssertEqual(1, Row["preconditions"].Length, "each row owns its preconditions")
}
Test("diagnostic snapshot: an unobserved resident row is explicit", _DSB_ResidentRow)





; ===================================
; ===================================
; ======= 4/ Collect and Emit =======
; ===================================
; ===================================

_DSB_Collect() {
	global Features, _ConfigDir
	SavedFeatures := Features, SavedConfig := _ConfigDir
	try {
		Features := Map("a", 1, "b", 0, "c", Map("d", 1))
		_ConfigDir := EnvGet("USERPROFILE") . "\cfg"
		Values := DiagSnapshot_Collect(1234)
		AssertEqual("windows", Values["driver"])
		AssertEqual("win32", Values["display"])
		AssertEqual(1234, Values["boot_ms"])
		AssertEqual("2/3", Values["features_enabled"])
		AssertEqual("~\cfg", Values["config_dir"])
		AssertEqual(A_IsAdmin ? "true" : "false", Values["elevated"])
		AssertEqual("AutoHotkey " . A_AhkVersion, Values["runtime"])
		AssertTrue(RegExMatch(Values["keyboard_layout"], "^(|0x[0-9A-F]{8})$") > 0, Values["keyboard_layout"])
		Line := DiagSnapshot_EarlyLine()
		AssertEqual(1, InStr(Line, "Boot environment (pid="), Line)
		AssertContains(Line, " compiled=false version=")
		AssertContains(Line, " config_dir=~\cfg).")
		AssertFalse(InStr(Line, "boot_ms"), "nothing is known about boot duration yet")
		Message := DiagSnapshot_Emit(77)
		AssertContains(Message, " features_enabled=2/3 boot_ms=77).")
		Logged := ""
		for _, Entry in LoggerRingBufferSnapshot()
			Logged .= Entry . "`n"
		AssertContains(Logged, "[Diagnostics] " . Message)
	} finally {
		Features := SavedFeatures, _ConfigDir := SavedConfig
	}
}
Test("diagnostic snapshot: collected values are rendered into the boot lines", _DSB_Collect)
