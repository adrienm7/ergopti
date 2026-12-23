; updater/ui/changelog/init.ahk

; ==============================================================================
; MODULE: Changelog Window
; DESCRIPTION:
; Shared-UI webview changelog for the Windows driver.
; Renders the same HTML/CSS/JS from _shared/ui/changelog/ that macOS uses,
; via WebView2 — so both platforms have an identical two-column interface:
; release list sidebar on the left, markdown content pane on the right.
;
; FEATURES & RATIONALE:
; 1. Shared assets: no duplicated UI code between Windows and macOS.
; 2. Native fetch bridge: AHK fetches GitHub releases in a curl child routed
;    through the Windows proxy (static or PAC), trying the API and then the
;    public Atom feed, and hands the text to the page as a JS string
;    (injectReleasesJson / injectReleasesFeed) so the page never makes its own
;    network call and never evaluates a response.
; 3. JS bridge: chrome.webview.postMessage is used by the page to request
;    channel changes and to open URLs in the default browser.
; 4. Singleton: a second call while the window is already open brings it to
;    the front instead of opening a duplicate.
; 5. One-click release install: « Install this version » posts install_release.
;    updater/engine/release_install.ahk backs the configuration up, finds the
;    release in the list this window last fetched from the GitHub API, then
;    hands it to the update path (Updater_DownloadAndInstall), whose phases and
;    failures reach the page through setInstallProgress(). The restore banner
;    posts restore_backup; the driver reloads on the restored configuration.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\reading_preferences.ahk

#Include %A_LineFile%\..\..\..\..\_generated\identifiers.ahk





; =====================================
; =====================================
; ======= 1/ Module-level State =======
; =====================================
; =====================================

global _CLW_Gui        := unset
global _CLW_WebView    := unset
global _CLW_Controller := unset
global _CLW_MsgSub     := unset
global _CLW_Ready      := false
global _CLW_Queue      := []
global _CLW_Channel    := ""
global _CLW_Request    := unset
global _CLW_BridgeSessionToken := ""
global _CLW_BridgeRejectionReported := false
; The release list the last fetch published: Map("kind", "json"|"feed", "json",
; text), or 0. An install finds its release here, so the page and the host act
; on one list.
global _CLW_LastList := 0

; Every asynchronous fetch owns both the WebView session that started it and a
; monotonically increasing request epoch.  A channel switch invalidates the
; request epoch; close/reopen also invalidates the window epoch.  Keeping both
; identities is necessary because deferred ExecuteScript timers otherwise use
; whichever global WebView happens to exist when they finally run.
global _CLW_WindowEpoch        := 0
global _CLW_RequestEpoch       := 0
global _CLW_ActiveRequest      := 0
global _CLW_ActiveRequestEpoch := 0

; True once _CLW_Reset() has torn the controller down. Close and Escape are wired
; to the SAME handler, and Controller.Close() pumps messages — so a second Close
; dispatched during that pump would re-enter Reset and close a controller that is
; already mid-teardown. Same guard as every other WebView2 host in the driver.
global _CLW_ResetDone  := false

; Virtual host mapped to _SharedDir so the document and its relative assets
; and the locale fetch resolve over https:// -- file:// is an opaque origin
; and the chrome.webview JS->AHK channel does not reliably deliver from it
; (see docs/memory project-webview2-bridge-gotchas).
global CHANGELOG_VHOST := "ergopti.changelog"   ; -> _SharedDir
; COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW.
global CHANGELOG_HOST_ACCESS_ALLOW := 1

; Release sources, tried in order: the REST API, then the public Atom feed on
; github.com, which corporate proxies usually leave reachable when they block
; or throttle api.github.com. Mirrors release_sources in
; _shared/updater/data/defaults.json (pinned by
; tools/test/test-changelog-network-resilience.cjs).
global CHANGELOG_API_URL_TEMPLATE  := "https://" . Identifiers.Hosts.GITHUB_API . "/repos/{owner}/{repo}/releases?per_page=20"
global CHANGELOG_FEED_URL_TEMPLATE := "https://" . Identifiers.Hosts.GITHUB . "/{owner}/{repo}/releases.atom"
global CHANGELOG_SOURCE_TIMEOUT_MS := 15000
; Share of the source budget allowed for DNS, proxy and TCP/TLS connection.
global CHANGELOG_CONNECT_TIMEOUT_MS := 10000
; Test seam: replaces the deferred start of the Atom feed request (0 = SetTimer).
global _CLW_FeedStarter := 0





; =====================================
; =====================================
; ======= 2/ Public Entry Point =======
; =====================================
; =====================================

/**
 * Opens (or brings to front) the shared changelog webview window.
 * @param {string} Channel - Registry channel shown first (the subscribed one).
 */
Changelog_Open(Channel) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	; A pause stops typing, not the changelog (UPD-2).
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	return _CLW_OpenCapturedRequest(Channel, Request)
}

_CLW_OpenCapturedRequest(Channel, Request) {
	global _CLW_Gui, _CLW_Channel, _CLW_Ready, _CLW_Queue
	global _CLW_Request
	if !_Updater_RequestMayPublish(Request)
		return false

	; Singleton: reuse the existing window.
	if IsSet(_CLW_Gui) {
		if !_Updater_RequestMayPublish(Request)
			return false
		WMPresentWindow(_CLW_Gui)
		if !_Updater_RequestMayPublish(Request)
			return false
		_CLW_Channel := Channel
		_CLW_Request := Request
		_CLW_FetchAndInject(Channel, Request)
		return
	}

	_CLW_Channel := Channel
	_CLW_Request := Request
	_CLW_Ready   := false
	_CLW_Queue   := []

	; There is no native Versions window: without WebView2 the opening refuses
	; in words before building anything (maintainer decision 2026-11-21).
	if !WebView_RequireAvailable("Versions window")
		return false

	_CLW_BuildWindow(Channel, Request)
}

/**
 * Closes the changelog window if open.
 */
Changelog_Close() {
	; Reset claims and detaches the exact closing owner before any COM callout.
	SavedGui := _CLW_Reset()
	try {
		if SavedGui
			SavedGui.Destroy()
	}
}





; =================================
; =================================
; ======= 3/ Window Builder =======
; =================================
; =================================

