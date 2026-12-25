; tests/unit/diagnostics/ui/healthcheck/test_collection_completion_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Collection Completion Tests
; DESCRIPTION:
; How a collection session acknowledges its archive, leaves with the
; application, opens its result and runs the guided check. The shell and the
; guided window are recorders: nothing is launched or shown.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk
#Include ../../../../fixtures/diagnostics_collection_session.ahk





; =============================
; =============================
; ======= 1/ Completion =======
; =============================
; =============================

_HCSB_Acknowledged(D, Changes := 0) {
	if !FileExist(D.Archive)
		FileAppend("synthetic archive", D.Archive, "UTF-8-RAW")
	Ack := Map("schema_version", 1, "session_id", D.Id, "archive_committed", 1, "bytes", FileGetSize(D.Archive),
		"sha256", CryptoSha256Bytes(FileRead(D.Archive, "RAW")))
	if Changes is Map
		for Key, Change in Changes
			Ack[Key] := Change
	return _HC_ValueToJson(Ack)
}

_HCSB_AckRules(Variant, D) {
	Changes := Map(
		"version", Map("schema_version", 2), "text version", Map("schema_version", "1"), "session", Map("session_id", "x"),
		"not committed", Map("archive_committed", 0), "text commit", Map("archive_committed", "1"), "extra key", Map("note", "x"),
		"size", Map("bytes", 18), "no bytes", Map("bytes", 0), "digest", Map("sha256", _HCAB_Repeat("0", 64)))
	Stdout := Variant == "silent" ? "" : Variant == "not json" ? "{" : _HCSB_Acknowledged(D, Changes.Get(Variant, 0))
	if Variant == "over the bound"
		D.Contract["max_archive_bytes"] := FileGetSize(D.Archive) - 1
	else if Variant == "at the bound"
		D.Contract["max_archive_bytes"] := FileGetSize(D.Archive)
	else if Variant == "no archive"
		FileDelete(D.Archive)
	if Variant == "after a fault"
		D.ProgressFault := true
	Sent := _HCSB_Published(D, () => AssertTrue(D.Completed(0, Stdout, "")))
	Committed := Variant == "at the bound" || Variant == "after a fault"
	AssertEqual(Committed, !!D.Result["archive_created"], Variant)
	AssertEqual(Variant == "at the bound" ? "completed" : "failed", D.Result["phase"], Variant)
	AssertEqual(D.Result["phase"], Sent[1]["phase"], "the page sees the final state")
	AssertTrue(D.Terminal && D.Result["worker_tree_retired"] && D.Result["folder_available"])
	AssertFalse(D.Result["owner_pending"])
	AssertEqual(0, D.CollectionTimer, "the poll retires with the worker")
}
for _HCSB_Kind in ["at the bound", "over the bound", "after a fault", "silent", "not json", "no archive", "version", "text version",
	"session", "not committed", "text commit", "extra key", "size", "no bytes", "digest"]
	Test("diagnostics session: the archive acknowledgement is exact, " . _HCSB_Kind . " (healthcheck-collection-session)",
		_HCSB_Session.Bind(_HCSB_AckRules.Bind(_HCSB_Kind)))

; AHK's && hands back its last operand: a missing archive gave "", which the page
; reads in JSON as a text and the exit receipt repeats.
_HCSB_ArchiveFlag(Variant, D) {
	Stdout := Variant == "silent" ? "" : _HCSB_Acknowledged(D, Variant == "bad digest" ? Map("sha256", "x") : 0)
	if Variant == "no archive"
		FileDelete(D.Archive)
	Sent := _HCSB_Published(D, () => AssertTrue(D.Completed(0, Stdout, "")))
	for Flag in [D.Result["archive_created"], Sent[1]["archive_created"]]
		Assert(Flag is Integer && Flag == (Variant == "committed" ? 1 : 0), Variant . ": the flag is a boolean, not a " . Type(Flag))
}
for _HCSB_Kind in ["committed", "no archive", "bad digest", "silent"]
	Test("diagnostics session: archive_created is a boolean, " . _HCSB_Kind . " (archive-created-boolean-2026-12-24)",
		_HCSB_Session.Bind(_HCSB_ArchiveFlag.Bind(_HCSB_Kind)))

