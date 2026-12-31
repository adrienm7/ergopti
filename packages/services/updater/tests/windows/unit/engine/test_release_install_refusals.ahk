; tests/unit/updater/engine/test_release_install_refusals.ahk

; ==============================================================================
; MODULE: Chosen Release Install Tests
; DESCRIPTION:
; The user installs one release of the Versions window: each reason why it does
; not start or stops, in the page and in the log, and the answers of an install
; that another one has replaced, which must reach nobody.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk
#Include %A_ScriptDir%/support/updater/chosen_install.ahk





; ==============================
; ==============================
; ======= 1/ Not started =======
; ==============================
; ==============================

_UpdIns_NotStarted(Install) {
	Log(Tag := "v1", Channel := "main") => UpdaterLog_Of(() => AssertEqual(false, ReleaseInstall_Start(Tag, Channel, Install.Ports)))
	Said(Level, Text) => "[" . Level . "] [ReleaseInstall] " . Text . "`n"
	for Tag in ["", 7]
		AssertEqual(Said("ERROR", "Refused an install request without a release tag."), Log(Tag))
	AssertEqual("", Install.Told, "a request without a release has no page to answer")
	Install.Busy := true
	AssertEqual(Said("WARNING", "Refused to install v1: another install or update is running."), Log())
	AssertEqual("v1 failed busy", Install.TakeTold())
	Install.Busy := false, Install.Blocked := "a.reason"
	AssertEqual(Said("ERROR", "Refused to install v1: this build cannot install a release (a.reason)."), Log())
	AssertEqual("v1 failed unexpected", Install.TakeTold())
	Install.Blocked := ""
	Reasons := RELEASE_INSTALL_REASONS
	Missing := Said("ERROR", "Refused to install v1: it is not in the release list the window loaded.")
	for Row in [[0, "unknown_release", Missing], [Map(), "unknown_release", Missing],
		[Map("reason", Reasons["unknown_release"]), "unknown_release", Missing],
		[Map("reason", Reasons["no_details"]), "no_details", Said("WARNING",
			"Refused to install v1: the window's list came from the Atom feed, which names no files or digests to verify.")],
		[Map("reason", Reasons["system"]), "system", Said("WARNING", "Refused to install v1: it needs a newer system than this one.")],
		[Map("reason", Reasons["feed_not_newest"]), "feed_not_newest", Said("WARNING", "Refused to install v1: from the Atom "
			. "feed only the channel's newest release installs, through its detached signature.")]] {
		Install.Found := Row[1]
		AssertEqual(Row[3], Log())
		AssertEqual("v1 failed " . Row[2], Install.TakeTold())
	}
	AssertEqual("find find find find find find", Install.Done, "nothing was saved nor downloaded")
	AssertEqual(false, ReleaseInstall_Busy())
}
Test("Chosen release: an install that cannot start says why (chosen-release-install)",
	() => ChosenInstall_With(_UpdIns_NotStarted))

; Each reason is a text the page can show.
_UpdIns_Reasons() {
	Names := ["busy", "unexpected", "backup", "no_asset", "download", "verify", "install", "unknown_release", "system",
		"no_details", "feed_not_newest", "feed_signature", "signature"]
	AssertEqual(Names.Length, RELEASE_INSTALL_REASONS.Count)
	for Name in Names {
		AssertEqual("changelog_window.install_error_" . Name, RELEASE_INSTALL_REASONS[Name])
		AssertTrue(t(RELEASE_INSTALL_REASONS[Name]) != RELEASE_INSTALL_REASONS[Name], "a text for " . Name)
	}
}
Test("Chosen release: every reason has its text (chosen-release-install)", _UpdIns_Reasons)





; ===================================
; ===================================
; ======= 2/ Started, stopped =======
; ===================================
; ===================================

