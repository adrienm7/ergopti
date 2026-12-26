; updater/ui/update_check.ahk

; ==============================================================================
; MODULE: Update Check Window
; DESCRIPTION:
; Hosts the shared update-check page (_shared/ui/update_check/) for the tray's
; "Check for updates" row: "checking" for the subscribed channel, then the
; answer (up to date, a release to install, no release on the channel yet, or
; why the check failed), with one line for every other channel whose latest
; release was published after the installed build.
;
; FEATURES & RATIONALE:
; 1. The manual check used to answer with tray balloons, and to start the
;    install prompt on a newer release; the window now carries every answer,
;    centered, and nothing downloads before its Update button.
; 2. Update runs the existing install of the offered release
;    (_Updater_ActivateCachedRelease, then Updater_DownloadAndInstall); a
;    switch goes through the channel owner (Updater_SetChannel), What's new
;    opens the Versions window, and a failure's Report reuses the error
;    window's GitHub report.
; 5. An offered release carries its body with the repository identity the page's
;    link policy needs: the page shows the changelog in place, and a clicked link
;    goes through the allowlist of every manual URL (_Updater_OpenManualUrl).
; 3. One window, bound to the manual check it shows and to an epoch: a late
;    answer of another check, or a message of a closed window, is inert.
; 4. Without WebView2, or when its WebView cannot be created, the window
;    refuses with the shared WebView2 message: it has no native form
;    (maintainer decision 2026-11-21).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\reading_preferences.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\font_scale.ahk

; Geometry is resolved at open time by the existing WebViewHost manifest owner.

; Virtual host for the shared page, mapped to _SharedDir like the error window's
global UC_VHOST             := "ergopti.updatecheck"
global UC_HOST_ACCESS_ALLOW := 1

; The page's actions, each with the phase it needs ("" = any phase)
global UC_PAGE_ACTIONS := Map("close", "", "update", "available", "whats_new", "available",
	"open_url", "available", "switch_channel", "", "report", "error", "open_log", "error")

; The actions that install, refused while the driver is paused: the
; self-update transaction stops at a pause. Every other action runs while
; paused, as on macOS and Linux (UPD-2: a pause stops typing, not what the user
; asks for)
global UC_INSTALL_ACTIONS := Map("update", true)

; The phases an answer may carry, as the page knows them
global UC_ANSWER_STATES := Map("up_to_date", true, "available", true, "no_release", true, "error", true,
	"offline", true, "unavailable", true)

; The reasons a failed check may give, as locale keys the page translates
global UC_REASONS := Map(
	"no_connection", "updater.no_connection",
	"parse_failed",  "updater.parse_failed",
	"unexpected",    "update_check.error_unexpected",
	"rate_limited",  "update_check.error_rate_limited")

; The calm sentences of a missing network and of an unavailable service
; (check_result.lua M.NOTICES)
global UC_NOTICES := Map("offline", "update_check.offline", "unavailable", "update_check.unavailable")

; The offline causes the generic notice covers; a proxy or a blocked host keeps
; its own sentence (check_result.lua GENERIC_OFFLINE_CAUSES)
global UC_GENERIC_OFFLINE_CAUSES := Map("offline", true, "unreachable", true)

; Replaces the window for the tests: called with the state instead of showing it
global _UC_PresentFn := 0

; The manual check the window shows (its request id), its state (the page's
; state message as a Map) and the release an "available" answer offers
global _UC_RequestId := 0
global _UC_State     := 0
global _UC_Release   := 0

; The open window: host Gui and its WebView2
global _UC_Gui         := unset
global _UC_Controller  := unset
global _UC_WebView     := unset
global _UC_MsgSub      := unset
global _UC_WindowEpoch := 0
global _UC_ResetDone   := true
global _UC_RetiredHosts := []
; A synchronous WebView factory pumps messages while its host must stay alive.
global _UC_PendingHost := 0





; =============================
; =============================
; ======= 1/ Public API =======
; =============================
; =============================

; Opens the window, or reuses the open one, showing "checking" for the channel
; of one manual check.
; @param Request {Object} The manual check's request context.
; @param Current {String} The installed version.
; @returns {Boolean} shown
UpdateCheck_Begin(Request, Current) {
	ManagedNetworkTerminalFailure.Retire("updater_check")
	global _UC_RequestId, _UC_Release
	_UC_RequestId := Request.RequestId
	_UC_Release := 0
	return _UpdateCheck_Present(Map("state", "checking", "channel", Request.Channel,
		"current", Current, "latest", "", "others", []), true)
}

