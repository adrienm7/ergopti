; tests/unit/core/lifecycle/engine/shutdown/test_uninstall_ownership.ahk

; ==============================================================================
; MODULE: Uninstall Ownership And Questions Tests
; DESCRIPTION:
; What a cancelled, refused or accepted removal does to the worker and the
; handles it owns, the two questions the user answers, and which folders the
; erase-everything choice names. The worker is an idle child of this runner:
; nothing is removed.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Worker =======
; =============================
; =============================

; Runs Body(Owner, Observer, Lines) with a removal owned over an idle child.
; Observer is a second handle of that child, which outlives the owner's.
_UNO_WithWorker(Phase, Body) {
	global PLC_PROCESS_TERMINATE, PLC_SYNCHRONIZE, _LOGGER_DEDUP_KEY
	State := UninstallState()
	AssertFalse(State.Has("Owner"), "no other removal may be under way")
	Child := ReloadSuccessorLaunch(TestIdleChildCommand(), A_Temp, "Hide")
	Observer := PLC_OpenProcessHandle(Child["pid"], PLC_SYNCHRONIZE | PLC_PROCESS_TERMINATE)
	Info := Buffer(A_PtrSize * 2 + 8, 0)
	NumPut("Ptr", Child["handle"], Info, 0)
	Prefix := "Local\UninstallOwnership." . PLC_CurrentProcessId() . "." . A_TickCount . "."
	Owner := Map("Phase", Phase, "ProcessInfo", Info, "Parent", PLC_OpenCurrentProcessHandle(0x100000),
		"Ready", PLC_CreateNamedManualResetEvent(Prefix . "Ready"),
		"Commit", PLC_CreateNamedManualResetEvent(Prefix . "Commit"))
	State["Owner"] := Owner
	Lines := []
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Owner, Observer, Lines)
	finally {
		LoggerClearTestSink()
		TestMsgBoxResponder("")
		UninstallCancel()
		_UninstallClose(Owner, true)
		PLC_TerminateProcessHandle(Observer)
		PLC_WaitHandle(Observer, TEST_NATIVE_SETTLE_TIMEOUT_MS)
		PLC_CloseNativeHandle(Observer)
	}
}

_UNO_HandlesReleased(Owner, Why) {
	AssertEqual(0, NumGet(Owner["ProcessInfo"], 0, "Ptr"), Why . ": the process handle slot")
	for Key in ["Parent", "Ready", "Commit"]
		AssertEqual(0, Owner[Key], Why . ": the " . Key . " handle")
}

_UNO_ACancelEndsTheWorker() {
	_UNO_WithWorker("Ready", _UNO_CancelBody)
}
_UNO_CancelBody(Owner, Observer, Lines) {
	AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Observer, 0), "the worker runs")
	UninstallCancel()
	AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Observer, 0), "a cancelled removal leaves no worker behind")
	_UNO_HandlesReleased(Owner, "cancelled")
	AssertFalse(UninstallState().Has("Owner"))
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "Removal authorization was canceled.")
	UninstallCancel()
	AssertEqual(1, Lines.Length, "without a removal there is nothing to cancel")
}
Test("uninstall: a cancel ends exactly its worker and releases its handles (uninstall-ownership)", _UNO_ACancelEndsTheWorker)

_UNO_ACommitLeavesTheWorker() {
	_UNO_WithWorker("Ready", _UNO_CommitBody)
}
_UNO_CommitBody(Owner, Observer, Lines) {
	AssertEqual(1, UninstallCommit("Exit"))
	AssertEqual(PLC_WAIT_TIMEOUT, PLC_WaitHandle(Observer, 0), "the authorized worker outlives this process's part")
	_UNO_HandlesReleased(Owner, "committed")
	AssertContains(Lines[1], "Removal worker authorized to wait for this process's exit.")
}
Test("uninstall: a commit releases its handles and lets the worker run (uninstall-ownership)", _UNO_ACommitLeavesTheWorker)

; Only a removal whose worker said it is ready is committed, and only by a quit.
_UNO_AnEarlyExitRevokes() {
	for Row in [["Preparing", "Exit"], ["Confirming", "Exit"], ["Ready", "Logoff"]]
		_UNO_WithWorker(Row[1], _UNO_RevokeBody.Bind(Row[2]))
}
_UNO_RevokeBody(Reason, Owner, Observer, Lines) {
	Dialogs := TestMsgBoxCount()
	AssertEqual(0, UninstallCommit(Reason), Owner["Phase"] . " at " . Reason)
	AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Observer, 0), "the worker is ended")
	AssertFalse(UninstallState().Has("Owner"))
	AssertEqual(Dialogs, TestMsgBoxCount(), "an exit that is no removal shows no failure")
}
Test("uninstall: an exit before the worker is ready removes nothing (uninstall-ownership)", _UNO_AnEarlyExitRevokes)

