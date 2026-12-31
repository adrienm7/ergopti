; tests/unit/updater/windows/test_failure_window_ends.ahk

; ==============================================================================
; MODULE: Failure Window Ends Tests
; DESCRIPTION:
; What is left of a download failure once its window, its page or its request is
; gone: no buttons to act on, no window on screen, nothing kept in memory.
;
; FEATURES & RATIONALE:
; 1. A failure can be replaced by its own request, by a message of its page or by
;    another part of the driver, so each case ends it from one of them.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Window =======
; =============================
; =============================

_UFE_Test(Name, Body) {
	Test("failure window ends: " . Name, (*) => _UTF_Scope(Body))
}

_UFE_ReplacedByItsRequest(State, Browser) {
	Answers := []
	Current(*) {
		if Answers.Length == 0 {
			Answers.Push(0)
			Answers[1] := _UFW_Show(State, _MNW_UnknownReceipt())
		}
		return true
	}
	AssertEqual(false, ManagedDownloadFailureWindow.Show(_MNW_ProxyReceipt(), State["owner"], Current),
		"a failure whose request opened a window meanwhile is not shown")
	AssertTrue(Answers[1])
	AssertEqual("unknown", ManagedDownloadFailureWindow.Current.Failure.Report["cause"], "the window that opened stays")
	AssertEqual(1, Browser.Controllers.Length)
}
_UFE_Test("a window its own request opened stays", _UFE_ReplacedByItsRequest)

_UFE_NoDocument(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Retry := JsonParse(_UFW_Message(Host, "failure_action", "retry"))
	Browser.Page.Address := ""
	AssertEqual(false, Host.Deliver(Host.Epoch, Retry), "a browser without a page asks nothing")
	AssertEqual(0, State["retries"])
}
_UFE_Test("a browser without a page cannot act", _UFE_NoDocument)

_UFE_ClosedBeforeRead(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Reads := []
	Browser.Page.Post(UpdaterBrowserMessage(Browser.Page.Address, "ready", () => Host.Close(), () => Reads.Push(1)))
	AssertEqual(0, Reads.Length, "the message of a window that closed is not even read")
	_UFW_AssertGone(Host, Browser)
}
_UFE_Test("a closed window reads no message", _UFE_ClosedBeforeRead)

_UFE_OtherPageLate(State, Browser) {
	Timed := _UFP_Timed(State, Browser)
	Browser.Page.Address := "https://example.invalid/"
	_UFP_Later(State, 5000)
	AssertEqual(false, Timed.Host.Deliver(Timed.Host.Epoch, JsonParse(_UFW_Message(Timed.Host, "failure_action", "retry"))))
	AssertTrue(ManagedDownloadFailureWindow.Current == Timed.Host, "another page's message does not close the window")
	AssertEqual(0, State["notices"].Length, "its own deadline does")
}
_UFE_Test("another page ends nothing", _UFE_OtherPageLate)

_UFE_NamedScript(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Browser.Page.ScriptsRun := false
	Log := UpdaterLog_Of(() => Browser.Page.Loaded())
	AssertContains(Log, "ManagedDownload.Failure", "a script that fails is logged under its window")
}
_UFE_Test("a script names its window", _UFE_NamedScript)

; Notes when the object that holds it is freed.
class _UFE_Freed {
	__New(Freed) => this.Freed := Freed
	__Delete() => this.Freed.Push(1)
}

_UFE_FreesItsWork(State, Browser) {
	Freed := []
	Host := _UFW_Open(State, Browser)
	Host.RenderWork.Witness := _UFE_Freed(Freed)
	Host.Close()
	AssertEqual(1, Freed.Length, "a closed window keeps no failure in memory")
}
_UFE_Test("a failure that is over is freed", _UFE_FreesItsWork)

_UFE_KeptDeadline(State, Browser) {
	Timed := _UFP_Timed(State, Browser)
	Timed.Host.TimerFn := _UFW_Refuse
	AssertEqual(false, Timed.Host._CancelRenderAcknowledgement(), "a timer that stays is not said to be canceled")
}
_UFE_Test("a deadline that stays is told", _UFE_KeptDeadline)