_CLW_BuildWindow(Channel, Request) {
	global _CLW_Gui, _CLW_Controller, _CLW_WebView, _CLW_ResetDone, _VendorDir
	global _CLW_BridgeSessionToken, _CLW_WindowEpoch
	if !_Updater_RequestMayPublish(Request)
		return false

	; Allocate the session identity before any deferred page work is queued.
	; This also aborts a request retained by an incompletely torn-down session.
	WindowEpoch := _CLW_BeginWindowSession()

	WinTitle := t("changelog_window.window_title")
	g := Gui_Create("+Resize +MinSize860x540", WinTitle)
	g.BackColor := WebView_PageBackground()
	g.MarginX   := 0
	g.MarginY   := 0

	; Full-window placeholder that WebView2.Fill() will cover.
	; Geometry mirrors _shared/ui/apps.manifest.json (changelog 860x620, SSoT);
	; pinned by tools/test/test-webview-geometry-single-source.cjs.
	Placeholder := g.Add("Text", "x0 y0 w860 h620", "")

	g.OnEvent("Close",  _CLW_OnClose)
	g.OnEvent("Escape", _CLW_OnClose)
	g.OnEvent("Size",   _CLW_OnResize)

	; Show pumps a real Close before it returns. Publish this native host first
	; so Close can retire it, and never let its old opening republish afterward.
	Published := false
	PreviousCritical := Critical("On")
	try {
		if WindowEpoch == _CLW_WindowEpoch && !IsSet(_CLW_Gui) {
			_CLW_Gui := g
			_CLW_ResetDone := false
			Published := true
		}
	} finally Critical(PreviousCritical)
	if !Published {
		try g.Destroy()
		return false
	}
	try g.Show("w860 h620")
	catch as Err {
		; Native destruction during Show is an ordinary retired opening.
		if WindowEpoch != _CLW_WindowEpoch || !IsSet(_CLW_Gui) || _CLW_Gui != g
			return false
		; This Show failed while its exact native host was still current.
		; Reset first, then destroy only that host: Destroy may open a successor.
		SavedGui := _CLW_Reset(g, WindowEpoch)
		try {
			if SavedGui
				SavedGui.Destroy()
		}
		throw Err
	}
	if WindowEpoch != _CLW_WindowEpoch || !IsSet(_CLW_Gui) || _CLW_Gui != g
		return false
	if !_Updater_RequestMayPublish(Request) {
		_CLW_OnClose(g)
		return false
	}

	; Spin up WebView2 now that the Hwnd is valid.
	loader := _VendorDir . "\64bit\WebView2Loader.dll"

	try {
		; Reuse the shared session environment (core/ui/engine/webview/utils.ahk) so no
		; second Chromium process boots and reopens are near-instant.
		CreatedController := WebView2.create(Placeholder.Hwnd, , WebView_SharedEnvironment(loader))
	} catch as Err {
		try LoggerError("Changelog", "WebView2 create failed: {1}.", Err.Message)
		if WindowEpoch != _CLW_WindowEpoch || !IsSet(_CLW_Gui) || _CLW_Gui != g
			return false
		; Retire this opening before destroying its native host, which may pump.
		SavedGui := _CLW_Reset(g, WindowEpoch, &ResetEpoch)
		try {
			if SavedGui
				SavedGui.Destroy()
		}
		; The epoch belongs to this retirement, before any abort/COM/native callout:
		; only this exact failed opening refuses, a newer one speaks for itself.
		if SavedGui && ResetEpoch == _CLW_WindowEpoch && !IsSet(_CLW_Gui)
			WebView_RefuseUnavailable("Versions window", Err.Message)
		return false
	}
	RequestCurrent := _Updater_RequestMayPublish(Request)
	if WindowEpoch != _CLW_WindowEpoch || !IsSet(_CLW_Gui) || _CLW_Gui != g {
		CreatedController.Close()
		LoggerInfo("Changelog", "Changelog opening cancelled after its window was closed or replaced.")
		return false
	}
	if !RequestCurrent {
		CreatedController.Close()
		if WindowEpoch == _CLW_WindowEpoch && IsSet(_CLW_Gui) && _CLW_Gui == g
			_CLW_OnClose(g)
		return false
	}
	_CLW_Controller := CreatedController
	_CLW_WebView := CreatedController.CoreWebView2
	; This controller/webview pair is fresh — re-arm the Reset() guard so this
	; session's close actually tears it down instead of short-circuiting on a flag
	; left behind by an earlier _CLW_Reset() call.
	_CLW_ResetDone := false

	; Harden the webview — no devtools, no context menu, no status bar.
	try {
		s := _CLW_WebView.Settings
		s.AreDevToolsEnabled               := false
		s.AreDefaultContextMenusEnabled    := false
		s.IsStatusBarEnabled               := false
		s.AreBrowserAcceleratorKeysEnabled := false
		s.IsSwipeNavigationEnabled         := false
	}

	; Map the virtual host BEFORE navigating so the document and every relative
	; asset and the locale fetch resolve through it instead of an opaque file://
	; origin.
	try _CLW_WebView.SetVirtualHostNameToFolderMapping(CHANGELOG_VHOST, _SharedDir, CHANGELOG_HOST_ACCESS_ALLOW)

	; Inject i18n base URL and active locale BEFORE the page scripts run,
	; exactly as ollama_webview.ahk does. Also inject repo config, the channel
	; shown first and the subscribed one. A channel change reloads the driver,
	; so the page asks the user to confirm before it requests one.
	locales_url := _CLW_LocalesUrl()
	locale_code := _I18nLocale
	gh_owner    := UPDATER_GH_OWNER
	gh_repo     := UPDATER_GH_REPO
	session     := _CLW_BridgeSessionToken
	seed := "window.__i18n_base='" . locales_url . "';"
		. "window._i18n_locale='" . locale_code . "';"
		. ReadingPrefs_SeedScript()
		. "window.__changelog_gh_owner='" . gh_owner . "';"
		. "window.__changelog_gh_repo='"  . gh_repo  . "';"
		. "window.__changelog_channel="  . _CLW_JsStr(Channel)  . ";"
		. "window.__subscribed_channel=" . _CLW_JsStr(UPDATER_CHANNEL) . ";"
		. "window.__channel_switch_restarts=true;"
		. "window.__changelog_session=" . _CLW_JsStr(session) . ";"
		. _CLW_InstallSeed()
	ReadingPrefs_Track(_CLW_WebView)
	try _CLW_WebView.AddScriptToExecuteOnDocumentCreated(seed)

	; Navigate to the shared HTML file.
	html_url := _CLW_HtmlUrl()
	; Bind immutable document/session provenance into this subscription. A stale
	; controller callback cannot adopt the globals of a reopened changelog.
	global _CLW_MsgSub := _CLW_WebView.WebMessageReceived(
		_CLW_OnWebMessage.Bind(WindowEpoch, session, html_url))
	try LoggerStart("Changelog", "Navigating to {1}…", html_url)
	NavOk := false
	try {
		_CLW_WebView.Navigate(html_url)
		NavOk := true
	} catch as e {
		try LoggerError("Changelog", "Navigate failed for {1}: {2}.", html_url, e.Message)
	}
	; Close the pair on both paths. The START above had no reachable SUCCESS
	; anywhere in this file, so a Navigate that threw — swallowed by the bare try
	; it used to sit in — looked exactly like one still in flight, forever.
	if NavOk
		try LoggerSuccess("Changelog", "Navigation issued for {1}.", html_url)

	; Fill the WebView2 to cover the entire window client area.
	try _CLW_Controller.Fill()
	WebView_TakeFocus(_CLW_Controller)

	; Safety flush in case the "ready" message from JS never fires.
	SetTimer(_CLW_SafetyFlush.Bind(WindowEpoch), -TimingsGet("ui", "webview_page_safety_flush_ms"))

	; Inject i18n strings once the page is ready (via the flush queue).
	_CLW_Eval(_CLW_I18nApplyScript())
}





; ====================================
; ====================================
; ======= 4/ JS Bridge & Queue =======
; ====================================
; ====================================

/**
 * Evaluates JS in the WebView, queuing it until the page signals "ready".
 * @param {string} Js - JavaScript expression.
 * @param {object|integer} Context - Optional immutable fetch context.
 */
_CLW_Eval(Js, Context := 0, NotifyFn := 0) {
	global _CLW_WebView, _CLW_Ready, _CLW_Queue, _CLW_WindowEpoch
	global UPDATER_REQUEST_POLICY_ALLOW
	ShouldSchedule := false
	AcceptWork := true
	NeedsRequestTerminal := false
	Request := 0
	PreviousCritical := Critical("On")
	try {
		if IsObject(Context) {
			Request := Context.HasProp("Request") ? Context.Request : 0
			NeedsRequestTerminal := _Updater_RequestPolicy(Request) != UPDATER_REQUEST_POLICY_ALLOW
			AcceptWork := !NeedsRequestTerminal && _CLW_RequestEpochIsCurrent(Context)
		}

		if AcceptWork {
			Work := {
				Js: Js,
				WindowEpoch: _CLW_WindowEpoch,
				RequestEpoch: IsObject(Context) ? Context.RequestEpoch : 0,
				Request: Request
			}
			ShouldSchedule := _CLW_Ready && IsSet(_CLW_WebView)
			if !ShouldSchedule {
				_CLW_Queue.Push(Work)
				; Cap the queue to avoid unbounded growth if the page never becomes ready.
				if (_CLW_Queue.Length > 200)
					_CLW_Queue.RemoveAt(1)
			}
		}
	} finally {
		Critical(PreviousCritical)
	}
	if NeedsRequestTerminal {
		_Updater_RequestMayPublish(Request, , NotifyFn)
		return false
	}
	if !AcceptWork
		return false

	if ShouldSchedule {
		; Run OUTSIDE the current call stack via a one-shot timer. ExecuteScript
		; is ExecuteScriptAsync().await(), which spins a NESTED message loop;
		; calling it synchronously from inside the WebMessageReceived COM
		; callback (as the "ready" handler does) re-enters the STA apartment
		; and wedges further WebView2 message delivery -- the channel then
		; delivers exactly one message then goes silent.
		SetTimer(_CLW_RunScript.Bind(Work), -1)
	}
	return true
}

