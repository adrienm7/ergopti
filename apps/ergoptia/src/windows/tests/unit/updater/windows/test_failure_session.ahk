; tests/unit/updater/windows/test_failure_session.ahk

; ==============================================================================
; MODULE: Failure Session Admission Tests
; DESCRIPTION:
; A session holds the one download failure a page may act on. These cases say
; which failures it takes, which page messages it obeys, and that it forgets
; everything once the failure is retried, replaced or closed.
;
; FEATURES & RATIONALE:
; 1. Both ways to publish a failure (a native receipt, a safe report) are held
;    to the same refusals: a rule kept by one and lost by the other is a defect.
; 2. The native probes run the caller's code in the middle of a publication, so
;    the cases replace or close the failure from inside them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs one case with controlled native probes, and checks that no step left the
; caller's thread uninterruptible.
_UFS_Test(Name, Body) {
	Test("failure session: " . Name, (*) => _UFS_Scope(Body))
}

_UFS_Scope(Body) {
	PreviousCritical := Critical("Off")
	try {
		_MNW_Scope(Body)
		AssertEqual(0, A_IsCritical, "the caller's thread stays interruptible")
	} finally Critical(PreviousCritical)
}

; The two ways to publish a proxy failure, as Fn(Session, Owner, Current, Retry, Folder).
_UFS_Publishers() {
	return Map(
		"receipt", (Session, Args*) => Session.Publish(_MNW_ProxyReceipt(), Args*),
		"report", (Session, Args*) => Session.PublishReport(
			Map("cause", "proxy", "message_key", "network.failure.proxy",
				"evidence", "proxy_connect_authentication", "actions", []), Args*))
}

; Runs Fn(Kind, Publish) for both of them.
_UFS_EachPublisher(Fn) {
	for Kind, Publish in _UFS_Publishers()
		Fn.Call(Kind, Publish)
}

_UFS_Yes(*) => true

; The disk failure whose folder the user may open.
_UFS_DiskReceipt() {
	return Map("stage", "file_write", "failure_provenance", "verified",
		"native_errno_domain", "win32", "native_errno", "112")
}

; The text of what Fn throws, "" when it does not.
_UFS_Thrown(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return ""
}

_UFS_AssertEmpty(Session, Label) {
	AssertEqual(0, Session.Owner, Label . ": no request")
	AssertEqual(0, Session.Report, Label . ": no failure")
	AssertEqual(0, Session.IsCurrentFn, Label . ": no admission")
	AssertEqual(0, Session.RetryFn, Label . ": no retry")
	AssertEqual(0, Session.OwnedFolderFn, Label . ": no folder")
	AssertContains(_UFS_Thrown(() => Session.Json()), "no current safe report", Label . ": nothing to show")
	AssertEqual(false, Session.Handle(_MNW_Action(Session, "diagnostics")), Label . ": no action")
}

; A session that runs Hook after its At-th admission check, as a timer that
; interrupts the publication there would.
class _UFS_Interrupted extends ManagedDownloadFailureSession {
	Checks := 0
	At := 0
	Hook := 0
	IsCurrent(ExpectedOwner, ExpectedEpoch) {
		Answer := super.IsCurrent(ExpectedOwner, ExpectedEpoch)
		this.Checks += 1
		if this.Checks == this.At
			this.Hook.Call()
		return Answer
	}
}

; A session that notes whether its thread could be interrupted at each write.
class _UFS_Watched extends ManagedDownloadFailureSession {
	static Interruptible := 0
	Owner {
		get => this.HeldOwner
		set => (this.HeldOwner := Value, _UFS_Watched.Note())
	}
	Report {
		get => this.HeldReport
		set => (this.HeldReport := Value, _UFS_Watched.Note())
	}
	static Note() => this.Interruptible += A_IsCritical ? 0 : 1
}





; ==============================
; ==============================
; ======= 2/ Publication =======
; ==============================
; ==============================

_UFS_NewSession(State) {
	First := ManagedDownloadFailureSession()
	AssertEqual(1, First.Id)
	AssertEqual(2, ManagedDownloadFailureSession().Id, "two windows never share a session number")
	AssertEqual(0, First.Epoch)
	AssertEqual(false, First.Closed)
	_UFS_AssertEmpty(First, "new session")
}
_UFS_Test("a new session holds nothing", _UFS_NewSession)