; Shows the answer of one manual check. The answer of another check (superseded
; by a later click, or of a window closed meanwhile) is ignored.
; @param Request {Object} The manual check's request context.
; @param Answer {Map} { state, current, latest?, others?, withheld?, reason?, detail?, release?,
;   rate_limited?, server_unavailable?, network_report? }: reason names a
;   UC_REASONS entry for an error, whose evidence turns it into an "offline" or
;   "unavailable" notice (UpdateCheck_ClassifyFailure); release is the offered
;   release object for "available".
; @returns {Boolean} shown
UpdateCheck_ShowResult(Request, Answer) {
	global _UC_Release, _UC_State, UC_ANSWER_STATES, UC_REASONS
	Owner := _UpdateCheck_CaptureActionOwner()
	if (Request.RequestId != Owner.request) {
		LoggerDebug("UpdateCheck", "Discarded the answer of a superseded update check.")
		return false
	}
	Phase := Answer.Get("state", "")
	if !UC_ANSWER_STATES.Get(Phase, false)
		throw ValueError("Unknown update-check answer: " . Phase)
	State := Map("state", Phase, "channel", Request.Channel,
		"current", Answer.Get("current", ""), "latest", Answer.Get("latest", ""),
		"others", Answer.Get("others", []))
	if Answer.Has("withheld")
		State["withheld"] := Answer["withheld"]
	if (Phase == "offline" || Phase == "unavailable")
		throw ValueError("An update-check failure names its reason, not its phase: " . Phase)
	if (Phase == "error") {
		Reason := Answer.Get("reason", "")
		Failure := UpdateCheck_ClassifyFailure(Reason, Answer.Get("rate_limited", false),
			Answer.Get("server_unavailable", false), Answer.Get("network_report", Map()))
		Key := Failure["key"]
		Phase := Failure["state"]
		State["state"] := Phase
		State["reason_key"] := Key
		; A missing network or an unavailable service is no error: neither
		; Report nor today's log is offered for it
		if (Phase == "error") {
			State["detail"] := Key == UC_REASONS[Reason] ? Answer.Get("detail", "") : ""
			State["log_path"] := LoggerTodayLogPath()
		}
		_UpdateCheck_AddHealth(State)
	}
	Release := (Phase == "available") ? Answer["release"] : 0
	if (Phase == "available") {
		State["notes"] := _UpdateCheck_ReleaseNotes(Release)
		if Answer.Get("check_only", false)
			State["check_only"] := true
	}
	LoggerInfo("UpdateCheck", "Update check window: {1} (channel {2}).", Phase, Request.Channel)
	PreviousCritical := Critical("On")
	try {
		if !_UpdateCheck_ActionCurrent(Owner)
			return false
		; An object nobody owns stands for no failure: retiring it does nothing.
		FailureOwner := ManagedNetworkTerminalFailure.Owners.Get("updater_check", {})
		_UC_Release := Release
		_UC_State := State
	} finally Critical(PreviousCritical)
	Current := () => _UC_State == State
	Accepted := _UpdateCheck_Present(State, false, Current)
	; Only the app's error opens the managed failure window; an offline or
	; unavailable notice stays in the update-check window alone
	if Accepted && Phase == "error" && ManagedNetworkFailureWindows_CanonicalReport(Answer.Get("network_report", Map()))
		_UpdateCheck_ShowManagedFailure(Request, State, Answer["network_report"])
	else
		ManagedNetworkTerminalFailure.Retire("updater_check", FailureOwner)
	return Accepted
}

; The reason key of a failed check, by the rule the Lua drivers share
; (_shared/updater/engine/check_result.lua failure_key), both replaying
; check_session_vectors.json failure_reasons (UPD-06): an unreached list names an
; exhausted rate limit, else a canonical network cause the evidence proves; an
; unknown cause proves nothing and keeps the reason's own key.
; @param Reason {String} A UC_REASONS name.
; @param RateLimited {Boolean} The API answered with an exhausted rate limit.
; @param Report {Map|Integer} The canonical managed-network report, or 0.
; @returns {String} key
UpdateCheck_FailureKey(Reason, RateLimited := false, Report := Map(), ServerUnavailable := false) {
	return UpdateCheck_ClassifyFailure(Reason, RateLimited, ServerUnavailable, Report)["key"]
}

