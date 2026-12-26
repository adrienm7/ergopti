; tests/unit/updater/engine/test_release_install_actions.ahk

; ==============================================================================
; MODULE: Failed Release Download Action Tests
; DESCRIPTION:
; A release that could not be downloaded offers actions in the page, « try again »
; among them. An action runs only for the failure it was offered for, in the
; window that shows it, and a new attempt keeps the first one's backup.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\chosen_install.ahk

; An install whose download failed with Receipt, its actions offered.
_UpdRty_Failed(Install, Receipt?) {
	Install.OfferActions()
	AssertTrue(ReleaseInstall_Start("v1", "dev", Install.Ports))
	Install.TakeTold(), Install.Done := ""
	return Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["download"], Receipt?)
}





; ============================
; ============================
; ======= 1/ The offer =======
; ============================
; ============================

_UpdRty_Offer(Install) {
	Receipt := Map("stage", "connect")
	AssertTrue(_UpdRty_Failed(Install, Receipt))
	AssertEqual("v1 failed download C:\backup", Install.TakeTold())
	AssertEqual("classify", Install.Done)
	AssertEqual(ObjPtr(Receipt), ObjPtr(Install.Receipt))
	AssertEqual("v1", Install.StageOf.Tag)
	Message := Install.Message
	AssertEqual(6, Message["operation"])
	AssertEqual(9, Message["failure_epoch"])
	AssertEqual(1, Message["managed_failure"])
	AssertEqual(ObjPtr(Install.Classified), ObjPtr(Message["failure_report"]))
	AssertTrue(Install.IsCurrent.Call())
	AssertEqual("the stage", Install.Checked["stage_owner"])
	for Field, Value in Map("Admitted", false, "Blocked", "a.reason", "Busy", true) {
		Saved := Install.%Field%
		Install.%Field% := Value
		AssertEqual(false, Install.IsCurrent.Call(), "no action when " . Field)
		Install.%Field% := Saved
	}
	Install.Admitted := 2
	AssertEqual(false, Install.IsCurrent.Call())
}
Test("Failed download: its actions are offered with the failure they are for (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_Offer))

; A window that names neither itself nor the download that failed.
_UpdRty_WithoutOwners(Install) {
	global _ReleaseInstallTag, _ReleaseInstallCurrent
	_ReleaseInstallTag := "", Install.Starts := true
	Install.Ports.Delete("failure_stage_owner")
	Owner := Install.Ports.Delete("failure_owner")
	ReleaseInstall_Start("v1", "dev", Install.Ports)
	Install.Ports["failure_owner"] := Owner
	AssertEqual(0, _ReleaseInstallCurrent["native_owner"])
	for Receipt in [0, Map("stage", "connect")]
		_UpdRty_WithReceipt(Install, Receipt)
	Install.Retry.Call()
	AssertEqual(0, Install.RetriedStage)
	_ReleaseInstallTag := ""
}

_UpdRty_WithReceipt(Install, Receipt) {
	global _ReleaseInstallTag
	_ReleaseInstallTag := "v1"
	Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["download"], Receipt)
	AssertEqual(Receipt is Map ? 1 : 0, Install.Receipt.Count)
}