_UFS_NumberLimits(State) {
	Largest := 9007199254740991
	ManagedDownloadFailureSession.Counter := Largest - 1
	AssertEqual(Largest, ManagedDownloadFailureSession().Id, "the last exact page number is still used")
	AssertContains(_UFS_Thrown(() => ManagedDownloadFailureSession()), "session exceeds the page integer range")
	_UFS_EachPublisher(_UFS_EpochLimit.Bind(State, Largest))
}
_UFS_EpochLimit(State, Largest, Kind, Publish) {
	ManagedDownloadFailureSession.Counter := 0
	Session := ManagedDownloadFailureSession()
	Session.Epoch := Largest - 1
	AssertTrue(Publish.Call(Session, State["owner"], _UFS_Yes), Kind . ": the last exact page number is still used")
	AssertContains(_UFS_Thrown(() => Publish.Call(Session, State["owner"], _UFS_Yes)),
		"epoch exceeds the page integer range", Kind)
	AssertEqual(0, A_IsCritical, Kind . ": the refusal leaves the thread interruptible")
}
_UFS_Test("numbers a page could confuse are refused", _UFS_NumberLimits)

_UFS_PublicationRefusals(State) {
	_UFS_EachPublisher(_UFS_RefusalsOf.Bind(State))
	Session := ManagedDownloadFailureSession()
	AssertEqual(false, Session.Publish("407", State["owner"], _UFS_Yes), "a receipt is a map")
	AssertEqual(false, Session.PublishReport(Map("cause", "proxy", "message_key", "network.failure.disk",
		"evidence", "proxy_connect_authentication", "actions", []), State["owner"], _UFS_Yes),
		"a report whose sentence is another cause's is refused")
	_UFS_AssertEmpty(Session, "refused failures")
}
_UFS_RefusalsOf(State, Kind, Publish) {
	Owner := State["owner"]
	Session := ManagedDownloadFailureSession()
	AssertTrue(Publish.Call(Session, Owner, _UFS_Yes))
	Held := Session.Report
	AssertEqual(false, Publish.Call(Session, 0, _UFS_Yes), Kind . ": a failure needs its request")
	AssertEqual(false, Publish.Call(Session, Owner, 0), Kind . ": a failure needs its admission")
	AssertEqual(false, Publish.Call(Session, Owner, (*) => false), Kind . ": a retired request publishes nothing")
	State["paused"] := true
	AssertEqual(false, Publish.Call(Session, Owner, _UFS_Yes), Kind . ": nothing is published while paused")
	State["paused"] := false
	AssertTrue(Session.Report == Held && Session.Owner == Owner, Kind . ": the failure held is untouched")
	AssertEqual(1, Session.Epoch, Kind)
	Session.Close()
	AssertEqual(false, Publish.Call(Session, Owner, _UFS_Yes), Kind . ": a closed session takes nothing")
	AssertEqual(2, Session.Epoch, Kind)
	_UFS_AssertEmpty(Session, Kind . " after closing")
}
_UFS_Test("only a current request publishes a failure", _UFS_PublicationRefusals)

_UFS_Capabilities(State) {
	global _ManagedNetworkWindowsPorts
	_ManagedNetworkWindowsPorts["folder_regular"] := (Path) => Path == "C:\downloads"
	State["folder_opener"] := true
	Owner := State["owner"]
	Session := ManagedDownloadFailureSession()
	Folder := () => "C:\downloads"
	AssertTrue(Session.Publish(_UFS_DiskReceipt(), Owner, _UFS_Yes, _UFS_Yes, Folder))
	AssertEqual(1, Session.Epoch)
	AssertTrue(Session.Owner == Owner)
	Page := JsonParse(Session.Json())
	AssertEqual("disk", Page["cause"])
	AssertEqual("network.failure.disk", Page["message_key"])
	AssertEqual("file_space_win32", Page["evidence"])
	AssertEqual("retry download_folder diagnostics", _UFS_ActionIds(Page), "every live capability is offered")
	AssertTrue(Session.Handle(_MNW_Action(Session, "download_folder")))
	AssertEqual("C:\downloads", State["opens"][1]["path"], "the request's own folder opens")
	AssertTrue(Session.PublishReport(Page, Owner, _UFS_Yes, _UFS_Yes, Folder))
	AssertEqual(Session.Json(), _UFS_Encoded(Page), "a safe report keeps its cause, sentence and proof")
	AssertTrue(Session.Handle(_MNW_Action(Session, "download_folder")))
	AssertTrue(Session.PublishReport(Page, Owner, _UFS_Yes))
	AssertEqual("diagnostics", _UFS_ActionIds(JsonParse(Session.Json())), "a capability the request lost is not offered")
}
_UFS_ActionIds(Page) {
	Ids := ""
	for Action in Page["actions"]
		Ids .= (A_Index == 1 ? "" : " ") . Action["id"]
	return Ids
}
_UFS_Encoded(Page) => ManagedNetworkFailureWindows_ReportJson(Page)
_UFS_Test("the page is offered what the request can do", _UFS_Capabilities)