_UpdIns_Started(Install) {
	global _ReleaseInstallCurrent, _ReleaseInstallOperation
	Started := 0
	Before := _ReleaseInstallOperation
	Log := UpdaterLog_Of(() => Started := ReleaseInstall_Start("v1", "dev", Install.Ports))
	AssertEqual("[START] [ReleaseInstall] Installing v1 from the Versions window (channel dev)…`n", Log)
	AssertTrue(Started)
	AssertEqual("v1 backing_up, v1 downloading C:\backup", Install.TakeTold())
	AssertEqual("find save asset install", Install.Done)
	AssertEqual("v1 dev", Install.Asked)
	AssertEqual(ObjPtr(Install.Release), ObjPtr(Install.Installing), "the listed release is the one installed")
	AssertTrue(ReleaseInstall_Busy())
	Current := _ReleaseInstallCurrent
	AssertEqual(Before + 1, Current["id"])
	AssertEqual("v1 dev C:\backup", Current["tag"] . " " . Current["channel"] . " " . Current["backup_path"])
	AssertEqual("v1 {}", Current["release"].Tag . " " . Current["release"].RawJson)
	AssertEqual("the window", Current["native_owner"])
	AssertEqual(false, ReleaseInstall_Start("v2", "dev", Install.Ports), "one install at a time")
	AssertEqual("v2 failed busy", Install.TakeTold())
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Install.Observer.Call("installing"))))
	AssertEqual("[SUCCESS] [ReleaseInstall] Verified release v1 handed to the swap and restart worker.`n",
		UpdaterLog_Of(() => AssertTrue(Install.Observer.Call("restarting"))))
	AssertTrue(Install.Observer.Call("verifying"), "a phase the page does not show")
	AssertEqual("v1 installing C:\backup, v1 restarting C:\backup", Install.TakeTold())
	AssertEqual("[ERROR] [ReleaseInstall] Install of v1 stopped: changelog_window.install_error_verify.`n",
		UpdaterLog_Of(() => AssertTrue(Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["verify"]))))
	AssertEqual("v1 failed verify C:\backup", Install.TakeTold())
	AssertEqual(false, ReleaseInstall_Busy())
	AssertEqual(false, Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["verify"]), "an install stops once")
	AssertEqual("", Install.Told)
	ReleaseInstall_Start("v1", "dev", Install.Ports)
	Install.TakeTold()
	AssertTrue(Install.Observer.Call("failed"))
	AssertEqual("v1 failed unexpected C:\backup", Install.TakeTold(), "a stop without a reason is an unexpected one")
}
Test("Chosen release: its phases reach the page until it stops (chosen-release-install)",
	() => ChosenInstall_With(_UpdIns_Started))

_UpdIns_Stopped(Install) {
	Failed(Reason, Text, Told) {
		Start := "[START] [ReleaseInstall] Installing v1 from the Versions window (channel main)…`n"
		Stop := "[ERROR] [ReleaseInstall] Install of v1 stopped: changelog_window.install_error_" . Reason . ".`n"
		AssertEqual(Start . (Text == "" ? "" : "[ERROR] [ReleaseInstall] " . Text . "`n") . Stop,
			UpdaterLog_Of(() => AssertEqual(false, ReleaseInstall_Start("v1", "main", Install.Ports))))
		AssertEqual(Told, Install.TakeTold())
		AssertEqual(false, ReleaseInstall_Busy(), "the next click may start")
	}
	Install.Saved := Error("disk full")
	Failed("backup", "Install of v1 refused: the configuration backup failed (disk full).", "v1 backing_up, v1 failed backup")
	AssertEqual(false, Install.Message.Has("backup_path"), "no backup is named when there is none")
	Install.Saved := Map("path", "C:\backup"), Install.Asset := Error("no list")
	Failed("unexpected", "Install of v1 refused: the release asset resolver failed.",
		"v1 backing_up, v1 failed unexpected C:\backup")
	Install.Asset := 0
	Failed("no_asset", "Install of v1 refused: the release has no asset for Windows.", "v1 backing_up, v1 failed no_asset C:\backup")
	for Unnamed in [0, Map()] {
		Install.Saved := Unnamed
		Failed("no_asset", "Install of v1 refused: the release has no asset for Windows.", "v1 backing_up, v1 failed no_asset")
	}
	Install.Saved := Map("path", "C:\backup"), Install.Asset := {}
	for Answer in [false, 2] {
		Install.Starts := Answer
		Failed("download", "", "v1 backing_up, v1 downloading C:\backup, v1 failed download C:\backup")
	}
	Install.Starts := Error("no worker")
	Failed("download", "The update path raised for v1: no worker.",
		"v1 backing_up, v1 downloading C:\backup, v1 failed download C:\backup")
	Install.Starts := true
	Install.Page := Error("the page is gone")
	Lost := "[ERROR] [ReleaseInstall] The Versions page could not be told the install phase: the page is gone.`n"
	Log := UpdaterLog_Of(() => AssertTrue(ReleaseInstall_Start("v1", "main", Install.Ports), "a closed page stops no install"))
	AssertEqual("[START] [ReleaseInstall] Installing v1 from the Versions window (channel main)…`n" . Lost . Lost, Log)
}
Test("Chosen release: an install that stops says why and frees the next one (chosen-release-install)",
	() => ChosenInstall_With(_UpdIns_Stopped))

