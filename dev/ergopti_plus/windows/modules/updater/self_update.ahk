; modules/updater/self_update.ahk

; ==============================================================================
; MODULE: Updater / Self-update Download + Swap + Background
; DESCRIPTION:
; The self-update mechanism: release-asset URL parser, background polling timer, tray-notify handler, the update prompt, and the download + executable-swap install flow.
;
; Split out of modules/updater.ahk (the module split); see modules/updater.ahk for the module
; overview. Functions and globals are hoisted, so load order across the
; updater/*.ahk files is irrelevant.
; ==============================================================================

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk

#Include %A_LineFile%\..\..\..\core\ui\engine\font_scale.ahk





; ==============================================================
; ==============================================================
; ======= 2/ Self-update: asset parser, swap, background =======
; ==============================================================
; ==============================================================



; ====================================
; ===== 2.1) Authenticated asset parser ========
; ====================================

; Parses the release object and returns the exact repository asset URL plus the
; SHA-256 digest authenticated by GitHub's release API. Asset objects contain
; nested metadata, so a flat-object regex cannot identify their field boundary
; safely. Returns 0 on malformed, unauthenticated, foreign or unusable input.
_Updater_FindAsset(Json, AssetName, Tag) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	if !(Json is String) || !(AssetName is String) || !(Tag is String)
		return 0
	if (AssetName == "" || Tag == "")
		return 0
	try Release := JsonParse(Json)
	catch as ParseErr {
		try LoggerWarn("Updater", "Release asset lookup for '{1}' could not parse the release JSON: {2}.",
			AssetName, ParseErr.Message)
		return 0
	}
	if !(Release is Map) || !Release.Has("assets")
		return 0
	Assets := Release["assets"]
	if !(Assets is Array)
		return 0
	ExpectedUrl := UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/"
		. UPDATER_GH_REPO . "/releases/download/" . Tag . "/" . AssetName
	for AssetIndex, Asset in Assets {
		if !(Asset is Map)
			continue
		if !Asset.Has("name") || !Asset.Has("browser_download_url")
			continue
		Name := Asset["name"]
		Url := Asset["browser_download_url"]
		if !(Name is String) || (Name !== AssetName)
			continue
		if !(Url is String) || (Url !== ExpectedUrl) || !Asset.Has("digest")
			return 0
		DigestField := Asset["digest"]
		if !(DigestField is String)
			return 0
		if !RegExMatch(DigestField, "i)^sha256:([0-9a-f]{64})$", &Match)
			return 0
		if !Asset.Has("size") || Type(Asset["size"]) != "Integer"
			|| Asset["size"] <= 0 || Asset["size"] > 2147483647
			return 0
		; JsonParse intentionally represents true as the native integer 1. Use
		; canonical source spans of this exact selected asset to retain JSON kind,
		; including decoded keys and the parser's last-member-wins identity.
		AssetSpans := JsonArrayElementSpans(JsonObjectMemberSpans(Json)["assets"]["text"])
		SizeToken := JsonObjectMemberSpans(AssetSpans[AssetIndex]["text"])["size"]["text"]
		if !RegExMatch(SizeToken, "^(?:0|[1-9][0-9]*)$")
			return 0
		return { Url: Url, Digest: StrLower(Match[1]), Size: Asset["size"] }
	}
	return 0
}



; =========================================
; ===== 2.2a) Check schedule ============
; =========================================

; Automatic checks follow the persisted check record, not the process start:
; a restart mid-interval does not check at boot, a machine that was off past its
; due time catches up once the boot delay has passed, and failures retry on the
; shared backoff. The decision is the shared port (modules/updater/schedule.ahk,
; replayed against _shared/updater/data/schedule_vectors.json).

; Test seams: the Storage port (a Map with "read" and "write" callables) and the
; wall clock (a callable returning epoch seconds). 0 means the production ones.
global _UpdaterCheckStateStore := 0
global _UpdaterClockFn := 0
; The persisted check record, loaded once from the Storage port.
global _UpdaterCheckState := 0
; When the driver started or the system last woke (epoch seconds): a catch-up
; check waits the shared boot delay after it, so the network can come up.
global _UpdaterStartedAt := _Updater_EpochNow()

; WM_POWERBROADCAST and its two resume notices (one per wake, the second only
; when a user is present). Re-evaluating twice is harmless.
global UPDATER_WM_POWERBROADCAST := 0x218
global UPDATER_PBT_APMRESUMESUSPEND := 0x7
global UPDATER_PBT_APMRESUMEAUTOMATIC := 0x12

; Current wall clock in UTC epoch seconds (the injected test clock when set).
_Updater_EpochNow() {
	global _UpdaterClockFn
	if HasMethod(_UpdaterClockFn, "Call")
		return _UpdaterClockFn.Call()
	return DateDiff(A_NowUTC, "19700101000000", "Seconds")
}

_Updater_CheckStateRead(Key) {
	global _UpdaterCheckStateStore
	if (_UpdaterCheckStateStore is Map)
		return _UpdaterCheckStateStore["read_exact"].Call(Key)
	return ST_ReadExact(Key)
}

_Updater_CheckStateWrite(Key, Value) {
	global _UpdaterCheckStateStore
	if (_UpdaterCheckStateStore is Map)
		return _UpdaterCheckStateStore["write"].Call(Key, Value)
	return ST_Set(Key, Value)
}

; Returns the persisted check record, loading it once. An invalid field is
; dropped with a warning; a missing install seed is created and saved. The last
; notified release is restored so a restart does not announce it again.
_Updater_CheckState() {
	global _UpdaterCheckState, UPDATER_LAST_NOTIFIED_TAG
	if (_UpdaterCheckState is Map)
		return _UpdaterCheckState
	Key := UpdateSchedule_Timing()["state_storage_key"]
	try Read := _Updater_CheckStateRead(Key)
	catch
		return 0
	if !(Read is Object) || !Read.HasOwnProp("Ok") || Read.Ok != true || !Read.HasOwnProp("Value")
		return 0
	Result := UpdateSchedule_SanitizeState(Read.Value)
	for _, Field in Result.Dropped
		try LoggerWarn("Updater", "Dropped the invalid '{1}' of the stored update-check record.", Field)
	State := Result.State
	_UpdaterCheckState := State
	if !State.Has("seed") {
		State["seed"] := Format("{:08x}{:08x}", Random(0, 0x7FFFFFFF), Random(0, 0x7FFFFFFF))
		_Updater_SaveCheckState(State)
	}
	if State.Has("last_notified_tag")
		UPDATER_LAST_NOTIFIED_TAG := State["last_notified_tag"]
	try LoggerDebug("Updater", "Update-check record loaded (last check {1}, failures {2}).",
		State.Get("last_check_at", "never"), State.Get("failures", 0))
	return State
}

; Saves the record. A refused write still advances this session's copy, so a
; failing Storage port cannot turn every re-evaluation into a new check.
_Updater_SaveCheckState(State) {
	global _UpdaterCheckState
	_UpdaterCheckState := State
	Saved := false
	try Saved := _Updater_CheckStateWrite(UpdateSchedule_Timing()["state_storage_key"], State)
	catch as Err
		try LoggerError("Updater", "The update-check record write raised: {1}.", Err.Message)
	if (Saved != true) {
		try LoggerError("Updater", "Could not save the update-check record; the schedule restarts from it next launch only if a later write succeeds.")
		return false
	}
	return true
}

; Records one completed background check. Ok means GitHub answered with a
; usable release list (up to date, a new release or no release yet). The result
; logger and record/clock acquisition may yield after the callback's first gate.
_Updater_RecordBackgroundCheck(Ok, Request) {
	if !_Updater_RequestMayPublish(Request)
		return false
	State := _Updater_CheckState()
	if !(State is Map)
		return false
	Next := UpdateSchedule_RecordCheck(State, _Updater_EpochNow(), Ok)
	if !_Updater_RequestMayPublish(Request)
		return false
	_Updater_SaveCheckState(Next)
	try LoggerInfo("Updater", "Background check recorded: {1} (consecutive failures: {2}).",
		Ok ? "success" : "failure", Next["failures"])
}

; Persists the release the user was just told about.
_Updater_RecordNotifiedTag(Tag) {
	State := _Updater_CheckState()
	if !(State is Map)
		return false
	State := State.Clone()
	State["last_notified_tag"] := Tag
	_Updater_SaveCheckState(State)
}

; The schedule at the current wall clock: { Due, WaitMs, ReevaluateMs, DueAt,
; Reason }. WaitMs is the timer delay while nothing is due (never past the due
; time, never beyond reevaluate_sec, at least one second).
_Updater_ScheduleDecision() {
	global UPDATER_CHECK_INTERVAL, _UpdaterStartedAt
	Timing := UpdateSchedule_Timing()
	Now := _Updater_EpochNow()
	if (Now < _UpdaterStartedAt)
		_UpdaterStartedAt := Now
	ReevaluateMs := Timing["reevaluate_sec"] * 1000
	State := _Updater_CheckState()
	if !(State is Map)
		return { Due: false, WaitMs: ReevaluateMs, ReevaluateMs: ReevaluateMs, DueAt: "", Reason: "record_unavailable" }
	Next := UpdateSchedule_NextDue(Now, _UpdaterStartedAt, UPDATER_CHECK_INTERVAL, State)
	if (Next.DueAt == "")
		return { Due: false, WaitMs: ReevaluateMs, ReevaluateMs: ReevaluateMs, DueAt: "", Reason: Next.Reason }
	return {
		Due: Next.DueAt <= Now,
		WaitMs: Max(1000, UpdateSchedule_DelayUntil(Next.DueAt, Now) * 1000),
		ReevaluateMs: ReevaluateMs,
		DueAt: Next.DueAt,
		Reason: Next.Reason
	}
}

; WM_POWERBROADCAST handler: a resume defers one re-evaluation off the message
; handler (the machine may have slept through a due check).
_Updater_OnPowerBroadcast(wParam, lParam, msg, hwnd, ReevaluateFn := 0) {
	global UPDATER_PBT_APMRESUMEAUTOMATIC, UPDATER_PBT_APMRESUMESUSPEND
	if (wParam != UPDATER_PBT_APMRESUMEAUTOMATIC and wParam != UPDATER_PBT_APMRESUMESUSPEND)
		return
	if HasMethod(ReevaluateFn, "Call") {
		ReevaluateFn.Call()
		return
	}
	SetTimer(_Updater_ReevaluateAfterWake, -1)
}

; Restarts the boot delay at the wake and re-arms the live cadence owner from
; the schedule. Nothing is dispatched here: a due check runs from its timer.
_Updater_ReevaluateAfterWake(*) {
	global _UpdaterStartedAt
	_UpdaterStartedAt := _Updater_EpochNow()
	return _Updater_RearmBackgroundOwner("wake")
}

; Re-arms the one armed cadence owner for the current schedule and disarms the
; timer it supersedes. A queued old callback is inert: its arm epoch is stale.
_Updater_RearmBackgroundOwner(Reason) {
	global _UpdaterBackgroundOwner
	Owner := 0
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (IsObject(_UpdaterBackgroundOwner) and _UpdaterBackgroundOwner.Active
			and _UpdaterBackgroundOwner.Armed and _UpdaterBackgroundOwner.Phase == "armed")
			Owner := _UpdaterBackgroundOwner
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !IsObject(Owner) {
		try LoggerDebug("Updater", "No armed update-check timer to re-evaluate after a {1}.", Reason)
		return false
	}
	OldTimerFn := Owner.TimerFn
	Decision := _Updater_ScheduleDecision()
	if !_Updater_ArmBackgroundOwner(Owner, -Decision.WaitMs) {
		if Updater_StopBackgroundChecks(false, Owner)
			try LoggerError("Updater", "Could not re-arm the background update timer after a {1}: {2}.",
				Reason, Owner.LastArmError)
		return false
	}
	if IsObject(OldTimerFn)
		try _Updater_BackgroundSchedule(Owner, 0, OldTimerFn)
	try LoggerInfo("Updater", "Update-check schedule re-evaluated after a {1}: next evaluation in {2} s ({3}).",
		Reason, Decision.WaitMs // 1000, Decision.Reason)
	return true
}



; =========================================
; ===== 2.2) Background poller ==========
; =========================================

; Schedules the periodic update check. No-op when:
;   - we're running from source (Updater_IsLocalSource — meaningless),
;   - the interval is 0 ("never"),
;   - a timer is already armed.
; Every period is one exact negative one-shot. Its callback publishes the next
; owned one-shot before dispatching HTTP, so a queued callback from an older
; Stop-Start epoch cannot adopt the successor's timer handle.
Updater_StartBackgroundChecks(ScheduleFn := 0, IsLocalSource := unset) {
	global UPDATER_CHECK_INTERVAL, _UpdaterBackgroundFn
	global _UpdaterBackgroundOwner, _UpdaterBackgroundOwnerCounter
	global _UpdaterAsyncAdmissionBoundary
	if !IsSet(IsLocalSource)
		IsLocalSource := Updater_IsLocalSource()
	if IsLocalSource {
		try LoggerDebug("Updater", "Local source — background checks disabled.")
		return true
	}
	if (UPDATER_CHECK_INTERVAL <= 0) {
		try LoggerDebug("Updater", "Check interval is 0 (never) — background checks disabled.")
		return true
	}
	Owner := 0
	AlreadyRunning := false
	AdmissionClosed := false
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		AdmissionClosed := IsObject(_UpdaterAsyncAdmissionBoundary)
		AlreadyRunning := IsSet(_UpdaterBackgroundFn)
			or IsObject(_UpdaterBackgroundOwner)
		if !AdmissionClosed and !AlreadyRunning {
			_UpdaterBackgroundOwnerCounter += 1
			Owner := {
				Id: _UpdaterBackgroundOwnerCounter,
				Active: true,
				Armed: false,
				Phase: "reserved",
				ScheduleFn: ScheduleFn,
				TimerFn: 0,
				ArmEpoch: 0,
				FiredArmEpoch: 0,
				LastArmError: ""
			}
			_UpdaterBackgroundOwner := Owner
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if AdmissionClosed {
		try LoggerDebug("Updater", "Background checks refused during channel replacement.")
		return false
	}
	if AlreadyRunning {
		try LoggerDebug("Updater", "Background checks already running — ignoring start.")
		return true
	}
	; The first timer follows the persisted schedule: the boot delay for a fresh
	; install or an overdue check, the remaining wait otherwise (bounded by the
	; re-evaluation period). It used to fire min(30 s, interval) after every boot.
	Decision := _Updater_ScheduleDecision()
	FirstMs := Decision.WaitMs
	if !_Updater_ArmBackgroundOwner(Owner, -FirstMs) {
		Retired := false
		PreviousCritical := A_IsCritical
		Critical("On")
		try {
			if (IsObject(_UpdaterBackgroundOwner)
				and ObjPtr(_UpdaterBackgroundOwner) == ObjPtr(Owner)) {
				Owner.Active := false
				Owner.Armed := false
				Owner.Phase := "retired"
				_UpdaterBackgroundFn := unset
				_UpdaterBackgroundOwner := 0
				Retired := true
			}
		} finally {
			Critical(PreviousCritical ? PreviousCritical : "Off")
		}
		if Retired and IsObject(Owner.TimerFn) {
			try _Updater_BackgroundSchedule(Owner, 0)
			; Owner.TimerFn is a BoundFunc that captures Owner. Break that reference
			; cycle after the exact callback has been disarmed.
			Owner.TimerFn := 0
		}
		try LoggerError("Updater", "Could not arm background update timer: {1}.",
			Owner.LastArmError == "" ? "timer owner was displaced" : Owner.LastArmError)
		return false
	}
	try LoggerInfo("Updater", "Background update checks armed (every {1} s; next evaluation in {2} s, {3}).",
		UPDATER_CHECK_INTERVAL, FirstMs // 1000, Decision.Reason)
	return true
}

; Arms one exact one-shot callback. If an injected scheduler dispatches inline,
; the callback records that this arm was consumed and Start retries once with a
; fresh epoch; success therefore always means a future callback exists.
_Updater_ArmBackgroundOwner(Owner, DelayMs) {
	global _UpdaterBackgroundFn, _UpdaterBackgroundOwner
	global _UpdaterAsyncAdmissionBoundary
	global UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS
	if Type(Owner) != "Object"
		return false
	loop UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS {
		ArmEpoch := 0
		TimerFn := 0
		PreviousCritical := A_IsCritical
		Critical("On")
		try {
			if IsObject(_UpdaterAsyncAdmissionBoundary) {
				Owner.LastArmError := "channel replacement closed timer admission"
				return false
			}
			if (!Owner.Active or !IsObject(_UpdaterBackgroundOwner)
				or ObjPtr(_UpdaterBackgroundOwner) != ObjPtr(Owner)) {
				Owner.LastArmError := "timer owner lost before arm"
				return false
			}
			Owner.ArmEpoch += 1
			ArmEpoch := Owner.ArmEpoch
			Owner.FiredArmEpoch := 0
			Owner.Armed := false
			Owner.Phase := "arming"
			TimerFn := Updater_BackgroundTick.Bind(Owner, ArmEpoch)
			Owner.TimerFn := TimerFn
			_UpdaterBackgroundFn := TimerFn
		} finally {
			Critical(PreviousCritical ? PreviousCritical : "Off")
		}
		ArmOk := false
		ArmErr := 0
		try ArmOk := _Updater_ResultSucceeded(
			_Updater_BackgroundSchedule(Owner, DelayMs))
		catch as Err
			ArmErr := Err
		ExactOwner := false
		ConsumedInline := false
		PreviousCritical := A_IsCritical
		Critical("On")
		try {
			ExactOwner := Owner.Active and IsObject(_UpdaterBackgroundOwner)
				and ObjPtr(_UpdaterBackgroundOwner) == ObjPtr(Owner)
				and !IsObject(_UpdaterAsyncAdmissionBoundary)
				and Owner.ArmEpoch == ArmEpoch
				and IsSet(_UpdaterBackgroundFn)
				and ObjPtr(_UpdaterBackgroundFn) == ObjPtr(TimerFn)
			ConsumedInline := ExactOwner and Owner.FiredArmEpoch == ArmEpoch
			if (ExactOwner and ArmOk and !ConsumedInline) {
				Owner.Armed := true
				Owner.Phase := "armed"
				Owner.LastArmError := ""
			} else if ExactOwner {
				Owner.Phase := ArmOk ? "armConsumed" : "armFailed"
				Owner.LastArmError := IsObject(ArmErr)
					? ArmErr.Message
					: (ArmOk
						? "timer callback consumed the arm inline"
						: "timer scheduler returned false")
			}
		} finally {
			Critical(PreviousCritical ? PreviousCritical : "Off")
		}
		if !ExactOwner {
			; Stop may have retired this owner while its scheduler pumped messages.
			; Disarm only the detached callback; never touch the replacement owner.
			try _Updater_BackgroundSchedule(Owner, 0, TimerFn)
			Owner.TimerFn := 0
			return false
		}
		if !ArmOk
			return false
		if !ConsumedInline
			return true
	}
	Owner.LastArmError := "timer callback consumed every bounded arm attempt inline"
	return false
}

_Updater_BackgroundSchedule(Owner, DelayMs, TimerFn := unset) {
	if Type(Owner) != "Object" or !Owner.HasOwnProp("TimerFn")
		return false
	if !IsSet(TimerFn)
		TimerFn := Owner.TimerFn
	if !IsObject(TimerFn)
		return false
	if Owner.HasOwnProp("ScheduleFn") and IsObject(Owner.ScheduleFn)
		return Owner.ScheduleFn.Call(TimerFn, DelayMs)
	; Default cadence arms only one-shots. Keeping the negative sign at the
	; SetTimer site also lets the fast-timer inventory prove this cannot become a
	; hidden repeating poller.
	if DelayMs == 0
		SetTimer(TimerFn, 0)
	else
		SetTimer(TimerFn, -Abs(DelayMs))
	return true
}

; Stops the periodic timer if armed. Safe to call when nothing is running.
Updater_StopBackgroundChecks(CancelInFlight := true, ExpectedOwner := 0) {
	global _UpdaterBackgroundFn, _UpdaterBackgroundOwner
	Stopped := false
	ExpectedOwnerLost := false
	Owner := 0
	TimerFn := 0
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (IsObject(ExpectedOwner)
			and (!IsObject(_UpdaterBackgroundOwner)
				or ObjPtr(_UpdaterBackgroundOwner) != ObjPtr(ExpectedOwner))) {
			ExpectedOwnerLost := true
		} else if IsSet(_UpdaterBackgroundFn) or IsObject(_UpdaterBackgroundOwner) {
			Stopped := true
			Owner := IsObject(_UpdaterBackgroundOwner)
				? _UpdaterBackgroundOwner : 0
			TimerFn := IsObject(Owner) ? Owner.TimerFn : _UpdaterBackgroundFn
			if IsObject(Owner) {
				Owner.Active := false
				Owner.Armed := false
				Owner.Phase := "retiring"
			}
			; Producer retirement is visible before SetTimer or cancellation can
			; pump a queued callback.
			_UpdaterBackgroundFn := unset
			_UpdaterBackgroundOwner := 0
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	StopErr := 0
	if Stopped
		try LoggerTrace("Updater", "Stopping background update checks…")
	if Stopped and IsObject(TimerFn) {
		try {
			if IsObject(Owner) {
				if !_Updater_ResultSucceeded(_Updater_BackgroundSchedule(Owner, 0))
					StopErr := Error("background scheduler returned false while disarming")
			} else {
				SetTimer(TimerFn, 0)
			}
		} catch as Err {
			StopErr := Err
		}
		if IsObject(Owner)
			Owner.Phase := IsObject(StopErr) ? "disarmFailed" : "retired"
		if IsObject(Owner)
			Owner.TimerFn := 0
	}
	if IsObject(StopErr)
		try LoggerError("Updater", "Could not disarm background update timer: {1}.", StopErr.Message)
	; Cancellation runs only after the producer has become unreachable.
	if CancelInFlight and !ExpectedOwnerLost
		_Updater_CancelAsyncChecks()
	if Stopped
		try LoggerDone("Updater", "Background update checks stopped.")
	return !ExpectedOwnerLost and !IsObject(StopErr)
}

; One iteration of the background poller: re-arms itself for the next interval,
; then dispatches a silent, ASYNCHRONOUS GitHub query. The response is harvested
; off this tick in _Updater_HandleBackgroundResult, so the network round-trip
; never blocks the main thread — the synchronous call here was what froze
; keyboard remapping a few seconds after startup on a slow or stalled network.
_Updater_BackgroundMayDispatch(IsLocalSource := unset, ExpectedOwner := 0) {
	global _UpdaterBackgroundFn, _UpdaterBackgroundOwner
	global _UpdaterAsyncAdmissionBoundary
	if A_IsSuspended
		return false
	if IsObject(_UpdaterAsyncAdmissionBoundary)
		return false
	if !IsSet(_UpdaterBackgroundFn) or !IsObject(_UpdaterBackgroundOwner)
		return false
	if (IsObject(ExpectedOwner)
		and ObjPtr(ExpectedOwner) != ObjPtr(_UpdaterBackgroundOwner))
		return false
	if (!_UpdaterBackgroundOwner.Active or !_UpdaterBackgroundOwner.Armed
		or _UpdaterBackgroundOwner.Phase != "armed")
		return false
	if !IsSet(IsLocalSource)
		IsLocalSource := Updater_IsLocalSource()
	return !IsLocalSource
}

Updater_BackgroundTick(Owner := 0, ArmEpoch := 0, *) {
	global UPDATER_CHANNEL, UPDATER_CHECK_INTERVAL, _UpdaterBackgroundFn
	global _UpdaterBackgroundOwner
	global UPDATER_REQUEST_ORIGIN_BACKGROUND
	if !IsObject(Owner) {
		Owner := _UpdaterBackgroundOwner
		if IsObject(Owner)
			ArmEpoch := Owner.ArmEpoch
	}
	InlineArm := false
	MayRun := false
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		Current := IsObject(Owner) and IsObject(_UpdaterBackgroundOwner)
			and ObjPtr(Owner) == ObjPtr(_UpdaterBackgroundOwner)
			and Owner.Active and Owner.ArmEpoch == ArmEpoch
		if Current and Owner.Phase == "arming" {
			Owner.FiredArmEpoch := ArmEpoch
			InlineArm := true
		} else if (Current and Owner.Phase == "armed" and Owner.Armed) {
			Owner.Armed := false
			Owner.Phase := "firing"
			MayRun := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if InlineArm or !MayRun
		return false
	; The wall clock decides, so a timer that slept through a suspend is
	; corrected at its next re-evaluation.
	try Decision := _Updater_ScheduleDecision()
	catch as Err {
		try LoggerError("Updater", "Update-check schedule could not be evaluated: {1}.", Err.Message)
		Decision := { Due: false, WaitMs: UpdateSchedule_Timing()["reevaluate_sec"] * 1000, Reason: "error" }
	}
	; Re-arm first so a thrown error below cannot leave the loop dead. A due
	; check is re-evaluated after reevaluate_sec: its completion records the
	; check, from which the next due time follows.
	if !_Updater_ArmBackgroundOwner(
		Owner, -(Decision.Due ? Decision.ReevaluateMs : Decision.WaitMs)) {
		; Retire only the owner whose arm failed. A yielding scheduler may already
		; have run Stop -> Start and installed a successor.
		if Updater_StopBackgroundChecks(false, Owner)
			try LoggerError("Updater", "Could not rearm background update timer: {1}.",
				Owner.LastArmError)
		return false
	}
	if !Decision.Due
		return
	; Pause invariant: a suspended driver must be fully silent. SetTimer
	; callbacks are not gated by native Suspend, so we re-arm above (so the
	; loop survives pause and resumes cleanly) but skip the network dispatch,
	; the TrayTip and the tray-menu rebuild while suspended. The record is left
	; unchanged, so the check runs at the first re-evaluation after resuming.
	if A_IsSuspended
		return
	if !_Updater_BackgroundMayDispatch(, Owner)
		return
	try LoggerInfo("Updater", "Background update check due ({1}).", Decision.Reason)
	Current := Updater_CurrentVersion()
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND)
	; ``Current`` and request provenance are captured at the same dispatch
	; boundary and stay paired until the async callback runs.
	_Updater_FetchLatestJsonAsync(UPDATER_CHANNEL, Request,
		(Json, CompletedRequest, Terminal := 0) => _Updater_HandleBackgroundResult(
			Json, Current, CompletedRequest, Terminal))
}

; Completion handler for a background check, invoked once the async fetch
; finishes (Json == "" on any failure). Compares tags, dedupes via
; LAST_NOTIFIED_TAG, and on a genuinely new release caches it, rebuilds the tray
; menu, and surfaces a TrayTip. Any failure is logged and the loop just waits
; for the next interval — a network blip must not silently kill the updater.
; @param CheckOnly {Boolean} The answer comes from the public Atom feed: a release
;   it names is announced, never cached for the tray's install row.
; @param FeedFn {Func|Integer} Replaces _Updater_FetchFeedJsonAsync (tests only).
; @param ShowFn {Func|Integer} Replaces the check-only balloon (tests only).
_Updater_HandleBackgroundResult(Json, Current, Request, Terminal := 0, CheckOnly := false, FeedFn := 0, ShowFn := 0) {
	; Background work may publish only in the exact pause generation where it
	; was born. This also closes the register-vs-suspend race in the shared owner.
	if !_Updater_RequestMayPublish(Request)
		return
	global UPDATER_LAST_NOTIFIED_TAG, UPDATER_LATEST_RELEASE
	if _Updater_AsyncTerminalIsCancelled(Terminal) {
		try LoggerDebug("Updater", "Background check cancelled ({1}).", Terminal.Reason)
		return
	}
	; Every outcome is INFO: a check runs a few times a day, and "did it check,
	; and what did it find" is the first question when an update never arrives.
	if !CheckOnly && _Updater_JsonPayloadIsFailure(Json) {
		; api.github.com gave no list (blocked, throttled, rate-limited), as on
		; Linux: a user behind such a proxy would otherwise never hear of a release.
		try LoggerInfo("Updater", "Background check: the GitHub API gave no list; reading the public Atom feed.")
		OnFeed := (FeedJson, CompletedRequest, FeedTerminal := 0) => _Updater_HandleBackgroundResult(
			FeedJson, Current, CompletedRequest, FeedTerminal, true, 0, ShowFn)
		(IsObject(FeedFn) ? FeedFn : _Updater_FetchFeedJsonAsync).Call(Request.Channel, Request, OnFeed)
		return
	}
	if _Updater_JsonPayloadIsFailure(Json) {
		try LoggerInfo("Updater", "Background check result: network unreachable.")
		_Updater_RecordBackgroundCheck(false, Request)
		return
	}
	if _Updater_JsonIsNoChannelRelease(Json) {
		try LoggerInfo("Updater", "Background check result: no release on channel {1} yet (current {2}).",
			Request.Channel, Current)
		_Updater_RecordBackgroundCheck(true, Request)
		return
	}
	Latest := Updater_ParseTagName(Json)
	if (Latest == "") {
		; This used to be reported as "up to date", hiding a malformed response.
		try LoggerWarn("Updater", "Background check result: the release response carried no tag (current {1}).", Current)
		_Updater_RecordBackgroundCheck(false, Request)
		return
	}
	_Updater_RecordBackgroundCheck(true, Request)
	if !UpdateChannels_ShouldOffer(
		Latest, Current, Request.Channel, _Updater_InstalledChannel()) {
		try LoggerInfo("Updater", "Background check result: up to date (current {1}, latest {2}, channel {3}).",
			Current, Latest, Request.Channel)
		return
	}
	if CheckOnly {
		_Updater_AnnounceCheckOnlyRelease(Latest, Current, Request, ShowFn)
		return
	}
	Release := {
		Tag:         Latest,
		Body:        Updater_ParseBody(Json),
		RawJson:     Json,
		HtmlUrl:     _Updater_ParseHtmlUrl(Json),
		PublishedAt: _Updater_ParsePublishedAt(Json),
		Prerelease:  _Updater_ParsePrerelease(Json)
	}
	; Parsing can outlive the initial callback gate. Commit both shared updater
	; fields through the generation lock immediately before visible output.
	if !_Updater_TryPublishRelease(Request, Release)
		return
	Reservation := _Updater_TryReserveReleaseNotification(Request, Latest)
	if !IsObject(Reservation) {
		try LoggerInfo("Updater", "Background check result: {1} available, already notified.", Latest)
		return
	}
	try LoggerInfo("Updater", "New release available: {1} (current: {2}).", Latest, Current)
	; Rebuild the tray menu so the one-click item label changes to
	; "Mettre à jour vers vX.Y.Z" without requiring a manual open.
	_Updater_ScheduleMenuRebuildForRequest(Request)
	; The TrayTip is the user's entry point: clicking the notification bubble opens
	; the full update prompt. The click is intercepted via OnMessage below.
	if !_Updater_RequestMayPublish(Request) {
		_Updater_ReleaseNotificationReservation(Reservation)
		return
	}
	try {
		_Updater_ClaimBalloon()
		_Updater_ShowReleaseBalloon(Format(t("updater.tray_new_version_body"), Latest))
		if _Updater_CommitReleaseNotification(Reservation, Request)
			_Updater_RecordNotifiedTag(Latest)
	} catch as Err {
		_Updater_ReleaseNotificationReservation(Reservation)
		try LoggerError("Updater", "Could not surface background update notification: {1}.", Err.Message)
	}
}

; Tells once that the public feed names a newer release. The tray's row installs
; from the cached release, which needs the API's asset list and digests, so
; nothing is cached and the balloon stays unclaimed: its click offers nothing the
; blocked API could not honour. Its text says why it cannot be installed yet.
_Updater_AnnounceCheckOnlyRelease(Latest, Current, Request, ShowFn := 0) {
	Reservation := _Updater_TryReserveReleaseNotification(Request, Latest)
	if !IsObject(Reservation) {
		try LoggerInfo("Updater", "Background check result: {1} available, already notified.", Latest)
		return
	}
	try LoggerInfo("Updater", "New release available (public feed, check only): {1} (current: {2}).", Latest, Current)
	if !_Updater_RequestMayPublish(Request) {
		_Updater_ReleaseNotificationReservation(Reservation)
		return
	}
	try {
		_Updater_ReleaseBalloon()
		Text := Format(t("updater.tray_new_version_body"), Latest) . " " . t("update_check.check_only")
		if IsObject(ShowFn)
			ShowFn.Call(Text)
		else
			_Updater_ShowReleaseBalloon(Text)
		if _Updater_CommitReleaseNotification(Reservation, Request)
			_Updater_RecordNotifiedTag(Latest)
	} catch as Err {
		_Updater_ReleaseNotificationReservation(Reservation)
		try LoggerError("Updater", "Could not surface the check-only update notification: {1}.", Err.Message)
	}
}

; The one balloon both release announcements show, under the same title.
; Raises when the notifier refused it, so the caller keeps the release unannounced
; and offers it again at the next check.
_Updater_ShowReleaseBalloon(Text) {
	if !NotifierSend(Text, Map("title", t("updater.tray_new_version_title"), "sound", true))
		throw Error("The notifier did not show the release balloon.")
}

; Balloon ownership. Every balloon of the driver is a TrayTip on the one tray
; icon, and Windows reports a click with no balloon identity, so ownership is
; last-shown-wins: the updater claims the balloon right before its update offer
; and releases it before any other balloon it shows; a NIN_BALLOONSHOW it did
; not claim hands the balloon to whoever showed it. Only a click while the
; updater owns the balloon opens the update prompt: a saved screenshot, a
; copied colour or the manual check's "up to date" used to open it too.
global _UpdaterBalloon := { Owned: false, ShowPending: false }
global UPDATER_NIN_BALLOONSHOW := 0x402
global UPDATER_NIN_BALLOONUSERCLICK := 0x405

; Claims the balloon the updater is about to show (its update offer).
_Updater_ClaimBalloon() {
	global _UpdaterBalloon
	_UpdaterBalloon.Owned := true
	_UpdaterBalloon.ShowPending := true
}

; Gives up the balloon before the updater shows one that is not an offer.
_Updater_ReleaseBalloon() {
	global _UpdaterBalloon
	_UpdaterBalloon.Owned := false
	_UpdaterBalloon.ShowPending := false
}

; NIN_BALLOONSHOW: the first show after a claim is the updater's own; any
; later one replaced it.
_Updater_OnBalloonShown() {
	global _UpdaterBalloon
	if _UpdaterBalloon.ShowPending {
		_UpdaterBalloon.ShowPending := false
		return
	}
	_UpdaterBalloon.Owned := false
}

; Spends the claim on the click that answers it; false when not owned.
_Updater_TakeBalloonClick() {
	global _UpdaterBalloon
	if !_UpdaterBalloon.Owned
		return false
	_Updater_ReleaseBalloon()
	return true
}

; Removes the notification-click and wake handlers when the driver exits,
; before its variables are freed (MenuPopulation_Shutdown explains why an exit
; can still dispatch messages).
Updater_ShutdownTrayNotifyHandler() {
	global UPDATER_WM_POWERBROADCAST
	OnMessage(0x404, _Updater_OnTrayMsg, 0)
	OnMessage(UPDATER_WM_POWERBROADCAST, _Updater_OnPowerBroadcast, 0)
}

; Wires an OnMessage handler so clicking the updater's balloon notification
; fires Updater_ShowAvailableUpdate. AHK v2 does not expose a dedicated
; TrayTip-click callback, but Windows posts WM_TRAYICON (0x404) with lParam ==
; 0x405 (NIN_BALLOONUSERCLICK) when the user clicks the notification body.
; Safe to call multiple times — the handler is idempotent (OnMessage replaces
; any prior registration for the same message + function pair).
Updater_InitTrayNotifyHandler() {
	global UPDATER_WM_POWERBROADCAST
	; maxThreads=1: no reentrant update prompts.
	OnMessage(0x404, _Updater_OnTrayMsg, 1)
	; A wake re-evaluates the update-check schedule (_Updater_OnPowerBroadcast).
	OnMessage(UPDATER_WM_POWERBROADCAST, _Updater_OnPowerBroadcast)
	try LoggerDebug("Updater", "Tray notification click and wake handlers registered.")
}

; OnMessage handler for WM_TRAYICON (0x404).
; lParam 0x402 = NIN_BALLOONSHOW, 0x405 = NIN_BALLOONUSERCLICK (the user clicked
; the notification body). Returns "" to let AHK continue its own tray processing.
_Updater_OnTrayMsg(wParam, lParam, msg, hwnd, ShowFn := 0) {
	global UPDATER_NIN_BALLOONSHOW, UPDATER_NIN_BALLOONUSERCLICK
	if (lParam == UPDATER_NIN_BALLOONSHOW) {
		_Updater_OnBalloonShown()
		return ""
	}
	; OnMessage bypasses native Suspend, so every genuine click on the updater's
	; balloon must reach the same visible entry policy as the tray-menu action
	; instead of disappearing.
	if (lParam == UPDATER_NIN_BALLOONUSERCLICK) {
		if !_Updater_TakeBalloonClick() {
			try LoggerDebug("Updater", "Balloon click ignored: the balloon is not the updater's offer.")
			return ""
		}
		if IsObject(ShowFn) {
			try ShowFn.Call()
		} else {
			try Updater_ShowAvailableUpdate()
		}
	}
	return ""
}



; =========================================
; ===== 2.3) "Update now" UI ============
; =========================================

; Singleton handle for the update-prompt Gui -- reused across calls so a second
; trigger (TrayTip click, changelog "Install this version", "Show update" menu
; item) brings the existing dialog to the front instead of opening a duplicate
; that could race Updater_DownloadAndInstall against the same staging file
; (updater-download-reentrancy).
global _Updater_PromptGui := unset
global _UpdaterDownloadWorker := 0
global _UpdaterDownloadRequest := 0
global _UpdaterDownloadArtifacts := 0
global _UpdaterDownloadStartedTick := 0
; Detached state is still busy until native and shared-path retirement completes.
global _UpdaterDownloadRetirement := 0
global _UpdaterStagingTransportCounter := 0
; Bound of one inherited staging value (a URL or a path) passed through cmd.exe.
global UPDATER_STAGING_ENV_MAX_CHARS := 7000
global _UpdaterSwapOwner := 0
; Boot installs an admitted recovery claim before loading this module. Other
; ordinary module consumers own an absent target; never overwrite a boot claim.
if !IsSet(_UpdaterRecoveryPublishTarget)
	global _UpdaterRecoveryPublishTarget := ""
global _UpdaterExitIntent := 0
global _UpdaterExitInvocation := 0
global _UpdaterSwapTransactionCounter := 0
global _UpdaterSelfUpdateEpoch := 0
global _UpdaterLifecycleRecoveryPending := false
global _UpdaterLifecycleRecoveryNoticeShown := false
global _UpdaterLifecycleRecoveryNoticeRequested := false
global _UpdaterLifecycleRecoveryAttemptCount := 0
; The window that shows an update download's progress and its Cancel (UPD-07),
; configured once by root boot: the shared download window, kind app_update.
global _UpdaterDownloadProgressPresenter := 0
; The progress of the running transaction: { Epoch, Percent, Shown }, or 0.
global _UpdaterDownloadProgress := 0

; The four-event handshake is timer-polled on the AHK side. Every wait is a
; zero-time probe; only the exact native PowerShell worker performs blocking waits
; after it has left the keyboard thread.
global UPDATER_SWAP_HANDSHAKE_POLL_MS := 50
global UPDATER_SWAP_READY_TIMEOUT_MS := 10000
global UPDATER_SWAP_ACK_TIMEOUT_MS := 10000
global UPDATER_SWAP_PROBATION_MS := 750
global UPDATER_SWAP_BOOT_READY_TIMEOUT_MS := 60000
global UPDATER_SWAP_RESTORE_ATTEMPTS := 3
global UPDATER_SWAP_RESTORE_RETRY_MS := 100
global UPDATER_SWAP_EXIT_RETRY_MS := 100
global UPDATER_SWAP_MAX_EXIT_RETRIES := 50
global UPDATER_SWAP_RECOVERY_RETRY_BASE_MS := 250
global UPDATER_SWAP_RECOVERY_RETRY_MAX_MS := 5000
global UPDATER_RECOVERY_HANDOFF_RETRY_MS := 250
global UPDATER_RECOVERY_CLEANUP_INITIAL_MS := 1000

; Win32 process/event constants for the exact suspended-child protocol.
global UPDATER_SWAP_CREATE_SUSPENDED := 0x00000004
global UPDATER_SWAP_CREATE_NO_WINDOW := 0x08000000
global UPDATER_SWAP_SYNCHRONIZE := 0x00100000
global UPDATER_SWAP_WAIT_OBJECT_0 := 0x00000000
global UPDATER_SWAP_WAIT_TIMEOUT := 0x00000102
global UPDATER_SWAP_WAIT_FAILED := 0xFFFFFFFF
global UPDATER_SWAP_RESUME_FAILED := 0xFFFFFFFF
#Include %A_LineFile%\..\..\..\adapters\updater_curl_capture.ahk

global _UpdaterCurlCaptureDebt := Map()
global _UpdaterCurlCaptureRetry := 0

_Updater_RetireCurlCapture(Capture) {
	global _UpdaterCurlCaptureDebt, _UpdaterCurlCaptureRetry, UPDATER_SWAP_CLEANUP_RETRY_MS
	if !(Capture is _UpdaterCurlCaptureLedger)
		return true
	_UpdaterCurlCaptureDebt[ObjPtr(Capture)] := Capture
	try Closed := Capture.Retire()
	catch
		Closed := false
	if Closed {
		if _UpdaterCurlCaptureDebt.Has(ObjPtr(Capture))
			_UpdaterCurlCaptureDebt.Delete(ObjPtr(Capture))
		return true
	}
	_UpdaterCurlCaptureDebt[ObjPtr(Capture)] := Capture
	if !HasMethod(_UpdaterCurlCaptureRetry, "Call") {
		Retry := _Updater_RetryCurlCaptureDebt
		_UpdaterCurlCaptureRetry := Retry
		Armed := false
		try Armed := TimerArmOneShotMs(Retry, UPDATER_SWAP_CLEANUP_RETRY_MS)
		catch
			Armed := false
		if !Armed && _UpdaterCurlCaptureRetry == Retry {
			_UpdaterCurlCaptureRetry := 0
			try LoggerWarn("Updater", "Curl capture retirement retry scheduling was refused; ownership debt is retained.")
		}
	}
	return false
}

_Updater_RetryCurlCaptureDebt(*) {
	global _UpdaterCurlCaptureDebt, _UpdaterCurlCaptureRetry
	_UpdaterCurlCaptureRetry := 0
	Pending := []
	for OwnerKey, Capture in _UpdaterCurlCaptureDebt
		Pending.Push(Capture)
	for Capture in Pending
		_Updater_RetireCurlCapture(Capture)
	return _UpdaterCurlCaptureDebt.Count == 0
}

_Updater_RetireCurlCaptureArtifacts(Artifacts, DiscardStaging := false) {
	if !IsObject(Artifacts)
		return true
	if DiscardStaging {
		if !Artifacts.HasOwnProp("StagingRetirement")
			return _Updater_RetireCurlCaptureArtifacts(Artifacts)
		Closed := _Updater_RetireCurlCapture(Artifacts.StagingRetirement)
		if !Closed
			try LoggerWarn("Updater", "Staged update retirement retains native file or process debt.")
		return Closed
	}
	if Artifacts.HasOwnProp("CurlCapture")
		return _Updater_RetireCurlCapture(Artifacts.CurlCapture)
	return true
}


global _UpdaterSwapCleanupDebt := Map()
global _UpdaterSwapCleanupDebtCounter := 0
global _UpdaterSwapCleanupRetryTimer := 0
global UPDATER_SWAP_CLEANUP_RETRY_MS := 50

; Returns the canonical executable encoded by a rollback recovery filename, or
; an empty string for every other path. The exact 32-hex GUID suffix prevents an
; arbitrary similarly named executable from entering the self-repair lifecycle.
_Updater_RecoveryTargetForExecutable(Path) {
	if (Type(Path) != "String" or Path == "")
		return ""
	if !RegExMatch(Path,
		"i)^(.*\.exe)\.[0-9a-f]{32}\.recovery\.exe$", &Match)
		return ""
	return Match[1]
}

; Environment input is untrusted. A canonical process may delete a recovery
; executable only when that sibling's encoded target is this exact executable.
_Updater_RecoveryCleanupPathForCurrent(CurrentPath, CandidatePath) {
	if (Type(CurrentPath) != "String" or Type(CandidatePath) != "String"
		or CurrentPath == "" or CandidatePath == "")
		return ""
	EncodedTarget := _Updater_RecoveryTargetForExecutable(CandidatePath)
	if (EncodedTarget == ""
		or StrCompare(EncodedTarget, CurrentPath, false) != 0)
		return ""
	return CandidatePath
}

; The claim is a two-line, same-directory capability written atomically by the
; swap worker only after both old-good executables are complete. The stage path
; is derived independently from the recovery filename before its content is
; trusted, so a forged claim cannot redirect MoveFileEx to an arbitrary file.
_Updater_LoadRecoveryDescriptor(RecoveryPath) {
	static RECOVERY_CLAIM_MAX_BYTES := 32768
	TargetPath := _Updater_RecoveryTargetForExecutable(RecoveryPath)
	if (TargetPath == "")
		return 0
	ExpectedStage := RegExReplace(RecoveryPath,
		"i)\.recovery\.exe$", ".republish.exe")
	ClaimPath := RecoveryPath . ".claim"
	ClaimText := FSReadBounded(ClaimPath, RECOVERY_CLAIM_MAX_BYTES)
	if !(ClaimText is String)
		return 0
	Lines := StrSplit(StrReplace(ClaimText, "`r", ""), "`n")
	while (Lines.Length and Lines[Lines.Length] == "")
		Lines.Pop()
	if (Lines.Length != 2
		or StrCompare(Lines[1], TargetPath, false) != 0
		or StrCompare(Lines[2], ExpectedStage, false) != 0)
		return 0
	RecoverySize := FSSize(RecoveryPath)
	if (!FSExists(RecoveryPath) or !FSExists(ExpectedStage)
		or RecoverySize <= 0 or FSSize(ExpectedStage) != RecoverySize)
		return 0
	return Map("Target", TargetPath, "Stage", ExpectedStage,
		"Claim", ClaimPath)
}

_Updater_ValidateBootReadyEventName(Name) {
	if (Type(Name) != "String")
		return ""
	return RegExMatch(Name,
		"^Local\\ErgoptiPlus\.Updater\.BootReady\.[0-9a-fA-F]{32}$")
		? Name : ""
}

_Updater_SwapFailureTerminalPath() {
	LocalAppData := ResolveLocalAppDataDir()
	if (LocalAppData == "")
		return ""
	return AppFoldersRoot() . "updates\swap_update.ps1.log.terminal"
}

; The inherited path is a capability, not an arbitrary file-read request. Only
; the exact bounded receipt owned by this updater installation is accepted.
_Updater_LoadSwapFailureTerminal(CandidatePath, ExpectedPath := "") {
	if (Type(CandidatePath) != "String" or CandidatePath == "")
		return ""
	if (ExpectedPath == "")
		ExpectedPath := _Updater_SwapFailureTerminalPath()
	if (Type(ExpectedPath) != "String" or ExpectedPath == ""
		or StrCompare(CandidatePath, ExpectedPath, false) != 0)
		return ""
	Terminal := FSReadBounded(CandidatePath, 2048)
	if !(Terminal is String)
		return ""
	Terminal := RTrim(Terminal, "`r`n")
	if !RegExMatch(Terminal, "^SWAP_ERROR:[^`r`n]{1,2000}$")
		return ""
	return Terminal
}

_Updater_ArmInheritedSwapFailureNotice() {
	global _UpdaterInheritedSwapFailure
	if (_UpdaterInheritedSwapFailure == "")
		return false
	return TimerArmOneShotMs(_Updater_SurfaceInheritedSwapFailure, 1)
}

_Updater_SurfaceInheritedSwapFailure(*) {
	global _UpdaterInheritedSwapFailure, _UpdaterInheritedSwapFailurePath
	Terminal := _UpdaterInheritedSwapFailure
	if (Terminal == "")
		return false
	try LoggerError("Updater", "Previous executable replacement failed after shutdown: {1}.", Terminal)
	try {
		Ui_MsgBox(t("updater.install_error") . "`n`n" . Terminal,
			t("updater.window_title"), "Icon!")
		if (_UpdaterInheritedSwapFailurePath != ""
			and !FSDelete(_UpdaterInheritedSwapFailurePath))
			throw Error("Consumed swap failure receipt could not be deleted")
		_UpdaterInheritedSwapFailure := ""
		_UpdaterInheritedSwapFailurePath := ""
		return true
	} catch as Err {
		try LoggerError("Updater", "Could not surface the inherited swap failure: {1}.", Err.Message)
		return false
	}
}

_Updater_SignalInheritedBootReady() {
	global _UpdaterInheritedBootReadyName
	Name := _UpdaterInheritedBootReadyName
	if (Name == "")
		return true
	if PLC_SignalNamedEvent(Name) {
		_UpdaterInheritedBootReadyName := ""
		return true
	}
	try LoggerError("Updater", "Inherited boot-ready event could not be signaled.")
	return false
}

_Updater_RecoveryRetryDelay(AttemptCount) {
	global UPDATER_SWAP_RECOVERY_RETRY_BASE_MS
	global UPDATER_SWAP_RECOVERY_RETRY_MAX_MS
	return Min(UPDATER_SWAP_RECOVERY_RETRY_BASE_MS * Max(AttemptCount, 1),
		UPDATER_SWAP_RECOVERY_RETRY_MAX_MS)
}

; The worker has already copied and validated the old-good bytes off-thread.
; Runtime recovery only retries one same-directory write-through rename, so an
; antivirus lock cannot trigger repeated full-executable copies on the keyboard
; thread.
_Updater_RepublishRecoveryExecutable(StagePath, TargetPath, ExpectedSize) {
	if (Type(StagePath) != "String" or Type(TargetPath) != "String"
		or StagePath == "" or TargetPath == "" or ExpectedSize <= 0)
		throw ValueError("Recovery publish requires an authorized stage and target")
	if (FSSize(StagePath) != ExpectedSize)
		throw Error("Recovery republish stage changed size")
	if !FSAtomicMoveReplace(StagePath, TargetPath)
		throw Error("Atomic recovery publish failed")
	; A successful same-directory MoveFileEx is the transaction's commit point.
	; Do not add a fallible post-rename probe here: the stage has been consumed,
	; so a transient probe failure would make every retry permanently impossible.
	; The handoff gate validates TargetPath again immediately before launch.
	return true
}

_Updater_ArmRecoveryMaintenanceAfterReady() {
	global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryCleanupPath
	global UPDATER_RECOVERY_CLEANUP_INITIAL_MS
	if (_UpdaterRecoveryPublishTarget != "") {
		TimerArmOneShotMs(_Updater_RecoveryRepublishPoll, 1)
	} else {
		_Updater_SignalInheritedBootReady()
	}
	if (_UpdaterRecoveryCleanupPath != "")
		TimerArmOneShotMs(_Updater_RecoveryCleanupPoll,
			UPDATER_RECOVERY_CLEANUP_INITIAL_MS)
}

; The recovery process remains a complete, responsive driver while antivirus or
; another process keeps Current.exe locked. Each retry stages off-path; only the
; final MoveFileEx rename touches the canonical executable.
_Updater_RecoveryRepublishPoll(*) {
	global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryPublishAttemptCount
	global _UpdaterRecoveryPublishStage, _UpdaterRecoveryHandoffPending
	TargetPath := _UpdaterRecoveryPublishTarget
	if (TargetPath == "" or _UpdaterRecoveryHandoffPending)
		return
	try {
		_Updater_RepublishRecoveryExecutable(_UpdaterRecoveryPublishStage,
			TargetPath, FSSize(A_ScriptFullPath))
		PreviousCritical := Critical("On")
		try {
			_UpdaterRecoveryPublishAttemptCount := 0
			_UpdaterRecoveryHandoffPending := true
		} finally {
			Critical(PreviousCritical)
		}
		try LoggerInfo("Updater", "Recovery driver atomically republished canonical executable '{1}'.", TargetPath)
		_Updater_RecoveryReadySignalPoll()
		return
	} catch as Err {
		PreviousCritical := Critical("On")
		try AttemptCount := ++_UpdaterRecoveryPublishAttemptCount
		finally Critical(PreviousCritical)
		DelayMs := _Updater_RecoveryRetryDelay(AttemptCount)
		try LoggerWarn("Updater", "Recovery republish attempt {1} failed; retrying in {2} ms: {3}.", AttemptCount, DelayMs, Err.Message)
		TimerArmOneShotMs(_Updater_RecoveryRepublishPoll, DelayMs)
	}
}

_Updater_RecoveryReadySignalPoll(*) {
	; The recovery launcher is not the process the swap worker ultimately needs
	; to trust. Preserve the inherited event for canonical Current.exe; that new
	; process signals only after its own _DriverReady contract is published.
	_Updater_RequestRecoveryHandoffExit()
}

; Current.exe inherits exactly one validated recovery path. Deletion is deferred
; until this replacement has reached ready, and remains best-effort: cleanup
; failure never disables the driver or re-enters the swap transaction.
_Updater_RecoveryCleanupPoll(*) {
	global _UpdaterRecoveryCleanupPath, _UpdaterRecoveryCleanupAttemptCount
	CandidatePath := _UpdaterRecoveryCleanupPath
	if (CandidatePath == "")
		return
	if (_Updater_RecoveryCleanupPathForCurrent(A_ScriptFullPath, CandidatePath) == "") {
		_UpdaterRecoveryCleanupPath := ""
		return
	}
	try {
		ClaimPath := CandidatePath . ".claim"
		if !FSDelete(ClaimPath)
			throw Error("Recovery claim could not be deleted")
		if !FSDelete(CandidatePath)
			throw Error("Recovery executable could not be deleted")
		_UpdaterRecoveryCleanupPath := ""
		_UpdaterRecoveryCleanupAttemptCount := 0
		try LoggerInfo("Updater", "Retired rollback recovery executable after canonical driver reached ready.")
	} catch as Err {
		PreviousCritical := Critical("On")
		try AttemptCount := ++_UpdaterRecoveryCleanupAttemptCount
		finally Critical(PreviousCritical)
		DelayMs := _Updater_RecoveryRetryDelay(AttemptCount)
		try LoggerWarn("Updater", "Recovery cleanup attempt {1} failed; retrying in {2} ms: {3}.", AttemptCount, DelayMs, Err.Message)
		TimerArmOneShotMs(_Updater_RecoveryCleanupPoll, DelayMs)
	}
}

; The transient invocation token is the recovery equivalent of the updater's
; Ack-to-exit token. A concurrent ordinary Quit after publication must not be
; converted into an automatic relaunch of Current.exe.
_Updater_RequestRecoveryHandoffExit(*) {
	global _UpdaterRecoveryHandoffPending, _UpdaterRecoveryExitInvocation
	global UPDATER_RECOVERY_HANDOFF_RETRY_MS
	if !_Updater_PrepareRecoverySuspendHandoff() {
		TimerArmOneShotMs(_Updater_RequestRecoveryHandoffExit,
			UPDATER_RECOVERY_HANDOFF_RETRY_MS)
		return
	}
	PreviousCritical := Critical("On")
	try {
		if !_UpdaterRecoveryHandoffPending
			return
		_UpdaterRecoveryExitInvocation := true
		TimerArmOneShotMs(_Updater_RequestRecoveryHandoffExit,
			UPDATER_RECOVERY_HANDOFF_RETRY_MS)
		LifecycleNoteExitRequester("the updater's recovery handoff")
		ExitApp(0)
	} finally {
		_UpdaterRecoveryExitInvocation := false
		Critical(PreviousCritical)
	}
}

_Updater_PrepareRecoverySuspendHandoff() {
	global _UpdaterRecoverySuspendPrepared
	Path := _SuspendMarkerPath()
	if !A_IsSuspended {
		; A prior refused attempt may have left inert pending state. Resuming the
		; still-live recovery driver revokes that intent before the next ExitApp.
		Cleaned := _SuspendHandoffCancelMarker(Path)
		_UpdaterRecoverySuspendPrepared := false
		return Cleaned
	}
	if (Path == "" or !_SuspendHandoffPrepareMarker(Path)) {
		try LoggerError("Updater", "Recovery handoff refused because suspended state could not be published.")
		return false
	}
	_UpdaterRecoverySuspendPrepared := true
	return true
}

; Before canonical publication the recovery executable is the only complete
; driver. No ordinary Quit/Reload may cross destructive teardown in that state;
; the external swap worker also supervises this lease before OnExit is armed.
_Updater_RecoveryMayEnterTerminalShutdown() {
	global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryHandoffPending
	if (_UpdaterRecoveryPublishTarget == "" or _UpdaterRecoveryHandoffPending)
		return true
	TimerArmOneShotMs(_Updater_RecoveryRepublishPoll, 1)
	return false
}

_Updater_DeferRecoveryHandoffRetry() {
	global _UpdaterRecoveryExitInvocation
	global UPDATER_RECOVERY_HANDOFF_RETRY_MS
	if !_UpdaterRecoveryExitInvocation
		return false
	TimerArmOneShotMs(_Updater_RequestRecoveryHandoffExit,
		UPDATER_RECOVERY_HANDOFF_RETRY_MS)
	return true
}

; Called as the last fallible action in Ergopti_OnShutdown. Every refusal gate
; has accepted before the canonical successor is launched, so it can wait on
; the still-owned driver mutex for the few milliseconds until this callback
; returns and the recovery process exits.
_Updater_CompleteRecoveryHandoffOnExit() {
	global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryHandoffPending
	global _UpdaterRecoveryExitInvocation, _UpdaterRecoveryClaimPath
	global _UpdaterInheritedBootReadyName, _UpdaterRecoverySuspendPrepared
	if !_UpdaterRecoveryExitInvocation
		return true
	TargetPath := _UpdaterRecoveryPublishTarget
	if (!_UpdaterRecoveryHandoffPending or TargetPath == "")
		return false
	try {
		if !FSExists(TargetPath)
			throw Error("Canonical recovery target disappeared before handoff")
		if (FSSize(TargetPath) != FSSize(A_ScriptFullPath))
			throw Error("Canonical recovery target changed size before handoff")
		EnvSet("ERGOPTI_UPDATER_RECOVERY_CLEANUP", A_ScriptFullPath)
		if (_UpdaterInheritedBootReadyName != "")
			EnvSet("ERGOPTI_UPDATER_BOOT_READY", _UpdaterInheritedBootReadyName)
		; The canonical child blocks on this process's driver mutex. Launch it
		; before publishing pause intent: if the following durable promotion
		; fails, this callback refuses exit and the child times out without ever
		; reaching config/bootstrap state.
		Run('"' . TargetPath . '"', , "Hide")
		if _UpdaterRecoverySuspendPrepared {
			Path := _SuspendMarkerPath()
			if !_SuspendHandoffCommitMarker(Path)
				throw Error("Suspended recovery intent could not reach terminal publication")
			_UpdaterRecoverySuspendPrepared := false
		}
		try {
			if (_UpdaterRecoveryClaimPath != "")
				FSDelete(_UpdaterRecoveryClaimPath)
		}
		try LoggerInfo("Updater", "Recovery handoff launched canonical driver after every shutdown refusal gate.")
		return true
	} catch as Err {
		try EnvSet("ERGOPTI_UPDATER_RECOVERY_CLEANUP", "")
		try EnvSet("ERGOPTI_UPDATER_BOOT_READY", "")
		try LoggerError("Updater", "Recovery handoff could not launch canonical driver: {1}.", Err.Message)
		return false
	}
}

; Two-pane window: release tag/date on the left summary, full release notes
; on the right, with three buttons at the bottom: ``Update now`` (downloads
; the asset and triggers the swap), ``Open on GitHub`` (browser fallback),
; and ``Later`` (close). Used both from the TrayTip click and from the
; explicit "Show update" menu item that appears on new-version availability.
Updater_ShowUpdatePrompt(Release, Request := unset) {
	global _VendorDir, _Updater_PromptGui
	global UPDATER_REQUEST_ORIGIN_MANUAL
	if !IsSet(Request) {
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	}
	if (Type(Release) != "Object")
		return
	if !_Updater_RequestMayPublish(Request)
		return
	; Singleton: bring the existing prompt forward instead of opening a
	; duplicate dialog that could trigger a second concurrent download
	; (updater-download-reentrancy).
	if IsSet(_Updater_PromptGui) {
		try LoggerDebug("Updater", "Update prompt already open -- reusing existing window instead of opening a duplicate.")
		if !_Updater_RequestMayPublish(Request) {
			_Updater_CloseGui(_Updater_PromptGui)
			return
		}
		WMPresentWindow(_Updater_PromptGui)
		if !_Updater_RequestMayPublish(Request)
			_Updater_CloseGui(_Updater_PromptGui)
		return
	}
	; The notes pane is the shared release-notes page: without WebView2 the
	; prompt refuses in words instead of showing a plain-text substitute.
	if !WebView_RequireAvailable("update prompt")
		return
	G := Gui_Create("+Resize +MinSize720x420", t("updater.update_window_title"))
	_Updater_PromptGui := G
	Gui_SetFont(G, "s11 bold", "Segoe UI")
	G.MarginX := 14
	G.MarginY := 12
	; Header: "Update available — vX.Y.Z" so the user immediately sees the
	; tag they're about to install. Date below if we have one.
	HeaderText := Format(t("updater.update_dialog_header"), Release.Tag)
	G.Add("Text", "xm w700", HeaderText)
	Gui_SetFont(G, "s9 norm")
	if (Release.HasProp("PublishedAt") and Release.PublishedAt != "") {
		G.Add("Text", "xm y+2 w700", SubStr(Release.PublishedAt, 1, 10))
	}
	Gui_SetFont(G, "s10 norm")
	G.Add("Text", "xm y+10 w700", t("updater.update_dialog_changelog"))

	; Placeholder that WebView2 overlays — same height as the former Edit control.
	BodyPane := G.Add("Text", "xm y+4 w700 h300", "")

	BtnInstall := G.Add("Button", "xm y+12 Default", t("updater.update_dialog_install"))
	BtnOpen    := G.Add("Button", "x+8 yp",          t("updater.update_dialog_open"))
	BtnLater   := G.Add("Button", "x+8 yp",          t("updater.update_dialog_later"))

	BtnInstall.OnEvent("Click", (*) => _Updater_InstallPromptRelease(G, Release))
	BtnOpen.OnEvent("Click",    (*) => _Updater_OpenPromptReleaseUrl(Release))
	BtnLater.OnEvent("Click",   (*) => _Updater_CloseGui(G))
	G.WVC := 0
	G.OnEvent("Close",  (*) => _Updater_CloseGui(G))
	G.OnEvent("Escape", (*) => _Updater_CloseGui(G))
	if !_Updater_RequestMayPublish(Request) {
		_Updater_CloseGui(G)
		return
	}
	G.Show("w740 AutoSize")
	if !_Updater_RequestMayPublish(Request) {
		_Updater_CloseGui(G)
		return
	}

	; Spin up WebView2 after Show() (Hwnd is valid then) and load the shared
	; release-notes page: the release's changelog, rendered like the Versions window.
	loader := _VendorDir . "\64bit\WebView2Loader.dll"
	try {
		; Reuse the shared session environment (core/ui/engine/webview/utils.ahk) so no
		; second Chromium process boots and reopens are near-instant.
		WVC := WebView2.create(BodyPane.Hwnd, , WebView_SharedEnvironment(loader))
		G.WVC := WVC
		try {
			s := WVC.CoreWebView2.Settings
			s.AreDevToolsEnabled              := false
			s.AreDefaultContextMenusEnabled   := false
			s.IsStatusBarEnabled              := false
			s.AreBrowserAcceleratorKeysEnabled := false
		}
		WVC.Fill()
		G.WVSub := _Updater_NavigateReleaseNotes(WVC, Release)
	} catch as Err {
		_Updater_CloseGui(G)
		return WebView_RefuseUnavailable("update prompt", Err.Message)
	}
	; WebView2 creation/navigation can pump the suspend reactor. A prompt owned
	; by an async request must not survive if its generation changed mid-build.
	if !_Updater_RequestMayPublish(Request)
		_Updater_CloseGui(G)
}

_Updater_OpenPromptReleaseUrl(Release, IsSuspended := unset, NotifyFn := 0, RunFn := 0) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	HasSuspendOverride := IsSet(IsSuspended)
	Request := HasSuspendOverride
		? _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, IsSuspended)
		: _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended)
			return false
	} else if !_Updater_RequestMayPublish(Request) {
		return false
	}
	Url := (Type(Release) == "Object" and Release.HasProp("HtmlUrl") and Release.HtmlUrl != "")
		? Release.HtmlUrl : Updater_ReleasesPageUrl()
	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended)
			return false
	} else if !_Updater_RequestMayPublish(Request) {
		return false
	}
	try {
		if IsObject(RunFn)
			RunFn.Call(Url)
		else
			Run(Url)
	} catch as Err {
		try LoggerError("Updater", "Could not open update URL '{1}': {2}.", Url, Err.Message)
		return false
	}
	return true
}

_Updater_InstallPromptRelease(G, Release) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	; The self-update transaction still stops at a pause (its staging monitor,
	; completion and swap), so an install asked while paused is refused visibly
	; rather than started and cancelled (UPD-2 leaves installs to a follow-up).
	if A_IsSuspended
		return _Updater_RefuseInstallWhileSuspended()
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	if !_Updater_RequestMayPublish(Request)
		return false
	_Updater_CloseGui(G)
	Updater_DownloadAndInstall(Release, Request)
}

_Updater_CloseGui(G) {
	global _Updater_PromptGui
	; Identity check happens BEFORE Destroy() so it never depends on reading
	; state from an already torn-down Gui. _Updater_CloseGui is shared with
	; the changelog window's own Gui instance, so only clear the singleton
	; when this call is actually closing the update prompt.
	IsPromptGui := IsSet(_Updater_PromptGui) && (G.Hwnd == _Updater_PromptGui.Hwnd)
	; Release the notes pane's bridge subscription while its controller is still
	; alive: freeing it unsubscribes on the controller, which fails once closed.
	if G.HasProp("WVSub")
		G.WVSub := 0
	if G.HasProp("WVC") && G.WVC
		try G.WVC.Close()
	try G.Destroy()
	if IsPromptGui
		_Updater_PromptGui := unset
}


; Menu/notification entry point — pulls the cached release record from the
; last background tick when present, otherwise hits the API on the spot so
; the user can always summon the prompt from the tray.
Updater_ShowAvailableUpdate(*) {
	return _Updater_ShowAvailableUpdateEntry()
}

; A pause does not refuse the prompt (UPD-2). ContinueFn replaces the running
; path (tests only).
_Updater_ShowAvailableUpdateEntry(ContinueFn := 0) {
	if IsObject(ContinueFn)
		return ContinueFn.Call()
	return _Updater_ShowAvailableUpdateRunning()
}

_Updater_ShowAvailableUpdateRunning() {
	global UPDATER_LATEST_RELEASE, UPDATER_CHANNEL
	global UPDATER_REQUEST_ORIGIN_MANUAL
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	if !_Updater_RequestMayPublish(Request)
		return false
	if IsSet(UPDATER_LATEST_RELEASE) and Type(UPDATER_LATEST_RELEASE) == "Object" {
		Updater_ShowUpdatePrompt(UPDATER_LATEST_RELEASE, Request)
		return
	}
	if Updater_IsLocalSource() {
		Ui_MsgBox(t("updater.local_source"), t("updater.window_title"), "Iconi")
		return
	}
	; No cached release — fetch one ASYNCHRONOUSLY so the network round-trip
	; never blocks the AHK main thread (a synchronous WinHttp.Send here would
	; freeze keyboard remapping and drop keystrokes for the whole resolve /
	; connect / receive budget on a stalled or captive-portal network). ``T2``
	; auto-dismisses the brief "Verification…" notice; the actual update prompt
	; is surfaced from the async callback once the response arrives.
	Ui_MsgBox(Format(t("updater.checking"), _Updater_ChannelLabel(UPDATER_CHANNEL)), t("updater.window_title"), "Iconi T2")
	; ``Current`` is captured with the request, as on the background path.
	Current := Updater_CurrentVersion()
	_Updater_FetchLatestJsonAsync(UPDATER_CHANNEL, Request,
		(Json, CompletedRequest, Terminal := 0) => _Updater_ShowAvailableUpdateCallback(
			Json, CompletedRequest, Terminal, 0, 0, Current))
}

; Completion handler for the async fetch dispatched by Updater_ShowAvailableUpdate
; when no release is cached. Mirrors the synchronous tail it replaced: surfaces a
; localized error on failure, reports an installed version that is already the
; channel's latest, otherwise builds the release record and shows the update
; prompt. Runs off a poll timer so it never blocks the main thread. NotifyFn and
; PromptFn are test seams for the message box and the prompt.
_Updater_ShowAvailableUpdateCallback(Json, Request, Terminal := 0, NotifyFn := 0, PromptFn := 0, Current := unset) {
	if !_Updater_RequestMayPublish(Request)
		return
	if _Updater_AsyncTerminalIsCancelled(Terminal) {
		try LoggerDebug("Updater", "Manual update check cancelled ({1}).", Terminal.Reason)
		return
	}
	if _Updater_JsonPayloadIsFailure(Json) {
		if !_Updater_RequestMayPublish(Request)
			return
		if IsObject(NotifyFn)
			NotifyFn.Call(t("updater.no_connection"), t("updater.title_update"), "Icon!")
		else
			Ui_MsgBox(t("updater.no_connection"), t("updater.window_title"), "Icon!")
		return
	}
	if _Updater_JsonIsNoChannelRelease(Json) {
		if !_Updater_RequestMayPublish(Request)
			return
		Ui_MsgBox(_Updater_NoChannelReleaseMessage(Request.Channel), t("updater.window_title"), "Iconi")
		return
	}
	Tag := Updater_ParseTagName(Json)
	if (Tag == "") {
		if !_Updater_RequestMayPublish(Request)
			return
		Ui_MsgBox(t("updater.parse_failed"), t("updater.window_title"), "Icon!")
		return
	}
	if !IsSet(Current)
		Current := Updater_CurrentVersion()
	; The same offer rule as the background check: this fallback used to show
	; the prompt for whatever the list's latest tag was, so a balloon click
	; announced "Update available" for the version already installed.
	if !UpdateChannels_ShouldOffer(Tag, Current, Request.Channel, _Updater_InstalledChannel()) {
		try LoggerInfo("Updater", "Update prompt not shown: {1} is up to date (latest {2}, channel {3}).",
			Current, Tag, Request.Channel)
		if !_Updater_RequestMayPublish(Request)
			return
		Message := Format(t("updater.up_to_date"), Current)
		if IsObject(NotifyFn)
			NotifyFn.Call(Message, t("updater.title_update"), "Iconi")
		else
			Ui_MsgBox(Message, t("updater.window_title"), "Iconi")
		return
	}
	Release := {
		Tag:         Tag,
		Body:        Updater_ParseBody(Json),
		RawJson:     Json,
		HtmlUrl:     _Updater_ParseHtmlUrl(Json),
		PublishedAt: _Updater_ParsePublishedAt(Json),
		Prerelease:  _Updater_ParsePrerelease(Json)
	}
	; GUI construction can yield to the suspend reactor; reject a request that
	; crossed that boundary while release metadata was being parsed.
	if !_Updater_RequestMayPublish(Request)
		return
	if IsObject(PromptFn)
		PromptFn.Call(Release, Request)
	else
		Updater_ShowUpdatePrompt(Release, Request)
}



; =====================================================
; ===== 2.4) Download + swap (binary replacement) =====
; =====================================================

; The Versions window's observer of the install it asked for (a release chosen
; there, modules/updater/release_install.ahk), or 0. While one is set, the
; phases and failures of the transaction go to that window, which shows them
; with a Retry button. Called as (Phase, ReasonKey, optional FailureReceipt).
global _UpdaterInstallObserver := 0
global _UpdaterInstallObserverEpoch := 0
; The shared failure interpreter and host presenter are initialized once at boot.
; The private terminal owner never crosses a WebView or a worker command line.
global _UpdaterManagedFailureContract := 0
global _UpdaterManagedFailurePresenter := 0
global _UpdaterManagedFailureRetireFn := 0
global _UpdaterManagedFailureOwner := 0

; Capture callback identity and its admission epoch together before callouts.
_Updater_CaptureInstallObservation() {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	PreviousCritical := Critical("On")
	try return {Observer: _UpdaterInstallObserver, Epoch: _UpdaterInstallObserverEpoch}
	finally Critical(PreviousCritical)
}

_Updater_InstallObservationValid(Observation) {
	return Type(Observation) == "Object" && Observation.HasOwnProp("Observer")
		&& Observation.HasOwnProp("Epoch") && Observation.Epoch is Integer
		&& Observation.Epoch >= 0
}

_Updater_InstallObservationCurrent(Observation) {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	return _Updater_InstallObservationValid(Observation)
		&& Observation.Epoch == _UpdaterInstallObserverEpoch
		&& Observation.Observer == _UpdaterInstallObserver
}

; Missing transaction metadata never borrows the current observer. The actual
; reservation, artifact registration and swap constructor own this receipt.
_Updater_ArtifactInstallObservation(Artifacts) {
	Observation := IsObject(Artifacts) && Artifacts.HasOwnProp("InstallObservation")
		? Artifacts.InstallObservation : 0
	return _Updater_InstallObservationValid(Observation) ? Observation : 0
}

; Tells the Versions window one phase of the install it follows: "installing",
; "restarting" or "failed" (which ends the following).
; @param Phase {String}
; @param ReasonKey {String} Page locale key of a failure.
; @returns {Boolean} True when a window follows this install.
_Updater_NotifyInstallPhase(Phase, ReasonKey := "", FailureReceipt := 0, ExpectedObserver := unset, ExpectedEpoch := unset) {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	PreviousCritical := Critical("On")
	try {
		Observer := IsSet(ExpectedObserver) ? ExpectedObserver : _UpdaterInstallObserver
		if IsSet(ExpectedEpoch) && (ExpectedEpoch != _UpdaterInstallObserverEpoch
			|| Observer != _UpdaterInstallObserver)
			return false
		if IsObject(Observer) && Phase == "failed"
			&& IsObject(_UpdaterInstallObserver) && _UpdaterInstallObserver == Observer {
			_UpdaterInstallObserver := 0
			_UpdaterInstallObserverEpoch += 1
		}
		DeliveryEpoch := _UpdaterInstallObserverEpoch
	} finally {
		Critical(PreviousCritical)
	}
	if IsSet(ExpectedEpoch) && _UpdaterInstallObserverEpoch != DeliveryEpoch
		return false
	if !IsObject(Observer)
		return false
	try {
		if FailureReceipt is Map
			Observer.Call(Phase, ReasonKey, FailureReceipt)
		else
			Observer.Call(Phase, ReasonKey)
	}
	catch as Err
		try LoggerError("Updater", "The Versions window's install observer raised: {1}.", Err.Message)
	return true
}

; Reports an install failure to the Versions window that follows the install,
; or in the modal box an update from the menu or the prompt has always shown.
; @param MessageKey {String} Updater locale key of the modal box.
; @param ReasonKey {String} Page locale key of the window's failure.
; @param Icon {String} Modal box icon option.
_Updater_ReportInstallFailure(MessageKey, ReasonKey, Icon := "Icon!", FailureReceipt := 0, Observation := unset) {
	if !IsSet(Observation)
		Observation := _Updater_CaptureInstallObservation()
	if !_Updater_InstallObservationCurrent(Observation)
		return false
	if _Updater_NotifyInstallPhase("failed", ReasonKey, FailureReceipt,
		Observation.Observer, Observation.Epoch)
		return true
	if !_Updater_InstallObservationCurrent(Observation)
		return false
	Ui_MsgBox(t(MessageKey), t("updater.window_title"), Icon)
	return true
}

; Whether the staging worker's ERR line is a refused verification (a missing or
; different SHA-256 digest, an executable too small to be one) rather than a
; failed or truncated download.
; @param Stdout {String}
; @returns {Boolean}
_Updater_StagingFailureIsVerification(Stdout) {
	return (Stdout is String) && (InStr(Stdout, "SHA-256") || InStr(Stdout, "too small"))
}

; The modal box of a staging failure no Versions window follows. A refused
; digest names the integrity check, as that window and the Linux download
; window do: « check your connection » sent the user after a network that
; worked (UPD-01).
; @param Failure {Map} The parsed staging failure.
; @param Tag {String} The release being installed.
; @returns {String}
_Updater_StagingFailureNotice(Failure, Tag) {
	if (Failure["reason"] == "verify")
		return StrReplace(t("changelog_window.install_error_verify"), "{tag}", Tag)
	return t("updater.install_error_download")
}


; Configures only native callbacks. The UI translates the shared contract's
; safe report; neither the envelope nor the retained owner is a page payload.
Updater_ConfigureManagedFailurePresenter(Contract, Presenter, RetireFn := 0) {
	global _UpdaterManagedFailureContract, _UpdaterManagedFailurePresenter
	global _UpdaterManagedFailureRetireFn
	if !HasMethod(Contract, "Classify") || !HasMethod(Contract, "Actions")
		|| !HasMethod(Presenter, "Call")
		throw TypeError("Invalid managed updater failure presenter")
	_UpdaterManagedFailureContract := Contract
	_UpdaterManagedFailurePresenter := Presenter
	_UpdaterManagedFailureRetireFn := RetireFn
}

_Updater_GetManagedFailureOwner() {
	global _UpdaterManagedFailureOwner
	return _UpdaterManagedFailureOwner
}

; Versions binds its own private request and original release at dispatch; a
; newer menu failure cannot become that window's safe report or retry owner.
_Updater_GetManagedFailureOwnerFor(Request, Release) {
	Owner := _Updater_GetManagedFailureOwner()
	if !_Updater_ManagedFailureOwnerIsCurrent(Owner) || Type(Release) != "Object"
		|| !Release.HasProp("RawJson") || !Release.HasProp("Tag")
		|| Owner["request"] != Request
		|| !(Release.RawJson is String) || !(Release.Tag is String)
		|| StrCompare(Owner["release"].RawJson, Release.RawJson, true) != 0
		|| StrCompare(Owner["release"].Tag, Release.Tag, true) != 0
		return 0
	return Owner
}

_Updater_ExactFailureField(Record, Name, Default := 0) {
	if !(Record is Map)
		return Default
	for Key, Value in Record
		if Key is String && StrCompare(Key, Name, true) == 0
			return Value
	return Default
}

; Parsing is after the existing epoch and process-completion fences. Unknown,
; malformed or extra worker fields can never turn stdout text into a diagnosis.
; The JSON codec maps both booleans and numbers to AHK integers. Admit this
; private flag from its actual top-level JSON token, never from truthiness or
; a regex that can borrow text from a nested receipt string.
_Updater_StagingNativeDebtToken(Stdout) {
	NativeDebt := false
	Seen := Map()
	Seen.CaseSense := "On"
	Position := 1
	_JsonSkipWs(&Stdout, &Position)
	Position += 1
	loop {
		_JsonSkipWs(&Stdout, &Position)
		if SubStr(Stdout, Position, 1) == "}"
			return NativeDebt
		Key := _JsonParseString(&Stdout, &Position, true)
		if Seen.Has(Key)
			throw ValueError("Duplicate private staging envelope field")
		Seen[Key] := true
		_JsonSkipWs(&Stdout, &Position)
		Position += 1
		_JsonSkipWs(&Stdout, &Position)
		Start := Position
		_JsonParseValue(&Stdout, &Position, 1)
		if StrCompare(Key, "native_cleanup_debt", true) == 0 {
			Token := SubStr(Stdout, Start, Position - Start)
			if StrCompare(Token, "true", true) == 0
				NativeDebt := true
			else if StrCompare(Token, "false", true) == 0
				NativeDebt := false
			else
				throw ValueError("Native cleanup flag is not a JSON boolean")
		}
		_JsonSkipWs(&Stdout, &Position)
		if SubStr(Stdout, Position, 1) == ","
			Position += 1
	}
}

_Updater_ParseStagingFailure(Stdout) {
	global _UpdaterManagedFailureContract
	Unknown := Map("valid", false, "reason", "download", "receipt", Map(), "cleanup_debt", [], "native_cleanup_debt", false)
	if !(Stdout is String) || StrLen(Stdout) > 4096 || _ManagedNetworkWindows_HasStoredNul(Stdout)
		return Unknown
	try Envelope := JsonParse(Stdout)
	catch
		return Unknown
	if !(Envelope is Map) || Envelope.Count < 5 || Envelope.Count > 7
		return Unknown
	for Key in Envelope
		if !(Key is String) || !RegExMatch(Key, "^(?:schema_version|state|operation|reason|receipt|cleanup_debt|native_cleanup_debt)$")
			return Unknown
	try NativeDebt := _Updater_StagingNativeDebtToken(Stdout)
	catch
		return Unknown
	Version := _Updater_ExactFailureField(Envelope, "schema_version")
	State := _Updater_ExactFailureField(Envelope, "state")
	Operation := _Updater_ExactFailureField(Envelope, "operation")
	if !(Version is Integer) || Version != 1 || !(State is String) || !(Operation is String)
		|| StrCompare(State, "failed", true) != 0 || StrCompare(Operation, "download", true) != 0
		return Unknown
	Reason := _Updater_ExactFailureField(Envelope, "reason", "")
	if !(Reason is String) || (StrCompare(Reason, "download", true) != 0
		&& StrCompare(Reason, "verify", true) != 0 && StrCompare(Reason, "deadline", true) != 0)
		return Unknown
	Contract := _UpdaterManagedFailureContract
	Admitted := _Updater_AdmitStagingReceipt(_Updater_ExactFailureField(Envelope, "receipt"), Contract)
	if !(Admitted is Map)
		return Unknown
	Debt := []
	if _Updater_ExactFailureField(Envelope, "cleanup_debt", -1) != -1 {
		RawDebt := _Updater_ExactFailureField(Envelope, "cleanup_debt")
		Resources := Map()
		Resources.CaseSense := "On"
		for Name in ["request", "output", "input", "response", "staged_executable", "swap_worker", "staging_directory"]
			Resources[Name] := true
		if !(RawDebt is Array) || RawDebt.Length > Resources.Count
			return Unknown
		for Entry in RawDebt {
			if !(Entry is Map) || Entry.Count != 2
				return Unknown
			Resource := _Updater_ExactFailureField(Entry, "resource")
			if !(Resource is String) || !Resources.Has(Resource)
				return Unknown
			CleanReceipt := _Updater_AdmitStagingReceipt(_Updater_ExactFailureField(Entry, "receipt"), Contract)
			if !(CleanReceipt is Map)
				return Unknown
			Debt.Push(Map("resource", Resource, "receipt", CleanReceipt))
		}
	}
	return Map("valid", true, "reason", Reason, "receipt", Admitted, "cleanup_debt", Debt, "native_cleanup_debt", NativeDebt)
}

_Updater_AdmitStagingReceipt(Receipt, Contract) {
	if !(Receipt is Map) || Receipt.Count > 16
		return 0
	if !HasMethod(Contract, "Classify") || !Contract.HasProp("Policy")
		return Map()
	Admitted := Map()
	Admitted.CaseSense := "On"
	for Field, Value in Receipt {
		Definition := _ManagedNetwork_Get(Contract.Policy["fields"], Field)
		if !(Definition is Map) || !_ManagedNetwork_Scalar(Value, Definition)
			|| (Value is String && StrLen(Value) > 128)
			return 0
		Admitted[Field] := Value
	}
	return Admitted
}

_Updater_NewManagedFailureOwner(Release, Request, AssetUrl, Digest, StagingEpoch, ExpectedObserver := unset, ExpectedObserverEpoch := unset) {
	global _UpdaterInstallObserver
	if !_Updater_RequestContextValid(Request) || Type(Release) != "Object"
		|| !Release.HasProp("RawJson") || !Release.HasProp("Tag")
		return 0
	Observation := _Updater_CaptureInstallObservation()
	return Map("release", { RawJson: Release.RawJson, Tag: Release.Tag },
		"request", Request, "asset_url", AssetUrl, "digest", Digest,
		"staging_epoch", StagingEpoch, "terminal", false, "retired", false,
		"install_observer", IsSet(ExpectedObserver) ? ExpectedObserver : Observation.Observer,
		"install_observer_epoch", IsSet(ExpectedObserverEpoch) ? ExpectedObserverEpoch
			: IsSet(ExpectedObserver) ? -1 : Observation.Epoch)
}

_Updater_DispatchManagedFailureRetirement(Owner) {
	global _UpdaterManagedFailureRetireFn
	if HasMethod(_UpdaterManagedFailureRetireFn, "Call") {
		try _UpdaterManagedFailureRetireFn.Call(Owner)
		catch as Err
			try LoggerWarn("Updater", "Managed failure retirement callback raised {1}; the old owner remains revoked.", Type(Err))
	}
}

_Updater_RetireManagedFailure(ExpectedOwner := unset) {
	global _UpdaterManagedFailureOwner
	PreviousCritical := Critical("On")
	try {
		Owner := _UpdaterManagedFailureOwner
		if IsSet(ExpectedOwner) && (!(Owner is Map) || Owner != ExpectedOwner)
			return false
		_UpdaterManagedFailureOwner := 0
		if Owner is Map
			Owner["retired"] := true
	} finally {
		Critical(PreviousCritical)
	}
	if Owner is Map
		TimerSetCallback(_Updater_DispatchManagedFailureRetirement.Bind(Owner), -1)
	return true
}

; Old pause/channel generations and a newer same-tag request cannot borrow this
; terminal request's release identity or consent, even if its dialog stays open.
_Updater_ManagedFailureOwnerIsCurrent(Owner) {
	global _UpdaterManagedFailureOwner, _UpdaterSelfUpdateEpoch
	global _UpdaterDownloadInProgress, _UpdaterDownloadWorker, _UpdaterSwapOwner
	global _UpdaterRecoveryPublishTarget, UPDATER_REQUEST_POLICY_ALLOW
	if !(Owner is Map) || !(_UpdaterManagedFailureOwner is Map)
		|| Owner != _UpdaterManagedFailureOwner || !Owner.Get("terminal", false)
		|| Owner.Get("retired", true) || Owner.Get("staging_epoch", 0) != _UpdaterSelfUpdateEpoch
		|| _UpdaterDownloadInProgress || IsObject(_UpdaterDownloadWorker)
		|| (_UpdaterSwapOwner is Map) || _UpdaterRecoveryPublishTarget != ""
		return false
	; An install still stops at a pause (UPD-2 leaves installs pause-sensitive), so
	; a pause retires its retry consent even though a manual check runs on.
	return _Updater_InstallRequestPolicy(Owner["request"]) == UPDATER_REQUEST_POLICY_ALLOW
}

_Updater_RetryManagedFailure(Owner, Observer := unset) {
	global BUNDLE_RELEASE_ASSET, _UpdaterInstallObserver
	if !_Updater_ManagedFailureOwnerIsCurrent(Owner)
		return false
	Release := Owner["release"]
	Asset := _Updater_FindAsset(Release.RawJson, BUNDLE_RELEASE_ASSET, Release.Tag)
	if !IsObject(Asset) || StrCompare(Asset.Url, Owner["asset_url"], true) != 0
		|| StrCompare(Asset.Digest, Owner["digest"], true) != 0
		|| !_Updater_ManagedFailureOwnerIsCurrent(Owner)
		return false
	; The existing Critical reservation compares and claims this exact owner.
	return _Updater_StartObservedInstall(Release, IsSet(Observer) ? Observer : _UpdaterInstallObserver, Owner["request"], Owner) == true
}

_Updater_PublishManagedFailure(Failure, Owner, StagingEpoch, Tag, Observation := 0) {
	global _UpdaterManagedFailureOwner, _UpdaterManagedFailurePresenter
	global _UpdaterSelfUpdateEpoch, _UpdaterInstallObserver
	if Owner is Map
		Observation := {Observer: Owner.Get("install_observer", 0), Epoch: Owner.Get("install_observer_epoch", -1)}
	if Failure.Get("native_cleanup_debt", false)
		try LoggerWarn("Updater", "Staging reported native resolver retirement debt; its owned process tree has physically retired.")
	if Failure.Get("cleanup_debt", []).Length > 0
		try LoggerWarn("Updater", "Staging reported {1} cleanup refusal(s); its process tree has physically retired.",
			Failure["cleanup_debt"].Length)
	if !_Updater_EndDownloadTransaction(StagingEpoch)
		return false
	PreviousCritical := Critical("On")
	try {
		if _UpdaterSelfUpdateEpoch != StagingEpoch
			return false
		if Owner is Map && Owner["staging_epoch"] == StagingEpoch {
			Owner["terminal"] := true
			Owner["failure"] := Failure
			_UpdaterManagedFailureOwner := Owner
		}
	} finally {
		Critical(PreviousCritical)
	}
	if (Owner is Map && !_Updater_ManagedFailureOwnerIsCurrent(Owner))
		|| !_Updater_InstallObservationCurrent(Observation)
		return false
	if Failure["reason"] == "verify" {
		if !_Updater_NotifyInstallPhase("failed", "changelog_window.install_error_verify",
			Failure["receipt"], Observation.Observer, Observation.Epoch)
			if _Updater_InstallObservationCurrent(Observation)
				Ui_MsgBox(_Updater_StagingFailureNotice(Failure, Tag), t("updater.window_title"), "Icon!")
		return true
	}
	Observed := _Updater_NotifyInstallPhase("failed",
		"changelog_window.install_error_download", Failure["receipt"], Observation.Observer, Observation.Epoch)
	if Owner is Map && !_Updater_ManagedFailureOwnerIsCurrent(Owner)
		return false
	if !Observed && !_Updater_InstallObservationCurrent(Observation)
		return false
	if !Observed && HasMethod(_UpdaterManagedFailurePresenter, "Call") {
		try {
			if _UpdaterManagedFailurePresenter.Call(Failure, Owner) == true
				return true
		}
	}
	if !Observed && _Updater_InstallObservationCurrent(Observation)
		Ui_MsgBox(t("updater.install_error_download"), t("updater.window_title"), "Icon!")
	return true
}

; Dispatches the whole staging transaction to a child process. AHK's one
; interpreter thread is also the keyboard hook thread, so response-body COM,
; disk persistence, integrity checks and swap-script creation must never run here.
; This side only validates the request, launches/polls the worker and performs
; the final non-blocking process hand-off after the worker reports READY.
_Updater_TryReserveDownloadTransaction(Request, BoundarySuspended, ExpectedFailureOwner := 0, Observation := unset) {
	global _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch
	global _UpdaterDownloadRequest, _UpdaterRecoveryPublishTarget
	global _UpdaterDownloadStartedTick, _UpdaterCurlCaptureDebt, _UpdaterDownloadArtifacts
	global _UpdaterDownloadRetirement
	global UPDATER_REQUEST_POLICY_ALLOW
	if !IsSet(Observation)
		Observation := _Updater_CaptureInstallObservation()
	Outcome := {
		Reserved: false,
		ShouldDrop: false,
		RecoveryBusy: false,
		DuplicateDownload: false,
		RetryStale: false,
		Epoch: 0
	}
	PreviousCritical := Critical("On")
	try {
		if ExpectedFailureOwner is Map && (!_Updater_ManagedFailureOwnerIsCurrent(ExpectedFailureOwner)
			|| ExpectedFailureOwner["request"] != Request) {
			Outcome.RetryStale := true
		} else if (_Updater_InstallRequestPolicy(Request, BoundarySuspended)
			!= UPDATER_REQUEST_POLICY_ALLOW) {
			Outcome.ShouldDrop := true
		} else if (_UpdaterRecoveryPublishTarget != "" || _UpdaterCurlCaptureDebt.Count != 0) {
			Outcome.RecoveryBusy := true
		} else if _UpdaterDownloadInProgress || IsObject(_UpdaterDownloadRetirement) {
			Outcome.DuplicateDownload := true
		} else {
			if ExpectedFailureOwner is Map
				_Updater_RetireManagedFailure(ExpectedFailureOwner)
			else
				_Updater_RetireManagedFailure()
			_UpdaterDownloadInProgress := true
			Outcome.Epoch := ++_UpdaterSelfUpdateEpoch
			_UpdaterDownloadRequest := Request
			_UpdaterDownloadArtifacts := {InstallObservation: Observation}
			_UpdaterDownloadStartedTick := A_TickCount
			Outcome.Reserved := true
		}
	} finally {
		Critical(PreviousCritical)
	}
	return Outcome
}

; Opens the lifecycle pair before publishing a cancellable owner. Logger sinks
; can pump lifecycle callbacks: if START itself is interrupted by Pause, there
; is deliberately no transaction for cancellation to terminate. The resumed
; reservation then observes stale provenance and closes START with WARNING.
_Updater_BeginDownloadTransaction(Request, BoundarySuspended, Tag, AssetUrl, ExpectedFailureOwner := 0, Observation := unset) {
	if !IsSet(Observation)
		Observation := _Updater_CaptureInstallObservation()
	try LoggerStart("Updater", "Downloading update '{1}' from {2}…", Tag, AssetUrl)
	try {
		Outcome := _Updater_TryReserveDownloadTransaction(
			Request, BoundarySuspended, ExpectedFailureOwner, Observation)
	} catch as Err {
		try LoggerError("Updater", "Download reservation failed after START: {1}.", Err.Message)
		throw Err
	}
	if Outcome.Reserved
		return Outcome
	if Outcome.RetryStale {
		try LoggerWarn("Updater", "Download retry cancelled because its exact terminal owner changed.")
	} else if Outcome.ShouldDrop {
		try LoggerWarn("Updater", "Download start cancelled before reservation because request policy changed.")
	} else if Outcome.RecoveryBusy {
		try LoggerWarn("Updater", "Update reservation refused while recovery or resource retirement is pending.")
	} else if Outcome.DuplicateDownload {
		try LoggerWarn("Updater", "Download reservation lost to a concurrent install request.")
	} else {
		try LoggerError("Updater", "Download reservation returned no terminal classification after START.")
	}
	return Outcome
}

Updater_DownloadAndInstall(Release, Request := unset, IsSuspended := unset, RebuildFn := 0, NotifyFn := 0, ExpectedFailureOwner := 0) {
	global BUNDLE_RELEASE_ASSET
	global _UpdaterDownloadInProgress
	global _UpdaterRecoveryPublishTarget, UPDATER_REQUEST_ORIGIN_MANUAL, UPDATER_REQUEST_POLICY_ALLOW
	global _UpdaterInstallObserver
	InstallObserver := _Updater_CaptureInstallObservation()
	HasSuspendOverride := IsSet(IsSuspended)
	; The self-update transaction still stops at a pause (its staging monitor,
	; completion and swap), so an install asked while paused is refused visibly
	; rather than started and cancelled (UPD-2 leaves installs to a follow-up).
	if (HasSuspendOverride ? IsSuspended : A_IsSuspended)
		return _Updater_RefuseInstallWhileSuspended(NotifyFn)
	if !IsSet(Request) {
		Request := HasSuspendOverride
			? _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, IsSuspended)
			: _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	}
	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
			return false
	} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
		return false
	}
	; A manual check may have run while paused, or across a pause (UPD-2): the
	; install the user asks for now, unpaused, owns a request born now, since the
	; install itself stays pause-sensitive (_Updater_InstallRequestPolicy). A
	; retry keeps the exact request its failure owner holds.
	if !(ExpectedFailureOwner is Map) && Request.Origin == UPDATER_REQUEST_ORIGIN_MANUAL
			&& _Updater_InstallRequestPolicy(Request, HasSuspendOverride ? IsSuspended : A_IsSuspended)
				!= UPDATER_REQUEST_POLICY_ALLOW
		Request := HasSuspendOverride
			? _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, IsSuspended)
			: _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	ActionOwner := _Updater_AcquireAsyncActionLease(
		"Update install", NotifyFn)
	if !IsObject(ActionOwner)
		return false
	try {
	if (_UpdaterRecoveryPublishTarget != "") {
		try LoggerWarn("Updater", "Update-now refused while the rollback recovery lease is repairing the canonical executable.")
		if HasSuspendOverride {
			if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
				return false
		} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
			return false
		}
		_Updater_ReportInstallFailure("updater.install_error", "changelog_window.install_error_busy", "Icon!", 0, InstallObserver)
		return false
	}
	if (Type(Release) != "Object" or !Release.HasProp("RawJson")) {
		try LoggerError("Updater", "Install request refused malformed release data.")
		if HasSuspendOverride {
			if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
				return false
		} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
			return false
		}
		_Updater_ReportInstallFailure("updater.install_error", "changelog_window.install_error_unexpected", "Icon!", 0, InstallObserver)
		return false
	}
	; Re-entrancy guard: two independent "Update now" triggers (the TrayTip
	; update prompt and the changelog's "Install this version" button, each
	; opening its own dialog) can both reach this function before the first
	; download finishes. Without this check both open a second async WinHTTP
	; request against the SAME staging file, and the two eventual stream
	; writes to disk race with no lock, risking a corrupted or truncated exe
	; that the swap script then moves into production
	; (updater-download-reentrancy).
	if _UpdaterDownloadInProgress {
		try LoggerWarn("Updater", "Download already in progress -- ignoring duplicate Updater_DownloadAndInstall call.")
		_Updater_NotifyInstallPhase("failed", "changelog_window.install_error_busy", 0,
			InstallObserver.Observer, InstallObserver.Epoch)
		return false
	}
	AssetName := IsSet(BUNDLE_RELEASE_ASSET) and BUNDLE_RELEASE_ASSET != ""
		? BUNDLE_RELEASE_ASSET : Identifiers.App.EXE
	; A release the public feed names (the Versions window's newest feed row)
	; carries no asset list: its asset has the conventional URL, and its size and
	; digest come from its signature below, never from the feed.
	FeedOnly := Release.HasProp("FeedOnly") && Release.FeedOnly == true
	Asset := FeedOnly ? {Url: AssetSignature_FeedAssetUrl(AssetName, Release.Tag)}
		: _Updater_FindAsset(Release.RawJson, AssetName, Release.Tag)
	if FeedOnly && Asset.Url == ""
		Asset := 0
	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
			return false
	} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
		return false
	}
	if !IsObject(Asset) {
		try LoggerError("Updater", "No authenticated asset named '{1}' in release '{2}'.", AssetName, Release.Tag)
		if HasSuspendOverride {
			if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
				return false
		} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
			return false
		}
		_Updater_ReportInstallFailure("updater.install_error_no_asset", "changelog_window.install_error_no_asset", "Icon!", 0, InstallObserver)
		return false
	}
	AssetUrl := Asset.Url
	if Updater_IsLocalSource() {
		; Running from source — replacing the .ahk would be wrong, and the
		; user is almost certainly developing on this very tree. Bail with a
		; friendly note rather than silently doing nothing.
		if HasSuspendOverride {
			if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
				return false
		} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
			return false
		}
		_Updater_ReportInstallFailure("updater.install_local_source", "changelog_window.install_error_unexpected", "Iconi", 0, InstallObserver)
		return false
	}

	; Before the transaction and the download: every install path, the release
	; installer's included, ends here. The fetch can pump messages. A feed
	; release is downloaded once here to compute the size and the digest its
	; required signature covers; the staging worker then enforces both.
	if FeedOnly {
		Asset := AssetSignature_AuthenticateFeedAsset(AssetName, Release.Tag, Request)
		if HasSuspendOverride {
			if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
				return false
		} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
			return false
		}
		if !IsObject(Asset) {
			_Updater_ReportInstallFailure("updater.install_error_signature", "changelog_window.install_error_feed_signature", "Icon!", 0, InstallObserver)
			return false
		}
		AssetUrl := Asset.Url
	}
	SignatureAllows := FeedOnly ? true : AssetSignature_AllowsInstall(AssetName, Asset, Release, Request)
	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
			return false
	} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
		return false
	}
	; A refused signature is named as one, never as an unexpected error (UPD-10)
	if !SignatureAllows {
		_Updater_ReportInstallFailure("updater.install_error_signature", "changelog_window.install_error_signature", "Icon!", 0, InstallObserver)
		return false
	}
	; The release asset is the full exe, also while its AI-off twin runs; the
	; swap relaunches it, and the first start of a new version runs the full graph.
	CurrentExe := AiOffVariant_FullExePath()
	; Its signature fetch pumps messages, so the request is checked again below.
	Twin := _Updater_NewTwinPlan(Release, AssetName, CurrentExe, FeedOnly, Request)

	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
			return false
	} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
		return false
	}
	LocalAppData := ResolveLocalAppDataDir()
	if HasSuspendOverride {
		if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
			return false
	} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
		return false
	}
	if (LocalAppData == "") {
		_Updater_ReportInstallFailure("updater.install_error", "changelog_window.install_error_install", "Icon!", 0, InstallObserver)
		return false
	}
	StagingDir := AppFoldersRoot() . "updates"
	NewExe := StagingDir . "\ErgoptiPlus_new.exe"
	SwapScriptPath := StagingDir . "\swap_update.ps1"
	if Twin.Url != ""
		Twin.Staged := StagingDir . "\ErgoptiPlus_ai_off_new.exe"
	; START precedes owner publication. A logger sink can pump Pause; that callback
	; must see no transaction until START has returned and the reservation below
	; atomically claims the exact request + epoch.
	BoundarySuspended := HasSuspendOverride ? IsSuspended : A_IsSuspended
	Reservation := _Updater_BeginDownloadTransaction(
		Request, BoundarySuspended, Release.Tag, AssetUrl, ExpectedFailureOwner, InstallObserver)
	if Reservation.RetryStale
		return false
	if Reservation.ShouldDrop {
		_Updater_RequestMayPublish(Request, BoundarySuspended, NotifyFn)
		return false
	}
	if Reservation.RecoveryBusy {
		if _Updater_RequestMayPublish(Request, BoundarySuspended, NotifyFn)
			_Updater_ReportInstallFailure("updater.install_error", "changelog_window.install_error_busy", "Icon!", 0, InstallObserver)
		return false
	}
	if Reservation.DuplicateDownload {
		_Updater_NotifyInstallPhase("failed", "changelog_window.install_error_busy", 0,
			InstallObserver.Observer, InstallObserver.Epoch)
		return false
	}
	if !Reservation.Reserved
		return false
	StagingEpoch := Reservation.Epoch
	if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return false
	if !_Updater_RegisterDownloadArtifacts(StagingEpoch, NewExe, SwapScriptPath, Twin.Staged) {
		_Updater_EndDownloadTransaction(StagingEpoch)
		return false
	}

	_Updater_StartStagingWorker(AssetUrl, Asset.Digest, NewExe, SwapScriptPath,
		CurrentExe, Release.Tag, StagingEpoch, Release, Request, InstallObserver, Asset.Size, Twin)
	if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return false
	if IsObject(RebuildFn)
		RebuildFn.Call()
	else
		_Updater_ScheduleMenuRebuildForRequest(Request)
	return true
	} finally {
		_Updater_ReleaseAsyncActionLease(ActionOwner)
	}
}


; The AI-off exe of a release travels with its full exe. It is optional: a
; release without it, a feed release (its twin would need a second verifying
; download in this thread) or a refused twin signature installs the full exe
; alone, and the swap retires the stale twin, which the launch's version check
; refuses anyway (AiOffVariant_ChooseExe).
; @param {Func} AllowsFn - Replaces the signature gate (tests only).
; @returns {Object} {Exe, Staged, Url, Digest, Size}; Url is "" when no twin
;     installs, and the caller names Staged in its staging folder otherwise.
_Updater_NewTwinPlan(Release, AssetName, CurrentExe, FeedOnly, Request, AllowsFn := AssetSignature_AllowsInstall) {
	TwinName := Identifiers.App.EXE_AI_OFF
	Plan := {Exe: AiOffVariant_OffExePath(CurrentExe), Staged: "", Url: "", Digest: "", Size: 0}
	if FeedOnly || AssetName != Identifiers.App.EXE
		return Plan
	Asset := _Updater_FindAsset(Release.RawJson, TwinName, Release.Tag)
	if !IsObject(Asset) {
		try LoggerInfo("Updater", "Release '{1}' has no authenticated {2}; the full exe installs alone.", Release.Tag, TwinName)
		return Plan
	}
	if !AllowsFn.Call(TwinName, Asset, Release, Request) {
		try LoggerWarn("Updater", "{1} of '{2}' was refused; the full exe installs alone.", TwinName, Release.Tag)
		return Plan
	}
	Plan.Url := Asset.Url, Plan.Digest := Asset.Digest, Plan.Size := Asset.Size
	return Plan
}

; The swap worker's named twin arguments: the twin to replace or retire, and
; the verified staged copy with its digest when one was planned.
_Updater_SwapTwinArgs(Twin) {
	if !IsObject(Twin)
		return []
	Args := ["-TwinExe", Twin.Exe]
	if Twin.Staged != ""
		Args.Push("-NewTwin", Twin.Staged, "-TwinSha256", Twin.Digest)
	return Args
}

; Starts an isolated PowerShell transaction. ShellRunner owns process polling,
; preventing a slow CDN, antivirus scan or file flush from entering AHK's hook
; dispatch loop.
_Updater_PowerShellPath() {
	return A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe"
}

; Both workers are readable bundled scripts run with -File. Antivirus sandboxes
; score an encoded command, or code decoded from the environment and compiled
; into a script block, as a malware stage; a plain script file is not.
_Updater_StagingWorkerPath() {
	global _VendorDir
	return _VendorDir . "\ergopti_updater_staging.ps1"
}

_Updater_SwapWorkerPath() {
	global _VendorDir
	return _VendorDir . "\ergopti_updater_swap.ps1"
}

; Publish the release data under unique inherited environment names and pass
; only that name prefix to the -File worker. Environment values are data, never
; PowerShell source, and unlike cmd.exe arguments they are not subject to the
; wrapper's %VAR% expansion. No script file is written on the menu thread.
; Bundled -File scripts still need a process execution policy: the default
; Windows client policy (Restricted) refuses every script file. RemoteSigned
; runs them, as the bundle is extracted by this exe and carries no
; Mark-of-the-Web, and the swap script is written by the staging worker.
_Updater_BuildStagingTransport(WorkerPath, SwapSourcePath, AssetUrl, ExpectedSha256, NewExe,
	SwapScriptPath, CurrentExe,
	MinimumSize, TimeoutMs, DownloadModulePath := "", DeadlineMs := 0, StartedTick := 0,
	ProxyPolicyPath := "", UpdaterDefaultsPath := "", AuthenticatedSize := 0, Twin := 0) {
	global _UpdaterStagingTransportCounter, UPDATER_STAGING_ENV_MAX_CHARS
	if (Type(WorkerPath) != "String" or WorkerPath == "")
		throw TypeError("Staging worker path must be a non-empty String")
	if (Type(SwapSourcePath) != "String" or SwapSourcePath == "")
		throw TypeError("Swap worker path must be a non-empty String")
	_UpdaterStagingTransportCounter += 1
	Prefix := "ERGOPTI_UPDATER_" . DllCall("GetCurrentProcessId", "UInt")
		. "_" . A_TickCount . "_" . _UpdaterStagingTransportCounter
	Environment := [
		{ Name: Prefix . "_URL", Value: AssetUrl },
		{ Name: Prefix . "_DIGEST", Value: ExpectedSha256 },
		{ Name: Prefix . "_NEW_EXE", Value: NewExe },
		{ Name: Prefix . "_SWAP_PATH", Value: SwapScriptPath },
		{ Name: Prefix . "_SWAP_SOURCE", Value: SwapSourcePath },
		{ Name: Prefix . "_CURRENT", Value: CurrentExe },
		{ Name: Prefix . "_MINIMUM", Value: MinimumSize },
		{ Name: Prefix . "_TIMEOUT", Value: TimeoutMs },
		{ Name: Prefix . "_DOWNLOAD_MODULE", Value: DownloadModulePath },
		{ Name: Prefix . "_DEADLINE", Value: DeadlineMs },
		{ Name: Prefix . "_STARTED_TICK", Value: StartedTick },
		{ Name: Prefix . "_PROXY_POLICY", Value: ProxyPolicyPath },
		{ Name: Prefix . "_UPDATER_DEFAULTS", Value: UpdaterDefaultsPath },
		{ Name: Prefix . "_AUTHENTICATED_SIZE", Value: AuthenticatedSize }
	]
	if IsObject(Twin) && Twin.Staged != "" {
		Environment.Push({ Name: Prefix . "_NEW_TWIN", Value: Twin.Staged },
			{ Name: Prefix . "_TWIN_URL", Value: Twin.Url },
			{ Name: Prefix . "_TWIN_DIGEST", Value: Twin.Digest },
			{ Name: Prefix . "_TWIN_SIZE", Value: Twin.Size })
	}
	for Pair in Environment {
		if StrLen(Pair.Value) > UPDATER_STAGING_ENV_MAX_CHARS
			throw ValueError("Staging environment value exceeds the cmd.exe inheritance budget")
	}
	Args := ShellRunner_WinPsArgs("-File", WorkerPath, "-TransportPrefix", Prefix)
	for Arg in Args {
		if (InStr(Arg, "`n") or InStr(Arg, "`r"))
			throw ValueError("Staging worker arguments unexpectedly contain a newline")
	}
	Published := []
	try {
		for Pair in Environment {
			EnvSet(Pair.Name, Pair.Value)
			Published.Push(Pair.Name)
		}
	} catch {
		for Name in Published
			try EnvSet(Name, "")
		throw
	}
	return {
		Args: Args,
		Environment: Environment,
		Prefix: Prefix,
		WorkerPath: WorkerPath
	}
}

; Bind only the parent's exact owned capture through the existing private transport.
_Updater_BindCurlCaptureTransport(Transport, Capture) {
	global UPDATER_STAGING_ENV_MAX_CHARS
	if !(Capture is _UpdaterCurlCaptureLedger) || Capture.Retired || Capture.Acquiring
		|| Type(Transport) != "Object" || !Transport.HasOwnProp("Environment")
		|| !(Transport.Environment is Array) || Transport.Environment.Length == 0
		|| !Transport.HasOwnProp("Prefix")
		|| !Capture.ValidatePaths()
		throw Error("Parent-owned curl capture transport was refused.")
	if StrLen(Capture.Path) > UPDATER_STAGING_ENV_MAX_CHARS
		throw ValueError("Curl capture exceeds the private inheritance budget.")
	if !RegExMatch(Transport.Prefix, "\AERGOPTI_UPDATER_[0-9]+_[0-9]+_[0-9]+\z")
		|| Transport.Environment[1].Name != Transport.Prefix . "_URL"
		throw Error("Curl capture requires the original staging environment owner.")
	Name := Transport.Prefix . "_CURL_CAPTURE"
	for Pair in Transport.Environment
		if Pair.Name == Name
			throw Error("Curl capture transport has already been initialized.")
	Transport.Environment.Push({Name: Name, Value: Capture.Path})
	EnvSet(Name, Capture.Path)
}


_Updater_ClearStagingTransport(Transport) {
	if (Type(Transport) != "Object" or !Transport.HasOwnProp("Environment"))
		return
	for Pair in Transport.Environment
		try EnvSet(Pair.Name, "")
}

_Updater_StartStagingWorker(AssetUrl, ExpectedSha256, NewExe, SwapScriptPath, CurrentExe, Tag, StagingEpoch, Release := 0, Request := 0, InstallObserver := unset, AuthenticatedSize := 0, Twin := 0) {
	global _UpdaterDownloadWorker, UPDATER_HTTP_DOWNLOAD_RECEIVE_TIMEOUT_MS, UPDATER_MIN_EXE_SIZE_BYTES
	global _VendorDir, _SharedDir, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS, _UpdaterDownloadStartedTick
	global _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch, _UpdaterDownloadArtifacts
	StagingWorker := _Updater_StagingWorkerPath()
	SwapWorker := _Updater_SwapWorkerPath()
	Observation := IsSet(InstallObserver) ? InstallObserver
		: _Updater_ArtifactInstallObservation(_UpdaterDownloadArtifacts)
	if !_Updater_InstallObservationValid(Observation) {
		_Updater_CancelSelfUpdateTransaction("Staging launch lacked its original install observation.", false, false, StagingEpoch)
		return
	}
	FailureOwner := _Updater_NewManagedFailureOwner(Release, Request, AssetUrl,
		ExpectedSha256, StagingEpoch, Observation.Observer, Observation.Epoch)
	_OnDone := (ExitCode, Stdout, Stderr) => _Updater_PollDownloadAsync(
		ExitCode, Stdout, Stderr, SwapScriptPath, NewExe, CurrentExe, Tag,
		StagingEpoch, FailureOwner, , 0, Twin)
	Transport := 0
	Worker := 0
	Started := false
	Published := false
	StartError := ""
	Capture := 0
	try {
		if !(AuthenticatedSize is Integer) || AuthenticatedSize <= 0
			throw Error("Authenticated release byte length is required before staging allocation.")
		if AuthenticatedSize > 0 {
			Capture := _UpdaterCurlCaptureLedger()
			PreviousCritical := Critical("On")
			try {
				if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch) || !IsObject(_UpdaterDownloadArtifacts)
					throw Error("Curl capture transaction is no longer current.")
				_UpdaterDownloadArtifacts.CurlCapture := Capture
				; The authenticated length is the progress's denominator (UPD-07)
				_UpdaterDownloadArtifacts.AuthenticatedSize := AuthenticatedSize
			} finally Critical(PreviousCritical)
			SplitPath(NewExe, , &CaptureParent)
			Capture.Acquire(CaptureParent)
			if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
				throw Error("Curl capture allocation crossed transaction retirement.")
		}
		Staged := _Updater_AcquireStagingArtifacts(StagingEpoch)
		if !(Staged is _UpdaterStagedArtifactRetirement)
			throw Error("Staged artifact exclusive allocation was refused.")
		for WorkerPath in [StagingWorker, SwapWorker]
			if !FileExist(WorkerPath)
				throw Error("Bundled updater worker is missing: " . WorkerPath)
		Transport := _Updater_BuildStagingTransport(
			StagingWorker, SwapWorker, AssetUrl, ExpectedSha256, NewExe, SwapScriptPath, CurrentExe,
			UPDATER_MIN_EXE_SIZE_BYTES, UPDATER_HTTP_DOWNLOAD_RECEIVE_TIMEOUT_MS,
			_VendorDir . "\ergopti_updater_download.ps1", UPDATER_HTTP_DOWNLOAD_DEADLINE_MS,
			_UpdaterDownloadStartedTick,
			_SharedDir . "\core\network\data\proxy_policy.json",
			_SharedDir . "\updater\data\defaults.json", AuthenticatedSize, Twin)
		_Updater_BindStagedArtifactTransport(Transport, Staged)
		if IsObject(Capture)
			_Updater_BindCurlCaptureTransport(Transport, Capture)
		if _Updater_SelfUpdateEpochIsCurrent(StagingEpoch) {
			NativeAdopt := IsObject(Capture) ? ObjBindMethod(Capture, "OnNativeAdopt") : 0
			Worker := ProxyOverride_SpawnWorker(
				_Updater_PowerShellPath(), Transport.Args, _OnDone, , NativeAdopt)
			if IsObject(Capture)
				Capture.Attach(Worker)
			PreviousCritical := Critical("On")
			try {
				if (_UpdaterDownloadInProgress
					and _UpdaterSelfUpdateEpoch == StagingEpoch) {
					_UpdaterDownloadWorker := Worker
					Published := true
				}
			} finally {
				Critical(PreviousCritical)
			}
			if Published
				Started := IsObject(Worker) and Worker.start()
			else if IsObject(Worker)
				try Worker.terminate()
		}
	} catch as Err {
		StartError := Err.Message
	} finally {
		; Run/CreateProcess has already inherited the values when start() returns.
		; Clear the parent copy immediately so secrets and paths do not linger.
		_Updater_ClearStagingTransport(Transport)
	}
	if !Started {
		if IsObject(Capture)
			_Updater_RetireCurlCapture(Capture)
		PreviousCritical := Critical("On")
		try {
			if (IsObject(Worker) and IsObject(_UpdaterDownloadWorker)
				and _UpdaterDownloadWorker == Worker)
				_UpdaterDownloadWorker := 0
		} finally {
			Critical(PreviousCritical)
		}
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
			return
		if StartError != "" {
			try LoggerError("Updater", "Could not prepare or launch the isolated update staging worker: {1}.", StartError)
		} else {
			try LoggerError("Updater", "Could not launch the isolated update staging worker.")
		}
		_Updater_ReportInstallFailure("updater.install_error_download", "changelog_window.install_error_download", "Icon!", 0, Observation)
		_Updater_EndDownloadTransaction(StagingEpoch)
		return
	}
	SetTimer(_Updater_MonitorStagingWorker, UPDATER_ASYNC_POLL_MS)
	_Updater_ShowDownloadProgress(Tag, StagingEpoch)
}

; Cancels the subprocess while native Suspend is active. ShellRunner deliberately
; defers completion callbacks during Suspend, so this independent timer enforces
; the stronger invariant that no network or staging I/O remains alive while paused.
_Updater_MonitorStagingWorker(*) {
	global _UpdaterDownloadInProgress
	if !_UpdaterDownloadInProgress {
		SetTimer(_Updater_MonitorStagingWorker, 0)
		return
	}
	if !A_IsSuspended {
		_Updater_PublishDownloadProgress()
		return _Updater_EnforceDownloadDeadline()
	}
	_Updater_CancelSelfUpdateForSuspend()
}

; Hands the updater the window of its download's progress, once, at boot.
; @param Presenter {Object} Show(Tag, OnCancel) -> Boolean, Update(Percent),
;   Done(Succeeded, Message) and Close(). Its close box must not cancel: the
;   update goes on without its window (UPD-05); only OnCancel stops it.
Updater_ConfigureDownloadProgressPresenter(Presenter) {
	global _UpdaterDownloadProgressPresenter
	if IsObject(_UpdaterDownloadProgressPresenter)
		throw Error("The update download progress window was configured twice")
	for Name in ["Show", "Update", "Done", "Close"]
		if !HasMethod(Presenter, Name)
			throw TypeError("Invalid update download progress window: no " . Name)
	_UpdaterDownloadProgressPresenter := Presenter
}

; The whole percentage of an authenticated download, capped at 99 until it is
; verified; -1 when nothing is known yet.
_Updater_DownloadProgressPercent(Received, Total) {
	if !(Received is Integer) || !(Total is Integer) || Total <= 0 || Received <= 0
		return -1
	return Min(99, Floor(Received * 100 / Total))
}

; Opens the progress window of one transaction (UPD-07).
_Updater_ShowDownloadProgress(Tag, StagingEpoch) {
	global _UpdaterDownloadProgressPresenter, _UpdaterDownloadProgress
	_UpdaterDownloadProgress := {Epoch: StagingEpoch, Percent: -1, Shown: false}
	Presenter := _UpdaterDownloadProgressPresenter
	if !IsObject(Presenter) {
		try LoggerError("Updater", "No update download window is configured; {1} downloads without its progress.", Tag)
		return false
	}
	Shown := false
	try Shown := Presenter.Show(Tag, _Updater_CancelDownloadFromWindow.Bind(StagingEpoch)) == true
	catch as Err
		try LoggerError("Updater", "The update download window could not open: {1}.", Err.Message)
	if !Shown
		try LoggerInfo("Updater", "The download window is busy; {1} downloads with its progress in the tray only.", Tag)
	_UpdaterDownloadProgress.Shown := Shown
	return Shown
}

; Publishes the bytes the staging worker received, read from the parent-owned
; capture it writes (ObserveBody), as a new whole percentage only.
_Updater_PublishDownloadProgress() {
	global _UpdaterDownloadProgress, _UpdaterDownloadProgressPresenter, _UpdaterDownloadArtifacts
	global _UpdaterDownloadWorker, _UpdaterSelfUpdateEpoch
	Progress := _UpdaterDownloadProgress
	Artifacts := _UpdaterDownloadArtifacts
	if !IsObject(Progress) || !Progress.Shown || Progress.Epoch != _UpdaterSelfUpdateEpoch
		|| !IsObject(Artifacts) || !Artifacts.HasOwnProp("CurlCapture") || !Artifacts.HasOwnProp("AuthenticatedSize")
		return false
	Received := 0
	try Received := Artifacts.CurlCapture.ObserveBody(_UpdaterDownloadWorker, Artifacts.AuthenticatedSize)
	catch as Err {
		try LoggerWarn("Updater", "The update download progress could not be read: {1}.", Err.Message)
		return false
	}
	Percent := _Updater_DownloadProgressPercent(Received, Artifacts.AuthenticatedSize)
	if (Percent < 0 || Percent == Progress.Percent)
		return false
	Progress.Percent := Percent
	try _UpdaterDownloadProgressPresenter.Update(Percent)
	catch as Err
		try LoggerWarn("Updater", "The update download progress could not be shown: {1}.", Err.Message)
	return true
}

; Ends one transaction's progress: a verified download says so, any other end
; closes its window.
_Updater_FinishDownloadProgress(StagingEpoch, Verified) {
	global _UpdaterDownloadProgress, _UpdaterDownloadProgressPresenter
	Progress := _UpdaterDownloadProgress
	if !IsObject(Progress) || Progress.Epoch != StagingEpoch
		return false
	_UpdaterDownloadProgress := 0
	if !Progress.Shown
		return false
	try {
		if Verified
			_UpdaterDownloadProgressPresenter.Done(true, t("menu.about.update_installing"))
		else
			_UpdaterDownloadProgressPresenter.Close()
	} catch as Err
		try LoggerWarn("Updater", "The update download window could not be closed: {1}.", Err.Message)
	return true
}

; The window's Cancel: the only user action that stops an update download.
_Updater_CancelDownloadFromWindow(StagingEpoch) {
	if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return false
	return _Updater_CancelSelfUpdateTransaction("Update download cancelled from its window.", true, false,
		StagingEpoch, true)
}

_Updater_SelfUpdateEpochIsCurrent(StagingEpoch) {
	global _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch
	PreviousCritical := Critical("On")
	try return _UpdaterDownloadInProgress
		and _UpdaterSelfUpdateEpoch == StagingEpoch
	finally Critical(PreviousCritical)
}

_Updater_RegisterDownloadArtifacts(StagingEpoch, NewExe, SwapScriptPath, NewTwin := "") {
	global _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch
	global _UpdaterDownloadArtifacts
	PreviousCritical := Critical("On")
	try {
		if (!_UpdaterDownloadInProgress
			or _UpdaterSelfUpdateEpoch != StagingEpoch)
			return false
		Observation := _Updater_ArtifactInstallObservation(_UpdaterDownloadArtifacts)
		if !_Updater_InstallObservationValid(Observation)
			return false
		_UpdaterDownloadArtifacts := {
			NewExe: NewExe,
			SwapScript: SwapScriptPath,
			InstallObservation: Observation
		}
		if NewTwin != ""
			_UpdaterDownloadArtifacts.NewTwin := NewTwin
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

; Suspend entry is an event, not a state that a 250 ms poll may sample later.
; Take every in-process owner synchronously and invalidate queued READY callbacks
; before returning to the suspend transition. Native termination happens outside
; Critical, using each adapter/owner's exact process or Job handles.
_Updater_CancelSelfUpdateForSuspend() {
	return _Updater_CancelSelfUpdateTransaction(
		"Update transaction synchronously aborted on suspend entry.", true, true)
}

_Updater_QuiesceSelfUpdateForSuspend() {
	_Updater_CancelSelfUpdateForSuspend()
	SwapClosed := _Updater_RetrySwapCleanupDebt()
	CaptureClosed := _Updater_RetryCurlCaptureDebt()
	return SwapClosed && CaptureClosed
}

; Retirement releases admission only for the exact detached terminal owner.
; Resource cleanup stays interruptible; a successor cannot reuse its fixed paths.
_Updater_ReleaseDownloadRetirement(Owner) {
	global _UpdaterDownloadRetirement
	if !IsObject(Owner)
		return false
	PreviousCritical := Critical("On")
	try {
		if _UpdaterDownloadRetirement != Owner
			return false
		_UpdaterDownloadRetirement := 0
		return true
	} finally Critical(PreviousCritical)
}

_Updater_CancelSelfUpdateTransaction(LogMessage, RebuildMenu := true, SurfacePausedRequest := false, ExpectedEpoch := 0, ByUser := false) {
	global _UpdaterDownloadInProgress, _UpdaterDownloadWorker
	global _UpdaterDownloadRequest
	global _UpdaterDownloadArtifacts, _UpdaterDownloadStartedTick
	global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
	global _UpdaterSelfUpdateEpoch, _UpdaterDownloadRetirement
	Worker := 0
	Owner := 0
	Request := 0
	Artifacts := 0
	Observation := 0
	HadTransaction := false
	Retirement := 0
	CancelledEpoch := 0
	PreviousCritical := Critical("On")
	try {
		if IsObject(_UpdaterDownloadRetirement)
			return false
		if ExpectedEpoch && _UpdaterSelfUpdateEpoch != ExpectedEpoch
			return false
		HadTransaction := _UpdaterDownloadInProgress
			or IsObject(_UpdaterDownloadWorker) or (_UpdaterSwapOwner is Map)
			or IsObject(_UpdaterDownloadRequest)
		Worker := IsObject(_UpdaterDownloadWorker) ? _UpdaterDownloadWorker : 0
		Owner := (_UpdaterSwapOwner is Map) ? _UpdaterSwapOwner : 0
		Request := IsObject(_UpdaterDownloadRequest) ? _UpdaterDownloadRequest : 0
		Artifacts := IsObject(_UpdaterDownloadArtifacts)
			? _UpdaterDownloadArtifacts : 0
		if HadTransaction
			Observation := Owner is Map ? Owner.Get("InstallObservation", 0)
				: _Updater_ArtifactInstallObservation(Artifacts)
		if HadTransaction {
			Retirement := {Epoch: _UpdaterSelfUpdateEpoch}
			_UpdaterDownloadRetirement := Retirement
		}
		_UpdaterDownloadWorker := 0
		_UpdaterDownloadRequest := 0
		_UpdaterDownloadArtifacts := 0
		_UpdaterDownloadStartedTick := 0
		_UpdaterSwapOwner := 0
		_UpdaterExitIntent := 0
		_UpdaterExitInvocation := 0
		_Updater_RetireManagedFailure()
		_UpdaterDownloadInProgress := false
		CancelledEpoch := _UpdaterSelfUpdateEpoch
		_UpdaterSelfUpdateEpoch += 1
	} finally {
		Critical(PreviousCritical)
	}
	try {
		if IsObject(Worker)
			try Worker.terminate()
		_Updater_FinishDownloadProgress(CancelledEpoch, false)
		if (Owner is Map)
			_Updater_CloseSwapOwner(Owner, true)
		_Updater_RetireCurlCaptureArtifacts(Artifacts, true)
		SetTimer(_Updater_MonitorStagingWorker, 0)
	} finally _Updater_ReleaseDownloadRetirement(Retirement)
	; Process teardown wins before the visible terminal. RequestMayPublish queues
	; exactly one manual notice for resume; a second cancellation has no Request.
	; The install policy keeps that notice, which a manual check no longer gets (UPD-2).
	if SurfacePausedRequest and IsObject(Request)
		_Updater_RequestMayPublish(Request, true, 0, true)
	if HadTransaction {
		; A user's Cancel is no error
		if ByUser {
			try LoggerInfo("Updater", LogMessage)
		} else {
			try LoggerError("Updater", LogMessage)
		}
		if _Updater_InstallObservationValid(Observation)
			_Updater_NotifyInstallPhase("failed", "changelog_window.install_error_download", 0,
				Observation.Observer, Observation.Epoch)
		if RebuildMenu
			try TimerArmOneShotMs((*) => _Updater_RebuildMenu(), 50)
	}
	return HadTransaction
}

; Enforces one monotonic wall-clock budget for the entire hidden download
; process. This is independent from HttpWebRequest's per-operation timeouts.
_Updater_EnforceDownloadDeadline(NowTick := unset, RebuildMenu := true,
	NotifyFn := 0, CancelFn := _Updater_CancelSelfUpdateTransaction, ExpectedEpoch := 0) {
	global _UpdaterSelfUpdateEpoch, _UpdaterDownloadInProgress, _UpdaterDownloadStartedTick
	global UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
	PreviousCritical := Critical("On")
	try {
		if ExpectedEpoch && (!_UpdaterDownloadInProgress || _UpdaterSelfUpdateEpoch != ExpectedEpoch)
			return false
		if !_UpdaterDownloadInProgress || !_UpdaterDownloadStartedTick
			return false
		StartedTick := _UpdaterDownloadStartedTick
	} finally {
		Critical(PreviousCritical)
	}
	if !IsSet(NowTick)
		NowTick := A_TickCount
	if !TickExpired64(StartedTick,
		UPDATER_HTTP_DOWNLOAD_DEADLINE_MS, NowTick)
		return false
	Cancelled := ExpectedEpoch
		? CancelFn.Call("Update download exceeded its absolute wall-clock deadline.",
			RebuildMenu, false, ExpectedEpoch)
		: CancelFn.Call("Update download exceeded its absolute wall-clock deadline.",
			RebuildMenu, false)
	if !Cancelled
		return false
	_Updater_SurfaceFailure("updater.install_error_download",
		"Absolute download deadline exceeded.", NotifyFn)
	return true
}

; State-only admission ends before any completion diagnostics, UI or native handoff.
_Updater_AdmitStagingCompletion(StagingEpoch) {
	global _UpdaterDownloadWorker
	PreviousCritical := Critical("On")
	try {
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
			return false
		_UpdaterDownloadWorker := 0
		TimerSetCallback(_Updater_MonitorStagingWorker, 0)
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

; READY is a creation/verification receipt from the exact completed worker.
; A failed CreateNew collision conveys no authority over the existing paths.
_Updater_AcquireStagingArtifacts(StagingEpoch) {
	global _UpdaterDownloadArtifacts
	PreviousCritical := Critical("On")
	try {
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch) || !IsObject(_UpdaterDownloadArtifacts)
			return 0
		if _UpdaterDownloadArtifacts.HasOwnProp("StagingRetirement")
			throw Error("Staged artifact ownership has already been published.")
		Owner := _UpdaterStagedArtifactRetirement(_UpdaterDownloadArtifacts)
		_UpdaterDownloadArtifacts.StagingRetirement := Owner
	} finally Critical(PreviousCritical)
	if !Owner.AcquireExclusive() || !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return 0
	return Owner
}

_Updater_RetainVerifiedStagingArtifacts(StagingEpoch) {
	global _UpdaterDownloadArtifacts
	PreviousCritical := Critical("On")
	try {
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch) || !IsObject(_UpdaterDownloadArtifacts)
			return 0
		Artifacts := _UpdaterDownloadArtifacts
		if !Artifacts.HasOwnProp("StagingRetirement")
			return 0
		Artifacts.StagingComplete := true
		return Artifacts.StagingRetirement
	} finally Critical(PreviousCritical)
}

; Complete only the still-current staging owner's notification state. No I/O,
; diagnostics, callbacks or native handoff belong in this short RAM transaction.
_Updater_ClearNotifiedTagForStaging(StagingEpoch) {
	global UPDATER_LAST_NOTIFIED_TAG
	PreviousCritical := Critical("On")
	try {
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
			return false
		UPDATER_LAST_NOTIFIED_TAG := ""
		return true
	} finally Critical(PreviousCritical)
}

; The only staging completion callback running in AHK. The worker's READY
; token means it has already persisted and verified the executable plus the
; UTF-8 PowerShell swap worker.
_Updater_PollDownloadAsync(ExitCode, Stdout, Stderr, SwapScriptPath, NewExe, CurrentExe, Tag, StagingEpoch, FailureOwner := 0, CompletionTick := unset, DeadlineNotifyFn := 0, Twin := 0) {
	global _UpdaterDownloadWorker
	if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return
	; Completion can arrive after the deadline but before the monitor's tick.
	; Keep the exact worker/monitor until the original parent budget is admitted.
	NowTick := IsSet(CompletionTick) ? CompletionTick : A_TickCount
	if _Updater_EnforceDownloadDeadline(NowTick, true, DeadlineNotifyFn,
		_Updater_CancelSelfUpdateTransaction, StagingEpoch)
		return
	if !_Updater_AdmitStagingCompletion(StagingEpoch)
		return
	_Updater_FinishDownloadProgress(StagingEpoch, ExitCode == 0 && Stdout == "READY")
	global _UpdaterDownloadArtifacts
	Observation := FailureOwner is Map
		? {Observer: FailureOwner.Get("install_observer", 0), Epoch: FailureOwner.Get("install_observer_epoch", -1)}
		: _Updater_ArtifactInstallObservation(_UpdaterDownloadArtifacts)
	if !_Updater_InstallObservationValid(Observation) {
		_Updater_CancelSelfUpdateTransaction("Staging completion lacked its original install observation.", false, false, StagingEpoch)
		return
	}
	if ExitCode == 0 && Stdout == "READY" {
		StagingOwner := _Updater_RetainVerifiedStagingArtifacts(StagingEpoch)
		Adopted := IsObject(StagingOwner) && StagingOwner.Validate()
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
			return
		if !Adopted {
			_Updater_ReportInstallFailure("updater.install_error_download", "changelog_window.install_error_download", "Icon!", 0, Observation)
			_Updater_EndDownloadTransaction(StagingEpoch)
			return
		}
	}
	if !_Updater_RetireCurlCaptureArtifacts(_UpdaterDownloadArtifacts) {
		_Updater_ReportInstallFailure("updater.install_error_download", "changelog_window.install_error_download", "Icon!", 0, Observation)
		_Updater_EndDownloadTransaction(StagingEpoch)
		return
	}
	if A_IsSuspended {
		try LoggerWarn("Updater", "Update staging completion discarded while suspended.")
		_Updater_NotifyInstallPhase("failed", "changelog_window.install_error_download", 0,
			Observation.Observer, Observation.Epoch)
		_Updater_EndDownloadTransaction(StagingEpoch)
		return
	}
	if (ExitCode != 0 or Stdout != "READY") {
		try LoggerError("Updater", "Update staging worker failed (exit {1}); private output omitted.", ExitCode)
		Failure := _Updater_ParseStagingFailure(Stdout)
		_Updater_PublishManagedFailure(Failure, FailureOwner, StagingEpoch, Tag, Observation)
		return
	}
	try LoggerSuccess("Updater", "Update downloaded and verified for '{1}'.", Tag)
	if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return
	_Updater_NotifyInstallPhase("installing", "", 0, Observation.Observer, Observation.Epoch)
	if !_Updater_StartSwapTransaction(SwapScriptPath, NewExe, CurrentExe, Tag,
		StagingEpoch, Twin) {
		if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
			return
		_Updater_ReportInstallFailure("updater.install_error", "changelog_window.install_error_install", "Icon!", 0, Observation)
		_Updater_EndDownloadTransaction(StagingEpoch)
		return
	}
	if !_Updater_SelfUpdateEpochIsCurrent(StagingEpoch)
		return
	_Updater_NotifyInstallPhase("restarting", "", 0, Observation.Observer, Observation.Epoch)
	_Updater_ClearNotifiedTagForStaging(StagingEpoch)
}

_Updater_QuoteCreateProcessArg(Value) {
	Text := Value . ""
	Result := '"'
	BackslashCount := 0
	Loop Parse Text {
		Character := A_LoopField
		if (Character == "\") {
			BackslashCount += 1
			continue
		}
		if (Character == '"') {
			Loop BackslashCount * 2 + 1
				Result .= "\"
			Result .= '"'
			BackslashCount := 0
			continue
		}
		Loop BackslashCount
			Result .= "\"
		BackslashCount := 0
		Result .= Character
	}
	Loop BackslashCount * 2
		Result .= "\"
	return Result . '"'
}

_Updater_CreateNamedSwapEvent(Name) {
	return PLC_CreateNamedManualResetEvent(Name)
}

_Updater_QueueSwapCleanupDebt(Handle, Terminate) {
	global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupDebtCounter
	if !Handle
		return 0
	PreviousCritical := Critical("On")
	try {
		for DebtId, Record in _UpdaterSwapCleanupDebt {
			if Record["handle"] == Handle {
				Record["terminate"] := Record["terminate"] || Terminate
				return DebtId
			}
		}
		_UpdaterSwapCleanupDebtCounter += 1
		DebtId := _UpdaterSwapCleanupDebtCounter
		_UpdaterSwapCleanupDebt[DebtId] := Map(
			"handle", Handle, "terminate", Terminate,
			"running", false, "warned", false)
		return DebtId
	} finally Critical(PreviousCritical)
}

_Updater_ScheduleSwapCleanupRetry() {
	global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer
	global UPDATER_SWAP_CLEANUP_RETRY_MS
	PreviousCritical := Critical("On")
	try {
		if _UpdaterSwapCleanupDebt.Count == 0
			return true
		if HasMethod(_UpdaterSwapCleanupRetryTimer, "Call")
			return true
		RetryTimer := (*) => _Updater_RetrySwapCleanupDebt()
		_UpdaterSwapCleanupRetryTimer := RetryTimer
	} finally Critical(PreviousCritical)
	try {
		SetTimer(RetryTimer, -UPDATER_SWAP_CLEANUP_RETRY_MS)
		return true
	} catch as Err {
		PreviousCritical := Critical("On")
		try {
			if _UpdaterSwapCleanupRetryTimer == RetryTimer
				_UpdaterSwapCleanupRetryTimer := 0
		} finally Critical(PreviousCritical)
		try LoggerError("Updater",
			"Could not schedule updater swap cleanup retry: {1}.", Err.Message)
		return false
	}
}

_Updater_TrySwapCleanupRecord(Record) {
	Handle := Record["handle"]
	if Record["terminate"] {
		Terminated := PLC_TerminateProcessHandle(Handle)
		if !Terminated && PLC_WaitHandle(Handle, 0) != 0
			return false
	}
	return PLC_CloseNativeHandle(Handle)
}

_Updater_DrainSwapCleanupRecord(DebtId) {
	global _UpdaterSwapCleanupDebt
	PreviousCritical := Critical("On")
	try {
		if !_UpdaterSwapCleanupDebt.Has(DebtId)
			return true
		Record := _UpdaterSwapCleanupDebt[DebtId]
		if Record["running"]
			return false
		Record["running"] := true
	} finally Critical(PreviousCritical)
	Complete := _Updater_TrySwapCleanupRecord(Record)
	Warn := false
	PreviousCritical := Critical("On")
	try {
		if (_UpdaterSwapCleanupDebt.Has(DebtId)
				&& ObjPtr(_UpdaterSwapCleanupDebt[DebtId]) == ObjPtr(Record)) {
			if Complete {
				_UpdaterSwapCleanupDebt.Delete(DebtId)
			} else {
				Record["running"] := false
				if !Record["warned"] {
					Record["warned"] := true
					Warn := true
				}
			}
		}
	} finally Critical(PreviousCritical)
	if Warn
		try LoggerWarn("Updater",
			"Retaining updater swap handle {1} after native cleanup refusal.",
			Record["handle"])
	return Complete
}

_Updater_ReleaseSwapHandle(Handle, Terminate := false) {
	if !Handle
		return true
	DebtId := _Updater_QueueSwapCleanupDebt(Handle, Terminate)
	Complete := _Updater_DrainSwapCleanupRecord(DebtId)
	if !Complete
		_Updater_ScheduleSwapCleanupRetry()
	return Complete
}

_Updater_RetrySwapCleanupDebt() {
	global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer
	PreviousCritical := Critical("On")
	try {
		_UpdaterSwapCleanupRetryTimer := 0
		Snapshot := _UpdaterSwapCleanupDebt.Clone()
	} finally Critical(PreviousCritical)
	for DebtId, _ in Snapshot
		_Updater_DrainSwapCleanupRecord(DebtId)
	PreviousCritical := Critical("On")
	try Pending := _UpdaterSwapCleanupDebt.Count != 0
	finally Critical(PreviousCritical)
	if Pending
		_Updater_ScheduleSwapCleanupRetry()
	return !Pending
}

_Updater_CloseNativeSwapHandle(Handle) {
	return _Updater_ReleaseSwapHandle(Handle)
}

_Updater_TakeSwapHandle(Owner, Name) {
	if !(Owner is Map)
		return 0
	PreviousCritical := Critical("On")
	try {
		Handle := Owner.Get(Name, 0)
		Owner[Name] := 0
	} finally {
		Critical(PreviousCritical)
	}
	return Handle
}

_Updater_TakeSwapResumeHandles(Owner) {
	if !(Owner is Map)
		return [0, 0]
	PreviousCritical := Critical("On")
	try {
		ThreadHandle := Owner.Get("ThreadHandle", 0)
		ParentHandle := Owner.Get("ParentHandle", 0)
		Owner["ThreadHandle"] := 0
		Owner["ParentHandle"] := 0
	} finally {
		Critical(PreviousCritical)
	}
	return [ThreadHandle, ParentHandle]
}

_Updater_TakeSwapProcessHandles(Owner) {
	if !(Owner is Map)
		return [0, 0]
	PreviousCritical := Critical("On")
	try {
		ProcessHandle := Owner.Get("ProcessHandle", 0)
		ThreadHandle := Owner.Get("ThreadHandle", 0)
		ProcessInfo := Owner.Get("ProcessInfo", 0)
		; CreateProcessW may have filled the shared PROCESS_INFORMATION Buffer
		; immediately before OnExit preempted the creator. Claim those unpublished
		; values exactly once so proceeding with exit cannot orphan the child.
		if (ProcessInfo is Buffer) {
			if !ProcessHandle
				ProcessHandle := NumGet(ProcessInfo, 0, "Ptr")
			if !ThreadHandle
				ThreadHandle := NumGet(ProcessInfo, A_PtrSize, "Ptr")
			NumPut("Ptr", 0, ProcessInfo, 0)
			NumPut("Ptr", 0, ProcessInfo, A_PtrSize)
		}
		Owner["ProcessHandle"] := 0
		Owner["ThreadHandle"] := 0
		Owner["ProcessInfo"] := 0
	} finally {
		Critical(PreviousCritical)
	}
	return [ProcessHandle, ThreadHandle]
}

_Updater_CloseSwapOwner(Owner, TerminateChild := false) {
	if !(Owner is Map)
		return true
	; Take-and-zero before TerminateProcess. A stale callback may still hold the
	; same Owner Map; reading first and closing later would let that callback use
	; a closed HANDLE value after Windows had already recycled it.
	ProcessHandles := _Updater_TakeSwapProcessHandles(Owner)
	ProcessHandle := ProcessHandles[1]
	ThreadHandle := ProcessHandles[2]
	Complete := _Updater_ReleaseSwapHandle(ProcessHandle, TerminateChild)
	Released := _Updater_CloseNativeSwapHandle(ThreadHandle)
	Complete := Released && Complete
	for Name in ["ParentHandle", "ReadyHandle",
		"CommitHandle", "AckHandle", "FinalExitHandle"] {
		Handle := _Updater_TakeSwapHandle(Owner, Name)
		Released := _Updater_CloseNativeSwapHandle(Handle)
		Complete := Released && Complete
	}
	return Complete
}

_Updater_MakeSwapEventName(TransactionId, Role) {
	ProcessId := PLC_CurrentProcessId()
	if !ProcessId
		throw Error("Updater event name requires the current process identity")
	return "Local\ErgoptiUpdaterSwap_" . ProcessId
		. "_" . TransactionId . "_" . A_TickCount . "_" . Role
}

_Updater_NewSwapOwner(TransactionId) {
	return Map(
		"Id", TransactionId,
		"ProcessHandle", 0,
		"ThreadHandle", 0,
		"ParentHandle", 0,
		"ReadyHandle", 0,
		"CommitHandle", 0,
		"AckHandle", 0,
		"FinalExitHandle", 0,
		"ProcessInfo", 0,
		"ProcessId", 0,
		"Phase", "Starting",
		"PhaseStartedTick", A_TickCount,
		"FinalExitSignaled", false,
		"ExitRetryCount", 0,
		"Tag", "",
		"InstallObservation", _Updater_CaptureInstallObservation())
}

; Reserve the process-wide owner before any native child exists. OnExit can
; claim this zero-handle Starting owner while CreateProcess is in flight; the
; creator then observes the lost reservation and terminates its still-local
; suspended handles instead of orphaning an unpublished process.
_Updater_ReserveSwapOwner(TransactionId, StagingEpoch := 0) {
	global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
	global _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch, _UpdaterDownloadArtifacts
	Owner := _Updater_NewSwapOwner(TransactionId)
	PreviousCritical := Critical("On")
	try {
		if (StagingEpoch and (!_UpdaterDownloadInProgress
			or _UpdaterSelfUpdateEpoch != StagingEpoch))
			return 0
		if (_UpdaterSwapOwner is Map)
			return 0
		Owner["Epoch"] := StagingEpoch
		if StagingEpoch {
			Observation := _Updater_ArtifactInstallObservation(_UpdaterDownloadArtifacts)
			if !_Updater_InstallObservationValid(Observation)
				return 0
			Owner["InstallObservation"] := Observation
		}
		_UpdaterSwapOwner := Owner
		_UpdaterExitIntent := 0
		_UpdaterExitInvocation := 0
		return Owner
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_CloseUnpublishedSwapHandles(Handles, TerminateChild := false) {
	if !(Handles is Map)
		return true
	ProcessInfo := Handles.Get("ProcessInfo", 0)
	ProcessHandle := ProcessInfo is Buffer ? NumGet(ProcessInfo, 0, "Ptr") : 0
	ThreadHandle := ProcessInfo is Buffer ? NumGet(ProcessInfo, A_PtrSize, "Ptr") : 0
	if (ProcessInfo is Buffer) {
		NumPut("Ptr", 0, ProcessInfo, 0)
		NumPut("Ptr", 0, ProcessInfo, A_PtrSize)
	}
	Handles["ProcessInfo"] := 0
	Complete := _Updater_ReleaseSwapHandle(ProcessHandle, TerminateChild)
	Released := _Updater_CloseNativeSwapHandle(ThreadHandle)
	Complete := Released && Complete
	for Name in ["ParentHandle", "ReadyHandle",
		"CommitHandle", "AckHandle", "FinalExitHandle"] {
		Handle := Handles.Get(Name, 0)
		Handles[Name] := 0
		Released := _Updater_CloseNativeSwapHandle(Handle)
		Complete := Released && Complete
	}
	return Complete
}

; Creates the exact swapper process suspended. ParentProcessHandle is an
; ownership-transfer seam used only by behavior tests; production passes 0 and
; receives an inheritable SYNCHRONIZE handle to this exact AHK process. A
; nonzero test handle is adopted at call entry and closed even when creation
; throws, so the caller must take-and-zero its own slot before invoking us.
; Twin {Exe, Staged, Digest} names the AI-off exe the worker replaces after the
; full exe (_Updater_NewTwinPlan); 0 leaves it alone.
_Updater_CreateSuspendedSwapOwner(SwapScriptPath, NewExe, CurrentExe, TransactionId, ParentProcessHandle := 0, ReservedOwner := 0, BeforePublishFn := 0, Twin := 0) {
	global UPDATER_SWAP_CREATE_SUSPENDED, UPDATER_SWAP_CREATE_NO_WINDOW
	global UPDATER_SWAP_SYNCHRONIZE, UPDATER_SWAP_PROBATION_MS
	global UPDATER_SWAP_BOOT_READY_TIMEOUT_MS
	global UPDATER_SWAP_RESTORE_ATTEMPTS, UPDATER_SWAP_RESTORE_RETRY_MS
	global _UpdaterSwapOwner
	Owner := ReservedOwner is Map ? ReservedOwner : _Updater_NewSwapOwner(TransactionId)
	if (Owner.Get("Id", 0) != TransactionId)
		throw ValueError("Reserved swap owner does not match its transaction")
	LocalHandles := Map(
		"ParentHandle", ParentProcessHandle,
		"ReadyHandle", 0,
		"CommitHandle", 0,
		"AckHandle", 0,
		"FinalExitHandle", 0)
	try {
		for Role in ["Ready", "Commit", "Ack", "FinalExit"] {
			EventName := _Updater_MakeSwapEventName(TransactionId, Role)
			Owner[Role . "Name"] := EventName
			LocalHandles[Role . "Handle"] := _Updater_CreateNamedSwapEvent(EventName)
		}
		if !LocalHandles["ParentHandle"] {
			LocalHandles["ParentHandle"] := PLC_OpenCurrentProcessHandle(
				UPDATER_SWAP_SYNCHRONIZE)
			if !LocalHandles["ParentHandle"]
				throw Error("OpenProcess could not create the inheritable exact-parent handle")
		}

		PowerShellPath := _Updater_PowerShellPath()
		Args := ShellRunner_WinPsArgv([PowerShellPath, "-NoProfile", "-NonInteractive"],
			"-File", SwapScriptPath, Owner["ReadyName"], Owner["CommitName"],
			Owner["AckName"], Owner["FinalExitName"], LocalHandles["ParentHandle"], NewExe,
			CurrentExe, UPDATER_SWAP_PROBATION_MS, UPDATER_SWAP_BOOT_READY_TIMEOUT_MS,
			UPDATER_SWAP_RESTORE_ATTEMPTS,
			UPDATER_SWAP_RESTORE_RETRY_MS, SwapScriptPath . ".log")
		for Arg in _Updater_SwapTwinArgs(Twin)
			Args.Push(Arg)
		CommandLine := ""
		for Arg in Args
			CommandLine .= (CommandLine == "" ? "" : " ") . _Updater_QuoteCreateProcessArg(Arg)
		CommandBuffer := Buffer((StrLen(CommandLine) + 1) * 2, 0)
		StrPut(CommandLine, CommandBuffer, "UTF-16")
		StartupInfo := Buffer(A_PtrSize == 8 ? 104 : 68, 0)
		NumPut("UInt", StartupInfo.Size, StartupInfo, 0)
		ProcessInfo := Buffer((A_PtrSize * 2) + 8, 0)
		LocalHandles["ProcessInfo"] := ProcessInfo
		PreviousCritical := Critical("On")
		try {
			ReservationLive := !(ReservedOwner is Map)
				or (_UpdaterSwapOwner is Map and _UpdaterSwapOwner == Owner)
			if !ReservationLive
				throw Error("Swap reservation was canceled before CreateProcessW")
			; PROCESS_INFORMATION is shared before the call. If an OnExit thread
			; lands at the first post-DllCall message check, it can atomically take
			; and terminate the exact handles Windows just wrote into this Buffer.
			Owner["ProcessInfo"] := ProcessInfo
		} finally {
			Critical(PreviousCritical)
		}
		CreationFlags := UPDATER_SWAP_CREATE_SUSPENDED | UPDATER_SWAP_CREATE_NO_WINDOW
		PLC_CreateProcessWithInheritedHandles(PowerShellPath, CommandBuffer,
			CreationFlags, StartupInfo, ProcessInfo)
		ProcessId := NumGet(ProcessInfo, A_PtrSize * 2, "UInt")
		if HasMethod(BeforePublishFn, "Call")
			BeforePublishFn.Call(Owner, ProcessId)
		Published := false
		PreviousCritical := Critical("On")
		try {
			ReservationLive := !(ReservedOwner is Map)
				or (_UpdaterSwapOwner is Map and _UpdaterSwapOwner == Owner)
			ProcessInfoOwned := Owner.Get("ProcessInfo", 0) == ProcessInfo
			if ReservationLive {
				if !ProcessInfoOwned
					throw Error("Swap PROCESS_INFORMATION ownership was lost before publication")
				Owner["ProcessHandle"] := NumGet(ProcessInfo, 0, "Ptr")
				Owner["ThreadHandle"] := NumGet(ProcessInfo, A_PtrSize, "Ptr")
				NumPut("Ptr", 0, ProcessInfo, 0)
				NumPut("Ptr", 0, ProcessInfo, A_PtrSize)
				Owner["ProcessInfo"] := 0
				for Name in ["ParentHandle", "ReadyHandle",
					"CommitHandle", "AckHandle", "FinalExitHandle"] {
					Owner[Name] := LocalHandles[Name]
					LocalHandles[Name] := 0
				}
				Owner["ProcessId"] := ProcessId
				Owner["Phase"] := "AwaitReady"
				Owner["PhaseStartedTick"] := A_TickCount
				Published := true
			}
		} finally {
			Critical(PreviousCritical)
		}
		if !Published
			throw Error("Swap reservation was canceled while CreateProcessW was in flight")
		return Owner
	} catch {
		_Updater_CloseUnpublishedSwapHandles(LocalHandles, true)
		_Updater_CloseSwapOwner(Owner, true)
		throw
	}
}

_Updater_ResumeSwapOwner(Owner) {
	global UPDATER_SWAP_RESUME_FAILED
	ResumeHandles := _Updater_TakeSwapResumeHandles(Owner)
	ThreadHandle := ResumeHandles[1]
	ParentHandle := ResumeHandles[2]
	if !ThreadHandle {
		_Updater_CloseNativeSwapHandle(ParentHandle)
		return false
	}
	ResumeResult := UPDATER_SWAP_RESUME_FAILED
	ResumeError := ""
	ResumeWin32Error := 0
	try {
		ResumeOutcome := PLC_ResumeThreadHandle(ThreadHandle)
		ResumeResult := ResumeOutcome["Value"]
		ResumeWin32Error := ResumeOutcome["Error"]
		ResumeError := ResumeOutcome["Exception"]
	} catch as Err {
		ResumeError := Err.Message
	} finally {
		_Updater_CloseNativeSwapHandle(ThreadHandle)
		_Updater_CloseNativeSwapHandle(ParentHandle)
	}
	if (ResumeError != "") {
		try LoggerError("Updater", "ResumeThread threw for swap worker transaction {1}: {2}.", Owner.Get("Id", 0), ResumeError)
		return false
	}
	if (ResumeResult == UPDATER_SWAP_RESUME_FAILED) {
		try LoggerError("Updater", "ResumeThread failed for swap worker transaction {1} (Win32 {2}).", Owner.Get("Id", 0), ResumeWin32Error)
		return false
	}
	return true
}

_Updater_CurrentSwapOwner(TransactionId := 0) {
	global _UpdaterSwapOwner
	PreviousCritical := Critical("On")
	try {
		Owner := _UpdaterSwapOwner
		if !(Owner is Map)
			return 0
		if (TransactionId and Owner.Get("Id", 0) != TransactionId)
			return 0
		return Owner
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_ClaimSwapOwner(TransactionId := 0) {
	global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
	PreviousCritical := Critical("On")
	try {
		Owner := _UpdaterSwapOwner
		if !(Owner is Map)
			return 0
		if (TransactionId and Owner.Get("Id", 0) != TransactionId)
			return 0
		_UpdaterSwapOwner := 0
		if (_UpdaterExitIntent is Map
			and _UpdaterExitIntent.Get("TransactionId", 0) == Owner.Get("Id", 0))
			_UpdaterExitIntent := 0
		if (_UpdaterExitInvocation is Map
			and _UpdaterExitInvocation.Get("TransactionId", 0) == Owner.Get("Id", 0))
			_UpdaterExitInvocation := 0
		return Owner
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_WaitHandleState(Handle) {
	global UPDATER_SWAP_WAIT_OBJECT_0, UPDATER_SWAP_WAIT_TIMEOUT
	global UPDATER_SWAP_WAIT_FAILED
	if !Handle
		return -1
	WaitResult := PLC_WaitHandle(Handle, 0)
	if (WaitResult == UPDATER_SWAP_WAIT_OBJECT_0)
		return 1
	if (WaitResult == UPDATER_SWAP_WAIT_TIMEOUT)
		return 0
	if (WaitResult == UPDATER_SWAP_WAIT_FAILED)
		return -1
	return -1
}

_Updater_SetSwapEvent(Handle) {
	return PLC_SetEventHandle(Handle)
}

; Shared HANDLE slots may be claimed and closed by OnExit. Keep each zero-time
; probe/signal inside the same short Critical span as its Map read so a stale
; callback can never issue a Win32 call on a closed and recycled value.
_Updater_WaitSwapOwnerHandleState(Owner, Name) {
	if !(Owner is Map)
		return -1
	PreviousCritical := Critical("On")
	try {
		return _Updater_WaitHandleState(Owner.Get(Name, 0))
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_SetSwapOwnerEvent(Owner, Name) {
	if !(Owner is Map)
		return false
	PreviousCritical := Critical("On")
	try {
		return _Updater_SetSwapEvent(Owner.Get(Name, 0))
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_ArmSwapHandshakePoll(TransactionId) {
	global UPDATER_SWAP_HANDSHAKE_POLL_MS
	TimerArmOneShotMs(() => _Updater_PollSwapHandshake(TransactionId),
		UPDATER_SWAP_HANDSHAKE_POLL_MS)
}

_Updater_StartSwapTransaction(SwapScriptPath, NewExe, CurrentExe, Tag, StagingEpoch, Twin := 0) {
	global _UpdaterSwapTransactionCounter
	TransactionId := ++_UpdaterSwapTransactionCounter
	Owner := _Updater_ReserveSwapOwner(TransactionId, StagingEpoch)
	if !(Owner is Map) {
		try LoggerError("Updater", "Could not reserve current-epoch ownership for swap transaction {1}.", TransactionId)
		return false
	}
	try {
		_Updater_CreateSuspendedSwapOwner(
			SwapScriptPath, NewExe, CurrentExe, TransactionId, 0, Owner, 0, Twin)
		Owner["Tag"] := Tag
	} catch as Err {
		Claimed := _Updater_ClaimSwapOwner(TransactionId)
		if (Claimed is Map)
			_Updater_CloseSwapOwner(Claimed, true)
		try LoggerError("Updater", "Could not create the suspended swap worker: {1}.", Err.Message)
		return false
	}
	if !_Updater_ResumeSwapOwner(Owner) {
		Claimed := _Updater_ClaimSwapOwner(TransactionId)
		if (Claimed is Map)
			_Updater_CloseSwapOwner(Claimed, true)
		try LoggerError("Updater", "Suspended swap worker could not be resumed; update remains staged and the driver stays alive.")
		return false
	}
	try LoggerInfo("Updater", "Swap worker transaction {1} launched; awaiting readiness acknowledgement.", TransactionId)
	_Updater_ArmSwapHandshakePoll(TransactionId)
	return true
}

_Updater_FailSwapTransaction(TransactionId, Message, ShowUi := true) {
	Owner := _Updater_ClaimSwapOwner(TransactionId)
	if !(Owner is Map)
		return
	StagingEpoch := Owner.Get("Epoch", 0)
	Observation := Owner.Get("InstallObservation", 0)
	_Updater_CloseSwapOwner(Owner, true)
	try LoggerError("Updater", "Swap transaction {1} aborted: {2}.", TransactionId, Message)
	if ShowUi {
		try _Updater_ReportInstallFailure("updater.install_error", "changelog_window.install_error_install", "Icon!", 0, Observation)
	} else {
		TimerArmOneShotMs(_Updater_ShowDeferredSwapFailureNotice, 1)
	}
	_Updater_EndDownloadTransaction(StagingEpoch)
}

; OnExit must return before user-visible UI or a recovery Reload can run. A
; named timer coalesces the failure notice and guarantees that a post-teardown
; reload happens only after the user has seen the updater failure.
_Updater_ShowDeferredSwapFailureNotice(*) {
	; A failure balloon is not an update offer: a click on it must not open the
	; update prompt.
	NotifyFn := (*) => (_Updater_ReleaseBalloon(), NotifierSend(t("updater.install_error"),
		Map("title", t("updater.title_update"), "level", "error")))
	ArmRetryFn := (DelayMs) => TimerArmOneShotMs(
		_Updater_ShowDeferredSwapFailureNotice, DelayMs)
	if _Updater_AttemptLifecycleRecovery(NotifyFn, ArmRetryFn,
		ReloadPreservingSuspend)
		return
	try Ui_MsgBox(t("updater.install_error"), t("updater.window_title"), "Icon!")
}

; A launched Reload returns at once and destroys this process only when its
; successor asks it to close, so the retry is armed only for a refusal: at once
; when no successor was launched, or from the refusal callback when OnExit later
; refused it. Arming before every attempt launched one more /restart successor
; per backoff tick while the first was still loading. Pending remains the sole
; recovery owner until the process ends. There is deliberately no in-place
; "success" state: KL_BeginShutdown and watcher teardown are terminal in this
; process.
_Updater_AttemptLifecycleRecovery(NotifyFn, ArmRetryFn, ReloadFn) {
	global _UpdaterLifecycleRecoveryPending, _UpdaterLifecycleRecoveryNoticeShown
	global _UpdaterLifecycleRecoveryNoticeRequested
	global _UpdaterLifecycleRecoveryAttemptCount
	global UPDATER_SWAP_RECOVERY_RETRY_BASE_MS, UPDATER_SWAP_RECOVERY_RETRY_MAX_MS
	if !(HasMethod(NotifyFn, "Call") and HasMethod(ArmRetryFn, "Call")
		and HasMethod(ReloadFn, "Call"))
		throw TypeError("Updater lifecycle recovery requires callable seams")
	ShowRecoveryNotice := false
	RetryDelayMs := 0
	PreviousCritical := Critical("On")
	try {
		if !_UpdaterLifecycleRecoveryPending
			return false
		if (_UpdaterLifecycleRecoveryNoticeRequested
			and !_UpdaterLifecycleRecoveryNoticeShown) {
			_UpdaterLifecycleRecoveryNoticeShown := true
			ShowRecoveryNotice := true
		}
		_UpdaterLifecycleRecoveryAttemptCount += 1
		RetryDelayMs := Min(
			UPDATER_SWAP_RECOVERY_RETRY_BASE_MS
				* _UpdaterLifecycleRecoveryAttemptCount,
			UPDATER_SWAP_RECOVERY_RETRY_MAX_MS)
	} finally {
		Critical(PreviousCritical)
	}
	if ShowRecoveryNotice
		try NotifyFn.Call()
	ArmRetry := _Updater_ArmLifecycleRecoveryRetry.Bind(ArmRetryFn, RetryDelayMs)
	Launched := false
	try Launched := ReloadFn.Call(0, 0, ArmRetry)
	catch as Err
		try LoggerError("Updater", "Lifecycle recovery Reload failed after swap cancellation: {1}.", Err.Message)
	if !((Launched is Integer) && Launched == 1)
		ArmRetry.Call()
	return true
}

_Updater_ArmLifecycleRecoveryRetry(ArmRetryFn, RetryDelayMs, *) {
	try ArmRetryFn.Call(RetryDelayMs)
	catch as Err
		try LoggerError("Updater", "Lifecycle recovery retry could not be armed: {1}.", Err.Message)
}

_Updater_ScheduleLifecycleRecoveryReload(ShowUpdaterFailureNotice := false) {
	global _UpdaterLifecycleRecoveryPending, _UpdaterLifecycleRecoveryNoticeShown
	global _UpdaterLifecycleRecoveryNoticeRequested
	global _UpdaterLifecycleRecoveryAttemptCount
	PreviousCritical := Critical("On")
	try {
		if !_UpdaterLifecycleRecoveryPending {
			_UpdaterLifecycleRecoveryNoticeShown := false
			_UpdaterLifecycleRecoveryNoticeRequested := false
			_UpdaterLifecycleRecoveryAttemptCount := 0
		}
		if ShowUpdaterFailureNotice
			_UpdaterLifecycleRecoveryNoticeRequested := true
		_UpdaterLifecycleRecoveryPending := true
	} finally {
		Critical(PreviousCritical)
	}
	TimerArmOneShotMs(_Updater_ShowDeferredSwapFailureNotice, 1)
}

_Updater_SetSwapPhase(TransactionId, Phase) {
	global _UpdaterSwapOwner
	PreviousCritical := Critical("On")
	try {
		if !(_UpdaterSwapOwner is Map)
			return false
		if (_UpdaterSwapOwner.Get("Id", 0) != TransactionId)
			return false
		_UpdaterSwapOwner["Phase"] := Phase
		_UpdaterSwapOwner["PhaseStartedTick"] := A_TickCount
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_PublishExitIntent(TransactionId, Owner) {
	global _UpdaterSwapOwner, _UpdaterExitIntent
	PreviousCritical := Critical("On")
	try {
		if !(_UpdaterSwapOwner is Map)
			return false
		if (_UpdaterSwapOwner != Owner
			or _UpdaterSwapOwner.Get("Id", 0) != TransactionId)
			return false
		if (_UpdaterExitIntent is Map)
			return _UpdaterExitIntent.Get("TransactionId", 0) == TransactionId
		_UpdaterExitIntent := Map("TransactionId", TransactionId, "Owner", Owner)
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_PollSwapHandshake(TransactionId, NowTick := unset,
	WaitFn := _Updater_WaitSwapOwnerHandleState,
	FailFn := _Updater_FailSwapTransaction, ArmFn := _Updater_ArmSwapHandshakePoll,
	SetEventFn := _Updater_SetSwapOwnerEvent) {
	global UPDATER_SWAP_READY_TIMEOUT_MS, UPDATER_SWAP_ACK_TIMEOUT_MS
	Owner := _Updater_CurrentSwapOwner(TransactionId)
	if !(Owner is Map)
		return
	if A_IsSuspended {
		FailFn.Call(TransactionId,
			"the driver was suspended before the swap handshake completed")
		return
	}
	ProcessState := WaitFn.Call(Owner, "ProcessHandle")
	if (ProcessState != 0) {
		FailFn.Call(TransactionId,
			ProcessState == 1 ? "the swap worker exited before ownership transfer"
				: "the exact swap-worker process handle could not be queried")
		return
	}
	Phase := Owner.Get("Phase", "")
	if (Phase == "AwaitReady") {
		ReadyState := WaitFn.Call(Owner, "ReadyHandle")
		if (ReadyState < 0) {
			FailFn.Call(TransactionId, "the Ready event could not be queried")
			return
		}
		if (ReadyState == 0) {
			PhaseStartedTick := Owner.Get("PhaseStartedTick", A_TickCount)
			if TickExpired64(PhaseStartedTick,
				UPDATER_SWAP_READY_TIMEOUT_MS, NowTick?) {
				FailFn.Call(TransactionId, "the Ready event timed out")
				return
			}
			ArmFn.Call(TransactionId)
			return
		}
		if !SetEventFn.Call(Owner, "CommitHandle") {
			FailFn.Call(TransactionId, "the Commit event could not be signaled")
			return
		}
		if !_Updater_SetSwapPhase(TransactionId, "AwaitAck")
			return
		ArmFn.Call(TransactionId)
		return
	}
	if (Phase != "AwaitAck") {
		FailFn.Call(TransactionId, "the swap handshake entered an invalid phase")
		return
	}
	AckState := WaitFn.Call(Owner, "AckHandle")
	if (AckState < 0) {
		FailFn.Call(TransactionId, "the Ack event could not be queried")
		return
	}
	if (AckState == 0) {
		PhaseStartedTick := Owner.Get("PhaseStartedTick", A_TickCount)
		if TickExpired64(PhaseStartedTick,
			UPDATER_SWAP_ACK_TIMEOUT_MS, NowTick?) {
			FailFn.Call(TransactionId, "the Ack event timed out")
			return
		}
		ArmFn.Call(TransactionId)
		return
	}
	; Ack is only authority to request shutdown while the exact child remains
	; alive. The OnExit handler performs the same check again immediately before
	; publishing FinalExit and once more before ownership transfer.
	if (WaitFn.Call(Owner, "ProcessHandle") != 0) {
		FailFn.Call(TransactionId, "the swap worker died after Ack")
		return
	}
	if !_Updater_PublishExitIntent(TransactionId, Owner) {
		FailFn.Call(TransactionId, "the updater exit intent could not be published atomically")
		return
	}
	try LoggerInfo("Updater", "Swap worker transaction {1} acknowledged commit; requesting guarded shutdown.", TransactionId)
	TimerArmOneShotMs(() => _Updater_RequestExitForIntent(TransactionId), 1)
}

_Updater_IntentOwner(TransactionId := 0) {
	global _UpdaterSwapOwner, _UpdaterExitIntent
	PreviousCritical := Critical("On")
	try {
		if !(_UpdaterExitIntent is Map) or !(_UpdaterSwapOwner is Map)
			return 0
		IntentId := _UpdaterExitIntent.Get("TransactionId", 0)
		if (TransactionId and IntentId != TransactionId)
			return 0
		if (_UpdaterSwapOwner.Get("Id", 0) != IntentId
			or _UpdaterExitIntent.Get("Owner", 0) != _UpdaterSwapOwner)
			return 0
		return _UpdaterSwapOwner
	} finally {
		Critical(PreviousCritical)
	}
}

; ExitIntent means the acknowledged child is eligible to request shutdown. It
; is intentionally NOT authority for an arbitrary concurrent Quit/Reload. The
; transient invocation exists only inside the Critical sequence that calls
; ExitApp synchronously; an OnExit refusal returns through finally and clears
; it before any delayed retry can coexist with an ordinary user exit.
_Updater_PublishExitInvocation(TransactionId, Owner) {
	global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
	PreviousCritical := Critical("On")
	try {
		if !(Owner is Map) or !(_UpdaterSwapOwner is Map)
			or !(_UpdaterExitIntent is Map)
			return false
		if (_UpdaterSwapOwner != Owner
			or _UpdaterSwapOwner.Get("Id", 0) != TransactionId
			or _UpdaterExitIntent.Get("TransactionId", 0) != TransactionId
			or _UpdaterExitIntent.Get("Owner", 0) != Owner)
			return false
		if (_UpdaterExitInvocation is Map)
			return false
		_UpdaterExitInvocation := Map(
			"TransactionId", TransactionId, "Owner", Owner)
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_ClearExitInvocation(TransactionId, Owner) {
	global _UpdaterExitInvocation
	PreviousCritical := Critical("On")
	try {
		if (_UpdaterExitInvocation is Map
			and _UpdaterExitInvocation.Get("TransactionId", 0) == TransactionId
			and _UpdaterExitInvocation.Get("Owner", 0) == Owner)
			_UpdaterExitInvocation := 0
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_ExitInvocationOwner(TransactionId := 0) {
	global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
	PreviousCritical := Critical("On")
	try {
		if !(_UpdaterExitInvocation is Map)
			or !(_UpdaterExitIntent is Map) or !(_UpdaterSwapOwner is Map)
			return 0
		InvocationId := _UpdaterExitInvocation.Get("TransactionId", 0)
		if (TransactionId and InvocationId != TransactionId)
			return 0
		if (_UpdaterExitIntent.Get("TransactionId", 0) != InvocationId
			or _UpdaterSwapOwner.Get("Id", 0) != InvocationId
			or _UpdaterExitInvocation.Get("Owner", 0) != _UpdaterSwapOwner
			or _UpdaterExitIntent.Get("Owner", 0) != _UpdaterSwapOwner)
			return 0
		return _UpdaterSwapOwner
	} finally {
		Critical(PreviousCritical)
	}
}

; Pure authorization seam for the three independent Ack-to-exit boundaries.
; SuspendedOverride exists so tests can reproduce a Pause landing between the
; initial exit request and OnExit without suspending the test runner itself.
_Updater_ExitIntentStillAuthorized(Owner, SuspendedOverride := unset) {
	if !(Owner is Map)
		return false
	PreviousCritical := Critical("On")
	try {
		SuspendedNow := IsSet(SuspendedOverride) ? SuspendedOverride : A_IsSuspended
		if SuspendedNow
			return false
		return _Updater_WaitHandleState(Owner.Get("ProcessHandle", 0)) == 0
	} finally {
		Critical(PreviousCritical)
	}
}

_Updater_RequestExitForIntent(TransactionId) {
	Owner := _Updater_IntentOwner(TransactionId)
	if !(Owner is Map)
		return
	if !_Updater_ExitIntentStillAuthorized(Owner) {
		_Updater_FailSwapTransaction(TransactionId,
			"suspend state or exact-child liveness revoked guarded shutdown")
		return
	}
	; Prevent a buffered menu/hotkey thread from landing after publication but
	; before ExitApp. OnExit itself starts as a fresh, non-interruptible thread,
	; so this Critical span ends at the synchronous exit call and never covers
	; shutdown I/O.
	PreviousCritical := Critical("On")
	InvocationPublished := false
	try {
		InvocationPublished := _Updater_PublishExitInvocation(TransactionId, Owner)
		if InvocationPublished {
			LifecycleNoteExitRequester("the updater's swap")
			ExitApp(0)
		}
	} finally {
		_Updater_ClearExitInvocation(TransactionId, Owner)
		Critical(PreviousCritical)
	}
	if !InvocationPublished
		_Updater_FailSwapTransaction(TransactionId,
			"the guarded updater ExitApp invocation could not be published")
}

; Called only from Ergopti_OnShutdown after every refusal gate has accepted the
; exit. Destructive teardown has already started, so the caller must cancel the
; transaction and schedule a recovery Reload if this authorization fails.
_Updater_SignalFinalExitForIntent() {
	Owner := _Updater_ExitInvocationOwner()
	if !(Owner is Map)
		return true
	TransactionId := Owner.Get("Id", 0)
	Authorized := false
	Signaled := false
	StatePublishError := ""
	PreviousCritical := Critical("On")
	try {
		Current := _Updater_ExitInvocationOwner(TransactionId)
		if (Current is Map and Current == Owner
			and _Updater_ExitIntentStillAuthorized(Current)) {
			Authorized := true
			Signaled := Current.Get("FinalExitSignaled", false)
				or _Updater_SetSwapEvent(Current.Get("FinalExitHandle", 0))
			if Signaled {
				try Current["FinalExitSignaled"] := true
				catch as Err
					StatePublishError := Err.Message
			}
		}
	} finally {
		Critical(PreviousCritical)
	}
	if (StatePublishError != "")
		try LoggerWarn("Updater", "FinalExit event was signaled, but its idempotence marker could not be published for transaction {1}: {2}.", TransactionId, StatePublishError)
	if (Authorized and Signaled)
		return true
	_Updater_FailSwapTransaction(TransactionId,
		Authorized ? "the FinalExit event could not be signaled"
			: "suspend state or exact-child liveness revoked FinalExit authorization",
		false)
	return false
}

_Updater_DeferExitIntentRetry() {
	global UPDATER_SWAP_EXIT_RETRY_MS, UPDATER_SWAP_MAX_EXIT_RETRIES
	Owner := _Updater_ExitInvocationOwner()
	if !(Owner is Map)
		return
	TransactionId := Owner.Get("Id", 0)
	PreviousCritical := Critical("On")
	try {
		Current := _Updater_IntentOwner(TransactionId)
		if !(Current is Map)
			return
		Current["ExitRetryCount"] := Current.Get("ExitRetryCount", 0) + 1
		RetryCount := Current["ExitRetryCount"]
	} finally {
		Critical(PreviousCritical)
	}
	if (RetryCount > UPDATER_SWAP_MAX_EXIT_RETRIES) {
		TimerArmOneShotMs(() => _Updater_ExhaustExitIntentRetry(TransactionId), 1)
		return
	}
	TimerArmOneShotMs(() => _Updater_RequestExitForIntent(TransactionId),
		UPDATER_SWAP_EXIT_RETRY_MS)
}

_Updater_ExhaustExitIntentRetry(TransactionId) {
	_Updater_FailSwapTransaction(TransactionId,
		"shutdown refusal gates did not clear inside the bounded retry budget", false)
}

; The final hotstring gate runs after KL_BeginShutdown and watcher teardown.
; Unlike the pre-teardown TapHold gate, it cannot safely leave this process live
; for a bounded retry. Cancel the updater child immediately, surface the failure,
; and reload only after OnExit has returned.
_Updater_CancelExitIntentAfterLifecycleTeardown(Message) {
	Owner := _Updater_IntentOwner()
	if !(Owner is Map)
		return false
	TransactionId := Owner.Get("Id", 0)
	_Updater_FailSwapTransaction(TransactionId, Message, false)
	_Updater_ScheduleLifecycleRecoveryReload(true)
	return true
}

; Called immediately after the final shutdown refusal gate. Once this returns
; true, every remaining OnExit action is best-effort: the exact live child owns
; the authorized transaction and _Updater_AbortStagingOnExit can no longer kill
; it accidentally.
_Updater_TransferExitIntentAfterShutdownGates() {
	global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
	global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts
	global _UpdaterDownloadStartedTick
	Owner := _Updater_ExitInvocationOwner()
	if !(Owner is Map)
		return true
	TransactionId := Owner.Get("Id", 0)
	Transferred := false
	PreviousCritical := Critical("On")
	try {
		Current := _Updater_ExitInvocationOwner(TransactionId)
		if (Current is Map and Current == Owner
			and _Updater_ExitIntentStillAuthorized(Current)) {
			_UpdaterSwapOwner := 0
			_UpdaterExitIntent := 0
			_UpdaterExitInvocation := 0
			_UpdaterDownloadInProgress := false
			_UpdaterDownloadArtifacts := 0
			_UpdaterDownloadStartedTick := 0
			Transferred := true
		}
	} finally {
		Critical(PreviousCritical)
	}
	if !Transferred {
		_Updater_FailSwapTransaction(TransactionId,
			"suspend state, ownership, or exact-child liveness revoked final transfer",
			false)
		return false
	}
	_Updater_CloseSwapOwner(Owner, false)
	try LoggerInfo("Updater", "Swap transaction {1} transferred to the acknowledged child after all shutdown gates.", TransactionId)
	return true
}

; The download guard spans HTTP polling, response persistence, integrity checks,
; swap-script creation, and the successful replacement hand-off. Releasing it
; merely because WaitForResponse completed admits a second updater transaction
; while both callbacks still target the same staging filenames.
_Updater_EndDownloadTransaction(StagingEpoch := 0) {
	global _UpdaterDownloadInProgress, _UpdaterDownloadRequest, _UpdaterSelfUpdateEpoch
	global _UpdaterDownloadArtifacts, _UpdaterDownloadStartedTick, _UpdaterDownloadRetirement
	Artifacts := 0
	Retirement := 0
	PreviousCritical := Critical("On")
	try {
		if IsObject(_UpdaterDownloadRetirement)
			return false
		if (StagingEpoch and _UpdaterSelfUpdateEpoch != StagingEpoch)
			return false
		Retirement := {Epoch: _UpdaterSelfUpdateEpoch}
		_UpdaterDownloadRetirement := Retirement
		Artifacts := _UpdaterDownloadArtifacts
		_UpdaterDownloadInProgress := false
		_UpdaterDownloadRequest := 0
		_UpdaterDownloadArtifacts := 0
		_UpdaterDownloadStartedTick := 0
	} finally {
		Critical(PreviousCritical)
	}
	try {
		DiscardStaging := IsObject(Artifacts) && Artifacts.HasOwnProp("StagingRetirement")
		_Updater_RetireCurlCaptureArtifacts(Artifacts, DiscardStaging)
		try SetTimer((*) => _Updater_RebuildMenu(), -TimingsGet("adapters", "updater_callback_defer_ms"))
	} finally _Updater_ReleaseDownloadRetirement(Retirement)
	return true
}