_HCSB_PartialArchive(Variant, D) {
	Failure := Map("session_id", Variant == "foreign" ? "x" : D.Id, "reason", Variant == "reason" ? "other" : "archive_creation_failed",
		"partial_retained", Variant == "nothing kept" ? 0 : 1)
	D.Write("archive-error.json", Failure)
	Size := FileGetSize(D.Directory . "\archive-error.json")
	D.Contract["max_output_bytes"] := Variant == "oversize" ? Size - 1 : Size
	D.Completed(3, "", "")
	if Variant == "kept"
		AssertTrue(D.Result["partial_retained"])
	else if Variant == "nothing kept"
		AssertFalse(D.Result["partial_retained"])
	else
		AssertFalse(D.Result.Has("partial_retained"), "an unproven receipt claims nothing")
	AssertEqual("failed", D.Result["phase"])
}
for _HCSB_Kind in ["kept", "nothing kept", "foreign", "reason", "oversize"]
	Test("diagnostics session: a partial archive is reported from its own receipt, " . _HCSB_Kind . " (healthcheck-collection-session)",
		_HCSB_Session.Bind(_HCSB_PartialArchive.Bind(_HCSB_Kind)))

_HCSB_Retirement(D) {
	Timer := D.CollectionTimer, Exiting := D.ExitCallback
	D.ExitArmed := true
	AssertEqual(false, D.RetireCallbacks(), "a live session keeps its callbacks")
	AssertTrue(D.CollectionTimer == Timer && D.ExitCallback == Exiting && D.ExitArmed)
	D.Terminal := true
	AssertEqual(true, D.RetireCallbacks())
	AssertEqual(0, D.CollectionTimer)
	AssertEqual(0, D.ExitCallback)
	AssertFalse(D.ExitArmed)
	AssertEqual(true, D.RetireCallbacks(), "a second retirement has nothing left to do")
}
Test("diagnostics session: callbacks are released once it is over (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Retirement))

_HCSB_RetirementFailure(D) {
	D.Terminal := true, D.ExitArmed := true
	Failing := "both"
	Refuse(Name, Args*) {
		if Failing == "both" || Failing == Name
			throw Error(Name . " refused")
	}
	Message := ""
	Run() {
		try D.RetireCallbacks()
		catch as Err
			Message := Err.Message
		AssertEqual("exit refused", Message, "the first failure is reported")
		AssertTrue(IsObject(D.ExitCallback) && D.ExitArmed && IsObject(D.CollectionTimer), "a refused release stays owned")
		Failing := "timer"
		try D.RetireCallbacks()
		catch as Err
			Message := Err.Message
		AssertEqual("timer refused", Message)
		AssertFalse(IsObject(D.ExitCallback))
		AssertTrue(IsObject(D.CollectionTimer))
	}
	_HCPW_WithStubs([[OnExit, Refuse.Bind("exit")], [SetTimer, Refuse.Bind("timer")]], Run)
}
Test("diagnostics session: a refused release is reported and kept (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_RetirementFailure))

_HCSB_Exit(D) {
	Terminations := 0
	Terminate(*) {
		Terminations += 1
		return true
	}
	D.Task := {requestTerminate: Terminate}
	AssertEqual(0, D.Exit("Exit", 0), "a retired worker lets the application leave")
	AssertEqual(1, Terminations)
	AssertTrue(D.Cancelled)
	Receipt := _HCSB_Receipt(D, "host-exit.json")
	AssertEqual(D.Id, Receipt["session_id"])
	AssertEqual("SKIP", Receipt["status"])
	AssertEqual("application_exit", Receipt["reason"])
	AssertEqual(1, Receipt["tree_retired"])
	AssertEqual(0, Receipt["archive_acknowledged"])
	AssertEqual(1, Receipt["schema_version"])
	Refuse(*) {
		throw Error("fixture write failure")
	}
	D.DefineProp("Write", {Call: Refuse})
	AssertEqual(1, D.Exit("Exit", 0), "an unproven cancellation holds the exit")
	D.Terminal := true
	AssertEqual(0, D.Exit("Exit", 0))
	AssertEqual(2, Terminations, "a finished session has no worker to stop")
}
Test("diagnostics session: the application leaves after its worker (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Exit))

_HCSB_ExitWithoutFolder(D) {
	DirDelete(D.Directory)
	AssertEqual(0, D.Exit("Exit", 0), "a session without worker or folder never holds the exit")
	AssertFalse(DirExist(D.Directory), "leaving creates no folder")
}
Test("diagnostics session: an exit before the start leaves nothing (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_ExitWithoutFolder))

_HCSB_Publish(D) {
	global _HC_Collection, _HC_WindowEpoch
	Saved := _HC_Collection, SavedEpoch := _HC_WindowEpoch, Sent := []
	Run() {
		_HC_Collection := 0
		D.Publish()
		AssertEqual(0, Sent.Length, "a replaced session says nothing")
		_HC_Collection := D, _HC_WindowEpoch := 77
		D.Publish()
		AssertEqual(1, Sent.Length)
		AssertEqual(77, Sent[1][1])
		Message := JsonParse(Sent[1][2])
		AssertEqual("collection", Message["type"])
		AssertEqual(D.Id, Message["collection"]["session_id"])
	}
	try _HCPW_WithStubs([[_HC_Send, (Args*) => Sent.Push(Args)]], Run)
	finally _HC_Collection := Saved, _HC_WindowEpoch := SavedEpoch
}
Test("diagnostics session: only the current one speaks to the page (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Publish))

; Explorer is a recorder: the command is observed, nothing is launched.
_HCSB_OpenFolder(D) {
	Opened := [], Launched := []
	Command(Name, Arguments) {
		Opened.Push(Name . " " . Arguments)
		return "fixture-never-launched"
	}
	Observe() {
		AssertEqual(false, D.OpenFolder(), "a running session has nothing to open")
		D.Terminal := true
		AssertEqual(false, D.OpenFolder(), "a folder that was not kept is not opened")
		D.Result["folder_available"] := true
		AssertEqual(true, D.OpenFolder())
		AssertEqual('explorer.exe "' . D.Directory . '"', Opened[1])
		DirDelete(D.Directory)
		AssertEqual(false, D.OpenFolder(), "a folder deleted since is not opened")
		D.Result["archive_created"] := true
		AssertEqual(false, D.OpenFolder(), "an archive deleted since is not opened")
		FileAppend("synthetic archive", D.Archive, "UTF-8-RAW")
		D.ArchiveDigest := CryptoSha256Bytes(FileRead(D.Archive, "RAW"))
		D.Contract["max_archive_bytes"] := FileGetSize(D.Archive)
		AssertEqual(true, D.OpenFolder(), "an unchanged archive at its bound is shown")
		AssertEqual('explorer.exe /select,"' . D.Archive . '"', Opened[2])
		D.Contract["max_archive_bytes"] -= 1
		AssertEqual(false, D.OpenFolder(), "an archive over its bound is refused")
		D.Contract["max_archive_bytes"] += 1, D.ArchiveDigest := _HCAB_Repeat("0", 64)
		AssertEqual(false, D.OpenFolder(), "a changed archive is refused")
	}
	_HCPW_WithStubs([[ShellRunner_SystemProgramCommand, Command], [Run, (Target) => Launched.Push(Target)]], Observe)
	AssertEqual(2, Opened.Length)
	AssertEqual(2, Launched.Length)
}
Test("diagnostics session: only its own unchanged result is shown in Explorer (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_OpenFolder))





; ===================================
; ===================================
; ======= 2/ The Guided Check =======
; ===================================
; ===================================

; A window whose controls are recorders: nothing appears on screen.
class _HCSB_Window {
	__New() {
		this.Hwnd := 4242, this.Handlers := Map(), this.Texts := [], this.Shown := 0, this.Destroyed := 0
	}
	AddText(Options, Text) {
		this.Texts.Push(Text)
	}
	AddEdit(Options) {
		this.Edit := {Value: "", Focused: 0, Focus: (This) => This.Focused += 1}
		return this.Edit
	}
	AddCheckbox(Options, Text) {
		this.Check := {Value: 0}
		return this.Check
	}
	AddButton(Options, Text) {
		Owner := this
		return {OnEvent: (Button, Event, Handler) => Owner.Handlers[Text] := Handler}
	}
	OnEvent(Event, Handler) {
		this.Handlers[Event] := Handler
	}
	Show() {
		this.Shown += 1
	}
	Destroy() {
		this.Destroyed += 1
	}
}

_HCSB_GuidedOpens(D) {
	Built := []
	Create(Options, Title) {
		Built.Push(_HCSB_Window())
		return Built[Built.Length]
	}
	_HCPW_WithStubs([[Gui_Create, Create]], Run)
	Run() {
		AssertEqual(false, D.Guided(), "the worker has not asked for the user yet")
		D.Result["phase"] := "guided", D.Cancelled := true
		AssertEqual(false, D.Guided())
		D.Cancelled := false, D.Terminal := true
		AssertEqual(false, D.Guided())
		D.Terminal := false
		AssertEqual(0, Built.Length)
		AssertEqual(true, D.Guided())
		AssertEqual(false, D.Guided(), "one guided window at a time")
		AssertEqual(1, Built.Length)
	}
	Window := Built[1]
	AssertEqual(1, Window.Shown)
	AssertEqual(1, Window.Edit.Focused, "typing starts in the field")
	AssertContains(Window.Texts[1], D.Contract["fixture"], "the user sees the text to type")
	AssertEqual(0, D.Holds["Ctrl"])
	AssertEqual(0, D.Holds["Shift"])
	for Name in ["Close", "Escape", t("common.cancel"), t("common.ok")] {
		AssertTrue(Window.Handlers.Has(Name), "the window handles " . Name)
		D.Gui := Window
		if FileExist(D.Directory . "\physical.json")
			FileDelete(D.Directory . "\physical.json")
		Window.Handlers[Name].Call(0)
		AssertEqual(A_Index, Window.Destroyed, Name . " closes the window")
		AssertEqual(0, D.Gui)
		AssertEqual(Name == t("common.ok") ? "FAIL" : "SKIP", _HCSB_Receipt(D, "physical.json")["physical_text"], Name)
	}
}
Test("diagnostics guided check: it opens once, when asked, and every way out answers (healthcheck-collection-guided)",
	_HCSB_Session.Bind(_HCSB_GuidedOpens))

_HCSB_Submit(D) {
	Fixture := D.Contract["fixture"]
	Answer(Text, Ctrl, Shift, Seen) {
		D.Gui := _HCSB_Window(), D.Editor := {Value: Text}, D.Visual := {Value: Seen}, D.Holds := Map("Ctrl", Ctrl, "Shift", Shift)
		if FileExist(D.Directory . "\physical.json")
			FileDelete(D.Directory . "\physical.json")
		AssertEqual(true, D.SubmitGuided())
		AssertEqual(0, D.Gui)
		Receipt := _HCSB_Receipt(D, "physical.json")
		AssertEqual(D.Id, Receipt["session_id"])
		AssertEqual(3, Receipt.Count, "the typed text is never written")
		return Receipt["physical_text"] . "," . Receipt["physical_display"]
	}
	AssertEqual("PASS,PASS", Answer(Fixture, 2, 2, 1))
	AssertEqual("PASS,SKIP", Answer(Fixture, 2, 2, 0), "an unticked display check is skipped, not failed")
	AssertEqual("FAIL,PASS", Answer(StrUpper(Fixture), 2, 2, 1), "the case matters")
	AssertEqual("FAIL,PASS", Answer(Fixture, 1, 2, 1), "Ctrl was never released")
	AssertEqual("FAIL,PASS", Answer(Fixture, 2, 0, 1), "Shift was never pressed")
	AssertEqual(false, D.SubmitGuided(), "no window, no answer")
	FileDelete(D.Directory . "\physical.json")
	D.Gui := _HCSB_Window(), D.Cancelled := true
	AssertEqual(false, D.SubmitGuided())
	D.Cancelled := false, D.Terminal := true
	AssertEqual(false, D.SubmitGuided())
	AssertEqual(false, D.SkipGuided())
	AssertFalse(FileExist(D.Directory . "\physical.json"), "a finished session records no observation")
}
Test("diagnostics guided check: only the exact text with both modifiers passes (healthcheck-collection-guided)",
	_HCSB_Session.Bind(_HCSB_Submit))

_HCSB_Modifiers(D) {
	Window := _HCSB_Window(), Down := Map("Ctrl", false, "Shift", false), Active := 4242
	D.Holds := Map("Ctrl", 0, "Shift", 0), D.Editor := {Value: ""}, Window.FocusedCtrl := D.Editor
	Run() {
		Down["Ctrl"] := true
		D.ObserveModifiers()
		AssertEqual(0, D.Holds["Ctrl"], "without the guided window no key is read")
		D.Gui := Window, Active := 1
		D.ObserveModifiers()
		AssertEqual(0, D.Holds["Ctrl"], "keys of another window are not observed")
		Active := 4242, Window.FocusedCtrl := {}
		D.ObserveModifiers()
		AssertEqual(0, D.Holds["Ctrl"], "keys outside the field are not observed")
		Window.FocusedCtrl := D.Editor
		D.ObserveModifiers()
		D.ObserveModifiers()
		AssertEqual(1, D.Holds["Ctrl"], "held")
		AssertEqual(0, D.Holds["Shift"])
		Down["Ctrl"] := false
		D.ObserveModifiers()
		AssertEqual(2, D.Holds["Ctrl"], "pressed and released")
		Down["Ctrl"] := true, Down["Shift"] := true
		D.ObserveModifiers()
		AssertEqual(2, D.Holds["Ctrl"], "a complete press stays complete")
		AssertEqual(1, D.Holds["Shift"])
	}
	Read(Key, Mode) {
		AssertEqual("P", Mode, "the physical key is read, not the remapped one")
		return Down[Key]
	}
	_HCPW_WithStubs([[WinExist, (*) => Active], [GetKeyState, Read]], Run)
}
Test("diagnostics guided check: a modifier counts once pressed then released in the field (healthcheck-collection-guided)",
	_HCSB_Session.Bind(_HCSB_Modifiers))