; The reason key and the page phase of a failed check, by the rule the Lua
; drivers share (_shared/updater/engine/check_result.lua classify_failure), both
; replaying check_session_vectors.json failure_reasons: only an unreached list
; reads evidence. An exhausted rate limit or an HTTP 5xx is an unavailable
; service; a canonical network cause takes its kind from managed_network.json
; (offline: a calm notice; unavailable: try later; error: its own sentence on
; the error path); an unknown cause proves nothing and stays an error.
; @param Reason {String} A UC_REASONS name.
; @param RateLimited {Boolean} The API answered with an exhausted rate limit.
; @param ServerUnavailable {Boolean} The API answered an HTTP 5xx.
; @param Report {Map|Integer} The canonical managed-network report, or 0.
; @returns {Map} { key, state } where state is "error", "offline" or "unavailable".
UpdateCheck_ClassifyFailure(Reason, RateLimited := false, ServerUnavailable := false, Report := Map()) {
	global UC_REASONS, UC_NOTICES, UC_GENERIC_OFFLINE_CAUSES
	if !UC_REASONS.Has(Reason)
		throw ValueError("Unknown update-check failure reason: " . Reason)
	if (Reason != "no_connection")
		return Map("key", UC_REASONS[Reason], "state", "error")
	if RateLimited
		return Map("key", UC_REASONS["rate_limited"], "state", "unavailable")
	if ServerUnavailable
		return Map("key", UC_NOTICES["unavailable"], "state", "unavailable")
	; A kind proves that the report and its sentence are canonical
	Kind := ManagedNetworkFailureWindows_Kind(Report)
	if (Kind != "" && Report["cause"] != "unknown") {
		if (Kind == "offline")
			return Map("key", UC_GENERIC_OFFLINE_CAUSES.Get(Report["cause"], false) ? UC_NOTICES["offline"]
				: Report["message_key"], "state", "offline")
		if (Kind == "unavailable")
			return Map("key", UC_NOTICES["unavailable"], "state", "unavailable")
		return Map("key", Report["message_key"], "state", "error")
	}
	return Map("key", UC_REASONS[Reason], "state", "error")
}

; Offers a release a manual check found: the window shows it with its Update
; button, the only consent that downloads it.
; @param Release {Object} The published release (Tag, RawJson…).
; @param Request {Object} The manual check's request context.
; @returns {Boolean} shown
UpdateCheck_ShowAvailable(Release, Request) {
	return UpdateCheck_ShowResult(Request, Map("state", "available",
		"current", Updater_CurrentVersion(), "latest", Release.Tag,
		"others", _Updater_RequestOtherChannels(Request), "release", Release,
		"withheld", _Updater_RequestWithheld(Request)))
}

; Closes the window when it still shows a check that ended without an answer
; (cancelled at a suspend boundary or by a channel switch).
; @param Request {Object}
UpdateCheck_Abandon(Request) {
	global _UC_RequestId
	if (Request.RequestId != _UC_RequestId)
		return
	LoggerInfo("UpdateCheck", "The update check was cancelled; its window closes.")
	_UpdateCheck_CloseWindow()
}





; ==================================
; ==================================
; ======= 2/ The Page's Data =======
; ==================================
; ==================================

; What the page's notes pane needs for an offered release.
; @param Release {Object} The offered release.
; @returns {Map} { body, owner, repo }
_UpdateCheck_ReleaseNotes(Release) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	return Map("body", Release.Body, "owner", UPDATER_GH_OWNER, "repo", UPDATER_GH_REPO)
}

; The page's state message. Release text is data: an HTML-safe JSON literal, as
; in the update prompt's seed (_Updater_ReleaseNotesSeed).
; Adds when a check last succeeded, and whether a week of failures may point at
; a firewall (UpdateSchedule_CheckHealth), to a failed answer. An unreadable
; record was logged by its reader and leaves the answer without it.
; @param State {Map} A failed answer's window state; it is modified.
_UpdateCheck_AddHealth(State) {
	Health := Updater_CheckHealth()
	if !IsObject(Health)
		return
	State["stale"] := Health.Stale
	if (Health.LastSuccessAt != "")
		State["last_success_at"] := Health.LastSuccessAt
}