; A second click that lands while the first one's release is looked up: the
; install that started keeps its page messages, and the other is refused.
_UpdIns_Overlap(Install) {
	Other := ChosenInstall()
	Other.Release.Tag := "v2"
	Install.Ports["find"] := (*) => (AssertTrue(ReleaseInstall_Start("v2", "dev", Other.Ports)), Install.Found)
	AssertEqual(false, ReleaseInstall_Start("v1", "dev", Install.Ports), "one install at a time")
	AssertEqual("v1 failed busy", Install.TakeTold())
	AssertEqual("", Install.Done, "nothing was saved nor downloaded for the refused one")
	AssertEqual("v2 backing_up, v2 downloading C:\backup", Other.TakeTold())
	AssertTrue(Other.Observer.Call("installing"), "the install in progress still reaches its page")
	AssertEqual("v2 installing C:\backup", Other.TakeTold())
}
Test("Chosen release: a click during the look-up of another cannot take its place (chosen-release-overlap)",
	() => ChosenInstall_With(_UpdIns_Overlap))

_UpdIns_UnknownReason(Install) {
	Check(Reason) {
		ReleaseInstall_Start("v1", "main", Install.Ports)
		Install.TakeTold()
		AssertEqual("[ERROR] [ReleaseInstall] Install of v1 stopped: changelog_window.install_error_unexpected.`n",
			UpdaterLog_Of(() => Install.Observer.Call("failed", Reason)))
		AssertEqual("v1 failed unexpected C:\backup", Install.TakeTold(), "a reason without a text is an unexpected one")
	}
	for Reason in ["", "changelog_window.other", "CHANGELOG_WINDOW.INSTALL_ERROR_VERIFY"]
		Check(Reason)
}
Test("Chosen release: a reason the page does not know is an unexpected one (chosen-release-install)",
	() => ChosenInstall_With(_UpdIns_UnknownReason))





; =====================================
; =====================================
; ======= 3/ Replaced meanwhile =======
; =====================================
; =====================================