/**
 * Executes a queued script on a fresh call stack (scheduled by _CLW_Eval via a
 * -1 timer). Uses ExecuteScriptAsync fire-and-forget (no .await()) -- we do
 * not need the script's return value, and awaiting it here would reintroduce
 * the same nested-message-loop wedge _CLW_Eval's deferral avoids.
 * @param {object} Work - Script plus its bound window/request epochs.
 */
_CLW_RunScript(Work, NotifyFn := 0) {
	global _CLW_WebView
	global UPDATER_REQUEST_POLICY_ALLOW
	ShouldRun := false
	NeedsRequestTerminal := false
	Request := 0
	PreviousCritical := Critical("On")
	try {
		if IsObject(Work) {
			Request := Work.HasProp("Request") ? Work.Request : 0
			if IsObject(Request)
				NeedsRequestTerminal := _Updater_RequestPolicy(Request) != UPDATER_REQUEST_POLICY_ALLOW
			ShouldRun := !NeedsRequestTerminal
				&& _CLW_ScriptWorkEpochIsCurrent(Work)
				&& IsSet(_CLW_WebView)
			if ShouldRun {
				; Capture the controller-owned WebView in the same atomic read that
				; validates its session.  The COM call itself remains off-Critical.
				WebView := _CLW_WebView
			}
		}
	} finally {
		Critical(PreviousCritical)
	}
	if NeedsRequestTerminal {
		_Updater_RequestMayPublish(Request, , NotifyFn)
		return
	}
	if !ShouldRun
		return
	WebView_RunScriptAsync(WebView, Work.Js, "Changelog")
}

/**
 * Flushes all queued JS calls now that the page is ready.
 */
_CLW_FlushQueue(ExpectedWindowEpoch, OnlyIfUnready := false) {
	global _CLW_WindowEpoch, _CLW_Ready, _CLW_Queue, _CLW_WebView
	PreviousCritical := Critical("On")
	try {
		if ExpectedWindowEpoch != _CLW_WindowEpoch
			return false
		if OnlyIfUnready && _CLW_Ready
			return false
		_CLW_Ready := true
		Pending := _CLW_Queue
		_CLW_Queue := []
	} finally {
		Critical(PreviousCritical)
	}
	; Defer each queued script (see _CLW_Eval) so none runs re-entrantly inside
	; the WebMessageReceived callback that typically triggers this flush.
	for _, Work in Pending
		SetTimer(_CLW_RunScript.Bind(Work), -1)
	return true
}

/**
 * Everything the page becoming ready must trigger, in one place.
 *
 * Flushing the queue LATCHES _CLW_Ready, and no later message re-triggers the
 * fetch — so an entry point that flushed without fetching left the window
 * permanently empty, styled and localised but with no releases in it. That is
 * the exact defect the model browser hit and fixed by routing both of its entry
 * points through a single handler (_LLM_MBW_OnPageReady); the two paths here go
 * through this one for the same reason.
 */
_CLW_OnPageReady(ExpectedWindowEpoch, OnlyIfUnready := false) {
	global _CLW_WindowEpoch, _CLW_Channel, _CLW_Request
	if !_CLW_FlushQueue(ExpectedWindowEpoch, OnlyIfUnready)
		return false
	PreviousCritical := Critical("On")
	try {
		if ExpectedWindowEpoch != _CLW_WindowEpoch
			return false
		Channel := _CLW_Channel
		Request := IsSet(_CLW_Request) ? _CLW_Request : 0
	} finally {
		Critical(PreviousCritical)
	}
	; Kick off the first fetch from AHK so the page receives data immediately.
	if IsObject(Request) && _Updater_RequestMayPublish(Request)
		return _CLW_FetchAndInject(Channel, Request, ExpectedWindowEpoch)
	return true
}

/**
 * Safety-net flush: fires 2 s after window creation in case the "ready"
 * postMessage from JS never arrives (e.g. navigation error).
 */
_CLW_SafetyFlush(ExpectedWindowEpoch) {
	if !_CLW_OnPageReady(ExpectedWindowEpoch, true)
		return false
	try LoggerWarn("Changelog", "No 'ready' message from the page after the safety delay — flushing and fetching anyway.")
	return true
}

/**
 * Receives messages from the page via chrome.webview.postMessage.
 * Expected payloads (JSON strings), each carrying the injected session token:
 *   {"action":"ready","session":"…"}
 *   {"action":"fetch","channel":"<registry channel id>","session":"…"}
 *   {"action":"set_channel","channel":"<registry channel id>","session":"…"}
 *   {"action":"open_url","url":"…","session":"…"}
 *   {"action":"install_release","tag":"…","channel":"…","session":"…"}
 *   {"action":"restore_backup","id":"…","session":"…"}
 */
_CLW_OnWebMessage(ExpectedWindowEpoch, ExpectedSession, ExpectedSource, Handler, Args) {
	global _CLW_Channel
	if !_CLW_BridgeSourceMatches(Args, ExpectedSource) {
		_CLW_ReportRejectedBridgeMessage()
		return
	}
	if !_CLW_BridgeSessionIsCurrent(ExpectedWindowEpoch, ExpectedSession) {
		_CLW_ReportRejectedBridgeMessage()
		return
	}
	; Capture entry-time pause provenance before the COM read can pump messages.
	Envelope := _Updater_ReadManualBridgeMessage(
		() => Args.TryGetWebMessageAsString())
	if (!IsObject(Envelope) or !Envelope.Ok)
		return
	if !_CLW_BridgeSessionIsCurrent(ExpectedWindowEpoch, ExpectedSession)
		return
	Request := Envelope.Request
	Msg := Envelope.Message
	; Try to parse as JSON action payload.
	try Payload := JsonParse(Msg)
	if !IsSet(Payload)
		return
	if !IsObject(Payload)
		return
	if !Payload.Has("session") || !(Payload["session"] is String) {
		_CLW_ReportRejectedBridgeMessage()
		return
	}
	if Payload["session"] !== ExpectedSession {
		_CLW_ReportRejectedBridgeMessage()
		return
	}
	if !_CLW_BridgeSessionIsCurrent(ExpectedWindowEpoch, ExpectedSession)
		return

	Action := Payload.Has("action") ? Payload["action"] : ""
	; Page-lifecycle signals are deliberately NOT pause-gated. The exact source
	; and session checks above still apply before the ready signal can mutate.
	if (Action == "ready") {
		_CLW_OnPageReady(ExpectedWindowEpoch)
		return
	}
	; A click while paused is a click (UPD-2): the request policy still drops
	; one whose channel changed meanwhile.
	if !_Updater_RequestMayPublish(Request)
		return

	if (Action == "fetch") {
		Ch := Payload.Has("channel") ? Payload["channel"] : _CLW_Channel
		if !UpdateChannels_IsKnown(Ch) {
			try LoggerWarn("Changelog", "Refused a fetch for a channel outside the registry.")
			return
		}
		_CLW_Channel := Ch
		_CLW_FetchAndInject(Ch, Request)
	} else if (Action == "set_channel") {
		_CLW_SubscribeChannel(Payload.Has("channel") ? Payload["channel"] : "", Request)
	} else if (Action == "open_url") {
		Url := Payload.Has("url") ? Payload["url"] : ""
		if !ExternalUrl_IsHttp(Url) {
			LoggerWarn("ExternalUrl", "Refusing external URL: only absolute HTTP and HTTPS URLs are allowed.")
			return
		}
		if (Url != "")
			_Updater_OpenManualUrl(() => Url, Request)
	} else if (Action == "install_release") {
		; Only this click installs a chosen release: nothing else calls the sequence.
		Tag := (Payload.Has("tag") && Payload["tag"] is String) ? Payload["tag"] : ""
		Channel := (Payload.Has("channel") && Payload["channel"] is String) ? Payload["channel"] : ""
		ReleaseInstall_Start(Tag, Channel, _CLW_InstallDeps(Request))
	} else if (Action == "install_failure_action") {
		ReleaseInstall_FailureAction(Payload.Get("operation", 0), Payload.Get("epoch", 0), Payload.Get("id", ""))
	} else if (Action == "restore_backup") {
		_CLW_RestoreBackup((Payload.Has("id") && Payload["id"] is String) ? Payload["id"] : "")
	}
}