; A worker that ended, or an event that cannot be signalled, took no authorization.
_UNO_ALostWorkerIsTold() {
	_UNO_WithWorker("Ready", _UNO_LostBody.Bind("ended"))
	_UNO_WithWorker("Ready", _UNO_LostBody.Bind("no event"))
}
_UNO_LostBody(What, Owner, Observer, Lines) {
	if What == "ended" {
		PLC_TerminateProcessHandle(Observer)
		AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Observer, TEST_NATIVE_SETTLE_TIMEOUT_MS))
	} else {
		PLC_CloseNativeHandle(Owner["Commit"])
		Owner["Commit"] := 0
	}
	Boxes := []
	TestMsgBoxResponder((Text, Title, Options) => Boxes.Push([Text, Title, Options]))
	AssertEqual(0, UninstallCommit("Exit"), What)
	AssertEqual(1, Boxes.Length, What . ": the user is told once")
	AssertEqual(t("dialog.uninstall.failed"), Boxes[1][1])
	AssertContains(Boxes[1][2], t("dialog.uninstall.window_title"))
	AssertEqual("Icon!", Boxes[1][3])
	AssertFalse(UninstallState().Has("Owner"), What . ": the removal is revoked")
	AssertEqual(PLC_WAIT_OBJECT_0, PLC_WaitHandle(Observer, 0), What . ": no worker is left waiting")
	AssertContains(Lines[Lines.Length], "The removal worker did not accept terminal authorization.")
}
Test("uninstall: a worker that takes no authorization is ended and told (uninstall-ownership)", _UNO_ALostWorkerIsTold)





; ================================
; ================================
; ======= 2/ The Questions =======
; ================================
; ================================

_UNO_ThePolicyFollowsTheAnswers() {
	Locations := Map("Config", "C:\App\config", "Logs", "D:\logs", "Internal", "C:\App", "Folders", ["C:\App"])
	try {
		for Row in [["No", "", "", 1], ["", "", "", 1], ["Yes", "Yes", "Erase", 2], ["Yes", "No", "Keep", 2],
				["Yes", "Cancel", "", 2], ["Yes", "", "", 2]] {
			Boxes := []
			TestMsgBoxResponder(_UNO_Answer.Bind(Boxes, [Row[1], Row[2]]))
			AssertEqual(Row[3], _UninstallAskDataPolicy(Locations), Row[1] . " then " . Row[2])
			AssertEqual(Row[4], Boxes.Length, "a refused removal asks nothing more")
		}
	} finally TestMsgBoxResponder("")
	for Path in ["C:\App\config", "D:\logs", "C:\App", t("dialog.uninstall.credentials_dpapi")]
		AssertContains(Boxes[1][1], Path, "the confirmation says where the data is")
	AssertEqual("YesNo Default2 Icon?", Boxes[1][3], "Enter removes nothing")
	AssertEqual(t("dialog.uninstall.erase_question"), Boxes[2][1])
	AssertEqual("YesNoCancel Default2 Icon!", Boxes[2][3], "Enter keeps the data")
	for Box in Boxes
		AssertContains(Box[2], t("dialog.uninstall.window_title"))
}
_UNO_Answer(Boxes, Answers, Text, Title, Options) {
	Boxes.Push([Text, Title, Options])
	return Answers[Boxes.Length]
}
Test("uninstall: only an explicit Yes erases the data (uninstall-questions)", _UNO_ThePolicyFollowsTheAnswers)





; ===================================
; ===================================
; ======= 3/ The Data Folders =======
; ===================================
; ===================================

_UNO_AFolderIsNamedOnce() {
	for Row in [
		; The folders inside the root go with it, the root itself included.
		["C:\App", "C:\App", "C:\APP\logs", "C:\App"],
		; A sibling whose name starts like the root is not inside it.
		["C:\App", "C:\App2", "C:\App\logs", "C:\App|C:\App2"],
		["C:\App", "C:\App\config", "C:\Apps\logs", "C:\App|C:\Apps\logs"],
		["C:\App", "D:\config", "E:\logs", "C:\App|D:\config|E:\logs"],
		["C:\App", "D:\data", "D:\DATA", "C:\App|D:\data"]
	] {
		Locations := UninstallDataLocations(Row[1], Row[2], Row[3])
		Joined := ""
		for Folder in Locations["Folders"]
			Joined .= (A_Index > 1 ? "|" : "") . Folder
		AssertEqual(Row[4], Joined, Row[2] . " and " . Row[3])
		AssertEqual(Row[2], Locations["Config"])
		AssertEqual(Row[3], Locations["Logs"])
		AssertEqual(Row[1], Locations["Internal"])
	}
}
Test("uninstall: a folder outside the application root is named on its own (uninstall-folders)", _UNO_AFolderIsNamedOnce)

_UNO_AnUnknownFolderRefuses() {
	for Row in [["", "C:\a", "C:\b"], ["C:\r", "", "C:\b"], ["C:\r", "C:\a", ""], ["\", "C:\a", "C:\b"]] {
		Message := ""
		try UninstallDataLocations(Row[1], Row[2], Row[3])
		catch as Err
			Message := Err.Message
		AssertEqual("The data folders could not be resolved", Message)
	}
}
Test("uninstall: a folder that is not known refuses the removal (uninstall-folders)", _UNO_AnUnknownFolderRefuses)

_UNO_TheWorkerIsToldWhatToErase() {
	Arguments := UninstallEraseArguments(Map("Folders", ["C:\App", "D:\config", "E:\logs"]))
	AssertEqual(7, Arguments.Length)
	for Index, Expected in Map(1, "-EraseData", 2, "-DataFolders", 3, "C:\App|D:\config|E:\logs",
			4, "-AppFolderNames", 6, "-EraseIncompleteText")
		AssertEqual(Expected, Arguments[Index])
	Names := StrSplit(Arguments[5], "|")
	Former := AppDirsMigrationFormerFolderNames()
	AssertEqual(1 + Former.Length, Names.Length, "the current name and every former one")
	AssertEqual(AppDirsFolderName(), Names[1])
	for Index, Name in Former
		AssertEqual(Name, Names[Index + 1])
	AssertEqual("C:\App", UninstallEraseArguments(Map("Folders", ["C:\App"]))[3], "one folder has no separator")
}
Test("uninstall: the worker receives every folder and every name (uninstall-folders)", _UNO_TheWorkerIsToldWhatToErase)