; Another reason, or a window without actions, only tells the failure.
_UpdRty_NoOffer(Install) {
	ReleaseInstall_Start("v1", "dev", Install.Ports)
	AssertTrue(Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["download"]))
	AssertEqual(false, Install.Message.Has("operation"))
	Install.OfferActions()
	ReleaseInstall_Start("v1", "dev", Install.Ports)
	Install.Done := ""
	AssertTrue(Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["verify"]))
	AssertEqual("", Install.Done)
	AssertEqual(false, Install.Message.Has("managed_failure"))
	Install.Starts := false
	AssertEqual(false, ReleaseInstall_Start("v1", "dev", Install.Ports))
	AssertEqual(1, Install.Message["managed_failure"], "a download that did not start offers them too")
	AssertEqual(0, Install.Receipt.Count, "without a receipt")
	Install.Retry.Call()
	AssertEqual(0, Install.RetriedStage, "and without an earlier download to go on from")
	_UpdRty_WithoutOwners(Install)
	Install.Starts := true, Install.Classified := Error("no policy")
	Failed := "[ERROR] [ReleaseInstall] Install of v1 stopped: changelog_window.install_error_download.`n"
	Install.TakeTold()
	ReleaseInstall_Start("v1", "dev", Install.Ports)
	AssertEqual(Failed . "[ERROR] [ReleaseInstall] Managed-network capability inspection failed; no failure actions admitted.`n",
		UpdaterLog_Of(() => AssertTrue(Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["download"]))))
	AssertEqual(false, Install.Message.Has("managed_failure"))
	AssertEqual(false, Install.IsCurrent.Call())
}
Test("Failed download: without actions it is still told (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_NoOffer))

; Another install starts while the failure of the first is examined.
_UpdRty_Undivided(Install) {
	ChosenInstall_Undivided(() => _UpdRty_Failed(Install))
	Install.Classified := Error("no policy")
	ChosenInstall_Undivided(() => _UpdRty_Failed(Install))
}
Test("Failed download: no other install slips into its end (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_Undivided))

_UpdRty_Overtaken(Install) {
	global _ReleaseInstallTag, _ReleaseInstallCurrent, _ReleaseInstallOperation, _ReleaseInstallTerminal
	Fails := false, Clears := false
	Overtake(*) {
		if Clears {
			_ReleaseInstallTerminal := 0
			return Install.Classified
		}
		_ReleaseInstallOperation += 1
		_ReleaseInstallCurrent := Map("id", _ReleaseInstallOperation), _ReleaseInstallTag := "v2"
		if Fails
			throw Error("no policy")
		return Install.Classified
	}
	Attempt(Port := "failure_classify") {
		_ReleaseInstallTag := ""
		Install.OfferActions()
		Install.Ports[Port] := Overtake
		ReleaseInstall_Start("v1", "dev", Install.Ports)
		Install.TakeTold()
		AssertEqual(false, Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["download"]))
		AssertEqual("", Install.Told, "the first one tells nothing more")
	}
	Attempt()
	Attempt("failure_stage_owner")
	AssertEqual("v2", _ReleaseInstallTag, "and leaves the second one running")
	Fails := true
	Attempt()
	Clears := true
	Attempt()
	AssertEqual(false, _ReleaseInstallCurrent.Has("failure_report"))
}
Test("Failed download: another install in between silences it (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_Overtaken))





; =============================
; =============================
; ======= 2/ The action =======
; =============================
; =============================

_UpdRty_Action(Install) {
	AssertEqual(false, ReleaseInstall_FailureAction(6, 9, "retry"), "nothing failed yet")
	_UpdRty_Failed(Install)
	Install.Done := ""
	for Wrong in [["6", 9, "retry"], [6, "9", "retry"], [6, 9, 7], [5, 9, "retry"], [6, 8, "retry"]]
		AssertEqual(false, ReleaseInstall_FailureAction(Wrong*), "case " . A_Index)
	Install.Admitted := false
	AssertEqual(false, ReleaseInstall_FailureAction(6, 9, "retry"), "the window has changed")
	Install.Admitted := true
	AssertEqual("", Install.Done)
	AssertTrue(ReleaseInstall_FailureAction(6, 9, "log"))
	AssertEqual("proxy log", Install.Action)
	AssertTrue(Install.ActionCurrent.Call())
	for Answer in [0, 2] {
		Install.Acted := Answer
		AssertEqual(false, ReleaseInstall_FailureAction(6, 9, "log"))
	}
}
Test("Failed download: an action runs for its own failure only (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_Action))

; The window's own checks may themselves end the failure.
_UpdRty_EndedByCheck(Install) {
	global _ReleaseInstallTerminal, _ReleaseInstallTag
	_UpdRty_Failed(Install)
	Install.Ports["failure_current"] := (*) => (_ReleaseInstallTerminal := 0, true)
	AssertEqual(false, Install.IsCurrent.Call())
	Install.Ports["failure_current"] := (*) => AssertTrue(false, "a failure that is over is not checked again")
	AssertEqual(false, Install.IsCurrent.Call())
	_UpdRty_Failed(Install)
	Install.Ports["failure_current"] := (*) => (_ReleaseInstallTag := "v2", true)
	AssertEqual(false, Install.IsCurrent.Call())
	_ReleaseInstallTag := ""
	Install.Ports.Delete("failure_current")
	AssertEqual(false, Install.IsCurrent.Call(), "a window that cannot answer admits nothing")
}
Test("Failed download: a failure that ends while it is checked offers nothing (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_EndedByCheck))





; ==================================
; ==================================
; ======= 3/ The new attempt =======
; ==================================
; ==================================

_UpdRty_Again(Install) {
	global _ReleaseInstallCurrent
	_UpdRty_Failed(Install)
	First := _ReleaseInstallCurrent
	Install.TakeTold(), Install.Done := ""
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Install.Retry.Call())))
	AssertEqual("v1 downloading C:\backup", Install.TakeTold())
	AssertEqual("retry", Install.Done, "the configuration is not saved again")
	AssertEqual("the stage", Install.RetriedStage)
	AssertTrue(ReleaseInstall_Busy())
	Second := _ReleaseInstallCurrent
	AssertEqual(First["id"] + 1, Second["id"])
	for Field in ["tag", "channel", "backup_path", "native_owner"]
		AssertEqual(First[Field], Second[Field])
	AssertEqual(ObjPtr(First["release"]), ObjPtr(Second["release"]))
	AssertEqual(false, Install.Retry.Call(), "one attempt for one click")
	AssertTrue(Install.Observer.Call("installing"))
	AssertEqual("v1 installing C:\backup", Install.TakeTold())
	AssertTrue(Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["download"]))
	AssertEqual(7, Install.Message["operation"])
	AssertEqual(10, Install.Message["failure_epoch"], "and it can fail again")
	Install.TakeTold()
	AssertTrue(ReleaseInstall_FailureAction(7, 10, "retry"))
	AssertTrue(Install.ActionRetry.Call())
}
Test("Failed download: trying again keeps the backup and the release (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_Again))

_UpdRty_AgainRefused(Install) {
	global _ReleaseInstallTag, _ReleaseInstallCurrent, _ReleaseInstallOperation
	Stopped := "[ERROR] [ReleaseInstall] Install of v1 stopped: changelog_window.install_error_download.`n"
	for Answer in [false, 2] {
		Install.Retried := Answer
		_UpdRty_Failed(Install)
		Install.TakeTold()
		AssertEqual(Stopped, UpdaterLog_Of(() => AssertEqual(false, Install.Retry.Call())))
		AssertEqual("v1 downloading C:\backup, v1 failed download C:\backup", Install.TakeTold())
		AssertEqual(false, ReleaseInstall_Busy())
	}
	Install.Retried := Error("no worker")
	_UpdRty_Failed(Install)
	AssertEqual("[ERROR] [ReleaseInstall] The retained native retry refused before dispatch.`n" . Stopped,
		UpdaterLog_Of(() => AssertEqual(false, Install.Retry.Call())))
	; Another install starts while the page is told of the attempt.
	Install.Retried := true
	_UpdRty_Failed(Install)
	Install.Done := ""
	Install.Ports["report"] := (*) => (_ReleaseInstallOperation += 1, _ReleaseInstallCurrent := Map("id", _ReleaseInstallOperation),
		_ReleaseInstallTag := "v2")
	AssertEqual(false, Install.Retry.Call())
	AssertEqual("", Install.Done, "the overtaken attempt downloads nothing")
}
Test("Failed download: an attempt that does not start is told as the first (failed-release-download)",
	() => ChosenInstall_With(_UpdRty_AgainRefused))