/**
 * Subscribes to the channel the page asked for through the one channel owner,
 * Updater_SetChannel, which persists it and reloads the driver. The page asked
 * the user to confirm the restart before posting. A refused request reports
 * the unchanged subscription back so the page shows the failure instead of
 * waiting.
 * @param {string} Channel - Registry channel id from the page.
 * @param {object} Request - Manual request context of the bridge message.
 * @param {func} SetChannelFn - Test seam replacing Updater_SetChannel.
 * @param {func} EvalFn - Test seam replacing _CLW_Eval.
 * @returns {boolean} Whether the channel owner accepted the change.
 */
_CLW_SubscribeChannel(Channel, Request, SetChannelFn := 0, EvalFn := 0) {
	global UPDATER_CHANNEL
	Accepted := false
	if (Channel is String) && UpdateChannels_IsKnown(Channel) {
		Accepted := IsObject(SetChannelFn)
			? SetChannelFn.Call(Channel, Request)
			: Updater_SetChannel(Channel, Request)
	} else {
		try LoggerWarn("Changelog", "Refused a subscription to a channel outside the registry.")
	}
	Accepted := Accepted == true
	Script := "setSubscribedChannel(" . _CLW_JsStr(Accepted ? Channel : UPDATER_CHANNEL) . ","
		. (Accepted ? "true" : "false") . ")"
	if IsObject(EvalFn)
		EvalFn.Call(Script)
	else
		_CLW_Eval(Script)
	return Accepted
}





; ========================================
; ========================================
; ======= 5/ GitHub Fetch & Inject =======
; ========================================
; ========================================

/**
 * Fetches releases from GitHub in a tree-owned curl child and injects them via JS.
 * Defers to next message-loop tick; every network phase stays off the AHK thread.
 * @param {string} Channel - Registry channel id.
 */
_CLW_FetchAndInject(Channel, Request := unset, ExpectedWindowEpoch := 0) {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	if !IsSet(Request)
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	if !_Updater_RequestMayPublish(Request)
		return false
	Context := _CLW_BeginFetchRequest(Channel, Request, ExpectedWindowEpoch)
	if !IsObject(Context)
		return false
	; Defer to a fresh call stack so the WebMessage callback returns immediately.
	SetTimer(_CLW_DoFetch.Bind(Context), -1)
	return true
}

_CLW_DoFetch(Context, Port := 0) {
	SourceStart := A_TickCount
	global CHANGELOG_SOURCE_TIMEOUT_MS, CHANGELOG_CONNECT_TIMEOUT_MS
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS
	if !_CLW_RequestIsCurrent(Context)
		return
	Channel := Context.Channel
	Url := _CLW_SourceUrl(Context.Stage)
	Req := 0
	try {
		CreateFn := Port is Map ? Port.Get("create_http", 0) : 0
		Req := IsObject(CreateFn) ? CreateFn.Call() : CurlAsyncRequest()
		; Publish immediately after construction, before any effect can reenter.
		if !_CLW_RegisterActiveRequest(Context, Req) {
			_CLW_AbortRequest(Req)
			return
		}
		Req.SetManagedRouting(Port is Map ? Port.Get("managed_settings", 0) : 0,
			() => _CLW_ManagedOwnerCurrent(Context))
		Req.SetDeadline(SourceStart, CHANGELOG_SOURCE_TIMEOUT_MS)
		Req.Open("GET", Url, true)
		Req.SetRequestHeader("Accept", Context.Stage == "feed"
			? "application/atom+xml" : "application/vnd.github+json")
		Req.SetRequestHeader("User-Agent", "ErgoptiPlus-Changelog/1.0")
		Req.SetTimeouts(UPDATER_HTTP_RESOLVE_TIMEOUT_MS,
			CHANGELOG_CONNECT_TIMEOUT_MS - UPDATER_HTTP_RESOLVE_TIMEOUT_MS, 0,
			CHANGELOG_SOURCE_TIMEOUT_MS - CHANGELOG_CONNECT_TIMEOUT_MS)
		if !_CLW_RequestIsCurrent(Context) {
			_CLW_AbortRequest(Req)
			_CLW_ReleaseActiveRequest(Context)
			return
		}
		if !Req.Send()
			throw Error("The exact managed Versions request refused dispatch.")
	} catch as Err {
		_CLW_AbortRequest(Req)
		_CLW_ReleaseActiveRequest(Context)
		if !_CLW_RequestIsCurrent(Context)
			return
		_CLW_SourceFailed(Context, 0, "managed dispatch refused")
		return
	}
	if !_CLW_RequestIsCurrent(Context) {
		_CLW_AbortRequest(Req)
		_CLW_ReleaseActiveRequest(Context)
		return
	}
	PollFn := Port is Map ? Port.Get("poll", 0) : 0
	if IsObject(PollFn)
		PollFn.Call(Req, Context, 0)
	else
		_CLW_PollFetch(Req, Context, 0)
}

_CLW_ManagedOwnerCurrent(Context) {
	global UPDATER_REQUEST_POLICY_ALLOW
	return _CLW_RequestEpochIsCurrent(Context) && IsObject(Context) && Context.HasProp("Request")
		&& _Updater_RequestPolicy(Context.Request) == UPDATER_REQUEST_POLICY_ALLOW
}

/**
 * Expands the URL of one release source from the repository identity.
 * @param {string} Stage - "api" or "feed".
 * @returns {string}
 */
_CLW_SourceUrl(Stage) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	global CHANGELOG_API_URL_TEMPLATE, CHANGELOG_FEED_URL_TEMPLATE
	Template := (Stage == "feed") ? CHANGELOG_FEED_URL_TEMPLATE : CHANGELOG_API_URL_TEMPLATE
	return StrReplace(StrReplace(Template, "{owner}", UPDATER_GH_OWNER), "{repo}", UPDATER_GH_REPO)
}

/**
 * Validates one completed response. A proxy block page served with HTTP 200
 * is a failure, not data.
 * @returns {string} "" when usable, otherwise the failure reason.
 */
_CLW_ClassifySource(Stage, Status, Body) {
	if (Status != 200)
		return (Status == 0) ? "no HTTP response (network, proxy or timeout)" : "HTTP " . Status
	if !(Body is String)
		return "HTTP 200 without a body"
	if (Stage == "feed")
		return RegExMatch(Body, "<feed[\s>]") ? "" : "HTTP 200 without an Atom feed"
	return RegExMatch(Body, "^\x{FEFF}?\s*\[[\s\S]*\]\s*$") ? "" : "HTTP 200 without a JSON release array"
}

/**
 * Routes a failed source: the API falls back to the Atom feed, the feed ends
 * the load with a visible, translated error.
 */
_CLW_SourceFailed(Context, Status, Reason) {
	global _CLW_FeedStarter
	Channel := Context.Channel
	if (Context.Stage == "api") {
		; Expected without a token (HTTP 403 rate limit): the feed serves the
		; list, and only exhausted sources are a warning.
		try LoggerInfo("Changelog", "GitHub API release list failed ({1}); trying the Atom feed (channel={2}).",
			Reason, Channel)
		Feed := {
			WindowEpoch: Context.WindowEpoch,
			RequestEpoch: Context.RequestEpoch,
			Channel: Channel,
			Request: Context.Request,
			Stage: "feed",
			ApiFailure: Reason,
			ApiStatus: Status
		}
		if IsObject(_CLW_FeedStarter)
			_CLW_FeedStarter.Call(Feed)
		else
			SetTimer(_CLW_DoFetch.Bind(Feed), -1)
		return
	}
	RateLimited := (Context.ApiStatus == 403 or Context.ApiStatus == 429)
	; A rate limit is GitHub answering: only an unanswered feed proves the
	; network missing, as in the shared Lua owner (release_sources.lua)
	if (!RateLimited && _CLW_NetworkOffline(Context)) {
		try LoggerInfo("Changelog", "Release sources unreachable, the network is offline (cause {1}): API ({2}), Atom feed ({3}) (channel={4}).",
			Context.NetworkReport["cause"], Context.ApiFailure, Reason, Channel)
	} else {
		try LoggerWarn("Changelog", "Release sources exhausted: API failed ({1}), Atom feed failed ({2}) (channel={3}).",
			Context.ApiFailure, Reason, Channel)
	}
	global _CLW_LastList := 0
	; A rate-limit is not an outage, and telling the user to check their
	; connection sends them after the wrong problem.
	ErrKey := RateLimited ? "changelog_window.error_rate_limited" : "changelog_window.error_network"
	NetworkKey := Context.HasProp("NetworkReport") ? ManagedNetworkFailureWindows_MessageKey(Context.NetworkReport) : ""
	if NetworkKey != "" && !RateLimited
		ErrKey := NetworkKey
	_CLW_Eval("injectError(" . _CLW_JsStr(t(ErrKey)) . ")", Context)
}