; @param State {Map} The window's state.
; @returns {String} JSON
_UpdateCheck_StateJson(State) {
	Others := ""
	for Entry in State.Get("others", []) {
		Others .= (Others == "" ? "" : ",") . '{"channel":' . JsonStringLiteral(Entry["channel"])
			. ',"tag":' . JsonStringLiteral(Entry["tag"]) . '}'
	}
	Json := '{"type":"state","state":' . JsonStringLiteral(State["state"])
		. ',"channel":' . JsonStringLiteral(State["channel"])
		. ',"current":' . JsonStringLiteral(State.Get("current", ""))
		. ',"latest":' . JsonStringLiteral(State.Get("latest", ""))
		. ',"others":[' . Others . ']'
	if State.Get("check_only", false)
		Json .= ',"check_only":true'
	if State.Has("withheld") && IsObject(State["withheld"]) {
		Withheld := State["withheld"]
		Json .= ',"withheld":{"tag":' . JsonStringLiteral(Withheld["tag"])
			. ',"name":' . JsonStringLiteral(Withheld["name"])
			. ',"minimum":' . JsonStringLiteral(Withheld["minimum"]) . '}'
	}
	if State.Has("notes") {
		Notes := State["notes"]
		Json .= ',"notes":{"body":' . JsonStringLiteral(Notes["body"], true)
			. ',"owner":' . JsonStringLiteral(Notes["owner"], true)
			. ',"repo":' . JsonStringLiteral(Notes["repo"], true) . '}'
	}
	if (State["state"] == "error") {
		Json .= ',"reason_key":' . JsonStringLiteral(State["reason_key"])
			. ',"log_path":' . JsonStringLiteral(State["log_path"])
	} else if (State["state"] == "offline" || State["state"] == "unavailable") {
		; A notice names its sentence only: no log for the page to offer
		Json .= ',"reason_key":' . JsonStringLiteral(State["reason_key"])
	}
	if State.Has("stale")
		Json .= ',"stale":' . (State["stale"] ? "true" : "false")
	if State.Has("last_success_at")
		Json .= ',"last_success_at":' . Integer(State["last_success_at"])
	return Json . '}'
}





; ==============================
; ==============================
; ======= 3/ The Actions =======
; ==============================
; ==============================

; Performs one action of the window, on the answer it holds.
; @param Name {String} One of UC_PAGE_ACTIONS.
; @param Channel {String} The channel of a switch line.
; @param Effects {Map|Integer} Replacements of the effects (tests only): install,
;   changelog, open_url, set_channel, report, open_log, close, refuse_paused.
; @param BornSuspended {Boolean} Whether the driver was paused when the click
;   arrived: an install is then refused visibly (UPD-2 runs the others).
; @param ActionOwner {Object} Optional exact answer captured at dispatch; direct
;   synchronous callers capture the current answer at entry.
; @param Url {String} The clicked link of an open_url action.
; @returns {Map} { ok, missing, closed }
UpdateCheck_Perform(Name, Channel := "", Effects := 0, BornSuspended := false, ActionOwner := unset, Url := "") {
	global UC_PAGE_ACTIONS, UC_INSTALL_ACTIONS
	Outcome := Map("ok", false, "missing", false, "closed", false)
	Owner := IsSet(ActionOwner) ? ActionOwner : _UpdateCheck_CaptureActionOwner()
	if !UC_PAGE_ACTIONS.Has(Name) || !_UpdateCheck_ActionCurrent(Owner)
		return Outcome
	State := Owner.state
	Needs := UC_PAGE_ACTIONS[Name]
	if (Needs != "" and State["state"] != Needs) {
		LoggerWarn("UpdateCheck", "Refused the update-check action '{1}' outside the '{2}' phase.", Name, Needs)
		return Outcome
	}
	Effect(Key, Default) => (Effects is Map && Effects.Has(Key)) ? Effects[Key] : Default
	if (BornSuspended && UC_INSTALL_ACTIONS.Get(Name, false)) {
		Effect("refuse_paused", _Updater_RefuseInstallWhileSuspended).Call()
		return Outcome
	}

	switch Name {
		case "close":
			Effect("close", _UpdateCheck_CloseWindow).Call()
			Outcome["ok"] := true, Outcome["closed"] := true
		case "update":
			if State.Get("check_only", false) {
				LoggerWarn("UpdateCheck", "Refused an update of a release only the public feed announced.")
				return Outcome
			}
			if Effect("install", _UpdateCheck_Install).Call(Owner.release) {
				Outcome["ok"] := true
				; A synchronous install callback can open a new check. Its window
				; never inherits the old action's completion/close authority.
				if _UpdateCheck_ActionCurrent(Owner) {
					Effect("close", _UpdateCheck_CloseWindow).Call()
					Outcome["closed"] := true
				}
			}
		case "whats_new":
			Effect("changelog", Changelog_Open).Call(State["channel"])
			Outcome["ok"] := true
		case "open_url":
			Outcome["ok"] := Effect("open_url", _UpdateCheck_OpenUrl).Call(Url) ? true : false
		case "switch_channel":
			if !_UpdateCheck_Lists(Channel, State) {
				LoggerWarn("UpdateCheck", "Refused a switch to '{1}': the answer did not list it.", Channel)
			} else if Effect("set_channel", Updater_SetChannel).Call(Channel) {
				Outcome["ok"] := true
				if _UpdateCheck_ActionCurrent(Owner) {
					; The channel owner reloads the application on the new channel.
					Effect("close", _UpdateCheck_CloseWindow).Call()
					Outcome["closed"] := true
				}
			}
		case "report":
			Record := Map("kind", "error", "module", "Updater",
				"message", "Update check failed on channel " . State["channel"] . ": " . State["detail"],
				"time", FormatTime(, "yyyy-MM-dd HH:mm:ss"))
			Outcome["ok"] := Effect("report", ErrorDialog_Report).Call(Record) ? true : false
		case "open_log":
			Outcome["ok"] := Effect("open_log", LogOpeners_OpenTodayLog).Call() ? true : false
	}
	return Outcome
}