_UFS_HiddenWhileProbing(State) {
	_UFS_EachPublisher(_UFS_HiddenDuring.Bind(State))
}
_UFS_HiddenDuring(State, Kind, Publish) {
	Session := ManagedDownloadFailureSession()
	AssertTrue(Publish.Call(Session, State["owner"], _UFS_Yes, _UFS_Yes))
	Seen := []
	State["log_hook"] := () => Seen.Push(Session.Report, Session.Handle(_MNW_Action(Session, "retry")), A_IsCritical)
	AssertTrue(Publish.Call(Session, State["owner"], _UFS_Yes, _UFS_Yes))
	AssertEqual(0, Seen[1], Kind . ": the replaced failure is gone while the new one is examined")
	AssertEqual(false, Seen[2], Kind . ": and nothing can be retried meanwhile")
	AssertEqual(0, Seen[3], Kind . ": the native probes run in an interruptible thread")
	AssertEqual("proxy", Session.Report["cause"], Kind)
	State["log_hook"] := () => State["owner"] := Map("request", "retired it")
	Owner := State["owner"]
	AssertEqual(false, Publish.Call(Session, Owner, (*) => State["owner"] == Owner, _UFS_Yes),
		Kind . ": a request retired during the examination shows nothing")
	AssertEqual(0, Session.Report, Kind)
}
_UFS_Test("a failure under examination cannot be acted on", _UFS_HiddenWhileProbing)

_UFS_Interruptions(State) {
	_UFS_EachPublisher(_UFS_InterruptionsOf.Bind(State))
}
_UFS_InterruptionsOf(State, Kind, Publish) {
	Newer := Map("request", "newer")
	Quiet := _UFS_Interrupted()
	AssertTrue(Publish.Call(Quiet, State["owner"], _UFS_Yes))
	AssertTrue(Quiet.Checks > 1, Kind . ": the failure is admitted again after the probes")
	loop Quiet.Checks {
		Label := Kind . " interrupted after check " . A_Index
		_UFS_InterruptAt(State, Publish, A_Index, Newer, Label)
	}
	; The request's own admission callback publishes a newer failure too.
	Session := ManagedDownloadFailureSession()
	Reenter := {Done: false}
	Current := (*) => _UFS_PublishNewer(Session, Newer, Reenter)
	AssertEqual(false, Publish.Call(Session, State["owner"], Current), Kind)
	AssertTrue(Session.Owner == Newer, Kind . ": the newer failure stays")
	AssertEqual("unknown", Session.Report["cause"], Kind)
	AssertEqual(1, Session.Epoch, Kind . ": the older failure never took the session")
}
_UFS_InterruptAt(State, Publish, At, Newer, Label) {
	Session := _UFS_Interrupted()
	Session.At := At
	Session.Hook := () => Session.Publish(_MNW_UnknownReceipt(), Newer, _UFS_Yes)
	AssertEqual(false, Publish.Call(Session, State["owner"], _UFS_Yes), Label)
	AssertTrue(Session.Owner == Newer, Label . ": the newer request is held")
	AssertEqual("unknown", Session.Report["cause"], Label . ": with its own failure")
	Session := _UFS_Interrupted()
	Session.At := At
	Session.Hook := () => Session.Close()
	AssertEqual(false, Publish.Call(Session, State["owner"], _UFS_Yes), Label . " by a closure")
	_UFS_AssertEmpty(Session, Label . " by a closure")
}
_UFS_PublishNewer(Session, Newer, Reenter) {
	if !Reenter.Done {
		Reenter.Done := true
		AssertTrue(Session.Publish(_MNW_UnknownReceipt(), Newer, _UFS_Yes))
	}
	return true
}
_UFS_Test("a newer failure or a closure wins over the one being published", _UFS_Interruptions)

_UFS_AtomicReplacement(State) {
	_UFS_EachPublisher(_UFS_AtomicOf.Bind(State))
}
_UFS_AtomicOf(State, Kind, Publish) {
	Session := _UFS_Watched()
	_UFS_Watched.Interruptible := 0
	AssertTrue(Publish.Call(Session, State["owner"], _UFS_Yes))
	Session.Retire()
	AssertEqual(0, _UFS_Watched.Interruptible, Kind . ": no thread sees a half-replaced failure")
}
_UFS_Test("a failure is replaced in one uninterruptible step", _UFS_AtomicReplacement)





; ===============================
; ===============================
; ======= 3/ Page Actions =======
; ===============================
; ===============================