/**
 * Whether the failed source's canonical managed-network report proves the
 * network missing (presentation kind "offline" in managed_network.json).
 * @param {Object} Context - The source's fetch context.
 * @returns {Boolean}
 */
_CLW_NetworkOffline(Context) {
	return Context.HasProp("NetworkReport")
		&& ManagedNetworkFailureWindows_Kind(Context.NetworkReport) == "offline"
}

; Non-blocking completion poll for one in-flight async changelog fetch. Asks
; the curl transport "is the response ready?" via WaitForResponse(0) (0 = do
; not wait) and re-arms itself until ready, then harvests ResponseText and
; either injects it or routes the failure. The poll budget follows the source
; budget so a wedged request can never leave a timer running forever.
_CLW_PollFetch(Req, Context, Polls) {
	global UPDATER_ASYNC_POLL_MS, CHANGELOG_SOURCE_TIMEOUT_MS
	if !_CLW_RequestIsCurrent(Context) {
		_CLW_AbortRequest(Req)
		_CLW_ReleaseActiveRequest(Context)
		return
	}
	Channel := Context.Channel

	ready  := false
	failed := false
	Reason := ""
	try {
		ready := Req.WaitForResponse(0)
	} catch as Err {
		failed := true
		Reason := "transport failed: " . Err.Message
	}
	if !_CLW_RequestIsCurrent(Context) {
		_CLW_AbortRequest(Req)
		_CLW_ReleaseActiveRequest(Context)
		return
	}
	if failed
		_CLW_AbortRequest(Req)

	if (!failed and !ready) {
		Polls += 1
		if (Polls > Ceil(CHANGELOG_SOURCE_TIMEOUT_MS / UPDATER_ASYNC_POLL_MS) + 20) {
			failed := true
			Reason := "poll budget exceeded"
			_CLW_AbortRequest(Req)
		} else {
			SetTimer(_CLW_PollFetch.Bind(Req, Context, Polls), -UPDATER_ASYNC_POLL_MS)
			return
		}
	}

	Json := ""
	Status := 0
	if !failed {
		try {
			Status := Req.Status
			Body := Req.ResponseText
			Reason := Req.ResponseEncodingValid
				? _CLW_ClassifySource(Context.Stage, Status, Body)
				: "response bytes are not valid UTF-8"
			if (Reason == "")
				Json := Body
		} catch as Err {
			Reason := "response read failed: " . Err.Message
		}
	}
	if Json == ""
		Context.NetworkReport := ManagedNetworkFailureWindows_FromTransport(Req, () => _CLW_ManagedOwnerCurrent(Context))
	_CLW_ReleaseActiveRequest(Context)
	if !_CLW_RequestIsCurrent(Context)
		return

	if (Json == "") {
		; A non-200 used to leave in silence; the HTTP status is what separates a
		; 403 rate-limit from a proxy refusal or an outage, so it is always logged.
		; An offline PC is no fault (maintainer report 2026-12-18): INFO keeps the
		; errors file for real failures.
		if (_CLW_NetworkOffline(Context)) {
			try LoggerInfo("Changelog", "Release source {1} returned HTTP {2}, the network is offline: {3} (channel={4}).",
				Context.Stage, Status, Reason, Channel)
		} else {
			try LoggerWarn("Changelog", "Release source {1} returned HTTP {2}: {3} (channel={4}).",
				Context.Stage, Status, Reason, Channel)
		}
		_CLW_SourceFailed(Context, Status, Reason)
		return
	}

	; The text crosses into the page as a JS string literal and is parsed there
	; (JSON.parse or the Atom reader); a response is never evaluated as script.
	; injectReleases* keeps what the channel's view lists (shared registry).
	global _CLW_LastList := Map("kind", Context.Stage == "feed" ? "feed" : "json", "json", Json,
		"request_epoch", Context.RequestEpoch)
	if (Context.Stage == "feed") {
		try LoggerDone("Changelog", "Injecting releases from the Atom feed (channel={1}; API failed: {2})…",
			Channel, Context.ApiFailure)
		_CLW_Eval("injectReleasesFeed(" . _CLW_JsStr(Json) . "," . _CLW_JsStr(Channel) . ")", Context)
		return
	}
	try LoggerDone("Changelog", "Injecting releases from the GitHub API (channel={1})…", Channel)
	_CLW_Eval("injectReleasesJson(" . _CLW_JsStr(Json) . "," . _CLW_JsStr(Channel) . ")", Context)
}





; ==================================
; ==================================
; ======= 6/ Release Install =======
; ==================================
; ==================================

/**
 * The page seeds of what this build can install and restore.
 * @returns {string} Script assignments.
 */
_CLW_InstallSeed() {
	global _ConfigDir
	BackupJson := "null"
	try {
		Latest := ConfigBackup_Latest(_ConfigDir, "pre_install")
		if IsObject(Latest)
			BackupJson := ReleaseInstall_MessageJson(Map("id", Latest["id"],
				"created_at", Latest["created_at"], "tag", Latest["tag"]))
	} catch as Err {
		try LoggerError("Changelog", "The restorable configuration backup could not be read: {1}.", Err.Message)
	}
	return "window.__installed_version=" . _CLW_JsStr(Updater_CurrentVersion()) . ";"
		. "window.__install_blocked_key=" . _CLW_JsStr(_CLW_InstallBlocked()) . ";"
		. "window.__restorable_backup=" . BackupJson . ";"
		. "window.__running_system={name:" . _CLW_JsStr(MINIMUM_SYSTEM_NAME)
		. ",version:" . _CLW_JsStr(WebView_RuntimeVersion()) . "};"
}

/**
 * Why this build cannot install a release, as a page locale key, or "".
 * @returns {string}
 */
_CLW_InstallBlocked() {
	return Updater_IsLocalSource() ? "changelog_window.install_blocked_source" : ""
}

/**
 * The ports of one install from this window, over the update path.
 * @param {object} Request - Manual request context of the click.
 * @returns {Map}
 */
_CLW_InstallDeps(Request) {
	global _CLW_LastList, _CLW_WindowEpoch, _CLW_BridgeSessionToken
	Owner := Map("list", _CLW_LastList, "window_epoch", _CLW_WindowEpoch,
		"session", _CLW_BridgeSessionToken, "request", Request)
	return Map(
		"busy", () => _UpdaterDownloadInProgress || _UpdaterRecoveryPublishTarget != "",
		"blocked", _CLW_InstallBlocked,
		"find", _CLW_FindRelease,
		"backup", (Release) => ConfigBackup_Create(_ConfigDir, "pre_install", Release.Tag, Updater_CurrentVersion()),
		"asset", _CLW_ReleaseAsset,
		"install", (Release, Observer) => _CLW_StartUpdatePath(Release, Observer, Request),
		"report", _CLW_ReportInstall,
		"failure_owner", () => Owner,
		"failure_stage_owner", (Release) => _Updater_GetManagedFailureOwnerFor(Request, Release),
		"failure_current", _CLW_ManagedFailureCurrent,
		"failure_classify", ManagedNetworkFailureWindows_Classify,
		"failure_action", ManagedNetworkFailureWindows_PerformAction,
		"failure_retry", _CLW_RetryUpdatePath)
}

