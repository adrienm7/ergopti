; tests/unit/updater/engine/test_channel_change.ahk

; ==============================================================================
; MODULE: Channel Change Tests
; DESCRIPTION:
; The user picks another update channel: what is written, what stops, what the
; program forgets of the old channel, and what is told and put back when one of
; these steps does not follow.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\channel_change.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\chosen_install.ahk

; One user action with its notices, its planned restart and its recovery kept.
class _UpdChg_Action {
	Notices := UpdaterNotices(), Plans := [], Failures := [], Recoveries := []
	Recovery := 1

	; Asks for Channel; returns what was logged, the answer is in Result.
	Ask(Channel, Notify := unset, Request := unset, Suspended := unset, Writer := 0, Recover := unset) {
		Schedule := (Continuation, Delay) => (this.Plans.Push(Continuation), 1)
		Failed := (Arguments*) => (this.Failures.Push(Arguments), 1)
		Recovering(Arguments*) {
			this.Recoveries.Push(Arguments)
			return this.Recovery
		}
		return UpdaterLog_Of(() => this.Result := Updater_SetChannel(Channel, Request?, Suspended?, Notify ?? this.Notices,
			Writer, (*) => 1, Schedule, Failed, Recover ?? Recovering))
	}

	; The notices shown, as the texts' names.
	Said() {
		Text := ""
		for Notice in this.Notices.Seen {
			for Key in ["updater.settings_save_failed", "updater.channel_transition_failed",
				"updater.channel_switch_blocked_download", "updater.channel_transition_busy"]
				if Notice == "error|" . t("updater.title_update") . "|" . t(Key)
						|| Notice == "warning|" . t("updater.title_update") . "|" . t(Key)
					Text .= (Text == "" ? "" : " ") . SubStr(Key, 9)
		}
		return Text
	}
}

; Runs Body(Scene, Action) with nothing real behind it.
_UpdChg_With(Body) {
	Scene := UpdaterChannelScene()
	UpdaterRequests_Fresh(() => Scene.Play(() => Body.Call(Scene, _UpdChg_Action())))
}





; =============================
; =============================
; ======= 1/ The change =======
; =============================
; =============================

_UpdChg_Done(Scene, Action) {
	global UPDATER_CHANNEL, _UpdaterChannelEpoch, _UpdaterFetchCache, UPDATER_LATEST_RELEASE
	global _UpdaterPendingReleaseNotification, _UpdaterAsyncRequests
	_UpdaterFetchCache := Map("main", {}), UPDATER_LATEST_RELEASE := {Tag: "v1"}, _UpdaterPendingReleaseNotification := {}
	Heard := []
	_Updater_RegisterAsyncRequestOwner(0, "main", (Json, Request, Terminal) => Heard.Push(Terminal), "test://old",
		_Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false))
	Log := ""
	ChosenInstall_Undivided(() => Log := Action.Ask("dev"))
	AssertEqual("[DEBUG] [Updater] Cancelled 1 in-flight async update request(s) (reason: channel switch).`n", Log)
	AssertTrue(Action.Result)
	AssertEqual("write", Scene.Done)
	AssertEqual(1, Scene.Updates.Length)
	AssertEqual("updater channel dev", Scene.Updates[1].Section . " " . Scene.Updates[1].Key . " " . Scene.Updates[1].Value)
	AssertEqual("the updater channel", Scene.Context)
	AssertEqual(0, Scene.Writer)
	AssertEqual(ObjPtr(Action.Notices), ObjPtr(Scene.Notify))
	AssertEqual("dev", UPDATER_CHANNEL)
	AssertEqual(2, _UpdaterChannelEpoch)
	AssertEqual(0, _UpdaterFetchCache.Count, "the old channel's list is forgotten")
	AssertEqual(0, _UpdaterPendingReleaseNotification)
	AssertFalse(IsSet(UPDATER_LATEST_RELEASE), "and its release leaves the menu")
	AssertEqual("channel switch", Heard[1].Reason)
	AssertEqual(1, Action.Plans.Length)
	AssertEqual("channel switch", _Updater_AsyncAdmissionBoundaryReason(), "nothing else starts before the restart")
	AssertTrue(Scene.Retained)
	AssertEqual("", Action.Said())
	AssertEqual(0, Action.Recoveries.Length)
}
Test("Channel change: it is written, then the program restarts on it (channel-change)",
	() => _UpdChg_With(_UpdChg_Done))