_UFE_LeavesAtOnce(State, Browser) {
	Visible := []
	Close() {
		Hwnd := ManagedDownloadFailureWindow.Current.Gui.Hwnd
		Visible.Push(DllCall("IsWindowVisible", "Ptr", Hwnd, "Int"))
		ManagedDownloadFailureWindow.Current.Close()
		Visible.Push(DllCall("IsWindowVisible", "Ptr", Hwnd, "Int"))
	}
	Browser.Hooks["create"] := Close
	AssertEqual(false, _UFW_Show(State))
	AssertTrue(Visible[1] == 1 && Visible[2] == 0, "a window closed while it opens leaves the screen at once")
}
_UFE_Test("it leaves the screen while it still opens", _UFE_LeavesAtOnce)





; ==============================
; ==============================
; ======= 2/ The Failure =======
; ==============================
; ==============================

_UFE_RetiredThenPublished(State, Browser) {
	_UTF_ReentrancyAt(2, "retired, then published", () => (ManagedNetworkTerminalFailure.Retire("check"),
		_UTF_Publish("check", , , _UTF_Presenter([]))))
}
_UFE_Test("the last of two failures wins, whatever ended between them", _UFE_RetiredThenPublished)

_UFE_FormerWindowGoes(State, Browser) {
	AssertTrue(_UTF_Publish("check"))
	Host := ManagedDownloadFailureWindow.Current
	AssertTrue(_UTF_Publish("check", , , _UTF_Presenter([])))
	_UFW_AssertGone(Host, Browser, "shown elsewhere, the next failure takes the former window away:")
}
_UFE_Test("a replaced failure leaves no window with dead buttons", _UFE_FormerWindowGoes)

_UFE_TakenInOneStep(State, Browser) {
	ChosenInstall_Undivided(() => AssertTrue(_UTF_Publish("check", , , _UTF_Presenter([]))))
}
_UFE_Test("a failure is taken in one step", _UFE_TakenInOneStep)

_UFE_OwnReport(State, Browser) {
	Session := ManagedDownloadFailureSession()
	Report := _MTF_Report()
	Report["private_url"] := "https://user:secret@example.invalid/"
	Actions := Report["actions"]
	AssertTrue(Session.PublishReport(Report, State["owner"], _UFS_Yes, _UFS_Yes))
	AssertEqual(false, Session.Report.Has("private_url"), "the session holds the safe fields alone")
	AssertTrue(Report["actions"] == Actions, "and the caller's report stays as it was")
}
_UFE_Test("a session holds a report of its own", _UFE_OwnReport)

_UFE_ReportedFolder(State, Browser) {
	global _ManagedNetworkWindowsPorts
	_ManagedNetworkWindowsPorts["folder_regular"] := (Path) => Path == "C:\downloads"
	State["folder_opener"] := true
	Folder := () => "C:\downloads"
	First := ManagedDownloadFailureSession()
	AssertTrue(First.Publish(_UFS_DiskReceipt(), State["owner"], _UFS_Yes, , Folder))
	Session := ManagedDownloadFailureSession()
	AssertTrue(Session.PublishReport(JsonParse(First.Json()), State["owner"], _UFS_Yes, , Folder))
	AssertTrue(Session.Handle(_MNW_Action(Session, "download_folder")), "the folder button of a report opens it")
	AssertEqual("C:\downloads", State["opens"][1]["path"])
	Session.Close()
	_UFS_AssertEmpty(Session, "closed")
}
_UFE_Test("a report's folder opens until it is closed", _UFE_ReportedFolder)

; The window closes while its script's deadline is being given back.
_UFE_ReleasedTwice(State, Browser) {
	Timed := _UFP_Timed(State, Browser)
	Host := Timed.Host, Work := Host.RenderWork, Cancelled := 0
	Host.TimerFn := (Callback, Period) => Cancelled += Period == 0
	AssertEqual(true, Host._ReleaseRenderAcknowledgement(Work))
	AssertEqual(true, Host._ReleaseRenderAcknowledgement(Work), "nothing is left to give back")
	AssertEqual(1, Cancelled)
}
_UFE_Test("the deadline of a script is given back once", _UFE_ReleasedTwice)