; This native owner is never serialized. A refreshed list or replaced window
; cannot lend an older staging intent its action authority.
_CLW_ManagedFailureCurrent(Current) {
	global _CLW_LastList, _CLW_RequestEpoch
	Owner := Current["native_owner"]
	return Owner is Map && IsObject(Owner["list"]) && (_CLW_LastList is Map)
		&& _CLW_LastList.Get("request_epoch", 0) == _CLW_RequestEpoch
		&& ObjPtr(Owner["list"]) == ObjPtr(_CLW_LastList)
		&& _CLW_BridgeSessionIsCurrent(Owner["window_epoch"], Owner["session"])
		&& _Updater_ManagedFailureOwnerIsCurrent(Current["stage_owner"])
}

_CLW_RetryUpdatePath(Owner, Observer) {
	return _Updater_RetryManagedFailure(Owner, Observer) == true
}

/**
 * The asset a release installs from: the authenticated one of an API release,
 * or the conventional URL of a feed release, whose size and digest the update
 * path takes from its required signature.
 * @param {Object} Release
 * @returns {Object|Integer} The asset, or 0 when the release has none for Windows.
 */
_CLW_ReleaseAsset(Release) {
	global BUNDLE_RELEASE_ASSET
	if Release.HasProp("FeedOnly") && Release.FeedOnly == true {
		Url := AssetSignature_FeedAssetUrl(BUNDLE_RELEASE_ASSET, Release.Tag)
		return Url == "" ? 0 : {Url: Url}
	}
	return _Updater_FindAsset(Release.RawJson, BUNDLE_RELEASE_ASSET, Release.Tag)
}

/**
 * Finds the release of a feed-only list that may install: the newest release
 * of the channel on screen when the shared offer rule offers it, as macOS hands
 * that one release to Sparkle. The feed names no files and no digests, so the
 * release installs only through its detached signature: without a provisioned
 * key every row keeps the no-details refusal.
 * @param {string} Tag
 * @param {string} Channel - Registry channel on screen, posted by the page.
 * @param {Func|Integer} AvailableFn - Replaces the signing-key probe (tests only).
 * @returns {Map} Map("release", Release) or Map("reason", page locale key).
 */
_CLW_FindFeedRelease(Tag, Channel, AvailableFn := 0) {
	global _CLW_LastList, RELEASE_INSTALL_REASONS, UPDATER_GH_OWNER, UPDATER_GH_REPO
	if !(IsObject(AvailableFn) ? AvailableFn.Call() : AssetSignature_FeedInstallAvailable())
		return Map("reason", RELEASE_INSTALL_REASONS["no_details"])
	if !(Channel is String) || Channel == "" || UpdateChannels_ForTag(Tag) == ""
		return Map("reason", RELEASE_INSTALL_REASONS["unknown_release"])
	List := _Updater_ParseReleaseFeed(_CLW_LastList["json"], UPDATER_GH_OWNER, UPDATER_GH_REPO, &Detail)
	if (List == "")
		return Map("reason", RELEASE_INSTALL_REASONS["unknown_release"])
	Wanted := _Updater_NormalizeTag(Tag)
	Listed := false
	for _, Row in Updater_ParseReleasesList(List)
		if (_Updater_NormalizeTag(Row.Tag) == Wanted)
			Listed := true
	if !Listed
		return Map("reason", RELEASE_INSTALL_REASONS["unknown_release"])
	Newest := _Updater_SelectChannelRelease(List, Channel, _Updater_ReleaseListIndex(List), true)
	NewestTag := (Newest is String && Newest != "") ? Updater_ParseTagName(Newest) : ""
	if (NewestTag == "" || _Updater_NormalizeTag(NewestTag) != Wanted
			|| !UpdateChannels_ShouldOffer(NewestTag, Updater_CurrentVersion(), Channel, _Updater_InstalledChannel()))
		return Map("reason", RELEASE_INSTALL_REASONS["feed_not_newest"])
	try LoggerInfo("Changelog", "Release {1} is the newest of channel {2} in the public feed: it installs only once its detached signature verifies.",
		NewestTag, Channel)
	return Map("release", {Tag: NewestTag, RawJson: Newest, FeedOnly: true, Body: "",
		HtmlUrl: "", PublishedAt: "", Prerelease: false})
}

/**
 * Finds a release in the list this window last fetched.
 * @param {string} Tag
 * @param {string} Channel - Registry channel on screen, posted by the page.
 * @returns {Map} Map("release", Release) or Map("reason", page locale key).
 */
_CLW_FindRelease(Tag, Channel := "") {
	global _CLW_LastList, _CLW_RequestEpoch, RELEASE_INSTALL_REASONS
	if !(_CLW_LastList is Map) || _CLW_LastList.Get("request_epoch", 0) != _CLW_RequestEpoch
		return Map("reason", RELEASE_INSTALL_REASONS["unknown_release"])
	; The Atom feed carries no asset list and no digest.
	if (_CLW_LastList["kind"] != "json")
		return _CLW_FindFeedRelease(Tag, Channel)
	if (UpdateChannels_ForTag(Tag) == "")
		return Map("reason", RELEASE_INSTALL_REASONS["unknown_release"])
	Wanted := _Updater_NormalizeTag(Tag)
	for _, Release in Updater_ParseReleasesList(_CLW_LastList["json"]) {
		if (_Updater_NormalizeTag(Release.Tag) != Wanted)
			continue
		if IsObject(MinimumSystem_Refusal(MinimumSystem_Parse(Release.Body), MINIMUM_SYSTEM_NAME, WebView_RuntimeVersion()))
			return Map("reason", RELEASE_INSTALL_REASONS["system"])
		return Map("release", Release)
	}
	return Map("reason", RELEASE_INSTALL_REASONS["unknown_release"])
}

/**
 * Hands a chosen release to the update path while this window observes it.
 * @returns {boolean} Whether the update path started.
 */
_CLW_StartUpdatePath(Release, Observer, Request) {
	Admission := _Updater_AdmitInstallObserver(Release, Observer, Request)
	if !(Admission is Map)
		return false
	Started := false
	try {
		Started := Updater_DownloadAndInstall(Release, Request) == true
	} finally {
		if !Started
			_Updater_RestoreInstallObserver(Admission)
	}
	return Started
}

/**
 * Shows one install phase in the page. A failure after the window closed is
 * shown in the updater's modal box instead of nowhere.
 * @param {Map} Message - tag, phase, reason_key, backup_path.
 */
_CLW_ReportInstall(Message) {
	global _CLW_Gui
	if !IsSet(_CLW_Gui) {
		if (Message["phase"] == "failed")
			Ui_MsgBox(t("updater.install_error"), t("updater.window_title"), "Icon!")
		return
	}
	_CLW_Eval("setInstallProgress(" . ReleaseInstall_MessageJson(Message) . ")")
}

/**
 * Restores a pre-install backup and reloads while old RAM cannot regain disk authority.
 * @param {string} Id - Backup id posted by the page.
 */