; Another install takes over while the log line of the first is written.
_UpdIns_Replaced(Install) {
	global _ReleaseInstallTag, _ReleaseInstallCurrent, _ReleaseInstallOperation
	TakeOver(*) {
		_ReleaseInstallOperation += 1
		_ReleaseInstallCurrent := Map("id", _ReleaseInstallOperation, "tag", "v2", "deps", Install.Ports)
		_ReleaseInstallTag := "v2"
	}
	Start() {
		_ReleaseInstallTag := ""
		ReleaseInstall_Start("v1", "main", Install.Ports)
		Install.TakeTold()
	}
	Start()
	AssertEqual(false, UpdaterDoubles_With([[LoggerSuccess, TakeOver]], () => Install.Observer.Call("restarting")))
	Start()
	AssertEqual(false, UpdaterDoubles_With([[LoggerError, TakeOver]],
		() => Install.Observer.Call("failed", RELEASE_INSTALL_REASONS["verify"])))
	AssertEqual("v2", _ReleaseInstallTag, "the new install goes on")
	_ReleaseInstallTag := ""
	Install.Asset := 0
	Seen := 0
	Second(*) {
		Seen += 1
		if Seen == 2
			TakeOver()
	}
	UpdaterDoubles_With([[LoggerError, Second]], () => AssertEqual(false, ReleaseInstall_Start("v1", "main", Install.Ports)))
	AssertEqual("v1 backing_up", Install.TakeTold(), "the old one tells its end to nobody")
	Install.Asset := {}
	Start()
	_ReleaseInstallTag := "V1"
	AssertEqual(false, Install.Observer.Call("installing"), "another tag, even by its case")
	AssertEqual("", UpdaterLog_Of(() => Install.Observer.Call("restarting")), "the log says nothing of an install that is over")
	_ReleaseInstallTag := "v1", _ReleaseInstallOperation += 1
	AssertEqual(false, Install.Observer.Call("installing"))
	_ReleaseInstallOperation -= 1
	AssertTrue(Install.Observer.Call("installing"))
	AssertTrue(_ReleaseInstall_OnPhase(Install.Ports, "v1", "", "installing"), "the install in force when none is named")
	_ReleaseInstallOperation := 1, _ReleaseInstallCurrent := Map("tag", "v1")
	AssertEqual(false, _ReleaseInstall_OnPhase(Install.Ports, "v1", "", "installing"), "an install without a number is nobody's")
	_ReleaseInstallCurrent := 0
	AssertEqual(false, _ReleaseInstall_OnPhase(Install.Ports, "v1", "", "installing"), "no install, no phase")
	AssertEqual("v1 installing C:\backup, v1 installing", Install.TakeTold())
}
Test("Chosen release: an install that was replaced tells nobody (chosen-release-install)",
	() => ChosenInstall_With(_UpdIns_Replaced))





; =====================================
; =====================================
; ======= 4/ The page's message =======
; =====================================
; =====================================

_UpdIns_Message() {
	Encode(Pairs*) => ReleaseInstall_MessageJson(Map(Pairs*))
	AssertEqual("{}", Encode())
	AssertEqual('{"managed_failure":true}', Encode("managed_failure", true))
	AssertEqual('{"tag":"v1","phase":"p","reason_key":"r","backup_path":"C:\\b","id":"i","created_at":"c"}',
		Encode("created_at", "c", "id", "i", "backup_path", "C:\b", "reason_key", "r", "phase", "p", "tag", "v1", "other", "x"))
	AssertEqual('{"phase":"p"}', Encode("phase", "p", "tag", 7, "id", Map()), "only a text is a text")
	AssertEqual('{"operation":1,"failure_epoch":2,"managed_failure":true}',
		Encode("operation", 1, "failure_epoch", 2, "managed_failure", true))
	AssertEqual("{}", Encode("operation", 0, "failure_epoch", "2", "managed_failure", false, "failure_report", "x"))
	AssertEqual('{"tag":"v1","operation":3}', Encode("tag", "v1", "operation", 3))
	Action(Id) => Map("id", Id, "label_key", "l." . Id, "private", "x")
	Report(Actions*) => Map("cause", "proxy", "message_key", "m", "actions", Actions, "private", "x")
	AssertEqual('{"failure_report":{"cause":"proxy","message_key":"m","actions":[]}}', Encode("failure_report", Report()))
	AssertEqual('{"phase":"p","managed_failure":true,"failure_report":{"cause":"proxy","message_key":"m","actions":['
		. '{"id":"a","label_key":"l.a"},{"id":"b","label_key":"l.b"}]}}',
		Encode("phase", "p", "managed_failure", true, "failure_report", Report(Action("a"), Action("b"))))
}
Test("Chosen release: the page receives the public fields only (chosen-release-install)", _UpdIns_Message)
