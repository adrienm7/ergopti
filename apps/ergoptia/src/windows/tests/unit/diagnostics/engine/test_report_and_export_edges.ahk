; tests/unit/diagnostics/engine/test_report_and_export_edges.ahk

; ==============================================================================
; MODULE: Report Text And Log Export Edge Tests (Windows)
; DESCRIPTION:
; A lone surrogate in an issue link, the case of its placeholders, what the
; redaction leaves alone, the UTF-8 read of a staged log, the folder an export
; with nothing to do leaves in place, a closed error window's page, and the
; refusals of the startup full-save receipt.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Issue Links =======
; ==============================
; ==============================

_RAE_Surrogates() {
	AssertEqual("a%EF%BF%BD", IssueLink_PercentEncode("a" . Chr(0xDC00)), "a lone low surrogate keeps its neighbor")
	AssertEqual("%EF%BF%BDa", IssueLink_PercentEncode(Chr(0xD800) . "a"), "a lone high surrogate keeps its neighbor")
	AssertEqual("%F0%9F%98%80", IssueLink_PercentEncode(Chr(0x1F600)))
}
Test("issue link: only a real surrogate pair is read as one character (issue-link-surrogates)", _RAE_Surrogates)

_RAE_Placeholders() {
	Templates := Map("templates", Map("bug", Map("file", "bug.yml", "title_prefix", "", "fields", [])),
		"max_url_bytes", 500, "truncation_marker", "…",
		"issue_new_url", "https://host.invalid/{owner}/{REPO}/{repo}/new")
	Url := IssueLink_BuildUrl(Templates, Map("owner", "o", "repo", "r"), "bug", Map())
	AssertContains(Url, "/o/{REPO}/r/new", "a placeholder is matched with its case")
}
Test("issue link: placeholders are case sensitive (issue-link-placeholders)", _RAE_Placeholders)





; ============================
; ============================
; ======= 2/ Redaction =======
; ============================
; ============================

_RAE_Redact(Text) {
	return Redact_Apply(Text, _TRE_Rules(), Map())
}

_RAE_EmptyProfileName() {
	Text := "C:\Users\\file.txt and more"
	AssertEqual(Text, _RAE_Redact(Text), "a profile folder with no name is left as it is")
}
Test("redaction: an empty profile folder name changes nothing (redact-empty-profile)", _RAE_EmptyProfileName)

