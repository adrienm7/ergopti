; updater/engine/core.ahk

; ==============================================================================
; MODULE: Updater / Config + Version + Release Fetch
; DESCRIPTION:
; Updater constants, channel and check-interval config, semantic-version parsing and comparison, GitHub Releases API URLs, and the (sync + async) latest-release / releases-list fetch and JSON parsing.
;
; Split out of updater/updater.ahk (the module split); see updater/updater.ahk for the module
; overview. Functions and globals are hoisted, so load order across the
; updater/*.ahk files is irrelevant.
; ==============================================================================



; =====================================
; ===== 1.1) Constants & Defaults =====
; =====================================

global UPDATER_GH_OWNER  := "adrienm7"
global UPDATER_GH_REPO   := "ergopti"
; The registry's most stable channel until Updater_LoadChannel() resolves the
; subscribed one at boot.
global UPDATER_CHANNEL   := UpdateChannels_Ids()[1]
global UPDATER_INI_KEY   := "channel"
global UPDATER_INI_SECTION := "updater"

; Locale key of the About version row for each build kind, and of the text
; shown for a commit that cannot be determined (Updater_VersionRowLabel). The
; AHK port of _shared/updater/engine/version_label.lua; both are pinned to
; _shared/updater/data/version_label_vectors.json.
global UPDATER_VERSION_ROW_KEYS := Map(
	"release", "menu.about.version_release",
	"local",   "menu.about.version_local",
	"unknown", "menu.about.version_unknown")
global UPDATER_UNKNOWN_COMMIT_KEY := "menu.about.commit_unknown"

; Every channel reads the same release list and keeps its own latest release
; through the shared registry (_Updater_SelectChannelRelease). GitHub's
; /releases/latest ignores prereleases and answers 404 while no stable release
; exists, which callers reported as an unreachable network. Mirrors
; update_check.releases_url in _shared/updater/data/defaults.json (pinned
; by tools/test/test-updater-constants-single-source.cjs).
global UPDATER_RELEASES_API_URL_TEMPLATE := "https://" . Identifiers.Hosts.GITHUB_API . "/repos/{owner}/{repo}/releases?per_page=100"
; The public releases Atom feed, read when api.github.com gives no list: a
; check-only answer, because the feed names no asset and no digest.
global UPDATER_GITHUB_WEB_ROOT := "https://" . Identifiers.Hosts.GITHUB . "/"
global UPDATER_RELEASES_FEED_URL_TEMPLATE := UPDATER_GITHUB_WEB_ROOT . "{owner}/{repo}/releases.atom"

; Returned instead of a release when the list holds none of the requested
; channel: distinct from "" (network or HTTP failure), which callers report
; as unreachable.
global UPDATER_NO_CHANNEL_RELEASE := "[]"

; Background update-check interval. 0 means "never" (disabled). The default and
; the presets are the shared ones (_shared/updater/data/defaults.json, read
; through updater/engine/schedule.ahk); a saved value outside them snaps to
; the nearest preset. Honoured by ``Updater_StartBackgroundChecks``.
global UPDATER_INI_INTERVAL_KEY    := ConfigLeaf.CHECK_INTERVAL_SECONDS
global UPDATER_DEFAULT_INTERVAL    := UpdateSchedule_Timing()["default_check_interval_sec"]
global UPDATER_CHECK_INTERVAL      := UPDATER_DEFAULT_INTERVAL

; WinHttp timeout budget (ms) for the synchronous GitHub Releases / asset calls.
; EVERY phase must be finite: WinHttp treats 0 as "infinite", so a stalled DNS
; resolve (a connecting VPN, a captive portal, a dead resolver) blocks the
; synchronous call — and therefore the AHK main thread, and therefore ALL
; keyboard remapping — until the network recovers. The resolve phase used to be
; passed as 0 here, which is exactly how the background check could freeze the
; driver a few seconds after startup. Bounding every phase turns a permanent
; freeze into a brief, self-healing hiccup on a flaky network.
global UPDATER_HTTP_RESOLVE_TIMEOUT_MS := 5000     ; DNS resolution
global UPDATER_HTTP_CONNECT_TIMEOUT_MS := 15000    ; TCP connect
global UPDATER_HTTP_SEND_TIMEOUT_MS    := 30000    ; request send
global UPDATER_HTTP_RECEIVE_TIMEOUT_MS := 30000    ; response receive
; The download phase streams a multi-MB binary asset, so it needs a far larger receive
; budget than the tiny JSON API calls above. Reusing the 30 s API value made the
; WinHttpRequest receive timeout abort the transfer at 30 s on slow/metered links,
; defeating the 600 s SetTimer poll ceiling (updater-download-receive-timeout).
; Both bounds come from archive_transfer of the shared updater defaults, which
; macOS and Linux read too (generated as UpdateArchiveTransferData()).
global UPDATER_HTTP_DOWNLOAD_RECEIVE_TIMEOUT_MS := UpdateArchiveTransferData()["archive_idle_timeout_ms"]
; Absolute wall-clock owner for the complete download transaction. Per-read
; timeouts do not stop a peer that sends one byte before every read deadline.
global UPDATER_HTTP_DOWNLOAD_DEADLINE_MS := UpdateArchiveTransferData()["archive_phase_timeout_ms"]

; Floor for the downloaded exe size (512 KB). A real ErgoptiPlus binary is
; several MB; anything below this is certainly a partial download or a CDN
; error page and must not be swapped in as the production exe.
global UPDATER_MIN_EXE_SIZE_BYTES := 524288

; In-flight async background-check requests, keyed by an incrementing id. Each
; value owns transport, callback, polling and the exact operation lease that
; linearizes cancellation against every yielding WinHTTP effect.
; The background poller dispatches through here so its network round-trip runs
; in WinHTTP async mode and is harvested by a poll timer — the synchronous call
; that used to block (and freeze) the main thread near startup is gone for the
; unprompted path. See _Updater_FetchLatestJsonAsync / _Updater_PollAsync.
global _UpdaterAsyncRequests := Map()
global _UpdaterAsyncCounter  := 0
global _UpdaterActiveSendLeaseCount := 0
global _UpdaterActiveAsyncTerminalDeliveryCount := 0
global _UpdaterAsyncAdmissionBoundary := 0
global _UpdaterAsyncActionLeases := Map()
global _UpdaterAsyncActionLeaseCounter := 0
global _UpdaterChannelReloadTransition := 0
global _UpdaterChannelReloadCounter := 0
global UPDATER_CHANNEL_RELOAD_POLL_MS := 25
global UPDATER_CHANNEL_RELOAD_QUIESCE_TIMEOUT_MS := 10000

; Immutable provenance carried by every asynchronous updater request. Manual
; work born while paused is refused at the entry point; work born running is
; invalidated by the first later suspend boundary.
global UPDATER_REQUEST_ORIGIN_BACKGROUND := "background"
global UPDATER_REQUEST_ORIGIN_MANUAL     := "manual"
global UPDATER_REQUEST_POLICY_ALLOW      := "allow"
global UPDATER_REQUEST_POLICY_DROP       := "drop"
global UPDATER_REQUEST_POLICY_NOTIFY     := "notify"
global UPDATER_CANCEL_REASON_SUSPEND     := "suspend"
global UPDATER_CANCEL_REASON_CHANNEL_SWITCH := "channel switch"
global UPDATER_ASYNC_TERMINAL_CANCELLED  := "cancelled"
global _UpdaterPauseGeneration          := 0
global _UpdaterBackgroundGeneration     := 0
global _UpdaterChannelEpoch             := 1
global _UpdaterRequestCounter           := 0
global _UpdaterPendingManualPauseNoticeCount := 0
global _UpdaterPendingManualPauseNoticeIds := Map()
global _UpdaterMenuRebuildPending       := false

; Cadence + safety cap for polling an async background check to completion. The
; poll only asks "ready yet?" (WaitForResponse(0), 0 = do not wait), so a slack
; interval is fine — freshness does not matter for a silent check. The max-polls
; cap is derived from the timeout budget so a wedged request can never leave a
; poll timer running forever.
global UPDATER_ASYNC_POLL_MS   := 250
global UPDATER_ASYNC_MAX_POLLS := Ceil((UPDATER_HTTP_RESOLVE_TIMEOUT_MS + UPDATER_HTTP_CONNECT_TIMEOUT_MS + UPDATER_HTTP_SEND_TIMEOUT_MS + UPDATER_HTTP_RECEIVE_TIMEOUT_MS) / UPDATER_ASYNC_POLL_MS) + 20

; Last release tag we already surfaced a notification for, so we don't keep
; nagging the user every interval tick about the same available update. Reset
; only when the user installs (or explicitly dismisses) the offer.
global UPDATER_LAST_NOTIFIED_TAG   := ""
global _UpdaterPendingReleaseNotification := 0

; Latest release record cached from the most recent successful background check.
; Used by the "Show update" tray entry so clicking the notification or the menu
; row does not have to re-hit the GitHub API. Cleared after a successful install.
global UPDATER_LATEST_RELEASE      := unset

; Background timer handle so ``Updater_SetCheckInterval`` can stop the previous
; timer before scheduling a new one with the freshly chosen cadence.
global _UpdaterBackgroundFn        := unset
global _UpdaterBackgroundOwner     := 0
global _UpdaterBackgroundOwnerCounter := 0
global UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS := 2

; Per-channel GitHub API cache for conditional GET (If-None-Match). A 304
; response does not count against the anonymous 60 req/h rate limit, which
; makes short intervals like 1m viable for background polling.
global _UpdaterFetchCache          := Map()

; On-disk copy of the complete release list and its ETag, so the first request
; after a restart revalidates with If-None-Match and a 304 costs no API quota
; (#95). The folder override is a test seam; "" means the user's Local AppData.
; The load result is memoised, so the ETag compared before a rewrite is the one
; on disk (or the last one saved).
global UPDATER_LIST_CACHE_MAGIC     := "ergopti-release-list-v1"
global UPDATER_LIST_CACHE_FILE      := "release_list.cache"
global _UpdaterListCacheDir         := ""
global _UpdaterListDiskLoaded       := false
global _UpdaterListDiskEntry        := 0

; AHK v2 loosely equates the String "0" with false. Native and injected
; effect seams therefore acknowledge success only with a non-zero Integer.
_Updater_ResultSucceeded(Result) {
	return Type(Result) == "Integer" and Result != 0
}

; Transport payloads are Strings. Keep the valid JSON String "0" distinct
; from the empty String and from non-String failure sentinels.
_Updater_JsonPayloadIsFailure(Json) {
	return !(Json is String) or Json == ""
}

_Updater_JsonPayloadIsUsable(Json) {
	return Json is String and Json != ""
}

; Shared visible failure terminal for updater effects. Notification itself is
; typed so a false, String-zero, or throwing notifier is observable upstream.
_Updater_SurfaceFailure(MessageKey, LogMessage, NotifyFn := 0,
	Level := "error") {
	try LoggerError("Updater", LogMessage)
	try {
		; A failure balloon is not an update offer: a click on it must not open
		; the update prompt.
		_Updater_ReleaseBalloon()
		Message := t(MessageKey)
		Options := Map("title", t("updater.title_update"), "level", Level)
		Result := IsObject(NotifyFn)
			? NotifyFn.Call(Message, Options)
			: NotifierSend(Message, Options)
		if !_Updater_ResultSucceeded(Result) {
			try LoggerError("Updater", "Updater failure notification returned an unsuccessful result for key '{1}'.", MessageKey)
			return false
		}
		return true
	} catch as Err {
		try LoggerError("Updater", "Could not surface updater failure '{1}': {2}.", MessageKey, Err.Message)
		return false
	}
}


; One exact channel transition closes HTTP admission across yielding persistence,
; cancellation callbacks and deferred Reload. Opaque identity prevents stale
; cleanup from reopening a successor transition.
_Updater_BeginAsyncAdmissionBoundary(Reason) {
	global _UpdaterAsyncAdmissionBoundary, _UpdaterAsyncActionLeases
	if !(Reason is String) or Reason == ""
		throw ValueError("Updater admission boundary requires a reason")
	Owner := { Reason: Reason }
	PreviousCritical := A_IsCritical
	Published := false
	Critical("On")
	try {
		if (!IsObject(_UpdaterAsyncAdmissionBoundary)
			and _UpdaterAsyncActionLeases.Count == 0) {
			_UpdaterAsyncAdmissionBoundary := Owner
			Published := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Published ? Owner : 0
}

_Updater_EndAsyncAdmissionBoundary(Owner) {
	global _UpdaterAsyncAdmissionBoundary
	if !IsObject(Owner)
		return false
	PreviousCritical := A_IsCritical
	Released := false
	Critical("On")
	try {
		if (IsObject(_UpdaterAsyncAdmissionBoundary)
			and ObjPtr(_UpdaterAsyncAdmissionBoundary) == ObjPtr(Owner)) {
			_UpdaterAsyncAdmissionBoundary := 0
			Released := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Released
}

_Updater_AsyncAdmissionBoundaryReason() {
	global _UpdaterAsyncAdmissionBoundary
	PreviousCritical := A_IsCritical
	Reason := ""
	Critical("On")
	try {
		if (IsObject(_UpdaterAsyncAdmissionBoundary)
			and _UpdaterAsyncAdmissionBoundary.HasOwnProp("Reason")
			and _UpdaterAsyncAdmissionBoundary.Reason is String)
			Reason := _UpdaterAsyncAdmissionBoundary.Reason
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Reason
}

_Updater_AsyncAdmissionBoundaryActive() {
	return _Updater_AsyncAdmissionBoundaryReason() != ""
}

_Updater_AsyncAdmissionBoundaryOwned(Owner) {
	global _UpdaterAsyncAdmissionBoundary
	if !IsObject(Owner)
		return false
	PreviousCritical := A_IsCritical
	Critical("On")
	try return IsObject(_UpdaterAsyncAdmissionBoundary)
		and ObjPtr(_UpdaterAsyncAdmissionBoundary) == ObjPtr(Owner)
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
}

_Updater_NotifyAsyncAdmissionRefusal(Action, Reason, NotifyFn := 0) {
	if !(Action is String) or Action == ""
		Action := "updater action"
	if !(Reason is String) or Reason == ""
		Reason := "channel transition"
	try LoggerWarn("Updater", "{1} refused while async admission is closed ({2}).", Action, Reason)
	try {
		Message := t("updater.channel_transition_busy")
		Options := Map("title", t("updater.title_update"), "level", "warning")
		Result := IsObject(NotifyFn)
			? NotifyFn.Call(Message, Options)
			: NotifierSend(Message, Options)
		if !_Updater_ResultSucceeded(Result)
			try LoggerError("Updater", "Channel-transition refusal notification returned an unsuccessful result.")
	} catch as Err {
		try LoggerError("Updater", "Could not surface channel-transition refusal: {1}.", Err.Message)
	}
	return false
}

; Non-HTTP updater actions can yield in TOML, GUI and staging code just like
; WinHTTP callbacks. An exact action lease makes those effects mutually
; exclusive with channel replacement in the same Critical domain.
_Updater_AcquireAsyncActionLease(Action, NotifyFn := 0) {
	global _UpdaterAsyncAdmissionBoundary, _UpdaterAsyncActionLeases
	global _UpdaterAsyncActionLeaseCounter
	if !(Action is String) or Action == ""
		throw ValueError("Updater action lease requires an action name")
	Owner := 0
	Reason := ""
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if IsObject(_UpdaterAsyncAdmissionBoundary) {
			Reason := _UpdaterAsyncAdmissionBoundary.HasOwnProp("Reason")
				and _UpdaterAsyncAdmissionBoundary.Reason is String
				? _UpdaterAsyncAdmissionBoundary.Reason : "channel transition"
		} else if _UpdaterAsyncActionLeases.Count > 0 {
			for _Id, Incumbent in _UpdaterAsyncActionLeases {
				Reason := (Type(Incumbent) == "Object"
					and Incumbent.HasOwnProp("Action")
					and Incumbent.Action is String)
					? Incumbent.Action : "updater action"
				break
			}
		} else {
			_UpdaterAsyncActionLeaseCounter += 1
			Owner := { Id: _UpdaterAsyncActionLeaseCounter, Action: Action }
			_UpdaterAsyncActionLeases[Owner.Id] := Owner
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !IsObject(Owner)
		_Updater_NotifyAsyncAdmissionRefusal(Action, Reason, NotifyFn)
	return Owner
}

_Updater_ReleaseAsyncActionLease(Owner) {
	global _UpdaterAsyncActionLeases
	if (Type(Owner) != "Object" or !Owner.HasOwnProp("Id"))
		return false
	Released := false
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (_UpdaterAsyncActionLeases.Has(Owner.Id)
			and ObjPtr(_UpdaterAsyncActionLeases[Owner.Id]) == ObjPtr(Owner)) {
			_UpdaterAsyncActionLeases.Delete(Owner.Id)
			Released := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Released
}

_Updater_AsyncActionLeaseOwned(Owner) {
	global _UpdaterAsyncActionLeases
	if (Type(Owner) != "Object" or !Owner.HasOwnProp("Id"))
		return false
	PreviousCritical := A_IsCritical
	Critical("On")
	try return _UpdaterAsyncActionLeases.Has(Owner.Id)
		and ObjPtr(_UpdaterAsyncActionLeases[Owner.Id]) == ObjPtr(Owner)
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
}

_Updater_HandoffAdmissionToActionLease(BoundaryOwner, Action) {
	global _UpdaterAsyncAdmissionBoundary, _UpdaterAsyncActionLeases
	global _UpdaterAsyncActionLeaseCounter
	if !IsObject(BoundaryOwner) or !(Action is String) or Action == ""
		return 0
	Owner := 0
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (IsObject(_UpdaterAsyncAdmissionBoundary)
			and ObjPtr(_UpdaterAsyncAdmissionBoundary) == ObjPtr(BoundaryOwner)) {
			_UpdaterAsyncActionLeaseCounter += 1
			Owner := { Id: _UpdaterAsyncActionLeaseCounter, Action: Action }
			_UpdaterAsyncActionLeases[Owner.Id] := Owner
			_UpdaterAsyncAdmissionBoundary := 0
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Owner
}

_Updater_AsyncTerminalDeliveryActive() {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	PreviousCritical := A_IsCritical
	Critical("On")
	try return _UpdaterActiveAsyncTerminalDeliveryCount > 0
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
}

_Updater_BeginAsyncTerminalDelivery() {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	PreviousCritical := A_IsCritical
	Critical("On")
	try _UpdaterActiveAsyncTerminalDeliveryCount += 1
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
	return true
}

_Updater_EndAsyncTerminalDelivery() {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	PreviousCritical := A_IsCritical
	Critical("On")
	try _UpdaterActiveAsyncTerminalDeliveryCount := Max(
		0, _UpdaterActiveAsyncTerminalDeliveryCount - 1)
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
	_Updater_ScheduleDeferredChannelReloadIfReady()
	return true
}

_Updater_ClaimAsyncTerminalRecord(Record) {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	if !(Record is Map)
		return false
	PreviousCritical := A_IsCritical
	Claimed := false
	Critical("On")
	try {
		if !Record.Get("terminal_claimed", false) {
			Record["terminal_claimed"] := true
			_UpdaterActiveAsyncTerminalDeliveryCount += 1
			Claimed := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Claimed
}

_Updater_EndAsyncTerminalRecord(Record) {
	global _UpdaterActiveAsyncTerminalDeliveryCount
	if !(Record is Map)
		return false
	PreviousCritical := A_IsCritical
	Ended := false
	Critical("On")
	try {
		if Record.Get("terminal_claimed", false) {
			Record["terminal_claimed"] := false
			_UpdaterActiveAsyncTerminalDeliveryCount := Max(
				0, _UpdaterActiveAsyncTerminalDeliveryCount - 1)
			Ended := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if Ended
		_Updater_ScheduleDeferredChannelReloadIfReady()
	return Ended
}

_Updater_InvokeAsyncOnJson(OnJson, Json, Request, Terminal := 0, Context := "async request", TerminalRecord := 0) {
	UsesRecord := TerminalRecord is Map
	if UsesRecord
		_Updater_ClaimAsyncTerminalRecord(TerminalRecord)
	else
		_Updater_BeginAsyncTerminalDelivery()
	try {
		if !IsObject(OnJson) {
			try LoggerError("Updater", "Async terminal callback was not callable during {1}.", Context)
			return false
		}
		OnJson.Call(Json, Request, Terminal)
		return true
	} catch as Err {
		try LoggerError("Updater", "OnJson callback threw during {1}: {2}.", Context, Err.Message)
		return false
	} finally {
		if UsesRecord
			_Updater_EndAsyncTerminalRecord(TerminalRecord)
		else
			_Updater_EndAsyncTerminalDelivery()
	}
}

_Updater_ChannelReloadTransitionActive() {
	global _UpdaterChannelReloadTransition
	PreviousCritical := A_IsCritical
	Critical("On")
	try return IsObject(_UpdaterChannelReloadTransition)
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
}

_Updater_ChannelReloadQuiescent() {
	global _UpdaterAsyncRequests, _UpdaterActiveSendLeaseCount
	global _UpdaterActiveAsyncTerminalDeliveryCount
	PreviousCritical := A_IsCritical
	Critical("On")
	try return _UpdaterAsyncRequests.Count == 0
		and _UpdaterActiveSendLeaseCount == 0
		and _UpdaterActiveAsyncTerminalDeliveryCount == 0
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
}

; A launched reload owns ConfigBundle until OnExit; RefusedFn hands it back.
_Updater_DefaultChannelReload(ConfigBundle, RefusedFn) {
	return ReloadPreservingSuspend(0, ConfigBundle, RefusedFn)
}

_Updater_DefaultChannelReloadSchedule(Continuation, DelayMs) {
	SetTimer(Continuation, -DelayMs)
	return true
}

_Updater_DefaultChannelRecoverySchedule(Continuation, DelayMs) {
	SetTimer(Continuation, -Abs(DelayMs))
	return true
}

; Keeps the public updater writer seam stable while routing persistence through
; the strict batch gateways. Tests and embedders historically receive
; (Value, Path, Section, Key); the gateway receives (Path, Updates).
_Updater_InvokeLegacyConfigWriter(WriteFn, Path, Updates) {
	if !HasMethod(WriteFn, "Call") || !(Updates is Array)
		|| Updates.Length != 1
		return false
	Update := Updates[1]
	if !(Update is Object) || !Update.HasOwnProp("Section")
		|| !Update.HasOwnProp("Key") || !Update.HasOwnProp("Value")
		return false
	return WriteFn.Call(Update.Value, Path, Update.Section, Update.Key)
}

; Channel changes share Reload's complete lifecycle bundle because config.toml
; is not the only durable authority Reload may have to reconcile. The bundle's
; process-wide admission flag also blocks every sibling configuration store.
_Updater_AcquireChannelConfigBundle() {
	global ConfigurationFile
	Bundle := 0
	try Bundle := ConfigWriteAcquireLifecycleBundle()
	catch as Err {
		try LoggerError("Updater", "Could not acquire the channel-transition configuration bundle: {1}.", Err.Message)
		return false
	}
	if !(Bundle is Object)
		return false
	if !(_ConfigWriteLeaseSelectOwner(Bundle, ConfigurationFile) is Object) {
		_ConfigWriteTerminalRelease(Bundle)
		return false
	}
	if !_Updater_ChannelConfigBundleReceipt(Bundle, "register") {
		_ConfigWriteTerminalRelease(Bundle)
		return false
	}
	return Bundle
}

; Retains at most one exact bundle graph. A successful release remains a local
; late-callback acknowledgment only until another genuinely current bundle is
; registered. No caller receives the mutable receipt, and it never substitutes
; for native issuer authority or READY.
_Updater_ChannelConfigBundleReceipt(Bundle, Operation := "inspect", RetentionOwner := 0) {
	static Receipt := 0
	global ConfigurationFile
	if !(Bundle is Object) || !(Operation is String)
		return false
	if Operation !== "inspect" && Operation !== "retained"
		&& Operation !== "register" && Operation !== "retain" && Operation !== "release"
		return false
	if Operation == "retain" && !(RetentionOwner is Object)
		return false
	PreviousCritical := Critical("On")
	try {
		ExactReceipt := (Receipt is Object) && Receipt.Bundle == Bundle
		if Operation == "inspect"
			return ExactReceipt
		if Operation == "retained"
			return ExactReceipt && Receipt.Retained
		if Operation == "release" && ExactReceipt && Receipt.Released
			return true
		; A copied bundle can pass an old token-based selector. Exact public
		; identity plus the native selector are both required for registration;
		; the closed issuer additionally checks its private issued receipt.
		State := _ConfigWriteLeaseState()
		if !(State.terminal is Object) || State.terminal != Bundle
			|| !(_ConfigWriteLeaseSelectOwner(Bundle,
				ConfigurationFile) is Object)
			return false
		if ExactReceipt {
			if Receipt.Released
				return false
		} else {
			; Genuine current admission retires the old local graph. It does not
			; manufacture a successful updater release for that predecessor.
			Receipt := { Bundle: Bundle, Retained: false, Released: false }
		}
		if Operation == "register"
			return true
		if Operation == "retain" {
			Receipt.Retained := true
			RetentionOwner.ConfigBundle := Bundle
			return true
		}
		Released := _ConfigWriteTerminalRelease(Bundle)
		if Released {
			Receipt.Retained := false
			Receipt.Released := true
		}
		return Released
	} finally Critical(PreviousCritical)
}

_Updater_ChannelConfigBundleRetained(Bundle) {
	return _Updater_ChannelConfigBundleReceipt(Bundle, "retained")
}

_Updater_RetainChannelConfigBundle(Bundle, RetentionOwner) {
	return _Updater_ChannelConfigBundleReceipt(Bundle, "retain", RetentionOwner)
}

_Updater_ReleaseChannelConfigBundle(Bundle) {
	return _Updater_ChannelConfigBundleReceipt(Bundle, "release")
}

_Updater_RestorePrecommitCadence(FailureMessage := "", FailureErr := 0,
	ScheduleFn := 0, StartFn := 0, PreclaimedOwner := 0) {
	if (IsObject(PreclaimedOwner)
		and !_Updater_AsyncActionLeaseOwned(PreclaimedOwner))
		return false
	try return _Updater_ResultSucceeded(IsObject(StartFn)
		? StartFn.Call() : Updater_StartBackgroundChecks())
	catch as Err {
		try LoggerError("Updater", "Could not restore pre-commit background cadence: {1}.", Err.Message)
		return false
	}
}

_Updater_FinishChannelRecovery(ActionOwner, RebuildFn := 0, *) {
	global _UpdaterAsyncActionLeases
	if !IsObject(ActionOwner)
		return false
	PreviousCritical := A_IsCritical
	Claimed := false
	Critical("On")
	try {
		if (ActionOwner.HasOwnProp("Id")
			and _UpdaterAsyncActionLeases.Has(ActionOwner.Id)
			and ObjPtr(_UpdaterAsyncActionLeases[ActionOwner.Id])
				== ObjPtr(ActionOwner)
			and ActionOwner.HasOwnProp("RecoveryPending")
			and ActionOwner.RecoveryPending) {
			ActionOwner.RecoveryPending := false
			Claimed := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !Claimed
		return false
	MenuOk := false
	try {
		MenuOk := _Updater_RebuildMenu(0, RebuildFn)
		if !MenuOk
			_Updater_SurfaceFailure("updater.channel_transition_failed",
				"The updater menu could not be restored after channel transition.")
		return MenuOk
	} finally {
		PreviousCritical := A_IsCritical
		Critical("On")
		try {
			ActionOwner.RecoveryCompleted := true
			ActionOwner.RecoveryResult := MenuOk
			ActionOwner.RecoveryContinuation := 0
		} finally {
			Critical(PreviousCritical ? PreviousCritical : "Off")
		}
		_Updater_ReleaseAsyncActionLease(ActionOwner)
		if ActionOwner.HasOwnProp("ConfigBundle")
			_Updater_ReleaseChannelConfigBundle(ActionOwner.ConfigBundle)
	}
}

_Updater_RecoverCommittedChannelTransition(FailureMessage := "",
	FailureErr := 0, ScheduleFn := 0, StartFn := 0,
	PreclaimedOwner := 0, RebuildFn := 0) {
	; Callers release the exact channel boundary first. A short-lived action
	; lease then excludes a successor channel transaction until cadence startup
	; has itself acknowledged a future timer; merely scheduling Start would leave
	; a retry window where another boundary can consume and lose that callback.
	if !IsObject(ScheduleFn)
		ScheduleFn := _Updater_DefaultChannelRecoverySchedule
	CallerOwnsLease := IsObject(PreclaimedOwner)
	ActionOwner := CallerOwnsLease
		? PreclaimedOwner
		: _Updater_AcquireAsyncActionLease("Channel recovery")
	if !IsObject(ActionOwner) {
		try LoggerError("Updater", "Channel-transition recovery could not acquire action admission.")
		return false
	}
	CadenceOk := false
	MenuOk := false
	try {
		try CadenceOk := _Updater_ResultSucceeded(IsObject(StartFn)
			? StartFn.Call() : Updater_StartBackgroundChecks())
		catch as Err
			try LoggerError("Updater", "Could not restore channel-transition cadence: {1}.", Err.Message)
		if !CadenceOk
			try LoggerError("Updater", "Channel-transition cadence recovery did not start.")
		ActionOwner.RecoveryPending := true
		ActionOwner.RecoveryCompleted := false
		ActionOwner.RecoveryResult := false
		ActionOwner.RecoveryRetained := false
		Continuation := _Updater_FinishChannelRecovery.Bind(
			ActionOwner, RebuildFn)
		ActionOwner.RecoveryContinuation := Continuation
		ScheduleOk := false
		try ScheduleOk := _Updater_ResultSucceeded(
			ScheduleFn.Call(Continuation, 1))
		catch as Err
			try LoggerError("Updater", "Could not schedule channel-transition menu recovery: {1}.", Err.Message)
		PreviousCritical := A_IsCritical
		Critical("On")
		try {
			if !ScheduleOk and !ActionOwner.RecoveryCompleted {
				ActionOwner.RecoveryPending := false
				ActionOwner.RecoveryContinuation := 0
			}
			if ScheduleOk and !ActionOwner.RecoveryCompleted {
				ActionOwner.RecoveryRetained := true
				MenuOk := true
			} else if ActionOwner.RecoveryCompleted {
				MenuOk := ActionOwner.RecoveryResult
			}
		} finally {
			Critical(PreviousCritical ? PreviousCritical : "Off")
		}
		if !MenuOk
			try LoggerError("Updater", "Channel-transition menu recovery was not scheduled.")
		return CadenceOk and MenuOk
	} finally {
		if (!CallerOwnsLease
			and (!ActionOwner.HasOwnProp("RecoveryRetained")
				or !ActionOwner.RecoveryRetained))
			_Updater_ReleaseAsyncActionLease(ActionOwner)
	}
}

_Updater_InvokeChannelRecovery(RecoverFn, FailureMessage, FailureErr := 0,
	BoundaryOwner := 0, ConfigBundle := 0) {
	HasBoundaryOwner := IsObject(BoundaryOwner)
	RecoveryOwner := HasBoundaryOwner
		? _Updater_HandoffAdmissionToActionLease(
			BoundaryOwner, "Channel recovery")
		: 0
	if !IsObject(RecoveryOwner) and !HasBoundaryOwner
		RecoveryOwner := _Updater_AcquireAsyncActionLease("Channel recovery")
	if !IsObject(RecoveryOwner) {
		try LoggerError("Updater", "Channel recovery could not acquire exact action ownership.")
		if IsObject(ConfigBundle)
			_Updater_ReleaseChannelConfigBundle(ConfigBundle)
		return false
	}
	if (IsObject(ConfigBundle)
		and !_Updater_RetainChannelConfigBundle(
			ConfigBundle, RecoveryOwner)) {
		try LoggerError("Updater", "Channel recovery could not retain the exact configuration bundle.")
		_Updater_ReleaseAsyncActionLease(RecoveryOwner)
		_Updater_ReleaseChannelConfigBundle(ConfigBundle)
		return false
	}
	if !IsObject(RecoverFn)
		RecoverFn := _Updater_RecoverCommittedChannelTransition
	RecoveryOk := false
	try {
		RecoveryOk := _Updater_ResultSucceeded(RecoverFn.Call(
			FailureMessage, FailureErr, 0, 0, RecoveryOwner))
	} catch as Err {
		try LoggerError("Updater", "Channel recovery callback threw: {1}.", Err.Message)
	} finally {
		if (!RecoveryOwner.HasOwnProp("RecoveryRetained")
			or !RecoveryOwner.RecoveryRetained) {
			_Updater_ReleaseAsyncActionLease(RecoveryOwner)
			if RecoveryOwner.HasOwnProp("ConfigBundle")
				_Updater_ReleaseChannelConfigBundle(
					RecoveryOwner.ConfigBundle)
		}
	}
	if !RecoveryOk
		try LoggerError("Updater", "Channel recovery callback did not complete successfully.")
	return RecoveryOk
}

_Updater_RetireDeferredChannelReload(State) {
	global _UpdaterChannelReloadTransition
	if !IsObject(State)
		return false
	PreviousCritical := A_IsCritical
	Retired := false
	Critical("On")
	try {
		if (IsObject(_UpdaterChannelReloadTransition)
			and ObjPtr(_UpdaterChannelReloadTransition) == ObjPtr(State)
			and State.Active) {
			State.Active := false
			State.Scheduled := false
			State.Continuation := 0
			_UpdaterChannelReloadTransition := 0
			Retired := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Retired
}

_Updater_FailDeferredChannelReload(State, FailureMessage, FailureErr := 0) {
	if !IsObject(State)
		return false
	PreviousCritical := A_IsCritical
	FirstFailure := false
	Critical("On")
	try {
		if !State.FailureDelivered {
			State.FailureDelivered := true
			FirstFailure := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !FirstFailure
		return false
	Detail := IsObject(FailureErr) ? FailureErr.Message : FailureMessage
	try LoggerError("Updater", "Deferred channel Reload failed: {1}.", Detail)
	try State.FailureFn.Call(FailureMessage, FailureErr)
	catch as Err
		try LoggerError("Updater", "Deferred channel Reload failure callback threw: {1}.", Err.Message)
	try _Updater_SurfaceFailure("updater.channel_transition_failed",
		"The persisted update channel could not be applied safely.",
		State.NotifyFn)
	RecoveryOk := _Updater_InvokeChannelRecovery(
		State.RecoverFn, FailureMessage, FailureErr, State.BoundaryOwner,
		State.ConfigBundle)
	if !RecoveryOk
		try LoggerError("Updater", "Deferred channel Reload recovery did not complete successfully.")
	State.RecoveryOwned := RecoveryOk
	return RecoveryOk
}

_Updater_ArmDeferredChannelReload(State) {
	global _UpdaterChannelReloadTransition, UPDATER_CHANNEL_RELOAD_POLL_MS
	if !IsObject(State)
		return false
	Continuation := 0
	Epoch := 0
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (IsObject(_UpdaterChannelReloadTransition)
			and ObjPtr(_UpdaterChannelReloadTransition) == ObjPtr(State)
			and State.Active and !State.Scheduled) {
			State.ArmEpoch += 1
			Epoch := State.ArmEpoch
			Continuation := _Updater_RunDeferredChannelReload.Bind(State, Epoch)
			State.Scheduled := true
			State.Continuation := Continuation
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !IsObject(Continuation)
		return false
	ScheduleFailed := false
	ScheduleErr := 0
	try {
		ScheduleResult := State.ScheduleFn.Call(
			Continuation, UPDATER_CHANNEL_RELOAD_POLL_MS)
		if !_Updater_ResultSucceeded(ScheduleResult)
			ScheduleFailed := true
	} catch as Err {
		ScheduleFailed := true
		ScheduleErr := Err
	}
	if !ScheduleFailed
		return true
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (State.Active and State.ArmEpoch == Epoch)
			State.Scheduled := false
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	_Updater_RetireDeferredChannelReload(State)
	_Updater_FailDeferredChannelReload(State,
		"channel Reload continuation could not be scheduled", ScheduleErr)
	return false
}

_Updater_BeginDeferredChannelReload(BoundaryOwner, ReloadFn := 0,
	ScheduleFn := 0, FailureFn := 0, RecoverFn := 0,
	StartTick := unset, TimeoutMs := unset, NotifyFn := 0,
	ConfigBundle := 0) {
	global _UpdaterAsyncAdmissionBoundary, _UpdaterChannelReloadTransition
	global _UpdaterChannelReloadCounter, UPDATER_CHANNEL_RELOAD_QUIESCE_TIMEOUT_MS
	global ConfigurationFile
	if !IsObject(BoundaryOwner)
		return 0
	if !(ConfigBundle is Object)
		return 0
	if !(_ConfigWriteLeaseSelectOwner(ConfigBundle,
			ConfigurationFile) is Object)
		return 0
	if !IsObject(ReloadFn)
		ReloadFn := _Updater_DefaultChannelReload
	if !IsObject(ScheduleFn)
		ScheduleFn := _Updater_DefaultChannelReloadSchedule
	if !IsObject(FailureFn)
		FailureFn := (*) => true
	if !IsObject(RecoverFn)
		RecoverFn := _Updater_RecoverCommittedChannelTransition
	if !IsSet(StartTick)
		StartTick := A_TickCount
	if !IsSet(TimeoutMs)
		TimeoutMs := UPDATER_CHANNEL_RELOAD_QUIESCE_TIMEOUT_MS
	if (Type(TimeoutMs) != "Integer" or TimeoutMs <= 0)
		throw ValueError("Channel Reload timeout must be a positive integer")
	State := 0
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (IsObject(_UpdaterAsyncAdmissionBoundary)
			and ObjPtr(_UpdaterAsyncAdmissionBoundary) == ObjPtr(BoundaryOwner)
			and !IsObject(_UpdaterChannelReloadTransition)) {
			_UpdaterChannelReloadCounter += 1
			CandidateState := {
				Id: _UpdaterChannelReloadCounter,
				BoundaryOwner: BoundaryOwner,
				ConfigBundle: ConfigBundle,
				ReloadFn: ReloadFn,
				ScheduleFn: ScheduleFn,
				FailureFn: FailureFn,
				RecoverFn: RecoverFn,
				NotifyFn: NotifyFn,
				StartTick: StartTick,
				TimeoutMs: TimeoutMs,
				Active: true,
				Scheduled: false,
				ArmEpoch: 0,
				Continuation: 0,
				FailureDelivered: false,
				RecoveryOwned: false
			}
			; Retention and deferred-state publication share one Critical boundary:
			; an ending async callback cannot arm or run the transition in between.
			if _Updater_RetainChannelConfigBundle(
					ConfigBundle, CandidateState) {
				State := CandidateState
				_UpdaterChannelReloadTransition := State
			}
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !IsObject(State)
		return 0
	if !_Updater_ArmDeferredChannelReload(State)
		return 0
	return State
}

_Updater_RunDeferredChannelReload(State, ArmEpoch := unset, NowTick := unset,
	FailFn := _Updater_FailDeferredChannelReload,
	ArmFn := _Updater_ArmDeferredChannelReload) {
	global _UpdaterChannelReloadTransition
	if !IsObject(State)
		return false
	if !IsSet(ArmEpoch)
		ArmEpoch := State.ArmEpoch
	PreviousCritical := A_IsCritical
	Current := false
	Critical("On")
	try {
		if (IsObject(_UpdaterChannelReloadTransition)
			and ObjPtr(_UpdaterChannelReloadTransition) == ObjPtr(State)
			and State.Active and State.Scheduled
			and State.ArmEpoch == ArmEpoch) {
			State.Scheduled := false
			Current := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !Current
		return false
	if !_Updater_ChannelReloadQuiescent() {
		StartedTick := State.StartTick
		if !IsSet(NowTick)
			NowTick := A_TickCount
		if TickExpired64(StartedTick, State.TimeoutMs, NowTick) {
			_Updater_RetireDeferredChannelReload(State)
			FailFn.Call(State,
				"channel reload quiescence timed out")
			return false
		}
		ArmFn.Call(State)
		return false
	}
	; Retire before Reload so a yielding handoff cannot rearm this exact state.
	if !_Updater_RetireDeferredChannelReload(State)
		return false
	ReloadErr := 0
	ReloadResult := false
	try ReloadResult := State.ReloadFn.Call(State.ConfigBundle,
		_Updater_OnDeferredChannelReloadRefused.Bind(State))
	catch as Err
		ReloadErr := Err
	if IsObject(ReloadErr) {
		FailFn.Call(
			State, "Reload raised an exception", ReloadErr)
		return false
	}
	if !_Updater_ResultSucceeded(ReloadResult) {
		FailFn.Call(State, "Reload returned false")
		return false
	}
	; The launched reload owns the configuration bundle until OnExit, so only
	; the admission boundary ends here. A refusal after launch returns the
	; bundle through _Updater_OnDeferredChannelReloadRefused and recovers under
	; a fresh action lease, hence the cleared boundary owner.
	BoundaryReleased := _Updater_EndAsyncAdmissionBoundary(
		State.BoundaryOwner)
	State.BoundaryOwner := 0
	if !BoundaryReleased {
		try LoggerError("Updater", "Launched channel Reload did not release its exact admission boundary.")
		return false
	}
	return true
}

; The launched channel Reload was refused, so this instance keeps running on
; the channel it had in memory while config.toml holds the new one. The bundle
; is owned again here; the ordinary failure path surfaces it and recovers.
_Updater_OnDeferredChannelReloadRefused(State, Reason := "") {
	_Updater_FailDeferredChannelReload(State,
		"Reload was refused after launch: " . Reason)
}

_Updater_ScheduleDeferredChannelReloadIfReady() {
	global _UpdaterChannelReloadTransition
	PreviousCritical := A_IsCritical
	State := 0
	Critical("On")
	try {
		if (IsObject(_UpdaterChannelReloadTransition)
			and _UpdaterChannelReloadTransition.Active
			and !_UpdaterChannelReloadTransition.Scheduled)
			State := _UpdaterChannelReloadTransition
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return IsObject(State) ? _Updater_ArmDeferredChannelReload(State) : false
}



; ====================================
; ===== 1.2) Channel persistence =====
; ====================================

; Loads the subscribed channel (via the shared INI cache).
;
; Priority order:
;   1. ``[updater] channel`` in config.toml — the user's choice from the About
;      menu or the Versions window, resolved through the shared registry, so a
;      hand-written alias ("stable") reads as its channel.
;   2. The installed build's channel (_Updater_InstalledChannel): a user who
;      downloads a dev pre-release stays on dev without flipping a setting.
; An unknown persisted value is logged and the installed channel is followed.
Updater_LoadChannel() {
	global _IniCache, UPDATER_CHANNEL, UPDATER_INI_SECTION, UPDATER_INI_KEY
	Installed := _Updater_InstalledChannel()
	UPDATER_CHANNEL := Installed
	if !IsSet(_IniCache)
		return
	Raw := IniCacheGet(_IniCache, UPDATER_INI_SECTION, UPDATER_INI_KEY)
	if (Raw == "_")
		return
	Resolved := UpdateChannels_Resolve(Raw)
	if (Resolved == "") {
		try LoggerWarn("Updater", "config.toml names an unknown update channel '{1}'; following the installed channel '{2}'.",
			Raw is String ? Raw : Type(Raw), Installed)
		return
	}
	UPDATER_CHANNEL := Resolved
}

; Persists the chosen channel, retires all old-channel producers and hands one
; exact closed-admission transaction to a quiescence-gated Reload timer.
Updater_SetChannel(Channel, Request := unset, IsSuspended := unset, NotifyFn := 0, WriteFn := 0, ReloadFn := 0, ReloadScheduleFn := 0, ReloadFailureFn := 0, ReloadRecoverFn := 0) {
	global UPDATER_CHANNEL, ConfigurationFile, UPDATER_INI_SECTION, UPDATER_INI_KEY
	global _UpdaterDownloadInProgress
	global _UpdaterBackgroundFn, _UpdaterBackgroundOwner
	global _UpdaterChannelEpoch, _UpdaterFetchCache
	global UPDATER_LATEST_RELEASE, _UpdaterPendingReleaseNotification
	global UPDATER_REQUEST_ORIGIN_MANUAL
	global UPDATER_CANCEL_REASON_CHANNEL_SWITCH
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		; Lifecycle-bundle discovery reads the stable WAL, and a successful action
		; persists config, retires producers, schedules Reload and emits feedback.
		; None of those operations may inherit a menu caller's Critical span.
		Critical("Off")
		try {
			if IsSet(Request) {
				if IsSet(IsSuspended)
					return Updater_SetChannel(Channel, Request, IsSuspended,
						NotifyFn, WriteFn, ReloadFn, ReloadScheduleFn,
						ReloadFailureFn, ReloadRecoverFn)
				return Updater_SetChannel(Channel, Request, unset,
					NotifyFn, WriteFn, ReloadFn, ReloadScheduleFn,
					ReloadFailureFn, ReloadRecoverFn)
			}
			if IsSet(IsSuspended)
				return Updater_SetChannel(Channel, unset, IsSuspended,
					NotifyFn, WriteFn, ReloadFn, ReloadScheduleFn,
					ReloadFailureFn, ReloadRecoverFn)
			return Updater_SetChannel(Channel, unset, unset,
				NotifyFn, WriteFn, ReloadFn, ReloadScheduleFn,
				ReloadFailureFn, ReloadRecoverFn)
		} finally Critical(InheritedCritical)
	}
	HasSuspendOverride := IsSet(IsSuspended)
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
	; Exact registry ids only: AHK's != compares case-insensitively, which let
	; "Main" through as a channel. Aliases are resolved where config is read.
	if !UpdateChannels_IsKnown(Channel) {
		try LoggerError("Updater", "Invalid update channel '{1}' was refused.",
			Channel is String ? Channel : Type(Channel))
		return false
	}
	; The self-update download's WinHttp request and poll-timer chain are
	; tracked only as local closures inside Updater_DownloadAndInstall /
	; _Updater_PollDownloadAsync -- never registered in the shared
	; _UpdaterAsyncRequests map that channel-switch cancellation drains. A
	; Reload here would orphan the in-flight request and the partial staging
	; file with zero log trace. Block the switch instead of racing it
	; (updater-channel-switch-download-race).
	BoundaryOwner := 0
	ConfigBundle := 0
	PreviousCritical := A_IsCritical
	DownloadActive := false
	CadenceWasRunning := false
	Critical("On")
	try {
		DownloadActive := _UpdaterDownloadInProgress
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if DownloadActive {
		try LoggerWarn("Updater", "Channel switch to '{1}' blocked: a download is currently in progress.", Channel)
		if IsObject(NotifyFn)
			_Updater_SurfaceFailure("updater.channel_switch_blocked_download",
				"An update download is already in progress.", NotifyFn)
		else
			Ui_MsgBox(t("updater.channel_switch_blocked_download"), t("updater.window_title"), "Icon!")
		return false
	}
	; Acquire machine-wide configuration admission before cadence retirement or
	; persistence. A sibling-path terminal transition must observe zero updater
	; writer, live, timer, menu and Reload effects.
	ConfigBundle := _Updater_AcquireChannelConfigBundle()
	if !(ConfigBundle is Object) {
		_Updater_SurfaceFailure("updater.settings_save_failed",
			"Channel persistence was refused because another configuration transition is in progress.",
			NotifyFn)
		return false
	}
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		; A download can acquire updater-local admission while lifecycle-bundle
		; discovery reads its journal. Recheck before closing updater admission.
		DownloadActive := _UpdaterDownloadInProgress
		if !DownloadActive {
			BoundaryOwner := _Updater_BeginAsyncAdmissionBoundary(
				UPDATER_CANCEL_REASON_CHANNEL_SWITCH)
			if IsObject(BoundaryOwner)
				CadenceWasRunning := IsSet(_UpdaterBackgroundFn)
					or IsObject(_UpdaterBackgroundOwner)
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if DownloadActive {
		_Updater_ReleaseChannelConfigBundle(ConfigBundle)
		try LoggerWarn("Updater", "Channel switch to '{1}' blocked: a download started during lifecycle admission.", Channel)
		_Updater_SurfaceFailure("updater.channel_switch_blocked_download",
			"An update download started during channel-transition admission.",
			NotifyFn)
		return false
	}
	if !IsObject(BoundaryOwner)
		try {
			return _Updater_NotifyAsyncAdmissionRefusal(
				"Channel switch", _Updater_AsyncAdmissionBoundaryReason(), NotifyFn)
		} finally {
			_Updater_ReleaseChannelConfigBundle(ConfigBundle)
		}
	TransitionOwned := false
	DurablyCommitted := false
	RestorePrecommitCadence := false
	try {
		; Retire the producer before the yielding write. A ready tick otherwise
		; observes the closed boundary, retires itself, and stays dead forever if
		; persistence later fails. The finally below restores only a cadence that
		; this exact pre-commit transaction actually displaced.
		if CadenceWasRunning {
			RestorePrecommitCadence := true
			StopOk := false
			try StopOk := _Updater_ResultSucceeded(
				Updater_StopBackgroundChecks(false))
			catch as Err
				try LoggerError("Updater", "Could not stop background cadence before channel persistence: {1}.", Err.Message)
			if !StopOk {
				_Updater_SurfaceFailure("updater.settings_save_failed",
					"Channel persistence was not attempted because the background cadence could not be retired.",
					NotifyFn)
				return false
			}
		}
		; Both TOML's normal false result and an injected/OS exception are durable
		; failures. Neither may publish the new epoch or leak closed admission.
		ConfigOwner := _ConfigWriteLeaseSelectOwner(
			ConfigBundle, ConfigurationFile)
		GatewayWriter := IsObject(WriteFn)
			? _Updater_InvokeLegacyConfigWriter.Bind(WriteFn) : 0
		Updates := [{ Section: UPDATER_INI_SECTION,
			Key: UPDATER_INI_KEY, Value: Channel }]
		Persisted := ConfigOwner is Object
			&& ConfigCommitBorrowedUpdates(ConfigOwner, ConfigurationFile,
				Updates, "the updater channel", GatewayWriter, NotifyFn)
		if !Persisted {
			try LoggerError("Updater", "Could not persist update channel '{1}'; keeping '{2}'.", Channel, UPDATER_CHANNEL)
			return false
		}

		; The durable write is the point of no return. Publish channel and monotone
		; epoch atomically, then invalidate every channel-derived cache. String
		; equality cannot revive stale main -> dev -> main work.
		PreviousCritical := A_IsCritical
		Critical("On")
		try {
			UPDATER_CHANNEL := Channel
			_UpdaterChannelEpoch += 1
			_UpdaterFetchCache := Map()
			_UpdaterPendingReleaseNotification := 0
			UPDATER_LATEST_RELEASE := unset
		} finally {
			Critical(PreviousCritical ? PreviousCritical : "Off")
		}
		DurablyCommitted := true
		RestorePrecommitCadence := false

		; Producer shutdown precedes the all-origin registry swap. Closed admission
		; prevents a ready tick or a reentrant terminal callback from publishing an
		; owner into the replacement Map that Reload would otherwise abandon.
		PostCommitErr := 0
		Transition := 0
		try {
			_Updater_CancelAsyncChecks(UPDATER_CANCEL_REASON_CHANNEL_SWITCH)
			Transition := _Updater_BeginDeferredChannelReload(
				BoundaryOwner, ReloadFn, ReloadScheduleFn,
				ReloadFailureFn, ReloadRecoverFn, , , NotifyFn,
				ConfigBundle)
		} catch as Err {
			PostCommitErr := Err
		}
		if IsObject(PostCommitErr) {
			Detail := PostCommitErr.Message
			try LoggerError("Updater", "Could not complete channel transition to '{1}': {2}.", Channel, Detail)
			_Updater_SurfaceFailure("updater.channel_transition_failed",
				"The persisted update channel could not be applied safely.", NotifyFn)
			RecoveryOk := _Updater_InvokeChannelRecovery(ReloadRecoverFn,
				"channel transition raised after commit", PostCommitErr,
				BoundaryOwner, ConfigBundle)
			if !RecoveryOk
				try LoggerError("Updater", "Committed channel-transition recovery was not owned.")
			return false
		}
		if !IsObject(Transition) {
			; Arm failure owns its own visible terminal, exact boundary release and
			; recovery. Surface here only if handoff returned false while our exact
			; boundary inexplicably remained live.
			if _Updater_AsyncAdmissionBoundaryOwned(BoundaryOwner) {
				try LoggerError("Updater", "Deferred Reload ownership was refused after switching channel to '{1}'.", Channel)
				_Updater_SurfaceFailure("updater.channel_transition_failed",
					"The persisted update channel could not be applied safely.", NotifyFn)
				RecoveryOk := _Updater_InvokeChannelRecovery(ReloadRecoverFn,
					"deferred Reload ownership was refused", 0,
					BoundaryOwner, ConfigBundle)
				if !RecoveryOk
					try LoggerError("Updater", "Refused channel-transition recovery was not owned.")
			}
			return false
		}
		TransitionOwned := true
		return true
	} finally {
		; A successful deferred owner retains the boundary until Reload or explicit
		; recovery. Every earlier exit retires only this exact owner.
		if !TransitionOwned {
			if (!DurablyCommitted and RestorePrecommitCadence) {
				PrecommitRecoverFn := IsObject(ReloadRecoverFn)
					? ReloadRecoverFn : _Updater_RestorePrecommitCadence
				RecoveryOk := _Updater_InvokeChannelRecovery(
					PrecommitRecoverFn,
					"channel transition ended before commit", 0,
					BoundaryOwner, ConfigBundle)
				if !RecoveryOk {
					try LoggerError("Updater", "Pre-commit channel cadence recovery was not owned.")
					_Updater_SurfaceFailure("updater.channel_transition_failed",
						"The previous background cadence could not be restored.",
						NotifyFn)
				}
			} else {
				_Updater_EndAsyncAdmissionBoundary(BoundaryOwner)
			}
			if (!_Updater_ChannelConfigBundleRetained(ConfigBundle))
				_Updater_ReleaseChannelConfigBundle(ConfigBundle)
		}
	}
}


; =========================================
; ===== 1.2b) Check-interval persistence ==
; =========================================

; Reads the saved background-check cadence from the INI cache. Accepts any
; non-negative integer (seconds) and snaps it to the nearest shared preset, so
; the frequency picker always ticks the cadence in force; 0 means "never". The
; shared default applies when the key is absent.
Updater_LoadCheckInterval() {
	global _IniCache, UPDATER_CHECK_INTERVAL, UPDATER_INI_SECTION
	global UPDATER_INI_INTERVAL_KEY, UPDATER_DEFAULT_INTERVAL
	if !IsSet(_IniCache) {
		UPDATER_CHECK_INTERVAL := UPDATER_DEFAULT_INTERVAL
		return
	}
	raw := IniCacheGet(_IniCache, UPDATER_INI_SECTION, UPDATER_INI_INTERVAL_KEY)
	; This interval belongs to the updater, not the feature manifest. The
	; compatibility cache erases native Boolean-vs-integer source types, so
	; use the actual bootstrap owner's typed value when that owner exists.
	Snapshot := ConfigTomlBootSnapshot(_IniCache)
	if IsObject(Snapshot) {
		for Row in Snapshot.Rows {
			if Row.Section == UPDATER_INI_SECTION && Row.Key == UPDATER_INI_INTERVAL_KEY {
				raw := Row.Typed
				break
			}
		}
	}
	if (raw == "_" or raw == "") {
		UPDATER_CHECK_INTERVAL := UPDATER_DEFAULT_INTERVAL
		return
	}
	; Only a finite whole number within the shared value schema's declaration
	; carries updater cadence intent. Coercing a quoted zero or truncating a
	; fraction would disable checks. A genuine source Boolean remains a TOML_Bool
	; above and is rejected here.
	Checked := ValueCheckValue(ValueCheckEntryFor(ConfigKey.UPDATER_CHECK_INTERVAL_SECONDS), raw)
	if !Checked["ok"] {
		try LoggerWarn("Updater", "Ignoring invalid check_interval_seconds '{1}' ({2}, {3} to {4} s) — using default ({5} s).",
			raw is Object ? Type(raw) : raw, Checked["reason"], Checked["min"], Checked["max"], UPDATER_DEFAULT_INTERVAL)
		UPDATER_CHECK_INTERVAL := UPDATER_DEFAULT_INTERVAL
		return
	}
	; IsNumber accepts magnitudes that can still overflow Integer(). Treat that
	; malformed extreme exactly like other invalid persisted values, never let it
	; abort the boot auto-execute path.
	try seconds := Integer(raw + 0)
	catch {
		try LoggerWarn("Updater", "Ignoring out-of-range check_interval_seconds '{1}' — using default ({2} s).", raw, UPDATER_DEFAULT_INTERVAL)
		UPDATER_CHECK_INTERVAL := UPDATER_DEFAULT_INTERVAL
		return
	}
	if seconds != raw {
		try LoggerWarn("Updater", "Ignoring non-integral check_interval_seconds '{1}' — using default ({2} s).", raw, UPDATER_DEFAULT_INTERVAL)
		UPDATER_CHECK_INTERVAL := UPDATER_DEFAULT_INTERVAL
		return
	}
	Snap := UpdateSchedule_SnapInterval(seconds)
	if Snap.Snapped
		try LoggerWarn("Updater", "check_interval_seconds {1} is not a frequency preset — using the nearest one, {2} s ({3}).",
			seconds, Snap.Seconds, Snap.Code)
	UPDATER_CHECK_INTERVAL := Snap.Seconds
}

; Builds the cadence transaction only after ConfigCommitBuilt owns config.toml.
; The old preference and timer owner therefore come from the same admitted
; snapshot as the durable rollback batch.
_Updater_BuildCheckIntervalPlan(Seconds, MenuScheduleFn := 0) {
	global UPDATER_CHECK_INTERVAL, UPDATER_INI_SECTION
	global UPDATER_INI_INTERVAL_KEY
	global _UpdaterBackgroundFn, _UpdaterBackgroundOwner
	PreviousCritical := Critical("On")
	try {
		OldSeconds := UPDATER_CHECK_INTERVAL
		CadenceWasRunning := IsSet(_UpdaterBackgroundFn)
			or IsObject(_UpdaterBackgroundOwner)
	} finally Critical(PreviousCritical)
	State := {
		OldSeconds: OldSeconds,
		CadenceWasRunning: CadenceWasRunning,
		NativeChanged: false,
		Finalized: false,
		Published: false
	}
	return {
		updates: [{ Section: UPDATER_INI_SECTION,
			Key: UPDATER_INI_INTERVAL_KEY, Value: Seconds }],
		rollback_updates: [{ Section: UPDATER_INI_SECTION,
			Key: UPDATER_INI_INTERVAL_KEY, Value: OldSeconds }],
		finalize: _Updater_FinalizeCheckInterval.Bind(
			State, Seconds, MenuScheduleFn),
		publish: _Updater_PublishCheckInterval.Bind(State, Seconds),
		compensate: _Updater_RestoreCheckInterval.Bind(State)
	}
}

_Updater_ScheduleCheckIntervalMenu(MenuScheduleFn := 0) {
	Callback := (*) => _Updater_RebuildMenu()
	if HasMethod(MenuScheduleFn, "Call")
		return _Updater_ResultSucceeded(
			MenuScheduleFn.Call(Callback, 50))
	try {
		SetTimer(Callback, -TimingsGet("adapters", "updater_callback_defer_ms"))
		return true
	} catch as Err {
		try LoggerError("Updater", "Could not schedule the check-interval menu rebuild: {1}.", Err.Message)
		return false
	}
}

; Applies all native effects under the same global config owner as durability.
; The new preference is provisional until PublishFn reasserts it after the
; cadence and menu handoffs in the following non-yielding Critical window.
_Updater_FinalizeCheckInterval(State, Seconds, MenuScheduleFn := 0) {
	global UPDATER_CHECK_INTERVAL
	if !(State is Object)
		return false
	State.NativeChanged := true
	StopOk := false
	try StopOk := _Updater_ResultSucceeded(
		Updater_StopBackgroundChecks())
	catch as Err
		try LoggerError("Updater", "Could not retire the previous check cadence: {1}.", Err.Message)
	if !StopOk
		return false
	PreviousCritical := Critical("On")
	try UPDATER_CHECK_INTERVAL := Seconds
	finally Critical(PreviousCritical)
	StartOk := false
	try StartOk := _Updater_ResultSucceeded(
		Updater_StartBackgroundChecks())
	catch as Err
		try LoggerError("Updater", "Could not arm the new check cadence: {1}.", Err.Message)
	if !StartOk
		return false
	if !_Updater_ScheduleCheckIntervalMenu(MenuScheduleFn)
		return false
	State.Finalized := true
	return true
}

; Compensation is idempotent because ConfigCommitBuilt also invokes it for a
; writer refusal, before finalization has touched the cadence. If finalization
; did begin, restore both the retained live preference and its exact timer mode
; before the gateway attempts the durable rollback.
_Updater_RestoreCheckInterval(State) {
	global UPDATER_CHECK_INTERVAL
	if !(State is Object)
		return false
	if !State.NativeChanged
		return true
	StopOk := false
	try StopOk := _Updater_ResultSucceeded(
		Updater_StopBackgroundChecks())
	catch as Err
		try LoggerError("Updater", "Could not retire the rejected check cadence: {1}.", Err.Message)
	PreviousCritical := Critical("On")
	try UPDATER_CHECK_INTERVAL := State.OldSeconds
	finally Critical(PreviousCritical)
	RestoreOk := StopOk
	if RestoreOk && State.CadenceWasRunning {
		try RestoreOk := _Updater_ResultSucceeded(
			Updater_StartBackgroundChecks())
		catch as Err {
			RestoreOk := false
			try LoggerError("Updater", "Could not restore the previous check cadence: {1}.", Err.Message)
		}
	}
	if RestoreOk {
		State.NativeChanged := false
		State.Finalized := false
		State.Published := false
	}
	return RestoreOk
}

_Updater_PublishCheckInterval(State, Seconds) {
	global UPDATER_CHECK_INTERVAL
	if !(State is Object) || !State.Finalized
		throw Error("Check-interval native finalization was not acknowledged")
	; Finalization has already armed the timer from this candidate. Reassert the
	; authoritative live value here so even a yielding injected scheduler cannot
	; leave a reentrant mutation published after the durable commit.
	UPDATER_CHECK_INTERVAL := Seconds
	State.Published := true
	return true
}

; Persists the chosen cadence to config.toml AND restarts the background
; poller in-process so the change takes effect without a Reload. The menu
; re-tick has to wait for the next tray rebuild — that's fine because the
; same item is what triggered this call (the user sees their click confirmed).
Updater_SetCheckInterval(Seconds, Request := unset, IsSuspended := unset, NotifyFn := 0, WriteFn := 0, MenuScheduleFn := 0) {
	global UPDATER_CHECK_INTERVAL, ConfigurationFile, UPDATER_INI_SECTION, UPDATER_INI_INTERVAL_KEY
	global UPDATER_REQUEST_ORIGIN_MANUAL
	HasSuspendOverride := IsSet(IsSuspended)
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
	; The consuming boundary checks the shared value schema's declaration. A
	; whole number written as a string ("300", from a config migration) is
	; still read as its number; any other string, a fraction (once truncated by
	; Integer()), NaN, an infinity or a value out of range is refused with a log
	; line and nothing is written.
	Candidate := (Seconds is String && RegExMatch(Seconds, "^\d+$")) ? Seconds + 0 : Seconds
	Checked := ValueCheckValue(ValueCheckEntryFor(ConfigKey.UPDATER_CHECK_INTERVAL_SECONDS), Candidate)
	if !Checked["ok"] {
		try LoggerWarn("Updater", "Ignoring invalid check interval '{1}' ({2}).",
			IsObject(Seconds) ? Type(Seconds) : Seconds, Checked["reason"])
		return false
	}
	Seconds := Integer(Checked["value"])
	ActionOwner := _Updater_AcquireAsyncActionLease(
		"Check-interval change", NotifyFn)
	if !IsObject(ActionOwner)
		return false
	try {
		GatewayWriter := IsObject(WriteFn)
			? _Updater_InvokeLegacyConfigWriter.Bind(WriteFn) : 0
		Committed := ConfigCommitBuilt(ConfigurationFile,
			"the updater check interval",
			_Updater_BuildCheckIntervalPlan.Bind(
				Seconds, MenuScheduleFn), GatewayWriter, NotifyFn)
		if Committed
			try LoggerInfo("Updater", "Background check interval set to {1} s.", Seconds)
		return Committed
	} finally {
		_Updater_ReleaseAsyncActionLease(ActionOwner)
	}
}



; ====================================
; ===== 1.3) Version helpers ==========
; ====================================

; Wrapper called from all updater SetTimer(-50) tray rebuild sites. initMenu()
; now stages child menus before publishing the replacement root; it advances the
; dispatcher epoch and prunes retired IDs at that publication point. Calling
; MenuDispatcher_Reset() here would erase registrations made during staging.
_Updater_RebuildMenu(PublishAuthorizeFn := 0, WorkerFn := 0) {
	try {
		Published := RebuildTrayMenu(PublishAuthorizeFn, WorkerFn, false)
		if !_Updater_ResultSucceeded(Published) {
			_Updater_MarkMenuRebuildPending()
			return false
		}
		return true
	} catch as Err {
		_Updater_MarkMenuRebuildPending()
		try LoggerError("Updater", "Updater menu rebuild failed: {1}.", Err.Message)
		return false
	}
}

; Returns true when running directly from the AHK source tree (not compiled).
; Detected by checking A_IsCompiled, which is 1 only for .exe builds.
; This state takes priority over any user-selected channel — update checking
; is meaningless and channel selection is hidden when running from source.
; The one answer to "installed build or source run" for every product
; decision: update, install a chosen release, and uninstall. Login startup also
; uses this owner to choose the source interpreter command or installed build.
; A_IsCompiled itself stays only where it picks how to launch this process.
Updater_IsLocalSource() {
	return !A_IsCompiled
}

; Returns the current driver version string.
; In compiled mode: BUNDLE_VERSION (stamped at build time).
; In local-source mode: the placeholder stays as-is → shown as "local".
Updater_CurrentVersion() {
	global BUNDLE_VERSION
	return Updater_DisplayVersion(BUNDLE_VERSION, Updater_IsLocalSource())
}

; The version every surface shows (About row, diagnostics, crash reports) from a
; build stamp. Semver "+build" metadata (a commit or CI run id) is dropped here,
; at the single owner: it is not part of the release's identity, it made the
; About row and the diagnostics read like a different version than the release
; page, and the commit already has its own diagnostics row.
; @param Stamp {String} BUNDLE_VERSION as stamped at build time.
; @param IsLocal {Boolean} True when running from the source tree.
; @returns {String} The version, or "local" for a source run or unstamped build.
Updater_DisplayVersion(Stamp, IsLocal) {
	if IsLocal
		return "local"
	if (Stamp == "__BUNDLE_VERSION__" or Stamp == "")
		return "local"
	Version := RegExReplace(Stamp, "\+.*$")
	return (Version == "") ? "local" : Version
}

; The About version row: « Version 0.0.0-dev.144 (c3005e0b9) » for a stamped
; release, « Version locale (c3005e0b9) » for a build that is not one. An
; unknown commit is spelled by its own key, never guessed. The placeholders are
; substituted once, left to right, so a value is never read again as one.
; @param Kind {String} "release", "local" or "unknown".
; @param Version {String} Release version; read only for a release.
; @param Commit {String} Abbreviated commit id, "" when unknown.
; @param TranslateFn {Func} Locale lookup, t() in production.
; @returns {String}
Updater_VersionRowLabel(Kind, Version, Commit, TranslateFn := t) {
	global UPDATER_VERSION_ROW_KEYS, UPDATER_UNKNOWN_COMMIT_KEY
	if !UPDATER_VERSION_ROW_KEYS.Has(Kind)
		throw ValueError("Unknown build kind: " . Kind)
	if (Kind == "release" && Version == "")
		throw ValueError("A release row needs its version")
	Values := Map(
		"version", Version,
		"commit", (Commit == "") ? TranslateFn.Call(UPDATER_UNKNOWN_COMMIT_KEY) : Commit)
	return _Updater_FillRow(TranslateFn.Call(UPDATER_VERSION_ROW_KEYS[Kind]), Values)
}

; Substitutes every {name} of a row's template in one pass, values literally.
_Updater_FillRow(Template, Values) {
	Out := ""
	Pos := 1
	while (Found := RegExMatch(Template, "\{(\w+)\}", &Token, Pos)) {
		Out .= SubStr(Template, Pos, Found - Pos) . (Values.Has(Token[1]) ? Values[Token[1]] : Token[0])
		Pos := Found + Token.Len
	}
	return Out . SubStr(Template, Pos)
}

; Adds the release a check found to the version row, so the line naming the build
; also says that it is no longer the newest. AHK port of version_label.lua
; with_pending; last_check_vectors.json pins both.
; @param Label {String} From Updater_VersionRowLabel.
; @param Tag {String} The offered release, "" for none.
; @param TranslateFn {Func} Locale lookup.
; @returns {String}
Updater_PendingVersionLabel(Label, Tag, TranslateFn := t) {
	if Tag == ""
		return Label
	return _Updater_FillRow(TranslateFn.Call("menu.about.version_pending"), Map("label", Label, "tag", Tag))
}

; The About row that says when the automatic check last ran and whether it failed.
; AHK port of last_check.lua; last_check_vectors.json pins both.
; @param Record {Map|Integer} The schedule's record, 0 when it cannot be read.
; @param LocalTimeFn {Func} fn(Epoch) -> yyyyMMddHHmm local time.
; @param TranslateFn {Func} Locale lookup.
; @returns {String}
Updater_LastCheckRowLabel(Record, LocalTimeFn := _Updater_LocalTime, TranslateFn := t) {
	At := (Record is Map) ? Record.Get("last_check_at", "") : ""
	if !(At is Number)
		return TranslateFn.Call("menu.about.last_check_never")
	Success := Record.Get("last_success_at", "")
	Key := (Success is Number && Success >= At) ? "menu.about.last_check" : "menu.about.last_check_failed"
	Stamp := LocalTimeFn.Call(At)
	Shown := _Updater_FillRow(TranslateFn.Call("menu.about.date_time"), Map(
		"year", SubStr(Stamp, 1, 4), "month", SubStr(Stamp, 5, 2), "day", SubStr(Stamp, 7, 2),
		"hour", SubStr(Stamp, 9, 2), "minute", SubStr(Stamp, 11, 2)))
	return _Updater_FillRow(TranslateFn.Call(Key), Map("date", Shown))
}

; An epoch time on this PC's clock, as yyyyMMddHHmmss.
_Updater_LocalTime(Epoch) {
	Stamp := DateAdd("19700101000000", Epoch, "Seconds")
	Utc := Buffer(16, 0)
	for Index, Part in [SubStr(Stamp, 1, 4), SubStr(Stamp, 5, 2), 0, SubStr(Stamp, 7, 2), SubStr(Stamp, 9, 2),
			SubStr(Stamp, 11, 2), SubStr(Stamp, 13, 2)]
		NumPut("UShort", Integer(Part), Utc, (Index - 1) * 2)
	LocalTime := NativeZoneLocalFromUtc(0, Utc, Epoch)
	return Format("{:04}{:02}{:02}{:02}{:02}{:02}", NumGet(LocalTime, 0, "UShort"), NumGet(LocalTime, 2, "UShort"),
		NumGet(LocalTime, 6, "UShort"), NumGet(LocalTime, 8, "UShort"), NumGet(LocalTime, 10, "UShort"),
		NumGet(LocalTime, 12, "UShort"))
}

; Resolves the build identity the About version row names: a stamped release
; or a local build (a source run or an unstamped exe, as Updater_DisplayVersion
; says), and the commit it was built from. The commit comes from the one
; resolver behind the diagnostics (DiagSnapshot_ResolveCommit): the
; BUNDLE_COMMIT stamp, else the checkout's .git read as files, never a spawned
; git. When neither tells, that resolver logs a WARNING with the reason and the
; commit stays empty; a resolver that throws is logged as an ERROR and read the
; same way, so the About submenu it heads is still drawn.
; @param Version {String} Updater_CurrentVersion() in production.
; @param StartDir {String} Directory the git lookup starts from.
; @param Stamp {String} Raw BUNDLE_COMMIT override, for tests.
; @returns {Map} { kind, version, commit }: commit is "" when unknown.
Updater_ResolveBuildIdentity(Version, StartDir, Stamp?) {
	Kind := (Version == "local") ? "local" : "release"
	try {
		Resolved := IsSet(Stamp) ? DiagSnapshot_ResolveCommit(StartDir, Stamp) : DiagSnapshot_ResolveCommit(StartDir)
		Commit := (Resolved["source"] == "unknown") ? "" : Resolved["commit"]
		Source := Resolved["source"]
	} catch as Err {
		try LoggerError("Updater", "Build commit resolution raised: {1}.", Err.Message)
		Commit := ""
		Source := "unknown"
	}
	try LoggerInfo("Updater", "Build identity: {1} build {2}, commit {3} (source {4}).",
		Kind, (Kind == "local") ? "from source" : Version, (Commit == "") ? "unknown" : Commit, Source)
	return Map("kind", Kind, "version", (Kind == "release") ? Version : "", "commit", Commit)
}

; The build identity, resolved on first use (the boot-time tray build): the
; commit a running script was built from cannot change under it, and the tray
; reads it on every rebuild.
; @returns {Map} { kind, version, commit }
Updater_BuildIdentity() {
	static Identity := 0
	if !IsObject(Identity)
		Identity := Updater_ResolveBuildIdentity(Updater_CurrentVersion(), A_ScriptDir)
	return Identity
}

; Strips the blanks and a leading "v" or "V" so "v2.1.2" and "2.1.2" compare equal.
; GitHub tag_name always carries the prefix; BUNDLE_VERSION is stamped without
; it (the CI strips it with `${tag#v}`). Without this normalisation the
; background poller fires a spurious "update available" notification even when
; the user is already on the latest release.
_Updater_NormalizeTag(Tag) {
	return RegExReplace(Trim(Tag, " `t`r`n"), "^[vV]")
}

; Semver helpers — canonical algorithm in _shared/updater/data/version.js.
; Parses "2.5.0-dev.3" into decimal strings { Maj, Min, Pat, PreParts } or 0 on failure.
_Updater_ParseVersion(Tag) {
	Norm := _Updater_NormalizeTag(Tag)
	if !RegExMatch(Norm, "^(?P<maj>\d+)\.(?P<min>\d+)\.(?P<pat>\d+)(?:-(?P<pre>.+))?$", &M)
		return 0
	PreParts := 0
	if M.pre != "" && (SubStr(M.pre, 1, 1) == "." || SubStr(M.pre, StrLen(M.pre), 1) == "." || InStr(M.pre, ".."))
		return 0
	if M.pre != "" {
		PreParts := []
		for , Part in StrSplit(M.pre, ".")
			PreParts.Push(Part)
	}
	return { Maj: M.maj, Min: M.min, Pat: M.pat, PreParts: PreParts }
}

; Compares arbitrary-length decimal strings without numeric conversion.
_Updater_CompareDecimal(A, B) {
	ai := RegExReplace(A, "^0+", ""), bi := RegExReplace(B, "^0+", "")
	if (StrLen(ai) != StrLen(bi))
		return StrLen(ai) > StrLen(bi) ? 1 : -1
	Cmp := StrCompare(ai, bi, true)
	return (Cmp > 0) ? 1 : (Cmp < 0) ? -1 : 0
}

; Compares two prerelease identifier segments (numeric when all digits).
_Updater_ComparePreId(A, B) {
	aNumeric := RegExMatch(A, "^\d+$"), bNumeric := RegExMatch(B, "^\d+$")
	if (aNumeric != bNumeric)
		return aNumeric ? -1 : 1
	if (aNumeric and bNumeric) {
		return _Updater_CompareDecimal(A, B)
	}
	Cmp := StrCompare(A, B, true)
	return (Cmp > 0) ? 1 : (Cmp < 0) ? -1 : 0
}

; Returns 1 if A > B, -1 if A < B, 0 if equal (semver prerelease rules).
_Updater_ComparePre(A, B) {
	if (A == 0 and B == 0)
		return 0
	if (A == 0 and B != 0)
		return 1
	if (A != 0 and B == 0)
		return -1
	MaxLen := Max(A.Length, B.Length)
	loop MaxLen {
		ai := (A_Index <= A.Length) ? A[A_Index] : ""
		bi := (A_Index <= B.Length) ? B[A_Index] : ""
		if (ai == "")
			return -1
		if (bi == "")
			return 1
		Cmp := _Updater_ComparePreId(ai, bi)
		if (Cmp != 0)
			return Cmp
	}
	return 0
}

; Returns 1 if A > B, -1 if A < B, 0 if equal.
_Updater_CompareVersions(A, B) {
	Pa := _Updater_ParseVersion(A)
	Pb := _Updater_ParseVersion(B)
	if (Pa == 0 or Pb == 0) {
		; Non-semver tag(s): refuse to order them. Fail closed (return 0 = "not
		; newer") rather than guess lexicographically — "10" vs "9" and other
		; ambiguous tags must never trigger or suppress an update by accident.
		; Mirrors macOS updater/engine/init.lua + _shared/.../version.js; kept in
		; lock-step by the version-compare parity gate (D-1)
		return 0
	}
	for , Key in ["Maj", "Min", "Pat"] {
		Cmp := _Updater_CompareDecimal(Pa.%Key%, Pb.%Key%)
		if (Cmp != 0)
			return Cmp
	}
	return _Updater_ComparePre(Pa.PreParts, Pb.PreParts)
}

; Returns true when Latest is strictly newer than Current (semver comparison).
; Handles pre-release tags (e.g. 2.5.0-dev.3 → 2.5.0-dev.4). Canonical
; vectors live in _shared/updater/data/version.js:versionTestVectors().
_Updater_IsNewerVersion(Latest, Current) {
	return _Updater_CompareVersions(Latest, Current) > 0
}

; Returns the immutable release channel stamped into the running executable by
; the release workflow, or the registry's unreleased-build channel for a
; source-tree run, whose placeholder is never replaced. Which tags a channel
; owns and which candidate a check offers live in the shared registry
; (updater/engine/channels.ahk: UpdateChannels_ShouldOffer).
_Updater_InstalledChannel() {
	global BUNDLE_CHANNEL
	if IsSet(BUNDLE_CHANNEL) && UpdateChannels_IsKnown(BUNDLE_CHANNEL)
		return BUNDLE_CHANNEL
	return UpdateChannels_UnreleasedBuildChannel()
}

; The short, translated name of a channel (its registry label key).
_Updater_ChannelLabel(Channel) {
	return t(UpdateChannels_Field(Channel, "label_key"))
}



; ==========================================
; ===== 1.3b) Async request provenance =====
; ==========================================

; Captures the lifecycle state that authorizes one async updater request.
; Callers retain this object unchanged until their terminal callback.
_Updater_NewRequestContext(Origin, BornSuspended := unset, Channel := unset) {
	global UPDATER_REQUEST_ORIGIN_BACKGROUND, UPDATER_REQUEST_ORIGIN_MANUAL
	global _UpdaterPauseGeneration, _UpdaterBackgroundGeneration, _UpdaterRequestCounter
	global _UpdaterChannelEpoch, UPDATER_CHANNEL
	if (Origin != UPDATER_REQUEST_ORIGIN_BACKGROUND and Origin != UPDATER_REQUEST_ORIGIN_MANUAL) {
		try LoggerError("Updater", "Invalid async request origin '{1}'.", Origin)
		throw ValueError("Invalid updater request origin: " . Origin)
	}
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if !IsSet(BornSuspended)
			BornSuspended := A_IsSuspended
		if !IsSet(Channel)
			Channel := UPDATER_CHANNEL
		_UpdaterRequestCounter += 1
		RequestId := _UpdaterRequestCounter
		Generation := _UpdaterPauseGeneration
		BackgroundGeneration := _UpdaterBackgroundGeneration
		ChannelEpoch := _UpdaterChannelEpoch
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return {
		RequestId: RequestId,
		PauseTerminalState: { Claimed: false },
		Origin: Origin,
		BornSuspended: BornSuspended ? true : false,
		Generation: Generation,
		BackgroundGeneration: BackgroundGeneration,
		Channel: Channel,
		ChannelEpoch: ChannelEpoch
	}
}

; Capture manual provenance before a WebView bridge COM read can pump messages.
_Updater_ReadManualBridgeMessage(ReadFn) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	Envelope := {
		Ok: false,
		Message: "",
		Request: _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	}
	try {
		Envelope.Message := ReadFn.Call()
		Envelope.Ok := true
	} catch as Err {
		try LoggerError("Updater", "Could not read changelog bridge message: {1}.", Err.Message)
	}
	return Envelope
}

; Reject malformed callback provenance before any property read can raise.
_Updater_RequestContextValid(Request) {
	global UPDATER_REQUEST_ORIGIN_BACKGROUND, UPDATER_REQUEST_ORIGIN_MANUAL
	if (Type(Request) != "Object"
		or !Request.HasProp("RequestId")
		or !Request.HasProp("PauseTerminalState")
		or !Request.HasProp("Origin")
		or !Request.HasProp("BornSuspended")
		or !Request.HasProp("Generation")
		or !Request.HasProp("BackgroundGeneration")
		or !Request.HasProp("Channel")
		or !Request.HasProp("ChannelEpoch"))
		return false
	RequestId := Request.RequestId
	PauseTerminalState := Request.PauseTerminalState
	if (Type(PauseTerminalState) != "Object"
			or !PauseTerminalState.HasProp("Claimed"))
		return false
	PauseTerminalClaimed := PauseTerminalState.Claimed
	Origin := Request.Origin
	BornSuspended := Request.BornSuspended
	Generation := Request.Generation
	BackgroundGeneration := Request.BackgroundGeneration
	Channel := Request.Channel
	ChannelEpoch := Request.ChannelEpoch
	return Type(RequestId) == "Integer"
		and RequestId > 0
		and Type(PauseTerminalClaimed) == "Integer"
		and (PauseTerminalClaimed == 0 or PauseTerminalClaimed == 1)
		and Origin is String
		and (Origin == UPDATER_REQUEST_ORIGIN_BACKGROUND or Origin == UPDATER_REQUEST_ORIGIN_MANUAL)
		and Type(BornSuspended) == "Integer"
		and (BornSuspended == 0 or BornSuspended == 1)
		and Type(Generation) == "Integer"
		and Generation >= 0
		and Type(BackgroundGeneration) == "Integer"
		and BackgroundGeneration >= 0
		and UpdateChannels_IsKnown(Channel)
		and Type(ChannelEpoch) == "Integer"
		and ChannelEpoch > 0
}

; Returns the immutable request's publication policy without mutating it.
_Updater_RequestPolicy(Request, IsSuspended := unset) {
	global UPDATER_REQUEST_ORIGIN_BACKGROUND, UPDATER_REQUEST_ORIGIN_MANUAL
	global UPDATER_REQUEST_POLICY_ALLOW, UPDATER_REQUEST_POLICY_DROP
	global UPDATER_REQUEST_POLICY_NOTIFY, _UpdaterPauseGeneration
	global _UpdaterBackgroundGeneration, _UpdaterChannelEpoch
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	if !_Updater_RequestContextValid(Request)
		return UPDATER_REQUEST_POLICY_DROP
	; A monotone epoch rejects stale main -> dev -> main completions even when
	; the channel String eventually matches again.
	if (Request.ChannelEpoch != _UpdaterChannelEpoch)
		return UPDATER_REQUEST_POLICY_DROP
	if (Request.Origin == UPDATER_REQUEST_ORIGIN_BACKGROUND) {
		if (Request.BornSuspended or IsSuspended
			or Request.Generation != _UpdaterPauseGeneration
			or Request.BackgroundGeneration != _UpdaterBackgroundGeneration)
			return UPDATER_REQUEST_POLICY_DROP
		return UPDATER_REQUEST_POLICY_ALLOW
	}
	if (Request.Origin != UPDATER_REQUEST_ORIGIN_MANUAL)
		return UPDATER_REQUEST_POLICY_DROP
	; A pause stops typing, not what the user asks for (UPD-2, the maintainer's
	; real pause, as macOS check_now and Linux check_for_updates): a manual check,
	; window or setting runs and answers whether or not the driver is paused.
	; Installs keep their own pause policy (_Updater_InstallRequestPolicy).
	return UPDATER_REQUEST_POLICY_ALLOW
}

; The policy of an install's request: the self-update transaction stops at a
; pause (suspend quiesce, staging monitor, staging completion, swap handshake),
; so an install request born paused drops, and one caught by a pause, or by a
; pause and resume since it was born, notifies once instead of running on.
; @param Request {Object} The immutable request context.
; @param IsSuspended {Boolean} The boundary's pause state; A_IsSuspended by default.
; @returns {String} One of the UPDATER_REQUEST_POLICY_* values.
_Updater_InstallRequestPolicy(Request, IsSuspended := unset) {
	global UPDATER_REQUEST_ORIGIN_MANUAL, UPDATER_REQUEST_POLICY_ALLOW
	global UPDATER_REQUEST_POLICY_DROP, UPDATER_REQUEST_POLICY_NOTIFY, _UpdaterPauseGeneration
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	Policy := _Updater_RequestPolicy(Request, IsSuspended)
	if (Policy != UPDATER_REQUEST_POLICY_ALLOW or Request.Origin != UPDATER_REQUEST_ORIGIN_MANUAL)
		return Policy
	if Request.BornSuspended
		return UPDATER_REQUEST_POLICY_DROP
	if (IsSuspended or Request.Generation != _UpdaterPauseGeneration)
		return UPDATER_REQUEST_POLICY_NOTIFY
	return UPDATER_REQUEST_POLICY_ALLOW
}

; Tells that an install waits for the end of the pause: the self-update
; transaction still stops at one (UPD-2 keeps this refusal for installs only).
; @param NotifyFn {Func|Integer} Replaces NotifierSend (tests only).
; @returns {Boolean} false, the refused action's result.
_Updater_RefuseInstallWhileSuspended(NotifyFn := 0) {
	try {
		Message := t("script_control.paused")
		Options := Map("title", t("updater.title_update"), "level", "warning")
		if IsObject(NotifyFn)
			NotifyFn.Call(Message, Options)
		else
			NotifierSend(Message, Options)
		try LoggerWarn("Updater", "Install refused while suspended: the self-update stops at a pause.")
		return false
	} catch as Err {
		try LoggerError("Updater", "Could not surface the paused install refusal: {1}.", Err.Message)
		return false
	}
}

_Updater_QueueManualPauseNotice(Request) {
	global _UpdaterPendingManualPauseNoticeCount, _UpdaterPendingManualPauseNoticeIds
	if !_Updater_RequestContextValid(Request)
		return false
	; The immutable request owns a shared latch object. Every callback carrying
	; that request observes the same claim, including callbacks delivered after
	; the pending-id Map was drained. The latch is garbage-collected with the last
	; request owner, so exact-once deduplication needs no unbounded tombstone Map.
	Added := false
	PauseTerminalState := Request.PauseTerminalState
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if (!PauseTerminalState.Claimed
				and !_UpdaterPendingManualPauseNoticeIds.Has(Request.RequestId)) {
			_UpdaterPendingManualPauseNoticeIds[Request.RequestId] := Request.Generation
			_UpdaterPendingManualPauseNoticeCount := _UpdaterPendingManualPauseNoticeIds.Count
			PauseTerminalState.Claimed := true
			Added := true
		}
	}
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
	if Added
		try LoggerWarn("Updater", "Manual update request {1} from generation {2} cancelled at a later suspend boundary; visible terminal queued.", Request.RequestId, Request.Generation)
	return Added
}

; Shared terminal policy for every updater/changelog async consumer. An install
; passes ForInstall and is held to _Updater_InstallRequestPolicy.
_Updater_RequestMayPublish(Request, IsSuspended := unset, NotifyFn := 0, ForInstall := false) {
	global UPDATER_REQUEST_POLICY_ALLOW, UPDATER_REQUEST_POLICY_NOTIFY
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	if !_Updater_RequestContextValid(Request) {
		try LoggerError("Updater", "Async completion discarded because request provenance is missing or malformed.")
		return false
	}
	Policy := ForInstall ? _Updater_InstallRequestPolicy(Request, IsSuspended)
		: _Updater_RequestPolicy(Request, IsSuspended)
	if (Policy == UPDATER_REQUEST_POLICY_ALLOW)
		return true
	if (Policy == UPDATER_REQUEST_POLICY_NOTIFY) {
		_Updater_QueueManualPauseNotice(Request)
		if !IsSuspended
			Updater_OnSuspendResume(NotifyFn)
		return false
	}
	try LoggerDebug("Updater", "Update request from generation {1} discarded at a suspend boundary.", Request.Generation)
	return false
}

_Updater_NewAsyncCancellation(Reason := "") {
	global UPDATER_ASYNC_TERMINAL_CANCELLED
	if !(Reason is String)
		Reason := ""
	return { Kind: UPDATER_ASYNC_TERMINAL_CANCELLED, Reason: Reason }
}

_Updater_AsyncTerminalIsCancelled(Terminal) {
	global UPDATER_ASYNC_TERMINAL_CANCELLED
	return Type(Terminal) == "Object"
		and Terminal.HasProp("Kind")
		and Terminal.HasProp("Reason")
		and Terminal.Kind is String
		and Terminal.Kind == UPDATER_ASYNC_TERMINAL_CANCELLED
		and Terminal.Reason is String
}

; Commits release state only while the originating request still owns the
; current lifecycle generation.
_Updater_TryPublishRelease(Request, Release, IsSuspended := unset) {
	global UPDATER_REQUEST_POLICY_ALLOW, UPDATER_LATEST_RELEASE
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	if (Type(Release) != "Object" or !Release.HasProp("Tag")) {
		try LoggerError("Updater", "Release publication refused malformed release data.")
		return false
	}
	PreviousCritical := A_IsCritical
	Published := false
	Critical("On")
	try {
		if (_Updater_RequestPolicy(Request, IsSuspended) == UPDATER_REQUEST_POLICY_ALLOW) {
			UPDATER_LATEST_RELEASE := Release
			Published := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !Published
		_Updater_RequestMayPublish(Request, IsSuspended)
	return Published
}

_Updater_TryReserveReleaseNotification(Request, Tag, IsSuspended := unset) {
	global UPDATER_REQUEST_ORIGIN_BACKGROUND, UPDATER_REQUEST_POLICY_ALLOW
	global UPDATER_LAST_NOTIFIED_TAG, _UpdaterPendingReleaseNotification
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	if (!_Updater_RequestContextValid(Request)
		or Type(Tag) != "String" or Tag == "")
		return 0
	Reservation := {
		Tag: Tag,
		NormalizedTag: _Updater_NormalizeTag(Tag),
		Generation: Request.Generation
	}
	PreviousCritical := A_IsCritical
	Reserved := false
	Critical("On")
	try {
		if (_Updater_RequestPolicy(Request, IsSuspended) == UPDATER_REQUEST_POLICY_ALLOW
			and Request.Origin == UPDATER_REQUEST_ORIGIN_BACKGROUND
			and _Updater_NormalizeTag(UPDATER_LAST_NOTIFIED_TAG) != Reservation.NormalizedTag
			and !IsObject(_UpdaterPendingReleaseNotification)) {
			_UpdaterPendingReleaseNotification := Reservation
			Reserved := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !Reserved
		_Updater_RequestMayPublish(Request, IsSuspended)
	return Reserved ? Reservation : 0
}

_Updater_CommitReleaseNotification(Reservation, Request, IsSuspended := unset) {
	global UPDATER_REQUEST_POLICY_ALLOW
	global UPDATER_LAST_NOTIFIED_TAG, _UpdaterPendingReleaseNotification
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	if !IsObject(Reservation)
		return false
	PreviousCritical := A_IsCritical
	Committed := false
	Critical("On")
	try {
		if (IsObject(_UpdaterPendingReleaseNotification)
			and ObjPtr(_UpdaterPendingReleaseNotification) == ObjPtr(Reservation)
			and _Updater_RequestPolicy(Request, IsSuspended) == UPDATER_REQUEST_POLICY_ALLOW) {
			UPDATER_LAST_NOTIFIED_TAG := Reservation.Tag
			_UpdaterPendingReleaseNotification := 0
			Committed := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Committed
}

_Updater_ReleaseNotificationReservation(Reservation) {
	global _UpdaterPendingReleaseNotification
	if !IsObject(Reservation)
		return false
	PreviousCritical := A_IsCritical
	Released := false
	Critical("On")
	try {
		if (IsObject(_UpdaterPendingReleaseNotification)
			and ObjPtr(_UpdaterPendingReleaseNotification) == ObjPtr(Reservation)) {
			_UpdaterPendingReleaseNotification := 0
			Released := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Released
}

_Updater_TryPublishFetchCache(Channel, Etag, Json, Request, Index := 0) {
	global _UpdaterFetchCache, UPDATER_REQUEST_POLICY_ALLOW
	Entry := _Updater_NewFetchCacheEntry(Etag, Json, Index)
	PreviousCritical := A_IsCritical
	Published := false
	Critical("On")
	try {
		if (_Updater_RequestPolicy(Request) == UPDATER_REQUEST_POLICY_ALLOW) {
			_UpdaterFetchCache[Channel] := Entry
			Published := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Published
}

; The folder of the on-disk release list copy.
; @throws {Error} When Local AppData cannot be resolved.
_Updater_ListCachePath() {
	global _UpdaterListCacheDir, UPDATER_LIST_CACHE_FILE
	Dir := _UpdaterListCacheDir
	if (Dir == "") {
		Dir := AppFoldersRoot() . "updater"
	}
	return RTrim(Dir, "\/") . "\" . UPDATER_LIST_CACHE_FILE
}

; Parses the stored copy: magic line, list URL, ETag, then the list verbatim.
; @returns {Object|Integer} { Etag, Json }, or 0 when the text is not a whole
;   copy of this list URL (wrong URL, empty ETag, truncated or foreign body).
_Updater_ParseListCache(Text, Url) {
	global UPDATER_LIST_CACHE_MAGIC
	if !(Text is String)
		return 0
	Parts := StrSplit(Text, "`n", , 4)
	if (Parts.Length != 4 || Parts[1] != UPDATER_LIST_CACHE_MAGIC || Parts[2] == "" || Parts[2] != Url || Parts[3] == "")
		return 0
	Body := Parts[4]
	if (SubStr(LTrim(Body, " `t`r`n"), 1, 1) != "[" || SubStr(RTrim(Body, " `t`r`n"), -1) != "]")
		return 0
	if !(_Updater_DecodeRelease(Body) is Array)
		return 0
	return { Etag: Parts[3], Json: Body }
}

; The release list copy an earlier session saved, read once per process. A copy
; that is not whole is discarded with a warning, so the next request is a full
; one; an unreadable file is logged and left for a later start.
; @returns {Object|Integer} { Etag, Json } or 0
_Updater_LoadListDiskEntry(Url) {
	global _UpdaterListDiskLoaded, _UpdaterListDiskEntry
	if _UpdaterListDiskLoaded
		return _UpdaterListDiskEntry
	_UpdaterListDiskLoaded := true
	try {
		Path := _Updater_ListCachePath()
		if !FileExist(Path)
			return 0
		Entry := _Updater_ParseListCache(FSReadStrict(Path), Url)
		if IsObject(Entry) {
			_UpdaterListDiskEntry := Entry
			try LoggerDebug("Updater", "Loaded the stored release list copy ({1} bytes).", StrLen(Entry.Json))
			return Entry
		}
		try LoggerWarn("Updater", "Discarded the corrupt or foreign release list copy '{1}'.", Path)
		if !FSDelete(Path)
			try LoggerError("Updater", "The corrupt release list copy '{1}' could not be removed.", Path)
	} catch as Err {
		try LoggerError("Updater", "The stored release list copy could not be read: {1}.", Err.Message)
	}
	return 0
}

; The conditional-GET entry of a channel: this session's, else the stored copy
; of the real list URL (a restart). Other URLs never touch the disk.
; @returns {Object|Integer} { Etag, Json } or 0
_Updater_FetchCacheEntry(Channel, Url) {
	global _UpdaterFetchCache
	if _UpdaterFetchCache.Has(Channel)
		return _UpdaterFetchCache[Channel]
	if (Url != Updater_ReleaseApiUrl())
		return 0
	Entry := _Updater_LoadListDiskEntry(Url)
	if IsObject(Entry)
		_UpdaterFetchCache[Channel] := Entry
	return Entry
}

; Saves the complete list with its validator, only when the ETag changed, in a
; stage that replaces the previous copy in one rename. A refused save is logged
; and this session keeps its in-memory copy; the next start sends a full request.
; @returns {Boolean} True when the stored copy now holds this ETag.
_Updater_PersistListCache(Url, Etag, Json, StageClockFn := 0) {
	global UPDATER_LIST_CACHE_MAGIC, _UpdaterListDiskEntry
	if (Url != Updater_ReleaseApiUrl() || !_Updater_JsonIsList(Json))
		return false
	Current := _Updater_LoadListDiskEntry(Url)
	if (IsObject(Current) && Current.Etag == Etag)
		return true
	try {
		Path := _Updater_ListCachePath()
		FSEnsureDirectoryStrict(RegExReplace(Path, "[\\/][^\\/]*$"))
		; Tests may freeze only the naming clock; the native filesystem stays real.
		if !HasMethod(StageClockFn, "Call") && !((StageClockFn is Integer) && StageClockFn == 0)
			throw TypeError("The release-list stage clock must be callable or zero.")
		StageTick := HasMethod(StageClockFn, "Call") ? StageClockFn.Call() : A_TickCount
		if !(StageTick is Integer) || StageTick < 0
			throw TypeError("The release-list stage clock must return a nonnegative integer.")
		if !FSWriteReplaceOwned(Path, UPDATER_LIST_CACHE_MAGIC . "`n" . Url . "`n" . Etag . "`n" . Json,
				"." . StageTick . ".tmp", &Detail)
			throw Error("the release-list stage could not be published: " . Detail)
		_UpdaterListDiskEntry := { Etag: Etag, Json: Json }
		try LoggerDebug("Updater", "Saved the release list copy ({1} bytes).", StrLen(Json))
		return true
	} catch as Err {
		try LoggerError("Updater", "The release list copy could not be saved; this session keeps it: {1}.", Err.Message)
		return false
	}
}

; Drain one retained visible terminal per interrupted manual request after the
; driver has resumed. Optional callables are deterministic test seams.
Updater_OnSuspendResume(NotifyFn := 0, IsSuspended := unset, RebuildFn := 0) {
	global _UpdaterPendingManualPauseNoticeCount, _UpdaterPendingManualPauseNoticeIds
	global _UpdaterPauseGeneration
	HasSuspendOverride := IsSet(IsSuspended)
	if (_UpdaterPendingManualPauseNoticeCount <= 0) {
		if HasSuspendOverride
			return _Updater_ReplayPendingMenuRebuild(RebuildFn, IsSuspended)
		return _Updater_ReplayPendingMenuRebuild(RebuildFn)
	}
	try {
		Message := t("script_control.paused")
		Options := Map("title", t("updater.title_update"), "level", "warning")
	} catch as Err {
		try LoggerError("Updater", "Could not resolve paused-request notification text: {1}.", Err.Message)
		return false
	}
	PreviousCritical := A_IsCritical
	Pending := []
	ResumeGeneration := -1
	Critical("On")
	try {
		CurrentlySuspended := HasSuspendOverride ? IsSuspended : A_IsSuspended
		if !CurrentlySuspended {
			for RequestId, RequestGeneration in _UpdaterPendingManualPauseNoticeIds
				Pending.Push({ RequestId: RequestId, Generation: RequestGeneration })
			_UpdaterPendingManualPauseNoticeIds.Clear()
			_UpdaterPendingManualPauseNoticeCount := 0
			ResumeGeneration := _UpdaterPauseGeneration
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	PendingCount := Pending.Length
	if (PendingCount <= 0)
		return false
	loop PendingCount {
		CurrentlySuspended := HasSuspendOverride ? IsSuspended : A_IsSuspended
		if (CurrentlySuspended or _UpdaterPauseGeneration != ResumeGeneration) {
			_Updater_RestoreManualPauseNotices(Pending, A_Index)
			return false
		}
		try {
			if IsObject(NotifyFn)
				NotifyFn.Call(Message, Options)
			else
				NotifierSend(Message, Options)
		} catch as Err {
			_Updater_RestoreManualPauseNotices(Pending, A_Index)
			try LoggerError("Updater", "Could not surface the paused-request terminal: {1}.", Err.Message)
			return false
		}
		CurrentlySuspended := HasSuspendOverride ? IsSuspended : A_IsSuspended
		if (CurrentlySuspended or _UpdaterPauseGeneration != ResumeGeneration) {
			Remaining := PendingCount - A_Index
			if (Remaining > 0)
				_Updater_RestoreManualPauseNotices(Pending, A_Index + 1)
			return (Remaining == 0)
		}
	}
	try LoggerInfo("Updater", "Surfaced {1} manual update request(s) cancelled by suspend.", PendingCount)
	if HasSuspendOverride
		_Updater_ReplayPendingMenuRebuild(RebuildFn, IsSuspended)
	else
		_Updater_ReplayPendingMenuRebuild(RebuildFn)
	return true
}

_Updater_RestoreManualPauseNotices(Notices, StartIndex) {
	global _UpdaterPendingManualPauseNoticeCount, _UpdaterPendingManualPauseNoticeIds
	if !IsObject(Notices) or Type(StartIndex) != "Integer" or StartIndex < 1
		return
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		loop Notices.Length - StartIndex + 1 {
			Notice := Notices[StartIndex + A_Index - 1]
			if !_UpdaterPendingManualPauseNoticeIds.Has(Notice.RequestId)
				_UpdaterPendingManualPauseNoticeIds[Notice.RequestId] := Notice.Generation
		}
		_UpdaterPendingManualPauseNoticeCount := _UpdaterPendingManualPauseNoticeIds.Count
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
}

_Updater_MarkMenuRebuildPending() {
	global _UpdaterMenuRebuildPending
	_UpdaterMenuRebuildPending := true
}

_Updater_ReplayPendingMenuRebuild(RebuildFn := 0, IsSuspended := unset) {
	global _UpdaterMenuRebuildPending, _UpdaterPauseGeneration
	if !_UpdaterMenuRebuildPending
		return false
	if !IsSet(IsSuspended)
		IsSuspended := A_IsSuspended
	if IsSuspended
		return false
	ResumeGeneration := _UpdaterPauseGeneration
	_UpdaterMenuRebuildPending := false
	try {
		Result := IsObject(RebuildFn)
			? _Updater_RunMenuRebuildForGeneration(
				ResumeGeneration, RebuildFn)
			: _Updater_ScheduleMenuRebuildForGeneration(ResumeGeneration)
		if !_Updater_ResultSucceeded(Result) {
			_UpdaterMenuRebuildPending := true
			return false
		}
	} catch as Err {
		_UpdaterMenuRebuildPending := true
		try LoggerError("Updater", "Could not replay the deferred updater menu rebuild: {1}.", Err.Message)
		return false
	}
	return true
}

_Updater_MenuGenerationAuthorized(Generation) {
	global _UpdaterPauseGeneration
	return !A_IsSuspended and Type(Generation) == "Integer"
		and Generation == _UpdaterPauseGeneration
}

_Updater_MenuRequestAuthorized(Request) {
	global UPDATER_REQUEST_POLICY_ALLOW
	return _Updater_RequestPolicy(Request) == UPDATER_REQUEST_POLICY_ALLOW
}

_Updater_ScheduleMenuRebuildForGeneration(Generation, DelayMs := 50) {
	global _UpdaterPauseGeneration
	if (A_IsSuspended or Generation != _UpdaterPauseGeneration) {
		_Updater_MarkMenuRebuildPending()
		return false
	}
	try SetTimer(_Updater_RunMenuRebuildForGeneration.Bind(Generation), -DelayMs)
	catch as Err {
		_Updater_MarkMenuRebuildPending()
		try LoggerError("Updater", "Could not schedule the lifecycle-owned updater menu rebuild: {1}.", Err.Message)
		return false
	}
	return true
}

_Updater_RunMenuRebuildForGeneration(Generation, WorkerFn := 0) {
	if !_Updater_MenuGenerationAuthorized(Generation) {
		_Updater_MarkMenuRebuildPending()
		return false
	}
	return _Updater_RebuildMenu(
		_Updater_MenuGenerationAuthorized.Bind(Generation), WorkerFn)
}

_Updater_ScheduleMenuRebuildForRequest(Request, DelayMs := 50) {
	global UPDATER_REQUEST_POLICY_ALLOW
	if (_Updater_RequestPolicy(Request) != UPDATER_REQUEST_POLICY_ALLOW) {
		_Updater_MarkMenuRebuildPending()
		return false
	}
	try SetTimer(_Updater_RunMenuRebuildForRequest.Bind(Request), -DelayMs)
	catch as Err {
		_Updater_MarkMenuRebuildPending()
		try LoggerError("Updater", "Could not schedule the updater menu rebuild: {1}.", Err.Message)
		return false
	}
	return true
}

_Updater_RunMenuRebuildForRequest(Request, WorkerFn := 0) {
	global UPDATER_REQUEST_POLICY_ALLOW
	if (_Updater_RequestPolicy(Request) != UPDATER_REQUEST_POLICY_ALLOW) {
		_Updater_MarkMenuRebuildPending()
		return false
	}
	return _Updater_RebuildMenu(
		_Updater_MenuRequestAuthorized.Bind(Request), WorkerFn)
}

; Returns the GitHub Releases list URL every channel reads. The list is ordered
; by publish date, so a channel's latest release is chosen by the registry's
; tag rule and semver order, never by position.
Updater_ReleaseApiUrl() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO, UPDATER_RELEASES_API_URL_TEMPLATE
	return StrReplace(StrReplace(UPDATER_RELEASES_API_URL_TEMPLATE,
		"{owner}", UPDATER_GH_OWNER), "{repo}", UPDATER_GH_REPO)
}

; Returns the public releases Atom feed URL.
Updater_ReleaseFeedUrl() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO, UPDATER_RELEASES_FEED_URL_TEMPLATE
	return StrReplace(StrReplace(UPDATER_RELEASES_FEED_URL_TEMPLATE,
		"{owner}", UPDATER_GH_OWNER), "{repo}", UPDATER_GH_REPO)
}

; Returns the GitHub Releases HTML page URL (for "Open in browser" actions).
Updater_ReleasesPageUrl() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	return UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO . "/releases"
}

; Returns the GitHub release URL to surface as the "current version" deep link
; in the tray menu. In compiled mode this is the stamped BUNDLE_RELEASE_URL
; (frozen at build time, so the link always points at the version actually
; running — even if a newer release has shipped since). In dev / source mode
; or when stamping failed we fall back to the channel's "latest" page so the
; menu entry still does something useful.
Updater_CurrentReleaseUrl() {
	global BUNDLE_RELEASE_URL, UPDATER_GH_OWNER, UPDATER_GH_REPO
	if IsSet(BUNDLE_RELEASE_URL)
		and BUNDLE_RELEASE_URL != ""
		and BUNDLE_RELEASE_URL != "__BUNDLE_RELEASE_URL__"
		return BUNDLE_RELEASE_URL
	return UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO . "/releases/latest"
}

; Shared manual URL boundary for both About-menu links and changelog actions.
; Refuse a born-paused click before URL resolution or Run, then retain the
; immutable request across either yielding operation.
_Updater_IsAllowedManualUrl(Url) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	if !(Url is String) || Url == ""
		return false
	if RegExMatch(Url, "[\x00-\x20\x7f]")
		return false
	AllowedRoot := UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO
	if SubStr(Url, 1, StrLen(AllowedRoot)) !== AllowedRoot
		return false
	Suffix := SubStr(Url, StrLen(AllowedRoot) + 1)
	if Suffix == ""
		return true
	Boundary := SubStr(Suffix, 1, 1)
	if !(Boundary == "/" || Boundary == "?" || Boundary == "#")
		return false
	; Browsers normalize backslashes and dot segments before navigating. Check
	; the path separately so a query or fragment cannot disguise a traversal.
	Path := RegExReplace(Suffix, "[?#].*", "")
	if InStr(Path, "\") || RegExMatch(Path, "i)(?:^|/)(?:\.|%2e){1,2}(?:/|$)")
		return false
	try Decoded := UriDecode(Path)
	catch
		return false
	return !RegExMatch(Decoded, "(?:^|/)\.\.(?:/|$)|[\\\x00-\x1f\x7f]")
}

_Updater_OpenManualUrl(ResolveUrlFn, Request := unset, IsSuspended := unset, NotifyFn := 0, RunFn := 0) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	HasSuspendOverride := IsSet(IsSuspended)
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
	try {
		Url := ResolveUrlFn.Call()
		if HasSuspendOverride {
			if !_Updater_RequestMayPublish(Request, IsSuspended, NotifyFn)
				return false
		} else if !_Updater_RequestMayPublish(Request, , NotifyFn) {
			return false
		}
		if !_Updater_IsAllowedManualUrl(Url) {
			try LoggerWarn("Updater", "Refused a manual URL outside the repository HTTPS allowlist.")
			return false
		}
		if IsObject(RunFn)
			RunFn.Call(Url)
		else
			Run(Url)
		return true
	} catch as e {
		try LoggerWarn("Updater", "Failed to open release URL: {1}.", e.Message)
		return false
	}
}

Updater_OpenCurrentRelease(*) {
	return _Updater_OpenManualUrl(Updater_CurrentReleaseUrl)
}

Updater_OpenReleasesPage(*) {
	return _Updater_OpenManualUrl(Updater_ReleasesPageUrl)
}

; The document that lists every host the application contacts, as the installed
; version shipped it. AHK port of repository_url.lua document_url.
; @param Identity {Map} Updater_BuildIdentity().
; @returns {String} On the release's own tag, else on the branch a source
; checkout follows, which carries its channel's name.
Updater_NetworkDocumentUrl(Identity := Updater_BuildIdentity()) {
	Revision := (Identity["kind"] == "release" && Identity["version"] != "")
		? "v" . RegExReplace(Identity["version"], "^v") : UpdateChannels_UnreleasedBuildChannel()
	return RegExReplace(Updater_ReleasesPageUrl(), "/releases$") . "/blob/" . Revision . "/"
		. RepoPaths.Ids["docs"] . "/network-connections.md"
}

; Configuration > Network: opens that document in the browser.
Updater_OpenNetworkDocument(*) {
	return _Updater_OpenManualUrl(() => Updater_NetworkDocumentUrl())
}



; ====================================
; ===== 1.4) Network call =============
; ====================================

; Makes a synchronous GET to the GitHub Releases API and returns the raw JSON
; string. Returns "" on any error (network, HTTP non-200, COM failure).
; Uses If-None-Match when a prior ETag is cached so unchanged feeds return 304
; without consuming the GitHub anonymous rate-limit budget.
Updater_FetchLatestJson(Channel) {
	Started := A_TickCount
	RequestOwner := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	global _UpdaterFetchCache
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS
	global UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS
	Url := Updater_ReleaseApiUrl()
	Json := ""
	try {
		Req := CurlAsyncRequest()
		Req.SetManagedRouting(0, () => _Updater_RequestPolicy(RequestOwner) == UPDATER_REQUEST_POLICY_ALLOW)
		Req.SetDeadline(Started, UPDATER_HTTP_RESOLVE_TIMEOUT_MS + UPDATER_HTTP_CONNECT_TIMEOUT_MS
			+ UPDATER_HTTP_SEND_TIMEOUT_MS + UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
		Req.Open("GET", Url, true)
		Req.SetRequestHeader("Accept", "application/vnd.github+json")
		Req.SetRequestHeader("User-Agent", "ErgoptiPlus-Updater/1.0")
		; Always-finite timeouts — a 0 in any slot means "infinite" to WinHttp
		; and lets a stalled DNS resolve freeze the AHK main thread (and all
		; keyboard remapping) until the network recovers. See the constants at
		; the top of this file for the per-phase budget and the rationale.
		Req.SetTimeouts(UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS,
			UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
		Cached := _Updater_FetchCacheEntry(Channel, Url)
		if IsObject(Cached) {
			Etag := Cached.Etag
			if (Etag is String and Etag != "")
				Req.SetRequestHeader("If-None-Match", Etag)
		}
		if !Req.Send() || !_HTTP_ManagedWait(Req)
			throw Error("The exact managed updater request refused completion.")
		if _Updater_RequestPolicy(RequestOwner) != UPDATER_REQUEST_POLICY_ALLOW
			return ""
		if !Req.ResponseEncodingValid
			throw Error("The managed latest-release response bytes are not valid UTF-8.")
		Etag := ""
		try Etag := Req.GetResponseHeader("ETag")
		Json := _Updater_InterpretResponse(Req.Status, Req.ResponseText, Etag, Channel, Url, RequestOwner,
			_Updater_ReadRateLimit(Req))
	} catch as Err {
		LoggerWarn("Updater", "HTTP request failed: {1}.", Err.Message)
	}
	return Json
}

; Interprets a completed GitHub Releases response into the single-object JSON
; string every downstream parser expects. Shared by the synchronous fetch above
; and the async background path so their status / ETag / array-unwrap handling
; can never drift apart. Returns "" when there is nothing usable (304 with no
; cached body, 403 rate limit, or any other non-200) and UPDATER_NO_CHANNEL_RELEASE
; when the list holds no release of the channel. Updates the per-channel
; conditional-GET cache on a fresh 200; the cache keeps the whole list, so a 304
; selects the channel's release again.
; Reads the final response's GitHub rate-limit headers; a missing one reads "".
_Updater_ReadRateLimit(Http) {
	Remaining := "", Reset := ""
	try Remaining := Http.GetResponseHeader("X-RateLimit-Remaining")
	try Reset := Http.GetResponseHeader("X-RateLimit-Reset")
	return Map("remaining", Remaining, "reset", Reset)
}

; Names an exhausted GitHub API rate limit (403 or 429 with no call left) and
; its UTC reset, the sentence of the Lua drivers' updater.rate_limit; "" when
; the response is not an exhausted rate limit (#95).
_Updater_RateLimitDetail(Status, Remaining, Reset) {
	if (Status != 403 && Status != 429) || Remaining != "0"
		return ""
	When := ""
	; A longer number is past every date Windows can write.
	if RegExMatch(Reset, "^\d{1,10}$")
		When := ", it resets at "
			. FormatTime(DateAdd("19700101000000", Integer(Reset), "Seconds"), "yyyy-MM-dd HH:mm:ss") . " UTC"
	return Format("HTTP {1}: the GitHub API rate limit is exhausted{2}", Status, When)
}

_Updater_InterpretResponse(Status, Body, Etag, Channel, Url, Request := unset,
		RateLimit := 0, StageClockFn := 0) {
	global _UpdaterFetchCache
	Json := ""
	; The list is decoded once per response (once per cached entry on a 304)
	; and both readers below share that index.
	Index := 0
	if (Status == 304) {
		Cached := _Updater_FetchCacheEntry(Channel, Url)
		if IsObject(Cached) {
			Json := Cached.Json
			Index := _Updater_CachedListIndex(Cached)
		}
		try LoggerDebug("Updater", "GitHub releases unchanged (304) for channel {1}.", Channel)
	} else if (Status == 200) {
		; A 200 that does not open JSON (a captive portal or proxy page) is no
		; release list: answer none, so the caller reads the Atom feed and says
		; « no connection » rather than « parse failed » (UPD-1). A body that opens
		; JSON stays the parser's: a malformed array, or an object such as GitHub's
		; error document, is still a malformed release response.
		if !(Body is String) || !RegExMatch(Body, "^\x{FEFF}?\s*[\[{]") {
			try LoggerWarn("Updater", "GitHub answered HTTP 200 without JSON for '{1}'.", Url)
			return ""
		}
		Json := Body
		if (Etag is String and Etag != ""
			and _Updater_JsonPayloadIsUsable(Json)) {
			if _Updater_JsonIsList(Json)
				Index := _Updater_ReleaseListIndex(Json)
			if IsSet(Request) {
				if _Updater_TryPublishFetchCache(Channel, Etag, Json, Request, Index)
					_Updater_PersistListCache(Url, Etag, Json, StageClockFn)
			} else {
				_UpdaterFetchCache[Channel] := _Updater_NewFetchCacheEntry(Etag, Json, Index)
				_Updater_PersistListCache(Url, Etag, Json, StageClockFn)
			}
		}
	} else if (Status == 403 || Status == 429) {
		Detail := (RateLimit is Map)
			? _Updater_RateLimitDetail(Status, RateLimit["remaining"], RateLimit["reset"]) : ""
		if (Detail != "") {
			try LoggerWarn("Updater", "GitHub releases for '{1}': {2}.", Url, Detail)
			; The check's window names the limit if the feed fails too (UPD-06)
			if IsSet(Request) && IsObject(Request)
				Request.RateLimited := true
		} else {
			try LoggerWarn("Updater", "GitHub refused the releases request (HTTP {1}) for '{2}'.", Status, Url)
		}
	} else if (Status == 0) {
		; No HTTP answer at all: the managed-network report of this request names
		; the cause, and the check logs it at the level its kind deserves (an
		; offline PC writes nothing to the errors file)
		try LoggerInfo("Updater", "GitHub API gave no HTTP response for '{1}'.", Url)
	} else {
		try LoggerWarn("Updater", "GitHub API HTTP {1} for '{2}'.", Status, Url)
		_Updater_RecordServerUnavailable(Request?, Status)
	}
	; The list answers every channel: keep this channel's latest release so every
	; downstream parser receives a single-object JSON string. A manual check also
	; keeps, on its request, the other channels with a newer release: the
	; update-check window lists them.
	if (_Updater_JsonPayloadIsUsable(Json) and _Updater_JsonIsList(Json)) {
		if !IsObject(Index)
			Index := _Updater_ReleaseListIndex(Json)
		if IsSet(Request)
			_Updater_RecordOtherChannels(Request, Json, Channel, Index)
		Json := _Updater_SelectChannelRelease(Json, Channel, Index)
	}
	return Json
}

; Records on a check that GitHub answered an HTTP 5xx: the window then says the
; service is unavailable, not that the app failed (check_result.lua
; classify_failure, server_unavailable). Like RateLimited, the flag stays for
; the whole check, so the feed's own failure cannot hide the API's answer.
; @param Request {Object|unset} The check's request context, when it has one.
; @param Status {Integer} The HTTP status of the answer.
_Updater_RecordServerUnavailable(Request?, Status := 0) {
	if !IsSet(Request) || !IsObject(Request) || !(Status is Integer) || Status < 500 || Status > 599
		return
	Request.ServerUnavailable := true
}

; Reports whether a payload's first significant character opens an array,
; without copying the payload.
_Updater_JsonIsList(Json) {
	return Json is String && RegExMatch(Json, "^[ \t\r\n]*\[") > 0
}

; A conditional-GET entry: the list, its validator and, when already decoded,
; the list's index (_Updater_CachedListIndex).
_Updater_NewFetchCacheEntry(Etag, Json, Index := 0) {
	Entry := { Etag: Etag, Json: Json }
	if IsObject(Index)
		Entry.Index := Index
	return Entry
}

; The index of a conditional-GET entry's list, decoded on first use. An entry's
; Json never changes (a new response replaces the whole entry), so its index
; stays valid for the entry's life and a 304 decodes nothing.
_Updater_CachedListIndex(Entry) {
	if !Entry.HasOwnProp("Index")
		Entry.Index := _Updater_ReleaseListIndex(Entry.Json)
	return Entry.Index
}

; The members of each listed release the update check reads: its tag, and its
; publication time for the other channels' notices.
_Updater_ReleaseListIndex(Json) {
	return _Updater_DecodeReleaseList(Json, ["tag_name", "published_at"])
}

; Keeps on a manual request the other channels whose latest release in the list
; was published after the installed build (UpdateChannels_NewerElsewhere). An
; API list names each release's assets, so a channel's latest release is its
; newest one carrying the Windows executable, as the checked channel's offer
; (_Updater_SelectChannelRelease); a feed list names tags only.
; @param Request {Object} The request context; only a manual one is annotated.
; @param Json {String} The release list.
; @param Channel {String} The checked channel.
; @param Index {Array} The list's index when already decoded.
; @param FeedOnly {Boolean} The list comes from the public Atom feed.
_Updater_RecordOtherChannels(Request, Json, Channel, Index := 0, FeedOnly := false) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	if (Type(Request) != "Object") || !Request.HasProp("Origin")
		|| (Request.Origin != UPDATER_REQUEST_ORIGIN_MANUAL)
		return
	if !IsObject(Index)
		Index := _Updater_ReleaseListIndex(Json)
	Releases := []
	for _, Span in Index
		Releases.Push(Map("tag", _Updater_ReleaseString(Span["members"], "tag_name"),
			"published_at", _Updater_ReleaseString(Span["members"], "published_at")))
	Installs := (Position) => _Updater_SpanInstalls(Json, Index[Position], FeedOnly)
	Request.OtherChannels := UpdateChannels_NewerElsewhere(Releases, Channel, Updater_CurrentVersion(), Installs)
	Request.Withheld := _Updater_WithheldRelease(Json, Index, Channel, FeedOnly)
}

; Whether this PC can install one indexed release: it lists the Windows
; executable (a feed list names no asset, so nothing is asked) and its stated
; minimum system is reached.
; @param Json {String} The release list.
; @param Span {Map} The release's index entry.
; @param FeedOnly {Boolean} The list comes from the public Atom feed.
; @returns {Boolean}
_Updater_SpanInstalls(Json, Span, FeedOnly) {
	return (FeedOnly || _Updater_SpanCarriesAsset(Json, Span, _Updater_ReleaseAssetName()))
		&& !IsObject(_Updater_SpanSystemRefusal(Json, Span))
}

; Why this PC cannot run one indexed release, or 0. The floors its notes state
; are remembered on its span, read with its assets for an API list and here for
; a feed list, which names none.
; @returns {Map|Integer} MinimumSystem_Refusal's result.
_Updater_SpanSystemRefusal(Json, Span) {
	if !Span.Has("floors")
		Span["floors"] := MinimumSystem_Parse(Updater_ParseBody(SubStr(Json, Span["start"], Span["length"])))
	return MinimumSystem_Refusal(Span["floors"], MINIMUM_SYSTEM_NAME, WebView_RuntimeVersion())
}

; The newest release of a channel that would be offered but for this PC's
; system: the rule of select in _shared/updater/engine/check_result.lua.
; @param Index {Array} The list's index.
; @returns {Map|Integer} The refusal with its "tag", or 0.
_Updater_WithheldRelease(Json, Index, Channel, FeedOnly) {
	Tags := []
	for _, Span in Index
		Tags.Push(_Updater_ReleaseString(Span["members"], "tag_name"))
	UpdateChannels_PickLatestWith(Tags, Channel, (Position) => _Updater_SpanInstalls(Json, Index[Position], FeedOnly), &Skipped)
	for _, Position in Skipped {
		if !FeedOnly && !_Updater_SpanCarriesAsset(Json, Index[Position], _Updater_ReleaseAssetName())
			continue
		if !UpdateChannels_ShouldOffer(Tags[Position], Updater_CurrentVersion(), Channel, _Updater_InstalledChannel())
			continue
		Withheld := _Updater_SpanSystemRefusal(Json, Index[Position])
		Withheld["tag"] := Tags[Position]
		return Withheld
	}
	return 0
}

; The newer release a manual check withheld from this PC, or 0.
; @param Request {Object}
_Updater_RequestWithheld(Request) {
	return (Type(Request) == "Object" && Request.HasProp("Withheld")) ? Request.Withheld : 0
}

; The other channels a manual check found with a newer release, or none.
; @param Request {Object}
; @returns {Array} of Map("channel", Id, "tag", Tag)
_Updater_RequestOtherChannels(Request) {
	return (Type(Request) == "Object" && Request.HasProp("OtherChannels")) ? Request.OtherChannels : []
}

; Returns the JSON object of a channel's latest release in a releases array,
; chosen by the shared registry's tag rule and semver order (GitHub lists by
; publish date, so a later stable must not hide a higher dev build or the
; reverse), or UPDATER_NO_CHANNEL_RELEASE when the list holds none. An API list
; offers the newest release that carries the Windows executable
; (UpdateChannels_PickLatestWith), the rule every driver shares: a release
; published for another OS only is skipped and logged. A feed list names tags
; only, so it keeps the channel's newest tag. Neither offers a release this PC
; cannot run (minimum_system.ahk).
; @param Index {Array} The list's index when already decoded.
; @param FeedOnly {Boolean} The list comes from the public Atom feed.
_Updater_SelectChannelRelease(Json, Channel, Index := 0, FeedOnly := false) {
	global UPDATER_NO_CHANNEL_RELEASE
	Releases := IsObject(Index) ? Index : _Updater_ReleaseListIndex(Json)
	Tags := []
	for _, Span in Releases
		Tags.Push(_Updater_ReleaseString(Span["members"], "tag_name"))
	Installs := (Position) => _Updater_SpanInstalls(Json, Releases[Position], FeedOnly)
	Best := UpdateChannels_PickLatestWith(Tags, Channel, Installs, &Skipped)
	for _, Position in Skipped {
		Refusal := _Updater_SpanSystemRefusal(Json, Releases[Position])
		if IsObject(Refusal) {
			try LoggerInfo("Updater", "Release {1} needs {2} {3} and this computer has {4}: it is not offered.",
				Tags[Position], Refusal["name"], Refusal["minimum"], Refusal["current"])
		} else {
			try LoggerInfo("Updater", "Release {1} of channel '{2}' carries no {3}; a newer release for another OS only is skipped.",
				Tags[Position], Channel, _Updater_ReleaseAssetName())
		}
	}
	if !Best {
		try LoggerInfo("Updater", "No release of channel '{1}' among the {2} listed.", Channel, Releases.Length)
		return UPDATER_NO_CHANNEL_RELEASE
	}
	return SubStr(Json, Releases[Best]["start"], Releases[Best]["length"])
}

; Reports whether one release object lists an asset of exactly this name. Only
; its assets are decoded, and only for the candidates the channel pick asks
; about; the asset's integrity is _Updater_FindAsset's to check at install.
; @param ReleaseJson {String} One release object of the list.
; @param AssetName {String}
; @param Notes {VarRef} Receives the release's notes, read in the same pass: they
;   state the minimum system, which every candidate is asked about next.
; @returns {Boolean}
_Updater_ReleaseNamesAsset(ReleaseJson, AssetName, &Notes := "") {
	Notes := ""
	try Members := JsonObjectMembers(ReleaseJson, ["assets", "body"])
	catch
		return false
	Notes := _Updater_ReleaseString(Members, "body")
	Assets := Members.Get("assets", 0)
	if !(Assets is Array)
		return false
	for _, Asset in Assets {
		if (Asset is Map) && (Asset.Get("name", "") is String) && (Asset.Get("name", "") == AssetName)
			return true
	}
	return false
}

; Whether one indexed release of a list lists the asset, remembered on its span:
; a cached list keeps its index, so a 304 decodes nothing again.
; @param Json {String} The release list.
; @param Span {Map} The release's index entry ("start", "length", "members").
; @param AssetName {String}
; @returns {Boolean}
_Updater_SpanCarriesAsset(Json, Span, AssetName) {
	if !Span.Has("carries") || (Span["carries"]["name"] !== AssetName) {
		Named := _Updater_ReleaseNamesAsset(SubStr(Json, Span["start"], Span["length"]), AssetName, &Notes)
		Span["carries"] := Map("name", AssetName, "value", Named)
		Span["floors"] := MinimumSystem_Parse(Notes)
	}
	return Span["carries"]["value"]
}

; Reports whether a fetch answered that its channel has no release yet.
_Updater_JsonIsNoChannelRelease(Json) {
	global UPDATER_NO_CHANNEL_RELEASE
	return Json is String && Json == UPDATER_NO_CHANNEL_RELEASE
}

; The user-facing sentence for a channel without any release yet.
_Updater_NoChannelReleaseMessage(Channel) {
	return StrReplace(t("updater.no_release_on_channel"), "{channel}", _Updater_ChannelLabel(Channel))
}

; Lists the releases of a GitHub releases Atom feed as the JSON array the update
; check reads: tag_name, published_at and, as its body, the minimum-system line
; its notes state; newest first as the feed orders them.
; Port of feed_release_list in _shared/updater/engine/release_sources.lua, replaying
; _shared/tests/corpus/updater/check_only_vectors.json: only an entry whose
; alternate link is a release tag of this repository counts, and a tag outside
; [A-Za-z0-9._+-] is dropped.
; @param Body {String} The feed document.
; @param Owner {String} Expected repository owner.
; @param Repo {String} Expected repository name.
; @param Reason {VarRef} Why the feed gives no list.
; @returns {String} The JSON array text; "" when the feed gives no list.
_Updater_ParseReleaseFeed(Body, Owner, Repo, &Detail := "") {
	Detail := ""
	if !(Body is String) || !RegExMatch(Body, "<feed[\s>]") {
		Detail := "not an Atom feed"
		return ""
	}
	Prefix := UPDATER_GITHUB_WEB_ROOT . Owner . "/" . Repo . "/releases/tag/"
	Rows := ""
	Position := 1
	while (Position := RegExMatch(Body, "s)<entry[\s>].*?</entry\s*>", &Entry, Position)) {
		Position += Entry.Len[0]
		Tag := _Updater_FeedEntryTag(Entry[0], Prefix)
		if (Tag == "")
			continue
		Updated := RegExMatch(Entry[0], "<updated[^>]*>\s*([^<]*?)\s*</updated>", &Stamp) ? Stamp[1] : ""
		; Only an ISO timestamp travels: no feed text reaches the JSON unescaped
		if !RegExMatch(Updated, "^[0-9T:.Z+-]+\z")
			Updated := ""
		; Rebuilt from the names and versions read, so no other feed text travels
		Floors := ""
		for Name, Version in MinimumSystem_Parse(Entry[0])
			Floors .= (Floors == "" ? "" : ", ") . Name . " " . Version
		Rows .= (Rows == "" ? "" : ",") . '{"tag_name":"' . Tag . '","published_at":"' . Updated . '"'
			. (Floors == "" ? "" : ',"body":"Minimum system: ' . Floors . '"') . '}'
	}
	if (Rows == "") {
		Detail := "an Atom feed without a release of " . Owner . "/" . Repo
		return ""
	}
	return "[" . Rows . "]"
}

; The release tag a feed entry's alternate link names under the repository's tag
; prefix, or "" when it names none.
; @param Entry {String} One <entry> element.
; @param Prefix {String} The repository's release tag URL prefix.
; @returns {String}
_Updater_FeedEntryTag(Entry, Prefix) {
	Position := 1
	while (Position := RegExMatch(Entry, "<link[\s/][^>]*>", &Link, Position)) {
		Position += Link.Len[0]
		Rel := _Updater_FeedAttribute(Link[0], "rel")
		if (Rel != "" && Rel != "alternate")
			continue
		Href := _Updater_FeedAttribute(Link[0], "href")
		if (Href == "")
			continue
		if (SubStr(Href, 1, StrLen(Prefix)) !== Prefix)
			return ""
		Tag := _Updater_FeedPercentDecode(SubStr(Href, StrLen(Prefix) + 1))
		return RegExMatch(Tag, "^[A-Za-z0-9._+-]+\z") ? Tag : ""
	}
	return ""
}

; One attribute of a raw start tag, quoted either way; "" when absent.
_Updater_FeedAttribute(StartTag, Name) {
	return RegExMatch(StartTag, "\s" . Name . "\s*=\s*([\x22'])(.*?)\1", &Match) ? Match[2] : ""
}

; Decodes the ASCII percent escapes of a URL path segment. Any other escape stays
; as text, which the tag rule then refuses.
_Updater_FeedPercentDecode(Segment) {
	Out := "", Position := 1
	while (Found := RegExMatch(Segment, "%([0-7][0-9A-Fa-f])", &Escape, Position)) {
		Code := Integer("0x" . Escape[1])
		Out .= SubStr(Segment, Position, Found - Position) . (Code > 0 ? Chr(Code) : Escape[0])
		Position := Found + Escape.Len[0]
	}
	return Out . SubStr(Segment, Position)
}

; Interprets the feed's response like _Updater_InterpretResponse does the API's:
; the channel's latest release as a single object, with the other channels kept
; on the request. Nothing is cached: the list is no copy of the API's.
; @returns {String} The release object; UPDATER_NO_CHANNEL_RELEASE; "" on a failure.
_Updater_InterpretFeedResponse(Status, Body, Channel, Request) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	if (Status == 0) {
		try LoggerInfo("Updater", "The public release feed gave no HTTP response.")
		return ""
	}
	if (Status != 200) {
		try LoggerWarn("Updater", "The public release feed answered HTTP {1}.", Status)
		_Updater_RecordServerUnavailable(Request, Status)
		return ""
	}
	List := _Updater_ParseReleaseFeed(Body, UPDATER_GH_OWNER, UPDATER_GH_REPO, &Detail)
	if (List == "") {
		try LoggerWarn("Updater", "The public release feed gives no list: {1}.", Detail)
		return ""
	}
	Index := _Updater_ReleaseListIndex(List)
	_Updater_RecordOtherChannels(Request, List, Channel, Index, true)
	return _Updater_SelectChannelRelease(List, Channel, Index, true)
}

; Reads the public feed as the same completion path as an API check; OnJson gets
; what _Updater_InterpretFeedResponse returns.
; @param Channel {String}
; @param Request {Object}
; @param OnJson {Func} Called as (Json, Request, Terminal).
; @returns {Object|Integer} The request owner, or 0.
_Updater_FetchFeedJsonAsync(Channel, Request, OnJson) {
	Owner := _Updater_RegisterAsyncRequestOwner(0, Channel, OnJson, Updater_ReleaseFeedUrl(), Request)
	if !IsObject(Owner) {
		_Updater_InvokeAsyncOnJson(OnJson, "", Request, 0, "invalid feed check ownership")
		return 0
	}
	Owner.Record["feed"] := true
	_Updater_SendOwnedAsyncRequest(Owner, _Updater_PollAsync,
		"Async feed check dispatch", _Updater_PrepareFeedAsyncTransport)
	return Owner
}

; Async, non-blocking sibling of Updater_FetchLatestJson. Dispatches the GitHub
; Releases request in a tree-owned curl child and returns at once;
; OnJson(Json) is invoked later from a poll timer once the response completes
; (Json == "" on any failure). This is what the background poller uses, so a
; slow or stalled network can never block the AHK main thread — and therefore
; never freeze keyboard remapping. User-initiated paths keep the synchronous
; fetch (bounded timeouts, the user is actively waiting on the click). Mirrors
; the WinHTTP-async + SetTimer-poll pattern used in modules/llm.
_Updater_FetchLatestJsonAsync(Channel, Request, OnJson) {
	Url := Updater_ReleaseApiUrl()
	; Publish exact cancellation ownership before the first COM call. Open(),
	; header configuration and cache-header application can pump messages; a
	; suspend reached from that re-entrancy must find this request in the shared
	; registry before any transport effect starts.
	Owner := _Updater_RegisterAsyncRequestOwner(
		0, Channel, OnJson, Url, Request)
	if !IsObject(Owner) {
		_Updater_InvokeAsyncOnJson(OnJson, "", Request, 0,
			"invalid async check ownership")
		return 0
	}
	_Updater_SendOwnedAsyncRequest(Owner, _Updater_PollAsync,
		"Async check dispatch", _Updater_PrepareLatestAsyncTransport)
	return Owner
}

; Publishes one opaque exact owner before transport construction or Send.
; Immutable request provenance lives with the record so completion,
; cancellation and setup failure all answer the same callback exactly once.
_Updater_RegisterAsyncRequestOwner(Http, Channel, OnJson, Url, Request) {
	NetworkStart := A_TickCount
	global _UpdaterAsyncRequests, _UpdaterAsyncCounter
	global _UpdaterAsyncAdmissionBoundary
	global _UpdaterActiveAsyncTerminalDeliveryCount
	global UPDATER_REQUEST_POLICY_ALLOW
	if !_Updater_RequestContextValid(Request) {
		try LoggerError("Updater", "Async request registration refused malformed provenance.")
		return 0
	}
	if ((!IsObject(Http)
			and !(Type(Http) == "Integer" and Http == 0))
		or !IsObject(OnJson)
		or !(Channel is String)
		or !(Url is String)) {
		try LoggerError("Updater", "Async request registration refused malformed transport ownership.")
		return 0
	}
	Record := Map(
		"http", Http,
		"network_start_tick", NetworkStart,
		"channel", Channel,
		"on_json", OnJson,
		"url", Url,
		"polls", 0,
		"request", Request,
		"send_leased", false,
		"cancel_terminal", 0,
		"terminal_claimed", false,
		"poll_fn", 0)
	Owner := { Id: 0, Record: Record }
	PreviousCritical := A_IsCritical
	AdmissionReason := ""
	Published := false
	Critical("On")
	try {
		if (IsObject(_UpdaterAsyncAdmissionBoundary)
			and _UpdaterAsyncAdmissionBoundary.HasOwnProp("Reason")
			and _UpdaterAsyncAdmissionBoundary.Reason is String) {
			AdmissionReason := _UpdaterAsyncAdmissionBoundary.Reason
			; Refusal owns a callback before registry absence becomes visible.
			Record["terminal_claimed"] := true
			_UpdaterActiveAsyncTerminalDeliveryCount += 1
		} else if (_Updater_RequestPolicy(Request) == UPDATER_REQUEST_POLICY_ALLOW) {
			_UpdaterAsyncCounter += 1
			Owner.Id := _UpdaterAsyncCounter
			_UpdaterAsyncRequests[Owner.Id] := Record
			Published := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if Published
		return Owner
	if (AdmissionReason != "") {
		Cancellation := _Updater_NewAsyncCancellation(AdmissionReason)
		_Updater_DeliverAsyncCancellationRecord(Record, Cancellation)
		Owner.TerminalDelivered := true
		return Owner
	}
	return 0
}

; Compatibility leaf for tests and callers that need only the numeric id.
_Updater_RegisterAsyncRequest(Http, Channel, OnJson, Url, Request) {
	Owner := _Updater_RegisterAsyncRequestOwner(
		Http, Channel, OnJson, Url, Request)
	return IsObject(Owner) ? Owner.Id : 0
}

_Updater_AsyncRequestOwned(Owner) {
	global _UpdaterAsyncRequests
	if (Type(Owner) != "Object"
		or !Owner.HasOwnProp("Id")
		or !Owner.HasOwnProp("Record")
		or Owner.Id <= 0
		or !(Owner.Record is Map))
		return false
	PreviousCritical := A_IsCritical
	Owned := false
	Critical("On")
	try {
		Owned := _UpdaterAsyncRequests.Has(Owner.Id)
			and ObjPtr(_UpdaterAsyncRequests[Owner.Id]) == ObjPtr(Owner.Record)
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Owned
}

; Acquires the exact record's operation lease. The historical "send" name is
; retained because this closes the claim-to-Send bug, but the same lease is also
; used by response polls: cancellation may detach registry admission at once,
; yet it must not Abort or callback while a COM frame still owns the transport.
_Updater_AcquireAsyncSendLease(Owner) {
	global _UpdaterAsyncRequests, _UpdaterActiveSendLeaseCount
	if (Type(Owner) != "Object"
		or !Owner.HasOwnProp("Id")
		or !Owner.HasOwnProp("Record")
		or !(Owner.Record is Map))
		return false
	Record := Owner.Record
	PreviousCritical := A_IsCritical
	Acquired := false
	Critical("On")
	try {
		if (_UpdaterAsyncRequests.Has(Owner.Id)
			and ObjPtr(_UpdaterAsyncRequests[Owner.Id]) == ObjPtr(Record)
			and !Record.Get("send_leased", false)) {
			Record["send_leased"] := true
			_UpdaterActiveSendLeaseCount += 1
			Acquired := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Acquired
}

; The Send decision is one atomic compare-and-commit against both exact registry
; ownership and any cancellation recorded while preparation pumped messages.
_Updater_CommitAsyncSendLease(Owner) {
	global _UpdaterAsyncRequests
	if (Type(Owner) != "Object"
		or !Owner.HasOwnProp("Id")
		or !Owner.HasOwnProp("Record")
		or !(Owner.Record is Map))
		return false
	Record := Owner.Record
	PreviousCritical := A_IsCritical
	Committed := false
	Critical("On")
	try {
		if (Record.Get("send_leased", false)
			and !IsObject(Record.Get("cancel_terminal", 0))
			and _UpdaterAsyncRequests.Has(Owner.Id)
			and ObjPtr(_UpdaterAsyncRequests[Owner.Id]) == ObjPtr(Record)) {
			Committed := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Committed
}

; Holds the global count until deferred Abort and callback return. A later
; lifecycle boundary must not mistake an empty registry for COM quiescence while
; the lower frame is still unwinding its exact cancellation terminal.
_Updater_ReleaseAsyncSendLease(Owner) {
	global _UpdaterActiveSendLeaseCount
	if (Type(Owner) != "Object"
		or !Owner.HasOwnProp("Record")
		or !(Owner.Record is Map))
		return false
	Record := Owner.Record
	PreviousCritical := A_IsCritical
	Released := false
	Cancellation := 0
	Critical("On")
	try {
		if Record.Get("send_leased", false) {
			Record["send_leased"] := false
			Cancellation := Record.Get("cancel_terminal", 0)
			Record["cancel_terminal"] := 0
			Released := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !Released
		return false
	try {
		if IsObject(Cancellation)
			_Updater_DeliverAsyncCancellationRecord(Record, Cancellation)
	} finally {
		PreviousCritical := A_IsCritical
		Critical("On")
		try _UpdaterActiveSendLeaseCount := Max(
			0, _UpdaterActiveSendLeaseCount - 1)
		finally Critical(PreviousCritical ? PreviousCritical : "Off")
		_Updater_ScheduleDeferredChannelReloadIfReady()
	}
	return IsObject(Cancellation)
}

_Updater_AsyncSendLeaseActive() {
	global _UpdaterActiveSendLeaseCount
	PreviousCritical := A_IsCritical
	Critical("On")
	try return _UpdaterActiveSendLeaseCount > 0
	finally Critical(PreviousCritical ? PreviousCritical : "Off")
}

_Updater_TakeAsyncRequest(Id, ExpectedRecord) {
	global _UpdaterAsyncRequests, _UpdaterActiveAsyncTerminalDeliveryCount
	if (Type(Id) != "Integer" or Id <= 0 or !(ExpectedRecord is Map))
		return false
	PreviousCritical := A_IsCritical
	Taken := false
	Critical("On")
	try {
		if (_UpdaterAsyncRequests.Has(Id)
			and ObjPtr(_UpdaterAsyncRequests[Id]) == ObjPtr(ExpectedRecord)) {
			_UpdaterAsyncRequests.Delete(Id)
			if !ExpectedRecord.Get("terminal_claimed", false) {
				ExpectedRecord["terminal_claimed"] := true
				_UpdaterActiveAsyncTerminalDeliveryCount += 1
			}
			Taken := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Taken
}

; Arms only while the same object still owns Id. Keeping the exact bound timer
; on the record lets cancellation disarm the one successor it is retiring.
_Updater_RearmOwnedPoll(Id, ExpectedRecord, PollFn, DelayMs) {
	global _UpdaterAsyncRequests
	if (Type(Id) != "Integer"
		or Id <= 0
		or !(ExpectedRecord is Map)
		or !IsObject(PollFn)
		or Type(DelayMs) != "Integer"
		or DelayMs <= 0)
		return false
	PreviousCritical := A_IsCritical
	Armed := false
	ArmErr := 0
	Critical("On")
	try {
		if (_UpdaterAsyncRequests.Has(Id)
			and ObjPtr(_UpdaterAsyncRequests[Id]) == ObjPtr(ExpectedRecord)) {
			ExpectedRecord["poll_fn"] := PollFn
			try {
				SetTimer(PollFn, -DelayMs)
				Armed := true
			} catch as Err {
				ExpectedRecord["poll_fn"] := 0
				ArmErr := Err
			}
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if IsObject(ArmErr)
		try LoggerError("Updater", "Could not arm async response poll: {1}.", ArmErr.Message)
	return Armed
}

_Updater_AbortAsyncTransport(Record, Context) {
	if !(Record is Map) or !IsObject(Record.Get("http", 0))
		return false
	try {
		Record["http"].Abort()
		return true
	} catch as AbortErr {
		try LoggerError("Updater", "Async transport Abort failed during {1}: {2}.", Context, AbortErr.Message)
		return false
	}
}

_Updater_DeferLeasedAsyncCancellation(Record, Cancellation) {
	if !(Record is Map) or !IsObject(Cancellation)
		return false
	PreviousCritical := A_IsCritical
	Deferred := false
	Critical("On")
	try {
		if Record.Get("send_leased", false) {
			if !IsObject(Record.Get("cancel_terminal", 0))
				Record["cancel_terminal"] := Cancellation
			Deferred := true
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return Deferred
}

; One direct cancellation terminal: stop the exact timer successor, abort the
; detached transport, then callback outside Critical. Leased records reach this
; same path only after their COM frame has returned.
_Updater_DeliverAsyncCancellationRecord(Record, Cancellation) {
	if !(Record is Map and Record.Has("on_json") and Record.Has("request")) {
		try LoggerError("Updater", "Cancelled async request lacked callback provenance.")
		if Record is Map
			_Updater_EndAsyncTerminalRecord(Record)
		return false
	}
	; Abort and callback may both pump the deferred Reload continuation. Publish
	; terminal ownership before either effect can observe a false quiescence.
	_Updater_ClaimAsyncTerminalRecord(Record)
	if IsObject(Record.Get("poll_fn", 0))
		try SetTimer(Record["poll_fn"], 0)
	_Updater_AbortAsyncTransport(Record, "async cancellation")
	return _Updater_InvokeAsyncOnJson(Record["on_json"], "",
		Record["request"], Cancellation, "async cancellation", Record)
}

_Updater_PrepareLatestAsyncTransport(Owner, FactoryFn := 0) {
	global _UpdaterFetchCache
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS
	global UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS
	Record := Owner.Record
	if IsObject(Record["request"]) && Record["request"].HasOwnProp("NetworkFailureReport")
		Record["request"].DeleteProp("NetworkFailureReport")
	Req := IsObject(FactoryFn)
		? FactoryFn.Call()
		: CurlAsyncRequest()
	if !IsObject(Req)
		throw TypeError("Async transport factory did not return an object")
	; Publish the exact transport immediately after construction. Every later
	; COM call is now reachable through the already-published registry owner.
	Record["http"] := Req
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Req.Open("GET", Record["url"], true)
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Req.SetRequestHeader("Accept", "application/vnd.github+json")
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Req.SetRequestHeader("User-Agent", "ErgoptiPlus-Updater/1.0")
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	; The actual request owns full native routing; explicit factories retain
	; their original fixed-route test/compatibility surface.
	if !IsObject(FactoryFn) {
		Req.SetManagedRouting(0, () => _Updater_AsyncRequestOwned(Owner))
		Req.SetDeadline(Record["network_start_tick"], UPDATER_HTTP_RESOLVE_TIMEOUT_MS + UPDATER_HTTP_CONNECT_TIMEOUT_MS
			+ UPDATER_HTTP_SEND_TIMEOUT_MS + UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
	} else {
		Proxy := SystemProxy_ForUrl(Record["url"])
		if (Proxy != "")
			Req.SetProxy(Proxy)
	}
	Req.SetTimeouts(UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS,
		UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Cached := _Updater_FetchCacheEntry(Record["channel"], Record["url"])
	if IsObject(Cached) {
		Etag := Cached.Etag
		if (Etag is String and Etag != "")
			Req.SetRequestHeader("If-None-Match", Etag)
	}
	return _Updater_AsyncRequestOwned(Owner) ? Req : 0
}

; The feed's transport: the list's, asking for Atom. No validator: the feed has
; no copy to answer a 304 from.
_Updater_PrepareFeedAsyncTransport(Owner, FactoryFn := 0) {
	return _Updater_PrepareReleasesListAsyncTransport(Owner, FactoryFn, "application/atom+xml")
}

_Updater_PrepareReleasesListAsyncTransport(Owner, FactoryFn := 0, Accept := "application/vnd.github+json") {
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS
	global UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS
	Record := Owner.Record
	if IsObject(Record["request"]) && Record["request"].HasOwnProp("NetworkFailureReport")
		Record["request"].DeleteProp("NetworkFailureReport")
	Req := IsObject(FactoryFn)
		? FactoryFn.Call()
		: CurlAsyncRequest()
	if !IsObject(Req)
		throw TypeError("Async transport factory did not return an object")
	Record["http"] := Req
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Req.Open("GET", Record["url"], true)
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Req.SetRequestHeader("Accept", Accept)
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	Req.SetRequestHeader("User-Agent", "ErgoptiPlus-Updater/1.0")
	if !_Updater_AsyncRequestOwned(Owner)
		return 0
	; The actual request owns full native routing; explicit factories retain
	; their original fixed-route test/compatibility surface.
	if !IsObject(FactoryFn) {
		Req.SetManagedRouting(0, () => _Updater_AsyncRequestOwned(Owner))
		Req.SetDeadline(Record["network_start_tick"], UPDATER_HTTP_RESOLVE_TIMEOUT_MS + UPDATER_HTTP_CONNECT_TIMEOUT_MS
			+ UPDATER_HTTP_SEND_TIMEOUT_MS + UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
	} else {
		Proxy := SystemProxy_ForUrl(Record["url"])
		if (Proxy != "")
			Req.SetProxy(Proxy)
	}
	Req.SetTimeouts(UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS,
		UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
	return _Updater_AsyncRequestOwned(Owner) ? Req : 0
}

_Updater_FailOwnedAsyncDispatch(Owner, FailureContext, FailureErr) {
	if (Type(Owner) != "Object"
		or !Owner.HasOwnProp("Id")
		or !Owner.HasOwnProp("Record")
		or !(Owner.Record is Map))
		return false
	Record := Owner.Record
	if !_Updater_TakeAsyncRequest(Owner.Id, Record)
		return false
	_Updater_AbortAsyncTransport(Record, FailureContext)
	Detail := IsObject(FailureErr) and FailureErr.HasProp("Message")
		? FailureErr.Message
		: FailureErr . ""
	try LoggerDebug("Updater", "{1} failed: {2}.", FailureContext, Detail)
	_Updater_InvokeAsyncOnJson(Record["on_json"], "", Record["request"],
		0, FailureContext . " failure", Record)
	return false
}

_Updater_SendOwnedAsyncRequest(Owner, PollFn, FailureContext, PrepareFn := 0) {
	if (Type(Owner) != "Object"
		or !Owner.HasOwnProp("Record")
		or !(Owner.Record is Map))
		return false
	if !IsObject(PollFn)
		return _Updater_FailOwnedAsyncDispatch(
			Owner, FailureContext, TypeError("Async request requires a poll callback"))
	if !_Updater_AcquireAsyncSendLease(Owner)
		return false
	Record := Owner.Record
	SendCommitted := false
	SendError := 0
	FailurePhase := "preparation"
	CancelledDuringLease := false
	try {
		Http := IsObject(PrepareFn)
			? PrepareFn.Call(Owner)
			: Record.Get("http", 0)
		if !IsObject(Http)
			throw Error("Async transport preparation did not return a transport")
		Record["http"] := Http
		FailurePhase := "Send"
		SendCommitted := _Updater_CommitAsyncSendLease(Owner)
		if SendCommitted
			Http.Send()
	} catch as Err {
		SendError := Err
	} finally {
		CancelledDuringLease := _Updater_ReleaseAsyncSendLease(Owner)
	}
	; Cancellation owns the terminal and wins over a simultaneous preparation or
	; Send exception. The lease release already performed Abort + callback.
	if CancelledDuringLease
		return false
	if IsObject(SendError)
		return _Updater_FailOwnedAsyncDispatch(
			Owner, FailureContext . " " . FailurePhase, SendError)
	if !SendCommitted {
		if _Updater_AsyncRequestOwned(Owner)
			return _Updater_FailOwnedAsyncDispatch(
				Owner, FailureContext . " Send commit",
				Error("Send commit was refused without a terminal owner"))
		return false
	}
	if !_Updater_AsyncRequestOwned(Owner)
		return false
	PollStarted := false
	try PollStarted := _Updater_ResultSucceeded(PollFn.Call(Owner.Id))
	catch as Err {
		return _Updater_FailOwnedAsyncDispatch(
			Owner, FailureContext . " poll handoff", Err)
	}
	if !PollStarted and _Updater_AsyncRequestOwned(Owner)
		return _Updater_FailOwnedAsyncDispatch(
			Owner, FailureContext . " poll handoff",
			Error("Poll callback returned an unsuccessful result"))
	return PollStarted
}

; Non-blocking completion poll for one in-flight async update check. Asks WinHTTP
; "is the response ready?" via WaitForResponse(0) (0 = do not wait); re-arms
; itself until ready, then interprets the response and fires the stored OnJson.
; A throw means the request errored (DNS / connect / timeout) — treated as a
; failure that yields OnJson(""). UPDATER_ASYNC_MAX_POLLS is a belt-and-suspenders
; cap so a wedged request can never leave a poll timer running forever.
; The async update check polls on a timer, and each tick calls
; WaitForResponse(0) on a COM object. A COM call that blocks stalls the whole
; message pump — the same failure mode the Ollama busy-loop fix addressed — and
; this path had no segment, so a stall here was invisible and looked like general
; sluggishness. Two QPC reads; the log line is gated by the profiler floor.
_Updater_PollAsync(id) {
	global _UpdaterAsyncRequests, UPDATER_ASYNC_POLL_MS, UPDATER_ASYNC_MAX_POLLS
	PreviousCritical := A_IsCritical
	rec := 0
	Critical("On")
	try {
		if _UpdaterAsyncRequests.Has(id)
			rec := _UpdaterAsyncRequests[id]
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !(rec is Map)
		return false
	Owner := { Id: id, Record: rec }
	_hpUpdaterPoll := HotPath_Now()
	if !_Updater_AcquireAsyncSendLease(Owner)
		return false
	ready := false
	failed := false
	Rearmed := false
	ArmFailed := false
	Status := 0
	Body := ""
	Etag := ""
	RateLimit := 0
	CancelledDuringLease := false
	try {
		http := rec.Get("http", 0)
		if !IsObject(http)
			throw TypeError("Async poll record has no transport")
		ready := http.WaitForResponse(0)
		if !ready {
			rec["polls"] += 1
			if (rec["polls"] > UPDATER_ASYNC_MAX_POLLS) {
				failed := true
				try LoggerWarn("Updater", "Async check exceeded its poll budget — aborting.")
			} else {
				PollFn := _Updater_PollAsync.Bind(id)
				Rearmed := _Updater_RearmOwnedPoll(
					id, rec, PollFn, UPDATER_ASYNC_POLL_MS)
				ArmFailed := !Rearmed
			}
		} else {
			try Etag := http.GetResponseHeader("ETag")
			RateLimit := _Updater_ReadRateLimit(http)
			Status := http.Status
			if (http is CurlAsyncRequest) && !http.ResponseEncodingValid
				throw Error("The managed async latest-release response bytes are not valid UTF-8.")
			Body := http.ResponseText
		}
	} catch as Err {
		failed := true
		try LoggerDebug("Updater", "Async check failed: {1}.", Err.Message)
	} finally {
		CancelledDuringLease := _Updater_ReleaseAsyncSendLease(Owner)
	}
	if CancelledDuringLease
		return false
	if Rearmed {
		; The re-arm exit is the one that runs on EVERY tick but the last, so
		; leaving it unmeasured would attribute the poll cost to the single
		; completion tick and report the path as fast.
		HotPath_LogIfSlow("Updater.Poll", _hpUpdaterPoll, "re-armed")
		return true
	}
	if ArmFailed
		return _Updater_FailOwnedAsyncDispatch(
			Owner, "Async poll handoff",
			Error("Could not arm the next async response poll"))
	Channel  := rec["channel"]
	Url      := rec["url"]
	Request  := rec["request"]
	Json := ""
	if (!failed and ready) {
		try {
			Json := rec.Get("feed", false)
				? _Updater_InterpretFeedResponse(Status, Body, Channel, Request)
				: _Updater_InterpretResponse(Status, Body, Etag, Channel, Url, Request, RateLimit)
		} catch as Err {
			try LoggerDebug("Updater", "Async response read failed: {1}.", Err.Message)
			Json := ""
		}
	}
	if Json == ""
		_Updater_AttachManagedNetworkFailure(Owner)
	if !_Updater_TakeAsyncRequest(id, rec)
		return false
	if failed
		_Updater_AbortAsyncTransport(rec, "async poll failure")
	_Updater_InvokeAsyncOnJson(rec["on_json"], Json, Request, 0,
		"async background completion", rec)
	HotPath_LogIfSlow("Updater.Poll", _hpUpdaterPoll, failed ? "failed" : "completed")
	return true
}

; Abandons every in-flight async update check. Called when background checks are
; stopped (e.g. the user switches the cadence to "never") so a response landing
; after the fact cannot still pop a notification. Dropping the registry entry
; releases the WinHTTP object; any pending poll timer no-ops on its next tick
; because the id is gone.
; The swap itself is side-effect free beyond atomic state publication. Callers
; own Critical so the replacement Map and generation invalidation are one
; indivisible boundary; callbacks are delivered only after Critical is restored.
_Updater_SwapAsyncRequestsForBoundary(Reason, ReplacementRequests) {
	global _UpdaterAsyncRequests, _UpdaterPauseGeneration
	global _UpdaterBackgroundGeneration, _UpdaterPendingReleaseNotification
	global _UpdaterActiveAsyncTerminalDeliveryCount
	global UPDATER_CANCEL_REASON_SUSPEND, UPDATER_REQUEST_ORIGIN_MANUAL, _UpdaterDownloadRequest
	if !(ReplacementRequests is Map)
		throw TypeError("Updater replacement registry must be a Map")
	PendingRequests := _UpdaterAsyncRequests
	if (Reason == UPDATER_CANCEL_REASON_SUSPEND) {
		_UpdaterPauseGeneration += 1
		; A manual request runs through a pause (UPD-2): it keeps its owner and
		; its poll; the background checks stop, and so does an install's own
		; request, which the self-update transaction cancels at a pause.
		Install := IsSet(_UpdaterDownloadRequest) ? _UpdaterDownloadRequest : 0
		Kept := Map()
		for Id, Record in PendingRequests {
			if (Record is Map) && _Updater_RequestContextValid(Record.Get("request", 0))
					&& Record["request"].Origin == UPDATER_REQUEST_ORIGIN_MANUAL
					&& !(IsObject(Install) && Record["request"] == Install)
				Kept[Id] := Record
		}
		for Id, Record in Kept {
			PendingRequests.Delete(Id)
			ReplacementRequests[Id] := Record
		}
	}
	_UpdaterBackgroundGeneration += 1
	_UpdaterPendingReleaseNotification := 0
	; Claim non-leased terminals before an empty replacement becomes visible.
	; Leased records remain covered by the send count and claim on lease release.
	for _Id, Record in PendingRequests {
		if !(Record is Map) or Record.Get("send_leased", false)
			continue
		if !Record.Get("terminal_claimed", false) {
			Record["terminal_claimed"] := true
			_UpdaterActiveAsyncTerminalDeliveryCount += 1
		}
	}
	_UpdaterAsyncRequests := ReplacementRequests
	return PendingRequests
}

_Updater_DeliverCancelledAsyncRequests(PendingRequests, Reason := "") {
	if !(PendingRequests is Map)
		return false
	for _Id, Record in PendingRequests {
		Cancellation := _Updater_NewAsyncCancellation(Reason)
		if _Updater_DeferLeasedAsyncCancellation(Record, Cancellation)
			continue
		_Updater_DeliverAsyncCancellationRecord(Record, Cancellation)
	}
	if PendingRequests.Count > 0
		try LoggerDebug("Updater", "Cancelled {1} in-flight async update request(s) (reason: {2}).", PendingRequests.Count, Reason == "" ? "stopped" : Reason)
	return true
}

_Updater_CancelAsyncChecks(Reason := "") {
	global _UpdaterAsyncRequests
	PreviousCritical := A_IsCritical
	Critical("On")
	try Pending := _Updater_SwapAsyncRequestsForBoundary(Reason, Map())
	finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	return _Updater_DeliverCancelledAsyncRequests(Pending, Reason)
}

; Aborts an in-flight self-update staging worker because the process is going
; away. Wired into the driver's single OnExit handler (Ergopti_OnShutdown).
;
; Reload() and ExitApp() tear the process down WITHOUT running any per-module
; destructor, and Reload is this driver's standard "apply settings" mechanism —
; it also fires automatically from the keyboard-layout watcher. The download
; transaction, however, lives entirely in process-local state
; (_UpdaterDownloadInProgress plus the ShellRunner task in
; _UpdaterDownloadWorker). Once staging succeeds, _UpdaterSwapOwner replaces
; that callback ownership with an exact native process HANDLE. A normal
; Reload/quit must terminate whichever child currently owns the transaction;
; only the updater ExitIntent path may transfer the acknowledged swapper after
; every shutdown refusal gate has passed.
;
; Killing the child and logging a WARNING makes the interrupted update visible
; instead of vanishing. Never throws: an OnExit callback that throws is
; swallowed by AHK and can hang the exit.
_Updater_AbortStagingOnExit() {
	try {
		_Updater_CancelSelfUpdateTransaction(
			"Update transaction aborted during ordinary process exit; its exact child owner was terminated.",
			false)
		if !_Updater_RetrySwapCleanupDebt()
			try LoggerError("Updater",
				"Updater swap cleanup remained incomplete at process exit.")
	}
}

; Async, non-blocking sibling of Updater_FetchReleasesListJson. Dispatches the
; GitHub releases-list request in a tree-owned curl child and returns
; at once; OnJson(Json) is invoked from a poll timer once the response completes
; (Json == "" on any failure). Its only caller, the native Versions window,
; was removed on 2026-11-21; the transport tests still pin it.
_Updater_FetchReleasesListJsonAsync(Channel, Request, OnJson) {
	Url := Updater_ReleaseApiUrl()
	Owner := _Updater_RegisterAsyncRequestOwner(
		0, Channel, OnJson, Url, Request)
	if !IsObject(Owner) {
		_Updater_InvokeAsyncOnJson(OnJson, "", Request, 0,
			"invalid releases-list ownership")
		return 0
	}
	; Use the same pre-effect registry owner as the latest-release fetch.
	; _Updater_CancelAsyncChecks drains only that registry, so every transport
	; must be present there before construction, Open, headers or Send.
	_Updater_SendOwnedAsyncRequest(Owner,
		_Updater_PollReleasesListAsync, "Async releases-list dispatch",
		_Updater_PrepareReleasesListAsyncTransport)
	return Owner
}

; Non-blocking completion poll for one in-flight async releases-list fetch.
; Mirrors _Updater_PollAsync — including its registry-based cancellation: a tick
; whose id has been dropped from _UpdaterAsyncRequests no-ops — but without the
; ETag / _InterpretResponse machinery (the releases list is always returned in
; full — no 304 caching).
_Updater_PollReleasesListAsync(id) {
	global _UpdaterAsyncRequests, UPDATER_ASYNC_POLL_MS, UPDATER_ASYNC_MAX_POLLS
	PreviousCritical := A_IsCritical
	rec := 0
	Critical("On")
	try {
		if _UpdaterAsyncRequests.Has(id)
			rec := _UpdaterAsyncRequests[id]
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
	if !(rec is Map)
		return false
	Owner := { Id: id, Record: rec }
	if !_Updater_AcquireAsyncSendLease(Owner)
		return false
	ready  := false
	failed := false
	Rearmed := false
	ArmFailed := false
	Status := 0
	Body := ""
	CancelledDuringLease := false
	try {
		Req := rec.Get("http", 0)
		if !IsObject(Req)
			throw TypeError("Async releases-list poll record has no transport")
		ready := Req.WaitForResponse(0)
		if !ready {
			rec["polls"] += 1
			if (rec["polls"] > UPDATER_ASYNC_MAX_POLLS) {
				failed := true
				try LoggerWarn("Updater", "Async releases-list exceeded poll budget — aborting.")
			} else {
				PollFn := _Updater_PollReleasesListAsync.Bind(id)
				Rearmed := _Updater_RearmOwnedPoll(
					id, rec, PollFn, UPDATER_ASYNC_POLL_MS)
				ArmFailed := !Rearmed
			}
		} else {
			Status := Req.Status
			if (Req is CurlAsyncRequest) && !Req.ResponseEncodingValid
				throw Error("The managed async releases-list response bytes are not valid UTF-8.")
			Body := Req.ResponseText
		}
	} catch as Err {
		failed := true
		try LoggerDebug("Updater", "Async releases-list poll failed: {1}.", Err.Message)
	} finally {
		CancelledDuringLease := _Updater_ReleaseAsyncSendLease(Owner)
	}
	if CancelledDuringLease
		return false
	if Rearmed
		return true
	if ArmFailed
		return _Updater_FailOwnedAsyncDispatch(
			Owner, "Async releases-list poll handoff",
			Error("Could not arm the next async releases-list response poll"))
	Request := rec["request"]
	Url := rec["url"]
	Json := ""
	if (!failed and ready) {
		try {
			if (Status == 200) {
				Json := Body
			} else {
				try LoggerWarn("Updater", "Releases-list HTTP {1} for '{2}'.", Status, Url)
			}
		} catch as Err {
			try LoggerDebug("Updater", "Async releases-list response read failed: {1}.", Err.Message)
		}
	}
	if Json == ""
		_Updater_AttachManagedNetworkFailure(Owner)
	if !_Updater_TakeAsyncRequest(id, rec)
		return false
	if failed
		_Updater_AbortAsyncTransport(rec, "async releases-list poll failure")
	_Updater_InvokeAsyncOnJson(rec["on_json"], Json, Request, 0,
		"async releases-list completion", rec)
	return true
}

; Fetches the releases LIST endpoint (synchronous, like ``Updater_FetchLatestJson``)
; and returns the raw JSON array string. Returns "" on any error.
Updater_FetchReleasesListJson(Channel := "") {
	Started := A_TickCount
	RequestOwner := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS
	global UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS
	Url := Updater_ReleaseApiUrl()
	Json := ""
	try {
		Req := CurlAsyncRequest()
		Req.SetManagedRouting(0, () => _Updater_RequestPolicy(RequestOwner) == UPDATER_REQUEST_POLICY_ALLOW)
		Req.SetDeadline(Started, UPDATER_HTTP_RESOLVE_TIMEOUT_MS + UPDATER_HTTP_CONNECT_TIMEOUT_MS
			+ UPDATER_HTTP_SEND_TIMEOUT_MS + UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
		Req.Open("GET", Url, true)
		Req.SetRequestHeader("Accept", "application/vnd.github+json")
		Req.SetRequestHeader("User-Agent", "ErgoptiPlus-Updater/1.0")
		; Always-finite timeouts — a 0 in any slot means "infinite" to WinHttp
		; and would let a stalled DNS resolve block the UI thread until the
		; network recovers. See the constants at the top of this file.
		Req.SetTimeouts(UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS,
			UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
		if !Req.Send() || !_HTTP_ManagedWait(Req)
			throw Error("The exact managed updater request refused completion.")
		if _Updater_RequestPolicy(RequestOwner) != UPDATER_REQUEST_POLICY_ALLOW
			return ""
		if !Req.ResponseEncodingValid
			throw Error("The managed releases-list response bytes are not valid UTF-8.")
		if (Req.Status == 200) {
			Json := Req.ResponseText
		} else {
			LoggerWarn("Updater", "Releases list HTTP {1} for '{2}'.", Req.Status, Url)
		}
	} catch as Err {
		LoggerWarn("Updater", "Releases list HTTP request failed: {1}.", Err.Message)
	}
	return Json
}

; Strictly decodes one release document with the shared JSON owner, or returns
; 0 when it is not complete valid JSON. Every metadata field is then read from
; the selected release object itself (never from a nested object such as the
; author or an asset), with its escapes decoded exactly once, as the shared Lua
; release parser does.
; @param Json {String} One release object (or, for tags, a raw release list).
; @returns {Map|Array|Integer|String|Object} The decoded root, or 0.
_Updater_DecodeRelease(Json) {
	if _Updater_JsonPayloadIsFailure(Json)
		return 0
	try return JsonParse(Json)
	catch
		return 0
}

; The release object's own string field; "" for an absent, null or non-string
; value, or when the release is not an object.
_Updater_ReleaseString(Release, Key) {
	if !(Release is Map)
		return ""
	Value := Release.Get(Key, "")
	return Value is String ? Value : ""
}

; Decodes a complete release list once: the exact span of every root object,
; in publication order, with the decoded values of only the named members of
; each release. The whole list is validated, but nothing a reader does not name
; is built: the assets, author and notes of a 6 MB list are never decoded (the
; release list freeze). A document that is not an array of objects offers no
; release at all: a nested array, a scalar or a string that only looks like a
; release object never reaches version selection.
; @param Json {String} The release list returned by the GitHub API.
; @param Members {Array} The release members to decode.
; @returns {Array} Maps with "start" and "length" (the raw object span in Json)
;   and "members" (a Map of the named members present).
_Updater_DecodeReleaseList(Json, Members) {
	if _Updater_JsonPayloadIsFailure(Json) || !_Updater_JsonIsList(Json)
		return []
	try return JsonArrayObjectMembers(Json, Members)
	catch
		return []
}

; Splits the top-level JSON array of releases into the exact raw text of each
; root object. Returns an Array of object-JSON strings (see
; _Updater_DecodeReleaseList for what is refused).
_Updater_SplitReleasesArray(Json) {
	out := []
	for _, Span in _Updater_DecodeReleaseList(Json, [])
		out.Push(SubStr(Json, Span["start"], Span["length"]))
	return out
}

; Extracts GitHub's boolean "prerelease" flag (the release workflow sets it
; from the channel's github_prerelease). Channel membership itself is decided
; by the tag, through the shared registry. True only for the release object's
; own Boolean true: the shared parser folds true and the number 1 into one
; value, so the member's own source token is the proof.
_Updater_ParsePrerelease(Json) {
	if _Updater_JsonPayloadIsFailure(Json)
		return false
	try Members := JsonObjectMemberSpans(Json)
	catch
		return false
	return Members.Has("prerelease") && Members["prerelease"]["text"] == "true"
}

; Extracts the "html_url" field from a single-release JSON object.
_Updater_ParseHtmlUrl(Json) {
	if RegExMatch(Json, '"html_url"\s*:\s*"([^"]+)"', &M)
		return M[1]
	return ""
}

; Extracts the release object's own "published_at" timestamp, decoded once.
; Timestamp validation stays with its consumers.
_Updater_ParsePublishedAt(Json) {
	return _Updater_ReleaseMember(Json, "published_at")
}

; One string member of a single release object, validated whole but with only
; that member decoded (a release carries about 60 KB of assets and notes); ""
; when the document is not a complete object or the member is not a string.
_Updater_ReleaseMember(Json, Key) {
	if _Updater_JsonPayloadIsFailure(Json)
		return ""
	try return _Updater_ReleaseString(JsonObjectMembers(Json, [Key]), Key)
	catch
		return ""
}

; Build an array of release records from the raw JSON list. With a ViewChannel,
; the list keeps what that channel's Versions view shows (UpdateChannels_VisibleIn:
; its own releases and those of every more stable channel), so the dev view
; shows every nightly side by side with the stable releases.
;
; Each entry: { Tag, Body, HtmlUrl, PublishedAt, RawJson }. The original
; API order is preserved (GitHub returns most-recent first) so callers do not
; need to sort. RawJson carries the per-release JSON chunk so changelog-list install
; can resolve the authenticated asset via _Updater_FindAsset (AHK-07). The list
; is decoded once; no consumer reads a per-release prerelease flag here. A
; release's Body is decoded from its RawJson on first read: a window lists every
; release but shows one release's notes at a time.
Updater_ParseReleasesList(Json, ViewChannel := "") {
	out := []
	for _, Span in _Updater_DecodeReleaseList(Json, ["tag_name", "published_at"]) {
		Members := Span["members"]
		Tag := _Updater_ReleaseString(Members, "tag_name")
		if (Tag == "")
			continue
		if (ViewChannel != "" and !UpdateChannels_VisibleIn(ViewChannel, Tag))
			continue
		RawJson := SubStr(Json, Span["start"], Span["length"])
		rec := {
			Tag:         Tag,
			HtmlUrl:     _Updater_ParseHtmlUrl(RawJson),
			PublishedAt: _Updater_ReleaseString(Members, "published_at"),
			RawJson:     RawJson
		}
		rec.DefineProp("Body", { get: _Updater_ReleaseRecordBody })
		out.Push(rec)
	}
	return out
}

; The Body getter of a listed release: its own "body", decoded from its RawJson
; once, then kept as the record's plain value. RawJson is a span of the list
; already validated whole, so decoding it cannot fail.
_Updater_ReleaseRecordBody(Record) {
	Body := _Updater_ReleaseString(JsonObjectMembers(Record.RawJson, ["body"]), "body")
	Record.DefineProp("Body", { value: Body })
	return Body
}

; Extracts the release object's own "tag_name", decoded once.
; Handles both a release object and a raw releases array: its first entry
; decides, even when that entry carries no usable tag.
Updater_ParseTagName(Json) {
	if _Updater_JsonPayloadIsFailure(Json)
		return ""
	if !_Updater_JsonIsList(Json)
		return _Updater_ReleaseMember(Json, "tag_name")
	Release := _Updater_DecodeRelease(Json)
	if Release is Array
		Release := Release.Length ? Release[1] : 0
	return _Updater_ReleaseString(Release, "tag_name")
}

; Extracts the release object's own "body" (release notes markdown), decoded
; once by the shared parser. Returns "" when the field is absent, null, not a
; string or empty.
; Carriage returns are kept: the shared release-notes page normalizes line
; endings when rendering.
Updater_ParseBody(Json) {
	if _Updater_JsonPayloadIsFailure(Json)
		return ""
	return _Updater_ReleaseMember(Json, "body")
}

_Updater_AttachManagedNetworkFailure(Owner) {
	global UPDATER_REQUEST_POLICY_ALLOW
	if !_Updater_AsyncRequestOwned(Owner)
		return false
	Request := Owner.Record["request"]
	if !IsObject(Request) || _Updater_RequestPolicy(Request) != UPDATER_REQUEST_POLICY_ALLOW
		return false
	Report := ManagedNetworkFailureWindows_FromTransport(Owner.Record.Get("http", 0),
		() => _Updater_AsyncRequestOwned(Owner) && _Updater_RequestPolicy(Request) == UPDATER_REQUEST_POLICY_ALLOW)
	if !(Report is Map)
		return false
	PreviousCritical := Critical("On")
	try {
		if !_Updater_AsyncRequestOwned(Owner) || _Updater_RequestPolicy(Request) != UPDATER_REQUEST_POLICY_ALLOW
			return false
		Request.NetworkFailureReport := Report
		return true
	} finally Critical(PreviousCritical)
}
