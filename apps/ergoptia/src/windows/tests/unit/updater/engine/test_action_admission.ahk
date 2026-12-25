; tests/unit/updater/engine/test_action_admission.ahk

; ==============================================================================
; MODULE: Updater Action Admission Tests
; DESCRIPTION:
; Two updater actions never run together: a change of channel, a change of
; cadence and an install each hold the updater until they end, and the one that
; comes too early is refused in words the user can read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk





; ==================================
; ==================================
; ======= 1/ Taking the turn =======
; ==================================
; ==================================

; What Fn refuses with, "" when it returns.
_UpdAct_Refusal(Fn) {
	try Fn.Call()
	catch ValueError as Refusal
		return Refusal.Message
	return ""
}

_UpdAct_Boundary() {
	for Reason in ["", 7]
		AssertEqual("Updater admission boundary requires a reason",
			_UpdAct_Refusal(_Updater_BeginAsyncAdmissionBoundary.Bind(Reason)), "a closed updater says why")
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertEqual("", _Updater_AsyncAdmissionBoundaryReason())
	AssertFalse(_Updater_AsyncAdmissionBoundaryOwned({}))
	AssertFalse(_Updater_EndAsyncAdmissionBoundary({}), "nothing is closed")
	First := 0
	AssertEqual("", UpdaterLog_Of(() => First := _Updater_BeginAsyncAdmissionBoundary("channel switch")))
	AssertEqual("channel switch", _Updater_AsyncAdmissionBoundaryReason())
	AssertEqual(0, _Updater_BeginAsyncAdmissionBoundary("another"), "one change at a time")
	for Stranger in [0, {Reason: "channel switch"}] {
		AssertFalse(_Updater_AsyncAdmissionBoundaryOwned(Stranger))
		AssertFalse(_Updater_EndAsyncAdmissionBoundary(Stranger), "only its owner opens it again")
	}
	AssertTrue(_Updater_AsyncAdmissionBoundaryOwned(First))
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_EndAsyncAdmissionBoundary(First))))
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertFalse(_Updater_EndAsyncAdmissionBoundary(First))
}
Test("Action admission: a change of channel closes the updater to the others (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Boundary))

_UpdAct_Leases() {
	global _UpdaterAsyncActionLeases
	Notices := UpdaterNotices()
	for Action in ["", 7]
		AssertEqual("Updater action lease requires an action name",
			_UpdAct_Refusal(_Updater_AcquireAsyncActionLease.Bind(Action)), "an action has a name")
	First := _Updater_AcquireAsyncActionLease("Install", Notices)
	AssertEqual("Install", First.Action)
	AssertTrue(_Updater_AsyncActionLeaseOwned(First))
	Second := "unset"
	Log := UpdaterLog_Of(() => Second := _Updater_AcquireAsyncActionLease("Cadence", Notices))
	AssertEqual("[WARNING] [Updater] Cadence refused while async admission is closed (Install).`n", Log)
	AssertEqual(0, Second)
	AssertEqual("warning|" . t("updater.title_update") . "|" . t("updater.channel_transition_busy"), Notices.Seen[1])
	AssertEqual(0, _Updater_BeginAsyncAdmissionBoundary("channel switch"), "nor may the channel change")
	for Stranger in [0, {}, {Id: First.Id}, {Id: First.Id + 1}] {
		AssertFalse(_Updater_AsyncActionLeaseOwned(Stranger))
		AssertFalse(_Updater_ReleaseAsyncActionLease(Stranger))
	}
	AssertEqual(1, _UpdaterAsyncActionLeases.Count)
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_ReleaseAsyncActionLease(First))))
	AssertFalse(_Updater_ReleaseAsyncActionLease(First))
	AssertFalse(_Updater_AsyncActionLeaseOwned(First))
	Third := _Updater_AcquireAsyncActionLease("Install", Notices)
	AssertEqual(First.Id + 1, Third.Id, "a late end of the first cannot end the second")
	AssertEqual(1, Notices.Seen.Length)
	_Updater_ReleaseAsyncActionLease(Third)
	Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
	Log := UpdaterLog_Of(() => _Updater_AcquireAsyncActionLease("Install", Notices))
	AssertEqual("[WARNING] [Updater] Install refused while async admission is closed (channel switch).`n", Log)
}
Test("Action admission: an action holds the updater until it ends (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Leases))

_UpdAct_Handoff() {
	Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
	for Stranger in [0, {}]
		AssertEqual(0, _Updater_HandoffAdmissionToActionLease(Stranger, "Recovery"))
	AssertTrue(_Updater_AsyncAdmissionBoundaryOwned(Boundary))
	Lease := 0
	AssertEqual("", UpdaterLog_Of(() => Lease := _Updater_HandoffAdmissionToActionLease(Boundary, "Recovery")))
	AssertEqual("Recovery", Lease.Action)
	AssertTrue(_Updater_AsyncActionLeaseOwned(Lease))
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertEqual(0, _Updater_HandoffAdmissionToActionLease(Boundary, "Recovery"), "handed over once")
	_Updater_ReleaseAsyncActionLease(Lease)
	Next := _Updater_BeginAsyncAdmissionBoundary("channel switch")
	Following := _Updater_HandoffAdmissionToActionLease(Next, "Recovery")
	AssertEqual(Lease.Id + 1, Following.Id)
}
Test("Action admission: a change hands its turn to its own recovery (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Handoff))





; ===================================
; ===================================
; ======= 2/ Telling the user =======
; ===================================
; ===================================

_UpdAct_Refusals() {
	Refuse(Notify := 0, Reason := "") => UpdaterLog_Of(
		() => AssertFalse(_Updater_NotifyAsyncAdmissionRefusal("Install", Reason, Notify)))
	Said := "[WARNING] [Updater] Install refused while async admission is closed (channel transition).`n"
	AssertEqual(Said, Refuse(UpdaterNotices()))
	AssertEqual(Said . "[ERROR] [Updater] Channel-transition refusal notification returned an unsuccessful result.`n",
		Refuse(UpdaterNotices(0)))
	AssertEqual(Said . "[ERROR] [Updater] Could not surface channel-transition refusal: no desktop.`n",
		Refuse(UpdaterNotices(Error("no desktop"))))
	Desktop := UpdaterNotices()
	AssertEqual(Said, UpdaterDouble_During([NotifierSend, Desktop], () => Refuse()))
	AssertEqual(1, Desktop.Seen.Length)
}
Test("Action admission: a refused action is told and logged (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Refusals))

_UpdAct_Failures() {
	Told := "unset"
	Surface(Notify := 0, Level := unset) => UpdaterLog_Of(
		() => Told := _Updater_SurfaceFailure("updater.install_error", "It broke.", Notify, Level?))
	Notices := UpdaterNotices()
	Said := "[ERROR] [Updater] It broke.`n"
	_Updater_ClaimBalloon()
	AssertEqual(Said, Surface(Notices))
	AssertTrue(Told)
	AssertFalse(_Updater_TakeBalloonClick(), "a click on a failure opens no update")
	AssertEqual("error|" . t("updater.title_update") . "|" . t("updater.install_error"), Notices.Seen[1])
	Surface(Notices, "warning")
	AssertEqual("warning|" . t("updater.title_update") . "|" . t("updater.install_error"), Notices.Seen[2])
	AssertEqual(Said . "[ERROR] [Updater] Updater failure notification returned an unsuccessful result for key "
		. "'updater.install_error'.`n", Surface(UpdaterNotices(0)))
	AssertFalse(Told)
	AssertEqual(Said . "[ERROR] [Updater] Could not surface updater failure 'updater.install_error': no desktop.`n",
		Surface(UpdaterNotices(Error("no desktop"))))
	AssertFalse(Told)
	Desktop := UpdaterNotices()
	AssertEqual(Said, UpdaterDouble_During([NotifierSend, Desktop], () => Surface()))
	AssertTrue(Told)
	AssertEqual(1, Desktop.Seen.Length)
}
Test("Action admission: a failure is told and logged (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Failures))





; =======================================
; =======================================
; ======= 3/ Delivering an answer =======
; =======================================
; =======================================

_UpdAct_Delivery() {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	Request := {}, Terminal := {}
	Seen := 0
	OnJson(Json, Asked, End) {
		Seen := {Json: Json, Request: Asked, Terminal: End, Active: _Updater_AsyncTerminalDeliveryActive(),
			Quiet: _Updater_ChannelReloadQuiescent()}
	}
	Delivered := "unset"
	Log(Fn, Record := 0) => UpdaterLog_Of(
		() => Delivered := _Updater_InvokeAsyncOnJson(Fn, "{}", Request, Terminal, "a test", Record))
	for Record in [0, Map("terminal_claimed", false), Map("terminal_claimed", true)] {
		_UpdaterActiveAsyncTerminalDeliveryCount := IsObject(Record) && Record["terminal_claimed"] ? 1 : 0
		Seen := 0
		AssertEqual("", Log(OnJson, Record))
		AssertTrue(Delivered)
		AssertEqual("{}", Seen.Json)
		AssertEqual(ObjPtr(Request), ObjPtr(Seen.Request))
		AssertEqual(ObjPtr(Terminal), ObjPtr(Seen.Terminal))
		AssertTrue(Seen.Active, "the channel waits for the answer to be read")
		AssertFalse(Seen.Quiet)
		AssertFalse(_Updater_AsyncTerminalDeliveryActive())
		AssertFalse(IsObject(Record) && Record["terminal_claimed"], "the answer is over")
		AssertEqual("[ERROR] [Updater] Async terminal callback was not callable during a test.`n", Log(0, Record))
		AssertFalse(Delivered)
		AssertEqual(0, _UpdaterActiveAsyncTerminalDeliveryCount)
		Broken(*) {
			throw Error("bad reader")
		}
		AssertEqual("[ERROR] [Updater] OnJson callback threw during a test: bad reader.`n", Log(Broken, Record))
		AssertFalse(Delivered)
		AssertEqual(0, _UpdaterActiveAsyncTerminalDeliveryCount)
	}
}
Test("Action admission: an answer is delivered once and counted meanwhile (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Delivery))

_UpdAct_Claims() {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	Record := Map("terminal_claimed", false)
	AssertFalse(_Updater_EndAsyncTerminalRecord(Record), "nothing to end")
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_ClaimAsyncTerminalRecord(Record))))
	AssertFalse(_Updater_ClaimAsyncTerminalRecord(Record), "an answer has one reader")
	AssertEqual(1, _UpdaterActiveAsyncTerminalDeliveryCount)
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_EndAsyncTerminalRecord(Record))))
	AssertFalse(_Updater_EndAsyncTerminalRecord(Record))
	AssertEqual(0, _UpdaterActiveAsyncTerminalDeliveryCount)
	AssertTrue(_Updater_ClaimAsyncTerminalRecord(Record))
	_UpdaterActiveAsyncTerminalDeliveryCount := 0
	_Updater_EndAsyncTerminalRecord(Record)
	_Updater_EndAsyncTerminalDelivery()
	AssertEqual(0, _UpdaterActiveAsyncTerminalDeliveryCount, "the count never goes below none")
	_UpdaterActiveAsyncTerminalDeliveryCount := 3
	_Updater_EndAsyncTerminalDelivery()
	AssertEqual(2, _UpdaterActiveAsyncTerminalDeliveryCount)
	AssertTrue(_Updater_AsyncTerminalIsCancelled(_Updater_NewAsyncCancellation("pause")))
	AssertEqual("pause", _Updater_NewAsyncCancellation("pause").Reason)
	AssertEqual("", _Updater_NewAsyncCancellation().Reason)
	for Other in [0, {}, {Kind: "failed", Reason: ""}, {Kind: "", Reason: ""}]
		AssertFalse(_Updater_AsyncTerminalIsCancelled(Other))
}
Test("Action admission: every delivery that begins ends once (action-admission)",
	() => UpdaterRequests_Fresh(_UpdAct_Claims))