; An action retains the answer the page displays, not whatever a timer finds
; later. Direct synchronous callers capture the same owner at their entry.
_UpdateCheck_CaptureActionOwner() {
	global _UC_RequestId, _UC_State, _UC_Release
	PreviousCritical := Critical("On")
	try return {request: _UC_RequestId, state: _UC_State, release: _UC_Release}
	finally Critical(PreviousCritical)
}

; Every new check and every answer is a state of its own, and a closed window
; holds none: the state alone names the answer an action was asked on.
_UpdateCheck_ActionCurrent(Owner) {
	global _UC_State
	return Owner.state is Map && _UC_State == Owner.state
}

; Whether the answer lists a channel as having a newer release.
; @param Channel {String}
; @param State {Map} The answer.
; @returns {Boolean}
_UpdateCheck_Lists(Channel, State) {
	for Entry in State["others"] {
		if (Entry["channel"] == Channel)
			return true
	}
	return false
}

; Opens a link of the release notes through the repository allowlist of every
; manual URL, which also refuses it while the driver is paused.
; @param Url {String}
; @returns {Boolean} opened
_UpdateCheck_OpenUrl(Url) {
	return _Updater_OpenManualUrl(() => Url)
}

; Installs the offered release: the user's click is the consent the tray's
; "Update to vX" row also gives.
; @param Release {Object}
; @returns {Boolean} started
_UpdateCheck_Install(Release) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	return _Updater_ActivateCachedRelease(Release, Request) == true
}





; ==============================
; ==============================
; ======= 4/ The Window ========
; ==============================
; ==============================

; Keeps native title construction independently testable. An ordinary window:
; it is raised and focused when it opens or a new check re-opens it, never kept
; above other applications.
_UpdateCheck_NewWindow() {
	return Gui_Create("", t("update_check.window_title"))
}

; Shows a state in the open window, or opens the window.
; @param State {Map}
; @param Reopen {Boolean} A new manual check: an open window is presented again.
; @param Current {Func|0} Optional exact-state publication predicate.
; @returns {Boolean} shown
_UpdateCheck_Present(State, Reopen := false, Current := 0) {
	global _UC_State, _UC_ResetDone, _UC_PresentFn, _UC_Gui
	PreviousCritical := Critical("On")
	try {
		; The window may have closed, or a new check begun, since its caller looked.
		if IsObject(Current) && !Current.Call()
			return false
		_UC_State := State
	} finally Critical(PreviousCritical)
	if HasMethod(_UC_PresentFn, "Call") {
		Accepted := _UC_PresentFn.Call(State) ? true : false
		return Accepted && (!IsObject(Current) || Current.Call())
	}
	if !_UC_ResetDone {
		_UpdateCheck_Send(_UpdateCheck_StateJson(State))
		; A result updates the window where it is; only the user's new click
		; brings a covered window back.
		if Reopen && IsSet(_UC_Gui)
			WMPresentWindow(_UC_Gui)
		return !IsObject(Current) || Current.Call()
	}
	return _UpdateCheck_Open()
}