; A menu calls it from a thread that may not be interrupted.
_UpdChg_FromMenu(Scene, Action) {
	Before := Critical("On")
	try {
		Written := []
		Action.Ask("dev", , , , (Value, Path, Section, Key) => Written.Push(Value . " " . Section . " " . Key))
		AssertTrue(A_IsCritical)
		AssertTrue(Action.Result)
		AssertEqual(1, Action.Plans.Length)
		Scene.Writer.Call("a file", Scene.Updates)
		AssertEqual("dev updater channel", Written[1])
		_Updater_RetireDeferredChannelReload(_UpdChg_Transition())
		_Updater_EndAsyncAdmissionBoundary(_UpdChg_Boundary())
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
		Action.Ask("main", , Request, true)
		AssertTrue(Action.Result, "a setting can change during a pause")
		Action.Ask("main", , 0)
		AssertFalse(Action.Result, "a call without its request changes nothing")
	} finally Critical(Before)
}

_UpdChg_Transition() {
	global _UpdaterChannelReloadTransition
	return _UpdaterChannelReloadTransition
}

_UpdChg_Boundary() {
	global _UpdaterAsyncAdmissionBoundary
	return _UpdaterAsyncAdmissionBoundary
}
Test("Channel change: a menu's own urgency is kept (channel-change)",
	() => _UpdChg_With(_UpdChg_FromMenu))





; ===============================
; ===============================
; ======= 2/ The refusals =======
; ===============================
; ===============================

_UpdChg_Refused(Scene, Action) {
	global _UpdaterDownloadInProgress, UPDATER_CHANNEL
	AssertEqual("[ERROR] [Updater] Invalid update channel 'beta' was refused.`n", Action.Ask("beta"))
	AssertFalse(Action.Result)
	AssertEqual("[ERROR] [Updater] Invalid update channel 'Integer' was refused.`n", Action.Ask(7))
	AssertEqual("[ERROR] [Updater] Async completion discarded because request provenance is missing or malformed.`n",
		Action.Ask("dev", , 0), "a call without its request")
	AssertFalse(Action.Result)
	AssertEqual("", Scene.Done)
	_UpdaterDownloadInProgress := true
	Blocked := "[WARNING] [Updater] Channel switch to 'dev' blocked: a download is currently in progress.`n"
	AssertEqual(Blocked . "[ERROR] [Updater] An update download is already in progress.`n", Action.Ask("dev"))
	AssertFalse(Action.Result)
	AssertEqual("channel_switch_blocked_download", Action.Said())
	Boxes := []
	AssertEqual(Blocked, UpdaterDouble_During([Ui_MsgBox, (Arguments*) => Boxes.Push(Arguments)], () => Action.Ask("dev", 0)))
	AssertFalse(Action.Result)
	AssertEqual(t("updater.channel_switch_blocked_download"), Boxes[1][1])
	AssertEqual(t("updater.window_title"), Boxes[1][2])
	AssertEqual("Icon!", Boxes[1][3])
	_UpdaterDownloadInProgress := false
	Scene.Hold := 0
	AssertEqual("[ERROR] [Updater] Channel persistence was refused because another configuration transition is in progress.`n",
		Action.Ask("dev"))
	AssertFalse(Action.Result)
	AssertEqual("channel_switch_blocked_download settings_save_failed", Action.Said())
	AssertEqual("", Scene.Done)
	AssertEqual("main", UPDATER_CHANNEL)
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
}
Test("Channel change: one that may not start changes nothing and says why (channel-change)",
	() => _UpdChg_With(_UpdChg_Refused))