_CLW_RestoreBackup(Id) {
	global _ConfigDir, ConfigurationFile
	if ReleaseInstall_Busy() {
		_CLW_RestoreReportFailure()
		return false
	}
	Bundle := ConfigWriteAcquireLifecycleBundle()
	if !(Bundle is Object) {
		try LoggerError("Changelog", "Configuration restore refused because another configuration transaction owns admission.")
		_CLW_RestoreReportFailure()
		return false
	}
	Attempt := {bundle: Bundle, path: ConfigurationFile, state: "preparing", publication_possible: false, pre_path: ""}
	try {
		; The pre-restore backup must include every earlier accepted RAM edit.
		; Keep the same terminal barrier until its replacement process takes over.
		if !_ConfigFullSaveSettleTerminal(Bundle) {
			try LoggerError("Changelog", "Configuration restore refused because an earlier accepted full save remains non-durable.")
			_CLW_RestoreReportFailure()
			return false
		}
		_CLW_Eval("setRestoreProgress(" . ReleaseInstall_MessageJson(Map("phase", "restoring")) . ")")
		Attempt.publication_possible := true
		Result := ConfigBackup_Restore(_ConfigDir, Id)
		Attempt.pre_path := IsObject(Result["pre"]) ? Result["pre"]["path"] : ""
		if !Result["ok"] {
			; These two results precede every restore write; a write refusal may
			; already have published earlier files and must retain disk authority.
			if Result["reason"] == "missing" || Result["reason"] == "backup"
				Attempt.publication_possible := false
			Key := (Result["reason"] == "missing") ? "changelog_window.restore_error_missing"
				: (Result["reason"] == "backup") ? "changelog_window.restore_error_backup"
				: "changelog_window.restore_error_unexpected"
			_CLW_RestoreReportFailure(Attempt.pre_path, Key)
			return false
		}
		_CLW_Eval("setRestoreProgress(" . ReleaseInstall_MessageJson(Map("phase", "restored",
			"backup_path", Attempt.pre_path)) . ")")
		Attempt.state := "waiting"
		try Armed := TimerArmOneShotMs(_CLW_ReloadRestoredConfiguration.Bind(Attempt), 400)
		catch as Err {
			if Attempt.state == "handed_off" {
				try LoggerWarn("Changelog", "The restore timer raised after its exact reload handoff: {1}.", Err.Message)
				return true
			}
			_CLW_RestoreReloadRefused(Attempt, "The restore reload timer failed: " . Err.Message)
			return false
		}
		if Attempt.state == "handed_off"
			return true
		if !((Armed is Integer) && Armed == 1) {
			_CLW_RestoreReloadRefused(Attempt, "The restore reload timer did not acknowledge admission.")
			return false
		}
		return Attempt.state == "waiting"
	} catch as Err {
		try LoggerError("Changelog", "Configuration restore raised: {1}.", Err.Message)
		_CLW_RestoreReportFailure(Attempt.pre_path)
		return false
	} finally {
		if Attempt.state == "preparing" {
			if Attempt.publication_possible
				_CLW_RestoreReloadRefused(Attempt, "A configuration restore write did not complete.")
			else
				_ConfigWriteTerminalRelease(Bundle)
		}
	}
}

/** Reports an existing localized restore failure without inventing new text. */
_CLW_RestoreReportFailure(PrePath := "", Key := "changelog_window.restore_error_unexpected") {
	_CLW_Eval("setRestoreProgress(" . ReleaseInstall_MessageJson(Map("phase", "failed",
		"reason_key", Key, "backup_path", PrePath)) . ")")
}

/** Transfers one exact terminal owner; replayed native callbacks are inert. */
_CLW_ReloadRestoredConfiguration(Attempt, *) {
	PreviousCritical := Critical("On")
	try {
		if Attempt.state != "waiting"
			return false
		Attempt.state := "launching"
	} finally Critical(PreviousCritical)
	if !_ConfigWriteTerminalOwnsExact(Attempt.bundle, Attempt.path) {
		Attempt.state := "retired"
		try LoggerWarn("Changelog", "A queued restore reload no longer owns its exact terminal bundle.")
		return false
	}
	try Accepted := ReloadPreservingSuspend(0, Attempt.bundle, _CLW_RestoreReloadRefused.Bind(Attempt))
	catch as Err {
		_CLW_RestoreReloadRefused(Attempt, "The restored configuration reload raised: " . Err.Message)
		return false
	}
	if !((Accepted is Integer) && Accepted == 1) {
		_CLW_RestoreReloadRefused(Attempt, "The restored configuration reload was refused before handoff.")
		return false
	}
	PreviousCritical := Critical("On")
	try {
		if Attempt.state == "launching"
			Attempt.state := "handed_off"
		return Attempt.state == "handed_off"
	} finally Critical(PreviousCritical)
}

/** Keeps restored disk authoritative when the live old runtime survives. */
_CLW_RestoreReloadRefused(Attempt, Reason) {
	Stale := false
	PreviousCritical := Critical("On")
	try {
		if Attempt.state == "refused"
			return false
		if !_ConfigWriteTerminalOwnsExact(Attempt.bundle, Attempt.path)
			Stale := true
		else {
			if !ConfigTransitionRetainBarrier(Attempt.bundle)
				throw Error("The restored configuration terminal barrier could not be retained.")
			Attempt.state := "refused"
		}
	} finally Critical(PreviousCritical)
	if Stale {
		try LoggerDebug("Changelog", "A stale restore refusal cannot retain another configuration transition.")
		return false
	}
	try LoggerError("Changelog", "The restored configuration remains protected until Reload or Exit succeeds ({1}).", Reason)
	try _CLW_RestoreReportFailure(Attempt.pre_path)
	finally ReloadRefusedNotify()
	return true
}





; ==========================
; ==========================
; ======= 7/ Helpers =======
; ==========================
; ==========================

_CLW_NewBridgeSessionToken() {
	Guid := Buffer(16, 0)
	if DllCall("ole32\CoCreateGuid", "Ptr", Guid, "Int") != 0
		throw Error("Could not allocate a changelog bridge session GUID")
	Text := Buffer(78, 0)
	if DllCall("ole32\StringFromGUID2", "Ptr", Guid, "Ptr", Text,
			"Int", 39, "Int") <= 0
		throw Error("Could not format the changelog bridge session GUID")
	return StrLower(RegExReplace(StrGet(Text.Ptr, "UTF-16"), "[{}-]"))
}

_CLW_BridgeSourceMatches(Args, ExpectedSource) {
	if !(ExpectedSource is String) || ExpectedSource == ""
		return false
	try Source := Args.Source
	catch {
		return false
	}
	return (Source is String) && Source == ExpectedSource
}

_CLW_BridgeSessionIsCurrent(ExpectedWindowEpoch, ExpectedSession) {
	global _CLW_WindowEpoch, _CLW_BridgeSessionToken
	PreviousCritical := Critical("On")
	try {
		return Type(ExpectedWindowEpoch) == "Integer"
			&& ExpectedWindowEpoch == _CLW_WindowEpoch
			&& ExpectedSession is String
			&& ExpectedSession != ""
			&& ExpectedSession == _CLW_BridgeSessionToken
	} finally {
		Critical(PreviousCritical)
	}
}

_CLW_ReportRejectedBridgeMessage() {
	global _CLW_BridgeRejectionReported
	ShouldLog := false
	PreviousCritical := Critical("On")
	try {
		if !_CLW_BridgeRejectionReported {
			_CLW_BridgeRejectionReported := true
			ShouldLog := true
		}
	} finally {
		Critical(PreviousCritical)
	}
	if ShouldLog
		try LoggerWarn("Changelog", "Rejected a bridge message with invalid document/session provenance.")
}

/**
 * Starts a distinct WebView lifetime and cancels any retained HTTP request.
 * @returns {integer} The new window epoch.
 */
_CLW_BeginWindowSession() {
	global _CLW_WindowEpoch, _CLW_RequestEpoch, _CLW_ResetDone
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch
	global _CLW_BridgeSessionToken, _CLW_BridgeRejectionReported
	NewSession := _CLW_NewBridgeSessionToken()
	OldRequest := 0
	PreviousCritical := Critical("On")
	try {
		_CLW_ResetDone := false
		_CLW_WindowEpoch += 1
		_CLW_RequestEpoch += 1
		OldRequest := _CLW_ActiveRequest
		_CLW_ActiveRequest := 0
		_CLW_ActiveRequestEpoch := 0
		_CLW_BridgeSessionToken := NewSession
		_CLW_BridgeRejectionReported := false
		WindowEpoch := _CLW_WindowEpoch
	} finally {
		Critical(PreviousCritical)
	}
	_CLW_AbortRequest(OldRequest)
	return WindowEpoch
}

/**
 * Invalidates all work owned by the closing WebView session.
 */
_CLW_InvalidateWindowSession() {
	_CLW_BeginWindowSession()
}

/**
 * Allocates immutable provenance for one channel request and aborts its
 * superseded predecessor outside Critical.
 * @param {string} Channel - Registry channel id.
 * @returns {object} Bound window/request epochs and channel.
 */