; Opens the window: the shared page in WebView2. Without WebView2 it refuses
; with the shared message; there is no native form.
; @returns {Boolean} opened
_UpdateCheck_Open() {
	global _VendorDir, _SharedDir, _I18nLocale, UC_VHOST, UC_HOST_ACCESS_ALLOW
	global _UC_Gui, _UC_Controller, _UC_WebView, _UC_MsgSub, _UC_ResetDone, _UC_WindowEpoch
	global _UC_PendingHost, _UC_RequestId, _UC_State, _UC_Release
	LoggerStart("UpdateCheck", "Opening the update-check window…")
	_UC_WindowEpoch += 1
	Epoch := _UC_WindowEpoch
	; A refused window drops its check: a late answer may not refuse again.
	if !WebView_RequireAvailable("update-check window") {
		_UC_RequestId := 0
		return false
	}
	Geo := WebViewHost.AppGeometry("update_check")
	G := _UpdateCheck_NewWindow()
	Host := {gui: G, closing: false, building: true}
	PreviousCritical := Critical("On")
	try {
		_UC_PendingHost := Host
		_UC_Gui := G
		_UC_ResetDone := false
	} finally Critical(PreviousCritical)
	Failed := false
	try {
		WebView_DressWindow(G)
		ContentCtl := G.Add("Text", "x0 y0 w" . Geo.w . " h" . Geo.h, "")
		G.OnEvent("Close", (*) => _UpdateCheck_CloseWindow(Epoch))
		G.OnEvent("Escape", (*) => _UpdateCheck_CloseWindow(Epoch))
		G.Show("w" . Geo.w . " h" . Geo.h)
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		Environment := WebView_SharedEnvironment(_VendorDir . "\64bit\WebView2Loader.dll")
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		; Even a cancelled factory's returned controller belongs to this exact
		; host. Its HWND is retained until that controller can be closed.
		Host.controller := WebView2.create(ContentCtl.Hwnd, , Environment)
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		View := Host.controller.CoreWebView2
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		try {
			Settings := View.Settings
			Settings.AreDevToolsEnabled := false
			Settings.AreDefaultContextMenusEnabled := false
			Settings.IsStatusBarEnabled := false
			Settings.AreBrowserAcceleratorKeysEnabled := false
		}
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		ReadingPrefs_Track(View)
		try View.AddScriptToExecuteOnDocumentCreated(
			"window.__i18n_base='https://" . UC_VHOST . "/core/i18n/data/locales/';window._i18n_locale='" . _I18nLocale . "';"
			. ReadingPrefs_SeedScript())
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		Host.subscription := View.WebMessageReceived(_UpdateCheck_OnWebMessage.Bind(Epoch))
		PreviousCritical := Critical("On")
		try {
			if !_UpdateCheck_StartupCurrent(Host)
				return false
			_UC_Controller := Host.controller
			_UC_WebView := View
			_UC_MsgSub := Host.subscription
		} finally Critical(PreviousCritical)
		try View.SetVirtualHostNameToFolderMapping(UC_VHOST, _SharedDir, UC_HOST_ACCESS_ALLOW)
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		try View.Navigate("https://" . UC_VHOST . "/ui/update_check/index.html?cb=" . A_TickCount)
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		try Host.controller.Fill()
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		WebView_TakeFocus(Host.controller)
		if !_UpdateCheck_StartupCurrent(Host)
			return false
		LoggerSuccess("UpdateCheck", "Update-check window opened.")
		return true
	} catch as Err {
		Failed := _UpdateCheck_StartupCurrent(Host)
		FailureReason := Err.Message
		LoggerError("UpdateCheck", "WebView2 could not be created for the update-check window: {1}", Err.Message)
	} finally {
		PreviousCritical := Critical("On")
		try {
			Host.building := false
			if Failed {
				; The check goes with its window: a click during the disposal
				; below opens a window of its own.
				_UC_ResetDone := true, _UC_RequestId := 0, _UC_State := 0, _UC_Release := 0
				_UC_Gui := unset
				_UC_Controller := unset
				_UC_WebView := unset
				_UC_MsgSub := unset
			}
			Retired := Failed || !_UpdateCheck_StartupCurrent(Host)
			if Retired
				_UpdateCheck_QueueHost(Host)
			if _UC_PendingHost == Host
				_UC_PendingHost := 0
		} finally Critical(PreviousCritical)
		if Retired
			Host.gui.Hide()
		_UpdateCheck_RetireHosts()
	}
	if !Failed
		return false
	; The environment's boot pumps messages: a window the user closed meanwhile
	; stays closed and a window opened since then speaks for itself. A refused
	; controller close still owns its HWND: its record stays retryable.
	return (Epoch == _UC_WindowEpoch && !Host.HasOwnProp("gui")) ? WebView_RefuseUnavailable("update-check window", FailureReason) : false
}