_UpdChg_Overtaken(Scene, Action) {
	global _UpdaterDownloadInProgress
	; The download begins while the configuration files are being taken.
	StartDownload(*) {
		_UpdaterDownloadInProgress := true
		return Scene.Bundle
	}
	Scene.Holding := 1
	Log := UpdaterDouble_During([_Updater_AcquireChannelConfigBundle, StartDownload], () => Action.Ask("dev"))
	AssertEqual("[WARNING] [Updater] Channel switch to 'dev' blocked: a download started during lifecycle admission.`n"
		. "[ERROR] [Updater] An update download started during channel-transition admission.`n", Log)
	AssertFalse(Action.Result)
	AssertEqual("channel_switch_blocked_download", Action.Said())
	AssertEqual("release", Scene.Done)
	_UpdaterDownloadInProgress := false
	Lease := _Updater_AcquireAsyncActionLease("Install")
	AssertEqual("[WARNING] [Updater] Channel switch refused while async admission is closed (channel transition).`n",
		Action.Ask("dev"))
	AssertFalse(Action.Result)
	AssertEqual("channel_switch_blocked_download channel_transition_busy", Action.Said())
	AssertEqual("release, release", Scene.Done)
	_Updater_ReleaseAsyncActionLease(Lease)
	_Updater_BeginAsyncAdmissionBoundary("another change")
	AssertContains(Action.Ask("dev"), "(another change)")
	AssertEqual("another change", _Updater_AsyncAdmissionBoundaryReason())
}
Test("Channel change: one overtaken by another action gives the files back (channel-change)",
	() => _UpdChg_With(_UpdChg_Overtaken))





; ===============================
; ===============================
; ======= 3/ The failures =======
; ===============================
; ===============================

_UpdChg_NotWritten(Scene, Action) {
	global UPDATER_CHANNEL, _UpdaterChannelEpoch, _UpdaterBackgroundOwner
	Scene.Write := 0
	NotKept := "[ERROR] [Updater] Could not persist update channel 'dev'; keeping 'main'.`n"
	AssertEqual(NotKept, Action.Ask("dev"))
	AssertFalse(Action.Result)
	AssertEqual("write, release", Scene.Done)
	AssertEqual("main", UPDATER_CHANNEL)
	AssertEqual(1, _UpdaterChannelEpoch)
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	AssertEqual(0, Action.Recoveries.Length, "no automatic check was stopped")
	_UpdaterBackgroundOwner := {}
	Scene.Done := ""
	AssertEqual(NotKept, Action.Ask("dev"))
	AssertEqual("stop, write, release", Scene.Done)
	AssertEqual("channel transition ended before commit", Action.Recoveries[1][1])
	AssertEqual(0, Action.Recoveries[1][2])
	_UpdaterBackgroundOwner := {}
	Scene.Done := ""
	AssertEqual(NotKept, Action.Ask("dev", , , , , 0))
	AssertEqual("stop, write, start, release", Scene.Done, "the usual recovery starts them again")
	Scene.Start := 0
	Failed := "[ERROR] [Updater] Channel recovery callback did not complete successfully.`n"
		. "[ERROR] [Updater] Pre-commit channel cadence recovery was not owned.`n"
		. "[ERROR] [Updater] The previous background cadence could not be restored.`n"
	AssertEqual(NotKept . Failed, Action.Ask("dev", , , , , 0))
	AssertEqual("channel_transition_failed", Action.Said())
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
}
Test("Channel change: one that is not written puts the checks back (channel-change)",
	() => _UpdChg_With(_UpdChg_NotWritten))