_CLW_BeginFetchRequest(Channel, Request := unset, ExpectedWindowEpoch := 0) {
	global _CLW_WindowEpoch, _CLW_RequestEpoch
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch
	global UPDATER_REQUEST_ORIGIN_MANUAL
	if !IsSet(Request)
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	if !_Updater_RequestContextValid(Request)
		throw TypeError("Invalid changelog updater request provenance")
	OldRequest := 0
	PreviousCritical := Critical("On")
	try {
		if ExpectedWindowEpoch && ExpectedWindowEpoch != _CLW_WindowEpoch
			return 0
		_CLW_RequestEpoch += 1
		OldRequest := _CLW_ActiveRequest
		_CLW_ActiveRequest := 0
		_CLW_ActiveRequestEpoch := 0
		Context := {
			WindowEpoch: _CLW_WindowEpoch,
			RequestEpoch: _CLW_RequestEpoch,
			Channel: Channel,
			Request: Request,
			Stage: "api",
			ApiFailure: "",
			ApiStatus: 0
		}
	} finally {
		Critical(PreviousCritical)
	}
	_CLW_AbortRequest(OldRequest)
	return Context
}

_CLW_RequestIsCurrent(Context) {
	if (!IsObject(Context) or !Context.HasProp("Request")
			or !_Updater_RequestMayPublish(Context.Request))
		return false
	return _CLW_RequestEpochIsCurrent(Context)
}

_CLW_ScriptWorkIsCurrent(Work) {
	if !IsObject(Work)
		return false
	if (Work.HasProp("Request") and IsObject(Work.Request)
			and !_Updater_RequestMayPublish(Work.Request))
		return false
	return _CLW_ScriptWorkEpochIsCurrent(Work)
}

; Epoch-only predicates are safe under a caller's short Critical transaction.
; Pause terminals and logging stay in the side-effecting wrappers above.
_CLW_RequestEpochIsCurrent(Context) {
	global _CLW_WindowEpoch, _CLW_RequestEpoch
	if (!IsObject(Context)
			or !Context.HasProp("WindowEpoch")
			or !Context.HasProp("RequestEpoch"))
		return false
	return Context.WindowEpoch == _CLW_WindowEpoch
		&& Context.RequestEpoch == _CLW_RequestEpoch
}

_CLW_ScriptWorkEpochIsCurrent(Work) {
	global _CLW_WindowEpoch, _CLW_RequestEpoch
	if (!IsObject(Work)
			or !Work.HasProp("WindowEpoch")
			or !Work.HasProp("RequestEpoch"))
		return false
	if (Work.WindowEpoch != _CLW_WindowEpoch)
		return false
	return Work.RequestEpoch == 0 || Work.RequestEpoch == _CLW_RequestEpoch
}

_CLW_RegisterActiveRequest(Context, Request) {
	global _CLW_WindowEpoch, _CLW_RequestEpoch
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch
	PreviousCritical := Critical("On")
	try {
		if (Context.WindowEpoch != _CLW_WindowEpoch
				|| Context.RequestEpoch != _CLW_RequestEpoch)
			return false
		_CLW_ActiveRequest := Request
		_CLW_ActiveRequestEpoch := Context.RequestEpoch
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

_CLW_ReleaseActiveRequest(Context) {
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch
	PreviousCritical := Critical("On")
	try {
		if (IsObject(Context) && _CLW_ActiveRequestEpoch == Context.RequestEpoch) {
			_CLW_ActiveRequest := 0
			_CLW_ActiveRequestEpoch := 0
		}
	} finally {
		Critical(PreviousCritical)
	}
}

_CLW_AbortRequest(Request) {
	if IsObject(Request)
		try Request.Abort()
}

/**
 * Returns the https:// virtual-host URL for _shared/ui/changelog/index.html.
 * A per-open cache-buster forces a fresh document each launch instead of a
 * WebView2-cached stale copy from the virtual host.
 * @returns {string}
 */
_CLW_HtmlUrl() {
	global CHANGELOG_VHOST
	return "https://" . CHANGELOG_VHOST . "/ui/changelog/index.html?cb=" . A_TickCount
}

/**
 * Returns the https:// virtual-host URL for _shared/core/i18n/data/locales/ (trailing slash).
 * @returns {string}
 */
_CLW_LocalesUrl() {
	global CHANGELOG_VHOST
	return "https://" . CHANGELOG_VHOST . "/core/i18n/data/locales/"
}

/**
 * Builds the ExecuteScript call that applies i18n strings to the page.
 * Reads the locale JSON from disk so no network call is needed.
 * @returns {string}
 */
_CLW_I18nApplyScript() {
	global _SharedDir, _I18nLocale
	json_path := _SharedDir . "\core\i18n\data\locales\" . _I18nLocale . ".json"
	json_str  := "{}"
	if FileExist(json_path)
		try json_str := FileRead(json_path, "UTF-8")
	return "window._i18n_strings=" . json_str
		. ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);"
}

/**
 * Escapes a Lua/AHK string for safe injection into a JS string literal.
 * @param {string} s
 * @returns {string} JS double-quoted string.
 */
_CLW_JsStr(s) {
	return JsonStringLiteral(s)
}

/**
 * Resets all module-level state after window close.
 */
_CLW_Reset(ExpectedGui := unset, ExpectedWindowEpoch := unset, &RetiredEpoch := 0) {
	global _CLW_Gui, _CLW_WebView, _CLW_Controller, _CLW_MsgSub, _CLW_Ready, _CLW_Queue, _CLW_ResetDone
	global _CLW_Request, _CLW_WindowEpoch, _CLW_RequestEpoch
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch
	global _CLW_BridgeSessionToken, _CLW_BridgeRejectionReported
	RetiredEpoch := 0
	PreviousCritical := Critical("On")
	try {
		if _CLW_ResetDone
			return 0
		if IsSet(ExpectedGui) && (!IsSet(_CLW_Gui) || _CLW_Gui != ExpectedGui)
			return 0
		if IsSet(ExpectedWindowEpoch) && ExpectedWindowEpoch != _CLW_WindowEpoch
			return 0
		; Keep every old strong reference alive through the RAM-only detach.
		; Subscription destruction, HTTP abort and controller Close may all reenter.
		SavedGui := IsSet(_CLW_Gui) ? _CLW_Gui : 0
		SavedWebView := IsSet(_CLW_WebView) ? _CLW_WebView : 0
		SavedController := IsSet(_CLW_Controller) ? _CLW_Controller : 0
		SavedSubscription := IsSet(_CLW_MsgSub) ? _CLW_MsgSub : 0
		SavedRequest := IsSet(_CLW_Request) ? _CLW_Request : 0
		SavedQueue := _CLW_Queue
		SavedActiveRequest := _CLW_ActiveRequest
		_CLW_ResetDone := true
		_CLW_WindowEpoch += 1
		_CLW_RequestEpoch += 1
		RetiredEpoch := _CLW_WindowEpoch
		_CLW_ActiveRequest := 0
		_CLW_ActiveRequestEpoch := 0
		_CLW_BridgeSessionToken := ""
		_CLW_BridgeRejectionReported := false
		_CLW_Gui := unset
		_CLW_WebView := unset
		_CLW_Controller := unset
		_CLW_MsgSub := unset
		_CLW_Request := unset
		_CLW_Ready := false
		_CLW_Queue := []
	} finally Critical(PreviousCritical)
	_CLW_AbortRequest(SavedActiveRequest)
	; Unsubscribe while this exact old controller is still alive.
	try SavedSubscription := unset
	if SavedController
		try SavedController.Close()
	return SavedGui
}





; ========================================
; ========================================
; ======= 8/ Window Event Handlers =======
; ========================================
; ========================================

_CLW_OnClose(GuiObj := unset, *) {
	; Native Close/Escape supplies its originating Gui. A delayed event from A
	; must never claim the replacement B published by a teardown callout.
	SavedGui := IsSet(GuiObj) ? _CLW_Reset(GuiObj) : _CLW_Reset()
	try {
		if SavedGui
			SavedGui.Destroy()
	}
}

_CLW_OnResize(GuiObj, MinMax, Width, Height) {
	global _CLW_Controller
	if (MinMax == -1)
		return
	if IsSet(_CLW_Controller)
		try WebView_FitToWindow(_CLW_Controller)
}