_UpdateCheck_StartupCurrent(Host) {
	global _UC_PendingHost
	; Closing the window forgets the host it was opening.
	return _UC_PendingHost == Host
}

; Caller holds Critical; native disposal is always deferred to the drain.
_UpdateCheck_QueueHost(Host) {
	global _UC_RetiredHosts
	for Existing in _UC_RetiredHosts
		if Existing == Host
			return
	_UC_RetiredHosts.Push(Host)
}

; Closes the window: the controller first, while its host window lives, then
; the window.
_UpdateCheck_CloseWindow(ExpectedEpoch := unset) {
	global _UC_Gui, _UC_Controller, _UC_WebView, _UC_MsgSub, _UC_ResetDone, _UC_WindowEpoch, _UC_State
	global _UC_Release, _UC_RequestId, _UC_RetiredHosts, _UC_PendingHost
	PreviousCritical := Critical("On")
	try {
		if IsSet(ExpectedEpoch) && ExpectedEpoch != _UC_WindowEpoch
			return false
		RetryOnly := _UC_ResetDone
		if !RetryOnly {
			; Retain references before detaching: native unsubscribe and Close may
			; pump messages and open a successor, which this stack must never clear.
			SavedFailure := ManagedNetworkTerminalFailure.Owners.Get("updater_check", {})
			if IsObject(_UC_PendingHost) {
				Host := _UC_PendingHost
				_UC_PendingHost := 0
			} else {
				Host := {closing: false, building: false}
				if IsSet(_UC_Gui)
					Host.gui := _UC_Gui
				if IsSet(_UC_Controller)
					Host.controller := _UC_Controller
				if IsSet(_UC_MsgSub)
					Host.subscription := _UC_MsgSub
			}
			_UpdateCheck_QueueHost(Host)
			_UC_ResetDone := true
			_UC_WindowEpoch += 1
			_UC_State := 0
			_UC_Release := 0
			_UC_RequestId := 0
			_UC_Gui := unset
			_UC_Controller := unset
			_UC_WebView := unset
			_UC_MsgSub := unset
		}
	} finally Critical(PreviousCritical)
	if RetryOnly
		return _UpdateCheck_RetireHosts()
	if Host.building
		Host.gui.Hide()
	ManagedNetworkTerminalFailure.Retire("updater_check", SavedFailure)
	Retired := _UpdateCheck_RetireHosts()
	LoggerInfo("UpdateCheck", "Update-check window closed.")
	return Retired
}

; Retain failed COM/native cleanup for a later close instead of destroying a
; host HWND while its controller still owns it. A reentrant drain skips owners
; whose native Close is already in flight.
_UpdateCheck_RetireHosts() {
	global _UC_RetiredHosts
	AllRetired := true
	for Host in _UC_RetiredHosts.Clone() {
		PreviousCritical := Critical("On")
		try {
			if Host.closing || Host.building {
				AllRetired := false
				continue
			}
			Host.closing := true
		} finally Critical(PreviousCritical)
		try {
			; A part that is gone leaves its host, so a retry never closes it twice.
			Host.subscription := 0
			if Host.HasOwnProp("controller") {
				Host.controller.Close()
				Host.DeleteProp("controller")
			}
			if Host.HasOwnProp("gui") {
				Host.gui.Destroy()
				Host.DeleteProp("gui")
			}
			PreviousCritical := Critical("On")
			try {
				for Index, Owned in _UC_RetiredHosts {
					if Owned == Host {
						_UC_RetiredHosts.RemoveAt(Index)
						break
					}
				}
			} finally Critical(PreviousCritical)
		} catch as Err {
			AllRetired := false
			LoggerWarn("UpdateCheck", "Window retirement failed; cleanup ownership retained: {1}.", Err.Message)
		} finally Host.closing := false
	}
	return AllRetired
}

; Sends one message into the window's page.
; @param Json {String}
_UpdateCheck_Send(Json) {
	global _UC_WebView
	if !IsSet(_UC_WebView)
		return
	WebView_RunScriptAsync(_UC_WebView, "if(window.receiveUpdateCheck)window.receiveUpdateCheck(" . Json . ")",
		"UpdateCheck")
}