_UpdChg_NotStopped(Scene, Action) {
	global _UpdaterBackgroundOwner, UPDATER_CHANNEL
	_UpdaterBackgroundOwner := {}
	NotStopped := "[ERROR] [Updater] Channel persistence was not attempted because the background cadence could not be retired.`n"
	Scene.Stop := 0
	AssertEqual(NotStopped, Action.Ask("dev"))
	AssertFalse(Action.Result)
	AssertEqual("stop, release", Scene.Done, "nothing is written")
	AssertEqual("settings_save_failed", Action.Said())
	AssertEqual(1, Action.Recoveries.Length)
	Scene.Stop := Error("no clock")
	AssertEqual("[ERROR] [Updater] Could not stop background cadence before channel persistence: no clock.`n" . NotStopped,
		Action.Ask("dev"))
	AssertEqual("main", UPDATER_CHANNEL)
	Scene.Stop := 1
	Action.Ask("dev")
	AssertTrue(Action.Result)
	AssertEqual(2, Action.Recoveries.Length, "a change that succeeds has nothing to put back")
}
Test("Channel change: checks that do not stop leave the channel as it was (channel-change)",
	() => _UpdChg_With(_UpdChg_NotStopped))

; A recovery that goes on keeps the configuration files it still needs.
_UpdChg_KeptFiles(Scene, Action, Broken) {
	Lease := 0
	Later(Message, Err, Schedule, Start, Owner) {
		Owner.RecoveryRetained := true, Lease := Owner
		return 1
	}
	Scene.Done := ""
	UpdaterDouble_During([_Updater_CancelAsyncChecks, Broken], () => Action.Ask("main", , , , , Later))
	AssertEqual("write", Scene.Done)
	AssertTrue(Scene.Retained)
	_Updater_ReleaseAsyncActionLease(Lease)
	Scene.Holding := 0, Scene.Retained := false
	Action.Notices.Seen.RemoveAt(2)
}

_UpdChg_AfterWriting(Scene, Action) {
	global UPDATER_CHANNEL, _UpdaterChannelReloadTransition, _UpdaterBackgroundOwner
	Broken(*) {
		throw Error("it broke")
	}
	Log := UpdaterDouble_During([_Updater_CancelAsyncChecks, Broken], () => Action.Ask("dev"))
	NotApplied := "[ERROR] [Updater] The persisted update channel could not be applied safely.`n"
	AssertEqual("[ERROR] [Updater] Could not complete channel transition to 'dev': it broke.`n" . NotApplied, Log)
	AssertFalse(Action.Result)
	AssertEqual("dev", UPDATER_CHANNEL, "what was written is in force")
	AssertEqual("channel_transition_failed", Action.Said())
	AssertEqual("channel transition raised after commit", Action.Recoveries[1][1])
	AssertEqual("it broke", Action.Recoveries[1][2].Message)
	AssertEqual("write, release", Scene.Done)
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	; A schedule that ran before is put back by that recovery alone.
	_UpdaterBackgroundOwner := {}
	UpdaterDouble_During([_Updater_CancelAsyncChecks, Broken], () => Action.Ask("main"))
	AssertEqual(2, Action.Recoveries.Length)
	Action.Recoveries.RemoveAt(2), Action.Notices.Seen.RemoveAt(2), _UpdaterBackgroundOwner := 0
	_UpdChg_KeptFiles(Scene, Action, Broken)
	Action.Recovery := 0
	Log := UpdaterDouble_During([_Updater_CancelAsyncChecks, Broken], () => Action.Ask("main"))
	AssertContains(Log, "[ERROR] [Updater] Committed channel-transition recovery was not owned.`n")
	Action.Recovery := 1
	Other := {Scheduled: true}
	_UpdaterChannelReloadTransition := Other
	AssertEqual("[ERROR] [Updater] Deferred Reload ownership was refused after switching channel to 'dev'.`n" . NotApplied,
		Action.Ask("dev"))
	AssertFalse(Action.Result)
	AssertEqual("deferred Reload ownership was refused", Action.Recoveries[3][1])
	AssertEqual(0, Action.Recoveries[3][2])
	AssertEqual("channel_transition_failed channel_transition_failed channel_transition_failed", Action.Said())
	AssertFalse(_Updater_AsyncAdmissionBoundaryActive())
	Action.Recovery := 0
	AssertContains(Action.Ask("main"), "[ERROR] [Updater] Refused channel-transition recovery was not owned.`n")
	AssertEqual(ObjPtr(Other), ObjPtr(_UpdaterChannelReloadTransition))
	_UpdaterChannelReloadTransition := 0
}
Test("Channel change: one written but not applied is told and recovered (channel-change)",
	() => _UpdChg_With(_UpdChg_AfterWriting))





