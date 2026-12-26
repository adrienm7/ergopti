; tests/unit/updater/engine/test_updater_core_ends.ahk

; ==============================================================================
; MODULE: Updater Core Ends Tests
; DESCRIPTION:
; How the updater's smallest steps end when their caller says no more than it
; has to, and what is left when one of them breaks half-way: an answer lost, a
; channel's old offer kept or configuration files held twice would last until
; the driver restarts.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\channel_change.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\chosen_install.ahk
#Include %A_LineFile%\..\test_channel_change.ahk
#Include %A_LineFile%\..\test_channel_recovery.ahk

; What a driver that has just started says of its manual check.
global UCE_CHECKING_AT_START := _UpdaterCheckInProgress





; ==============================
; ==============================
; ======= 1/ The answers =======
; ==============================
; ==============================

_UCE_AtStart() {
	AssertEqual(false, UCE_CHECKING_AT_START, "the menu offers a check from the first moment")
}
Test("Updater core: a driver that has just started checks nothing (updater-core-ends)", _UCE_AtStart)

_UCE_Delivery() {
	Heard := []
	Hear(Json, Request, Terminal) => Heard.Push(Terminal)
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	AssertTrue(_Updater_InvokeAsyncOnJson(Hear, "{}", Request))
	AssertEqual(0, Heard[1], "an answer without an end of its own was not canceled")
	AssertEqual("[ERROR] [Updater] Async terminal callback was not callable during async request.`n",
		UpdaterLog_Of(() => AssertEqual(false, _Updater_InvokeAsyncOnJson(0, "{}", Request))))
}
Test("Updater core: an answer is delivered as it came (updater-core-ends)", () => UpdaterRequests_Fresh(_UCE_Delivery))

_UCE_Stopped() {
	Heard := []
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	_Updater_RegisterAsyncRequestOwner(0, "main", (Json, Asked, Terminal) => Heard.Push(Terminal), "test://stopped", Request)
	AssertEqual("[DEBUG] [Updater] Cancelled 1 in-flight async update request(s) (reason: stopped).`n",
		UpdaterLog_Of(() => _Updater_DeliverCancelledAsyncRequests(_UpdaterAsyncRequests)))
	AssertTrue(_Updater_AsyncTerminalIsCancelled(Heard[1]))
	AssertEqual("", Heard[1].Reason, "no reason is invented")
}
Test("Updater core: requests stopped without a reason give none (updater-core-ends)", () => UpdaterRequests_Fresh(_UCE_Stopped))

_UCE_PauseNotice() {
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	AssertEqual(true, _Updater_QueueManualPauseNotice(Request), "the first stop is to be told")
	AssertEqual(false, _Updater_QueueManualPauseNotice(Request), "the next one was told already")
}
Test("Updater core: a stopped request is told once (updater-core-ends)", () => UpdaterRequests_Fresh(_UCE_PauseNotice))

_UCE_ListCopy(Path) {
	AssertEqual(0, _Updater_ParseListCache({}, Updater_ReleaseApiUrl()), "a copy that is no text is no copy")
	AssertEqual(true, _Updater_PersistListCache(Updater_ReleaseApiUrl(), '"v1"', "[]"), "the list is kept by the machine's own clock")
	AssertEqual("[]", StrSplit(FileRead(Path, "UTF-8"), "`n")[4])
}
Test("Updater core: the release list is kept for the next start (updater-core-ends)", () => UpdaterListCache_With(_UCE_ListCopy))





; =======================================
; =======================================
; ======= 2/ The channel's change =======
; =======================================
; =======================================

_UCE_OldOffer(Scene, Action) {
	global _UpdaterPendingReleaseNotification
	_UpdaterPendingReleaseNotification := {Tag: "v1"}
	Broken(*) {
		throw Error("it broke")
	}
	UpdaterDouble_During([_Updater_CancelAsyncChecks, Broken], () => Action.Ask("dev"))
	AssertEqual(0, _UpdaterPendingReleaseNotification, "the old channel's release is not offered on the new one")
}
Test("Updater core: a channel left behind offers nothing, even when its checks do not stop (updater-core-ends)",
	() => _UpdChg_With(_UCE_OldOffer))

_UCE_RefusedRestart(Scene) {
	Told := []
	Recover(Message, Arguments*) {
		Told.Push(Message)
		return 1
	}
	NewState() => {FailureDelivered: false, FailureFn: 0, NotifyFn: UpdaterNotices(), RecoverFn: Recover, BoundaryOwner: 0, ConfigBundle: 0}
	Log := UpdaterLog_Of(() => _Updater_OnDeferredChannelReloadRefused(NewState()))
	AssertContains(Log, "Deferred channel Reload failed: Reload was refused after launch: .`n", "a refusal without a reason invents none")
	AssertEqual("Reload was refused after launch: ", Told[1])
	State := NewState()
	AssertEqual(true, _Updater_FailDeferredChannelReload(State, "x"), "the caller learns that the recovery took over")
	AssertEqual(false, _Updater_FailDeferredChannelReload(State, "x"), "a failure is recovered once")
	AssertEqual(2, Told.Length)
}
Test("Updater core: a refused restart is recovered once (updater-core-ends)", () => _UpdRcv_With(_UCE_RefusedRestart))

_UCE_MenuAfter(Scene) {
	Timers := [], Asked := []
	Draw(Authorize, Arguments*) {
		Asked.Push(Authorize)
		return 1
	}
	Scene.Holding := 1
	UpdaterDouble_During([SetTimer, (Arguments*) => Timers.Push(Arguments)],
		() => _Updater_InvokeChannelRecovery(0, "x", 0, 0, Scene.Bundle))
	ChosenInstall_Undivided(() => UpdaterDouble_During([RebuildTrayMenu, Draw], () => AssertTrue(Timers[1][1].Call())))
	AssertEqual(1, Asked.Length)
	AssertEqual(0, Asked[1], "the menu is drawn without asking a request that is over")
}
Test("Updater core: the menu drawn after a recovery ends it in one step (updater-core-ends)",
	() => _UpdRcv_With(_UCE_MenuAfter))

_UCE_GivenBack() {
	Bundle := {Name: "the hold"}
	Receipt(Operation) => _Updater_ChannelConfigBundleReceipt(Bundle, Operation)
	UpdaterDouble_During([_ConfigWriteLeaseState, () => {terminal: Bundle}, _ConfigWriteLeaseSelectOwner, (*) => {},
		_ConfigWriteTerminalRelease, (*) => true], () => (
		AssertEqual(true, Receipt("register")),
		AssertEqual(true, Receipt("release")),
		AssertEqual(true, Receipt("release"), "a late release is acknowledged"),
		AssertEqual(false, Receipt("register"), "files given back are not taken again by the same hold")))
}
Test("Updater core: configuration files given back stay given back (updater-core-ends)", _UCE_GivenBack)