; Receives the page's messages. WebMessageReceived is a COM callback: the
; message is read here and handled on a fresh stack, bound to its window.
_UpdateCheck_OnWebMessage(Epoch, Handler, Args) {
	global _UC_WindowEpoch
	if (Epoch != _UC_WindowEpoch)
		return
	; The callback bypasses native Suspend: whether the driver was paused is read
	; before the COM read can pump messages. The page still loads and closes
	; while paused; its updater actions are refused (UpdateCheck_Perform)
	BornSuspended := A_IsSuspended
	Owner := _UpdateCheck_CaptureActionOwner()
	try Raw := Args.TryGetWebMessageAsString()
	catch as Err {
		LoggerWarn("UpdateCheck", "An update-check message could not be read: {1}.", Err.Message)
		return
	}
	SetTimer(_UpdateCheck_HandleMessage.Bind(Epoch, Raw, BornSuspended, 0, Owner), -1)
}

; Handles one message of the page, on its own stack.
; @param Epoch {Integer}
; @param Raw {String}
; @param BornSuspended {Boolean} Whether the driver was paused when it arrived.
; @param Effects {Map|Integer} Replacements of the effects (tests only).
; @param ActionOwner {Object} Optional exact answer retained before the COM read.
_UpdateCheck_HandleMessage(Epoch, Raw, BornSuspended := false, Effects := 0, ActionOwner := unset) {
	global _UC_WindowEpoch, _UC_State, UC_PAGE_ACTIONS
	Owner := IsSet(ActionOwner) ? ActionOwner : _UpdateCheck_CaptureActionOwner()
	if (Epoch != _UC_WindowEpoch) || !_UpdateCheck_ActionCurrent(Owner)
		return
	if (Raw == "ready") {
		_UpdateCheck_Send(_UpdateCheck_StateJson(_UC_State))
		return
	}
	try Message := JsonParse(Raw)
	catch
		Message := 0
	if Message is Map
		Channel := Message.Get("channel", ""), Url := Message.Get("url", "")
	if !(Message is Map) || !Message.Has("action") || !UC_PAGE_ACTIONS.Has(Message["action"])
		|| !(Channel is String) || !(Url is String) {
		LoggerWarn("UpdateCheck", "Refused an update-check message that is not one of its actions.")
		return
	}
	_UpdateCheck_Act(Message["action"], Channel, BornSuspended, Effects, Owner, Url)
}

; Performs one action and answers it in the page.
; @param Name {String}
; @param Channel {String}
; @param BornSuspended {Boolean} Whether the driver was paused at the click.
; @param Effects {Map|Integer} Replacements of the effects (tests only).
; @param Owner {Object} The exact answer retained by the event source.
; @param Url {String} The clicked link of an open_url action.
_UpdateCheck_Act(Name, Channel, BornSuspended, Effects, Owner, Url) {
	LoggerInfo("UpdateCheck", "Update-check window action: {1}.", Name)
	try Outcome := UpdateCheck_Perform(Name, Channel, Effects, BornSuspended, Owner, Url)
	catch as Err {
		LoggerError("UpdateCheck", "The update-check action '{1}' failed: {2}", Name, Err.Message)
		Outcome := Map("ok", false, "missing", false, "closed", false)
	}
	if Outcome["closed"] || !_UpdateCheck_ActionCurrent(Owner)
		return
	_UpdateCheck_Send('{"type":"action","action":' . JsonStringLiteral(Name)
		. ',"ok":' . (Outcome["ok"] ? "true" : "false")
		. ',"missing":' . (Outcome["missing"] ? "true" : "false") . '}')
}

; Whether a failed check is still the one the window shows.
_UpdateCheck_ManagedCurrent(Request, State) {
	global _UC_State, UPDATER_REQUEST_POLICY_ALLOW
	return _UC_State == State && _Updater_RequestPolicy(Request) == UPDATER_REQUEST_POLICY_ALLOW
}

_UpdateCheck_ShowManagedFailure(Request, State, Report, PresentFn := 0) {
	return ManagedNetworkTerminalFailure.Publish("updater_check", Report, () => _UpdateCheck_ManagedCurrent(Request, State),
		"update_check.window_title", _UpdateCheck_RetryManaged, PresentFn)
}

; Checks again as the tray row does.
; @returns {Boolean} Whether a new check opened in the window.
_UpdateCheck_RetryManaged() {
	global _UC_RequestId, _UC_ResetDone
	BeforeRequest := _UC_RequestId
	Updater_OneClickUpdate()
	return !_UC_ResetDone && _UC_RequestId != BeforeRequest
}