_UFS_MessageRefusals(State) {
	Session := _MNW_NewSession(State, _MNW_ProxyReceipt())
	Changed(Key, Value) {
		Payload := _MNW_Action(Session, "retry")
		Payload[Key] := Value
		return Payload
	}
	Refused := Map("no map", "retry",
		"session as text", Changed("session", "1"), "session as float", Changed("session", 1.0),
		"another session", Changed("session", 2), "an earlier session", Changed("session", 0),
		"epoch as text", Changed("epoch", "1"), "epoch as float", Changed("epoch", 1.0),
		"another failure", Changed("epoch", 2), "an earlier failure", Changed("epoch", 0),
		"another message", Changed("action", "failure_rendered"), "no message name", Changed("action", ""),
		"an unknown action", Changed("id", "format"), "an action that is no text", Changed("id", 1),
		"an action of another cause", Changed("id", "download_folder"))
	for Label, Payload in Refused
		AssertEqual(false, Session.Handle(Payload), Label)
	AssertEqual(0, State["retries"])
	AssertEqual(0, State["opens"].Length)
	AssertTrue(Session.Handle(_MNW_Action(Session, "retry")), "the exact message is obeyed")
	AssertEqual(1, State["retries"])
}
_UFS_Test("only the exact message of the failure on screen is obeyed", _UFS_MessageRefusals)

_UFS_RetryOnce(State) {
	Session := ManagedDownloadFailureSession()
	Seen := []
	Retry() {
		Seen.Push(Session.Owner, Session.Report, Session.Epoch, A_IsCritical)
		return State["answer"]
	}
	for Answer in [true, false, "1"] {
		State["answer"] := Answer
		Seen.Length := 0
		AssertTrue(Session.Publish(_MNW_ProxyReceipt(), State["owner"], _UFS_Yes, Retry))
		Message := _MNW_Action(Session, "retry")
		AssertEqual(A_Index == 1, Session.Handle(Message), "the page learns whether the download started again")
		AssertEqual(4, Seen.Length, "one click retries once")
		AssertTrue(Seen[1] == 0 && Seen[2] == 0, "the failure is forgotten before the download starts again")
		AssertEqual(Message["epoch"] + 1, Seen[3], "and its message is worn out")
		AssertEqual(0, Seen[4], "the download starts in an interruptible thread")
		AssertEqual(false, Session.Handle(Message))
		AssertEqual(4, Seen.Length, "a second click does nothing")
	}
	AssertTrue(Session.Publish(_MNW_ProxyReceipt(), State["owner"], _UFS_Yes))
	AssertEqual(false, Session.Handle(_MNW_Action(Session, "retry")), "a request that cannot be retried refuses")
	Seen.Length := 0
	AssertEqual(false, Session._Retry(Session.Epoch - 1, Retry), "a retry kept from an earlier failure is refused")
	AssertEqual(0, Seen.Length)
	AssertEqual("proxy", Session.Report["cause"], "and the failure on screen stays")
}
_UFS_Test("a retry forgets the failure, then starts once", _UFS_RetryOnce)

_UFS_WindowAdmission(State) {
	Session := _MNW_NewSession(State, _MNW_ProxyReceipt())
	Message := _MNW_Action(Session, "proxy_settings")
	AssertEqual(false, Session.Handle(Message, (*) => false), "a window that is gone gets no action")
	AssertEqual(false, Session.Handle(Message, (*) => "1"), "only a plain yes admits the window")
	AssertEqual(0, State["opens"].Length)
	AssertTrue(Session.Handle(Message, _UFS_Yes))
	AssertEqual(1, State["opens"].Length)
	AssertEqual(false, Session.Handle(Message, (*) => (Session.Close(), true)), "closing during the check refuses the action")
	AssertEqual(1, State["opens"].Length)
}
_UFS_Test("the window that sent the message must still be there", _UFS_WindowAdmission)

_UFS_CurrentIntent(State) {
	Session := _MNW_NewSession(State)
	Owner := State["owner"]
	AssertTrue(Session.IsCurrent(Owner, 1))
	AssertEqual(false, Session.IsCurrent(Map("request", "first"), 1), "another request is not the one held")
	AssertEqual(false, Session.IsCurrent(Owner, 2))
	AssertEqual(false, Session.IsCurrent(Owner, 0))
	State["current_hook"] := () => Session.Retire()
	AssertEqual(false, Session.IsCurrent(Owner, 1), "a failure retired by its own admission is over")
	AssertEqual(2, Session.Epoch)
	AssertEqual(false, Session.Closed, "a retired session can take the next failure")
	_UFS_AssertEmpty(Session, "retired")
	AssertEqual(false, Session.IsCurrent(0, 2), "nothing held is nothing current")
	AssertEqual(false, Session.Publish(_MNW_ProxyReceipt(), Owner, (*) => "1"), "only a plain yes admits a request")
}
_UFS_Test("a failure is current for its own request and number", _UFS_CurrentIntent)

_UFS_Closed(State) {
	Session := _MNW_NewSession(State)
	Session.Close()
	AssertTrue(Session.Closed)
	AssertEqual(2, Session.Epoch, "a message sent before the closure is worn out")
	_UFS_AssertEmpty(Session, "closed")
}
_UFS_Test("a closed session keeps nothing", _UFS_Closed)