_RAE_BrokenQuote() {
	Rules := _TRE_Rules()
	Out := _RAE_Redact('password="abcdefghijklmnop\' . "`nthe next line stays")
	AssertContains(Out, "`nthe next line stays", "a backslash at a line's end does not reach the next line")
	AssertContains(Out, Rules["secret_placeholder"])
}
Test("redaction: an unclosed quoted value ends with its line (redact-quote-line)", _RAE_BrokenQuote)





; =============================
; =============================
; ======= 3/ Log Export =======
; =============================
; =============================

_RAE_StagedUtf8() {
	Folder := A_Temp . "\lw_rae_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Folder)
	Encoding := A_FileEncoding
	try {
		FileAppend("été", Folder . "\source.log", "UTF-8-RAW")
		FileEncoding("CP1252")
		LogExportFiles_StageScrubbed(Folder . "\source.log", Folder . "\target.log", (Text) => Text)
		AssertEqual("été", FileRead(Folder . "\target.log", "UTF-8"), "a log is read as UTF-8 whatever the default")
	} finally {
		FileEncoding(Encoding)
		DirDelete(Folder, true)
	}
}
Test("log export: a staged log is read as UTF-8 (log-export-utf8)", _RAE_StagedUtf8)

_RAE_NothingToExport() {
	Folder := A_Temp . "\lw_rae_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Folder . "\logs")
	DirCreate(Folder . "\default")
	DirCreate(Folder . "\mutated")
	Working := A_WorkingDir
	Told := []
	try {
		SetWorkingDir(Folder)
		AssertTrue(_LogExport_Archive(Map("logs_dir", Folder . "\logs\", "default_dir", Folder . "\default\",
			"notify", (Args*) => Told.Push(Args), "run_wait", (*) => 0)) != false)
		AssertTrue(DirExist(Folder . "\mutated") != "", "an export with nothing to do removes no folder")
	} finally {
		SetWorkingDir(Working)
		DirDelete(Folder, true)
	}
}
Test("log export: nothing to export removes nothing (log-export-nothing)", _RAE_NothingToExport)

_RAE_Raised(Fn) {
	try Fn.Call()
	catch as Err
		return Err
	throw Error("nothing was raised")
}

_RAE_ExportRefusals() {
	Err := _RAE_Raised(() => LogExport_WindowDates("2026-02-30", 1))
	AssertEqual("LogExport_WindowDates", Err.What)
	Err := _RAE_Raised(() => LogExport_Select([]))
	AssertTrue(Err is TypeError)
	AssertEqual("LogExport_Select: the listing must be a Map.", Err.Message)
}
Test("log export: an impossible date and a listing that is no Map are refused (log-export-refusals)",
	_RAE_ExportRefusals)





; ===============================
; ===============================
; ======= 4/ Error Window =======
; ===============================
; ===============================

_RAE_NoSession() {
	global _ED_WindowEpoch, _ED_Session
	_EDW_Open([])
	_ED_Session := 0
	Performed := []
	for Raw in ["ready", '{"action":"copy"}']
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, Raw, (Args*) => (Performed.Push(Args), Map("ok", true)))
	AssertEqual(0, Performed.Length)
	AssertFalse(InStr(_EDX_Logged(), "could not be initialized"), "a window with no report answers nothing")
}
Test("error window: a message without a report is ignored (error-dialog-no-session)",
	_EDX_Isolated.Bind(_RAE_NoSession))





; ====================================
; ====================================
; ======= 5/ Startup Receipts ========
; ====================================
; ====================================

; Runs a full-save publication whose drain answers Result and leaves Committed.
_RAE_FullSave(Generations, Drain) {
	global _SSR_Nonce
	Folder := _SSR_Folder()
	Saved := _SSR_Boot()
	Owner := _ConfigFullSaveCoordinator()
	State := _SSR_Coordinator(Generations*)
	try {
		_ConfigFullSaveCoordinator(State)
		_ConfigDrainFullSave.DefineProp("Call", { Call: (Self, *) => Drain.Call(State) })
		try {
			Err := _RAE_Raised(() => StartupSmokePublishFullSave(Folder, _SSR_Nonce))
			AssertFalse(FileExist(Folder . "\full-save.json"))
			return Err
		} finally _ConfigDrainFullSave.DeleteProp("Call")
	} finally {
		_ConfigFullSaveCoordinator(Owner)
		_SSR_Restore(Saved)
		DirDelete(Folder, true)
	}
}

_RAE_FailedDrain() {
	global CONFIG_SAVE_OK
	; The generations move on, but the drain itself reports no success.
	Err := _RAE_FullSave([3, 2, 2], (State) => (State.committed_generation := 3, State.settled_generation := 3,
		CONFIG_SAVE_OK + 1))
	AssertEqual("The startup full save did not acknowledge its existing boot generation.", Err.Message)
}
Test("startup receipts: a drain that reports a failure publishes nothing (startup-full-save-failed)", _RAE_FailedDrain)

_RAE_Uncommitted() {
	global CONFIG_SAVE_OK
	Err := _RAE_FullSave([3, 2, 3], (State) => CONFIG_SAVE_OK)
	AssertEqual("The startup boot full-save generation is not committed.", Err.Message)
}
Test("startup receipts: a settled but uncommitted generation publishes nothing (startup-full-save-uncommitted)",
	_RAE_Uncommitted)

_RAE_NoGeneration() {
	Err := _RAE_FullSave([0, 0, 0], (State) => 0)
	AssertEqual("The startup probe has no accepted boot full-save generation.", Err.Message)
}
Test("startup receipts: a boot without a full save says so (startup-full-save-none)", _RAE_NoGeneration)