; ===============================
; ===============================
; ======= 4/ At the start =======
; ===============================
; ===============================

_UpdChg_AtStart() {
	global _IniCache, UPDATER_CHANNEL, BUNDLE_CHANNEL
	SavedCache := IsSet(_IniCache) ? _IniCache : unset
	SavedBundle := IsSet(BUNDLE_CHANNEL) ? BUNDLE_CHANNEL : unset
	Load(Raw) {
		_IniCache := Map("updater", Map("channel", Raw))
		return UpdaterLog_Of(Updater_LoadChannel)
	}
	try {
		BUNDLE_CHANNEL := "main"
		AssertEqual("main", _Updater_InstalledChannel())
		AssertEqual("[WARNING] [Updater] config.toml names an unknown update channel 'beta'; following the installed channel 'main'.`n",
			Load("beta"))
		AssertEqual("main", UPDATER_CHANNEL)
		AssertContains(Load(7), "unknown update channel 'Integer'")
		AssertEqual("", Load("dev"))
		AssertEqual("dev", UPDATER_CHANNEL)
		AssertEqual("", Load("_"), "a value never set is the installed channel")
		AssertEqual("main", UPDATER_CHANNEL)
		_IniCache := unset
		UPDATER_CHANNEL := "dev"
		AssertEqual("", UpdaterLog_Of(Updater_LoadChannel))
		AssertEqual("main", UPDATER_CHANNEL)
		BUNDLE_CHANNEL := "beta"
		AssertEqual(UpdateChannels_UnreleasedBuildChannel(), _Updater_InstalledChannel(), "an unknown stamp is a source run")
		BUNDLE_CHANNEL := unset
		AssertEqual(UpdateChannels_UnreleasedBuildChannel(), _Updater_InstalledChannel())
		AssertEqual(t("updater.channel.main"), _Updater_ChannelLabel("main"))
		AssertEqual(StrReplace(t("updater.no_release_on_channel"), "{channel}", t("updater.channel.dev")),
			_Updater_NoChannelReleaseMessage("dev"))
	} finally {
		_IniCache := IsSet(SavedCache) ? SavedCache : unset
		BUNDLE_CHANNEL := IsSet(SavedBundle) ? SavedBundle : unset
	}
}
Test("Channel change: a start follows the written channel or the installed one (channel-change)",
	() => UpdaterRequests_Fresh(_UpdChg_AtStart))

_UpdChg_Writer() {
	Seen := []
	Write(Arguments*) {
		Seen.Push(Arguments)
		return 5
	}
	Update := {Section: "s", Key: "k", Value: "v"}
	AssertEqual(5, _Updater_InvokeLegacyConfigWriter(Write, "p", [Update]))
	AssertEqual("v p s k", Seen[1][1] . " " . Seen[1][2] . " " . Seen[1][3] . " " . Seen[1][4])
	for Updates in [0, [], [Update, Update], [7], [{Key: "k", Value: "v"}], [{Section: "s", Value: "v"}], [{Section: "s", Key: "k"}]]
		AssertEqual(false, _Updater_InvokeLegacyConfigWriter(Write, "p", Updates), "case " . A_Index)
	AssertEqual(false, _Updater_InvokeLegacyConfigWriter(0, "p", [Update]))
	AssertEqual(1, Seen.Length)
}
Test("Channel change: a caller's own writer receives one value (channel-change)", _UpdChg_Writer)
