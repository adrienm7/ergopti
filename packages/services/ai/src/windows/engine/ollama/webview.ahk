; ai/engine/ollama/webview.ahk

; ==============================================================================
; MODULE: Ollama WebView2 Install/Download Window
; DESCRIPTION:
; Hosts the shared download_window HTML UI inside a WebView2 control for
; the Windows driver. Provides the same visual experience as the Hammerspoon
; counterpart — bootstrap mode during Ollama engine install, download mode
; during model pull — by evaluating the same JS API (setKind, setStep,
; setDetail, addLog, update, done) from AHK.
;
; FEATURES & RATIONALE:
; 1. Shared HTML/CSS/JS: loads _shared/ui/download_window/index.html so both
;    platforms converge on a single UI source of truth.
; 2. WebView2-based: uses the vendored WebView2.ahk wrapper; gracefully
;    aborts if WebView2 Runtime is absent (should never happen on Win 10+).
; 3. Message bridge: JS buttons (cancel, retry) post messages received by
;    OllamaWV_OnWebMessage and forwarded to registered callbacks.
; 4. Deferred navigation: EvalJS calls are queued until the page signals
;    readiness via chrome.webview.postMessage("ready"), preventing lost
;    updates during the WebView2 bootstrap race.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\reading_preferences.ahk





; ===============================
; ===============================
; ======= 1/ Module State =======
; ===============================
; ===============================

; Window dimensions — matches the Hammerspoon download_window proportions
global _OllamaWV_W      := 460
global _OllamaWV_H      := 420
global _OllamaWV_Margin := 10   ; gap from screen edge and taskbar (physical pixels, -DPIScale)

; Internal state
global _OllamaWV_Gui        := unset
global _OllamaWV_Controller := unset
global _OllamaWV_WebView    := unset
; Subscription handle returned by WebView2.WebMessageReceived(). The thqby
; binding ties the event subscription to this object's LIFETIME: when it is
; garbage-collected its __Delete unsubscribes via remove_WebMessageReceived —
; silently killing the handler the instant it is discarded. It MUST be kept
; alive in a persistent global for the JS->AHK channel to keep delivering
; messages (see onboarding/ui/webview.ahk's _OnbWeb_MsgSub for the sibling
; fix this mirrors).
global _OllamaWV_MsgSub     := unset
global _OllamaWV_Ready      := false   ; true once JS signals "ready"
global _OllamaWV_Queue      := []      ; JS calls buffered before page ready
global _OllamaWV_PendingFlush := 0    ; authorized unready flush deferred by pause
global _OllamaWV_Delivery := 0        ; exact session owner of unsent scripts
global _OllamaWV_OnCancel   := unset
global _OllamaWV_OnRetry    := unset
; Every deferred WebView callback is bound to the window instance that armed it.
; A close/reopen must never let an old auto-close, safety flush, or script timer
; mutate the replacement window.
global _OllamaWV_Epoch      := 0
; Whether what the window shows goes on through a pause: only an update of the app
; does, as on Linux; the downloads of the AI stop with the driver.
global _OllamaWV_ThroughPause := false





; =============================
; =============================
; ======= 2/ Public API =======
; =============================
; =============================

/**
 * Opens (or focuses) the download window in bootstrap mode.
 * @param {string} kind      - "ollama_install", "ollama_model" or "app_update".
 * @param {string} subtitle  - Subtitle shown in bootstrap mode (unused in download mode).
 * @param {Func}   on_cancel - Optional callback fired when the user clicks Cancel.
 * @param {Func}   on_retry  - Optional callback fired when the user clicks Retry.
 */
OllamaWV_Show(kind := "ollama_install", subtitle := "", on_cancel := unset, on_retry := unset) {
	global _OllamaWV_OnCancel, _OllamaWV_OnRetry, _OllamaWV_ThroughPause

	_OllamaWV_ThroughPause := kind == "app_update"
	if IsSet(on_cancel)
		_OllamaWV_OnCancel := on_cancel
	if IsSet(on_retry)
		_OllamaWV_OnRetry := on_retry

	if OllamaWV_IsAlive() {
		OllamaWV_EvalJS("setKind(" OllamaWV_JSStr(kind) "," OllamaWV_JSStr("") "," OllamaWV_JSStr(subtitle) ")")
		return
	}

	OllamaWV_Create(kind, subtitle)
}

/**
 * Updates the bootstrap step label.
 * @param {string} text - French step label.
 */
OllamaWV_SetStep(text) {
	OllamaWV_EvalJS("setStep(" OllamaWV_JSStr(text) ")")
}

/**
 * Updates the bootstrap detail line (raw subprocess output).
 * @param {string} text - Raw output line; ANSI stripping handled by JS.
 */
OllamaWV_SetDetail(text) {
	OllamaWV_EvalJS("setDetail(" OllamaWV_JSStr(text) ")")
}

/**
 * Fills the bootstrap progress bar.
 * @param {integer} pct - Whole percentage 0–100.
 */
OllamaWV_SetProgress(pct) {
	if !(pct is Integer) || pct < 0 || pct > 100
		throw ValueError("The bootstrap progress must be a whole percentage from 0 to 100.")
	OllamaWV_EvalJS("setProgress(" pct ")")
}

/**
 * Appends a line to the terminal log area.
 * @param {string} line - Log line (ANSI codes stripped by JS).
 */
OllamaWV_AddLog(line) {
	OllamaWV_EvalJS("addLog(" OllamaWV_JSStr(line) ")")
}

/**
 * Switches to download mode and updates progress stats.
 * @param {integer} pct           - Completion percentage 0–99.
 * @param {string}  downloaded    - Formatted size string e.g. "847 Mo / 2.3 Go".
 * @param {string}  speed         - Speed string e.g. "2.5 MB/s".
 * @param {string}  eta           - ETA string e.g. "2m 15s".
 */
OllamaWV_Update(pct, downloaded := "", speed := "", eta := "") {
	OllamaWV_EvalJS("update(" pct "," OllamaWV_JSStr(downloaded) ","
		OllamaWV_JSStr(speed) "," OllamaWV_JSStr(eta) ",null)")
}

/**
 * Sets the model name shown in download mode.
 * @param {string} name - Model tag e.g. "qwen2.5:3b".
 */
OllamaWV_SetModel(name) {
	OllamaWV_EvalJS("setModel(" OllamaWV_JSStr(name) ")")
}

/**
 * Switches to error state (bootstrap or download).
 * @param {string} msg - Short French error message.
 */
OllamaWV_SetError(msg) {
	OllamaWV_EvalJS("setError(" OllamaWV_JSStr(msg) ")")
}

/**
 * Transitions the window to its final state and schedules auto-close.
 * @param {boolean} is_success - True for success, false for error.
 * @param {string}  msg        - Final message shown to the user.
 */
OllamaWV_Done(is_success, msg := "") {
	global _OllamaWV_Epoch
	js_bool := is_success ? "true" : "false"
	OllamaWV_EvalJS("done(" js_bool "," OllamaWV_JSStr(msg) ")")
	if is_success {
		captured_epoch := _OllamaWV_Epoch
		SetTimer(OllamaWV_CloseIfEpoch.Bind(captured_epoch),
			-TimingsGet("tooltip", "ollama_webview_autoclose_ms"))
	}
}

; A terminal state belongs only to the WebView instance that displayed it.  An
; anonymous OllamaWV_Close timer used to close a new window reopened within the
; previous window's 1.8 s grace period.
OllamaWV_CloseIfEpoch(captured_epoch, *) {
	global _OllamaWV_Epoch
	if (captured_epoch != _OllamaWV_Epoch)
		return
	OllamaWV_Close()
}

/**
 * Hides and destroys the window.
 */
OllamaWV_Close() {
	global _OllamaWV_PendingFlush, _OllamaWV_Delivery
	global _OllamaWV_Gui, _OllamaWV_Controller, _OllamaWV_WebView, _OllamaWV_Ready, _OllamaWV_Queue, _OllamaWV_Udir, _OllamaWV_MsgSub, _OllamaWV_Epoch
	Retired := Map()
	PreviousCritical := Critical("On")
	try {
		; Keep every old object alive while detaching the public session. COM
		; unsubscribe and native cleanup may publish a successor when they yield.
		Retired["queue"] := _OllamaWV_Queue
		Retired["pending_flush"] := _OllamaWV_PendingFlush
		Retired["delivery"] := _OllamaWV_Delivery
		if IsSet(_OllamaWV_Gui)
			Retired["gui"] := _OllamaWV_Gui
		if IsSet(_OllamaWV_Controller)
			Retired["controller"] := _OllamaWV_Controller
		if IsSet(_OllamaWV_WebView)
			Retired["webview"] := _OllamaWV_WebView
		if IsSet(_OllamaWV_MsgSub)
			Retired["subscription"] := _OllamaWV_MsgSub
		if IsSet(_OllamaWV_Udir)
			Retired["udir"] := _OllamaWV_Udir
		_OllamaWV_Epoch += 1
		_OllamaWV_Ready := false
		_OllamaWV_Queue := []
		_OllamaWV_PendingFlush := 0
		_OllamaWV_Delivery := 0
		_OllamaWV_MsgSub := unset
		_OllamaWV_Gui := unset
		_OllamaWV_Controller := unset
		_OllamaWV_WebView := unset
		_OllamaWV_Udir := unset
	} finally Critical(PreviousCritical)
	_OllamaWV_RetireDelivery(Retired["delivery"])
	; The subscription must unsubscribe while its captured controller is alive.
	; Its finalizer runs outside the RAM transaction, before native Close.
	if Retired.Has("subscription") {
		Subscription := Retired.Delete("subscription")
		Subscription := unset
	}
	if Retired.Has("controller")
		try Retired["controller"].Close()
	if Retired.Has("gui")
		try Retired["gui"].Destroy()
	if Retired.Has("udir") {
		UdirToDelete := Retired["udir"]
		WebView_RetireProfile(UdirToDelete)
	}
}

/**
 * Returns true when the window exists and is visible.
 * @returns {boolean}
 */
OllamaWV_IsAlive() {
	global _OllamaWV_Gui
	if !IsSet(_OllamaWV_Gui)
		return false
	try return WinExist("ahk_id " _OllamaWV_Gui.Hwnd) ? true : false
	return false
}





; =====================================
; =====================================
; ======= 3/ WebView2 Lifecycle =======
; =====================================
; =====================================

/**
 * Creates the Gui + WebView2 control and navigates to the shared HTML.
 * @param {string} kind     - Initial kind preset ("ollama_install" | "ollama_model").
 * @param {string} subtitle - Subtitle for bootstrap mode.
 */
OllamaWV_Create(kind, subtitle) {
	global _OllamaWV_Gui, _OllamaWV_Controller, _OllamaWV_WebView, _OllamaWV_MsgSub
	global _OllamaWV_Ready, _OllamaWV_Queue, _OllamaWV_W, _OllamaWV_H, _OllamaWV_Margin, _OllamaWV_Epoch

	global _OllamaWV_PendingFlush, _OllamaWV_Delivery
	PreviousCritical := Critical("On")
	try {
		; Keep detached owners alive until native cleanup is interruptible.
		RetiredPending := _OllamaWV_PendingFlush
		RetiredQueue := _OllamaWV_Queue
		RetiredDelivery := _OllamaWV_Delivery
		_OllamaWV_Epoch += 1
		captured_epoch := _OllamaWV_Epoch
		_OllamaWV_Ready := false
		_OllamaWV_Queue := []
		_OllamaWV_PendingFlush := 0
		_OllamaWV_Delivery := 0
	} finally Critical(PreviousCritical)
	_OllamaWV_RetireDelivery(RetiredDelivery)

	if !WebView_RequireAvailable("model download window")
		return

	; -DPIScale: tell AHK to treat all coordinates as logical pixels (no auto-scaling).
	; Without this, AHK v2 in PerMonitorV2 mode interprets Gui dimensions as physical
	; pixels, making the window larger than intended on scaled displays.
	g := Gui_Create("+Caption +MinimizeBox +Resize -DPIScale", t("ui_typing.dataset_ai"))
	WebView_DressWindow(g)
	g.MarginX := 0
	g.MarginY := 0
	g.OnEvent("Close", OllamaWV_CloseIfEpoch.Bind(captured_epoch))

	; Position bottom-right, flush above the taskbar with a small margin.
	; SPI_GETWORKAREA (48) always returns physical pixels.
	; With -DPIScale, Gui.Show() position coords are physical pixels too, but
	; window dimensions (w/h) are logical pixels — AHK scales them up internally.
	; So the physical footprint of the window is w*scale × h*scale; we must
	; subtract that from wa_r/wa_b to keep the window fully on-screen.
	work_rc   := Buffer(16, 0)
	DllCall("SystemParametersInfo", "UInt", 48, "UInt", 0, "Ptr", work_rc, "UInt", 0)
	wa_r      := NumGet(work_rc,  8, "Int")
	wa_b      := NumGet(work_rc, 12, "Int")
	place     := _OllamaWV_Place(wa_r, wa_b, A_ScreenDPI)
	LoggerInfo("LLM", "Window position: " place " (wa_r=" wa_r " wa_b=" wa_b " dpi=" A_ScreenDPI ").")

	g.Show(place)
	_OllamaWV_Gui := g

	; Spin up WebView2
	loader := _VendorDir . "\64bit\WebView2Loader.dll"
	global _OllamaWV_Udir := WebView_NewProfilePath("ergopti_ollama_wv_")
	WebView_SweepStaleProfiles("ergopti_ollama_wv_")
	try DirCreate(_OllamaWV_Udir)

	try {
		_OllamaWV_Controller := WebView2.create(g.Hwnd, , 0, _OllamaWV_Udir, "", 0, loader)
		WebView_WatchProfile(_OllamaWV_Udir, _OllamaWV_Controller.CoreWebView2)
	} catch as err {
		LoggerError("LLM", "WebView2 controller creation failed: " err.Message ".")
		if IsSet(_OllamaWV_Controller)
			try _OllamaWV_Controller.Close()
		WebView_AbandonProfile(_OllamaWV_Udir)
		try g.Destroy()
		_OllamaWV_Gui := unset
		return
	}

	_OllamaWV_WebView := _OllamaWV_Controller.CoreWebView2

	; Suppress Edge chrome surfaces
	try {
		s := _OllamaWV_WebView.Settings
		s.AreDevToolsEnabled              := true
		s.AreDefaultContextMenusEnabled   := true
		s.IsStatusBarEnabled              := false
		s.AreBrowserAcceleratorKeysEnabled := false
	}

	; JS → AHK message bridge (cancel / retry buttons).
	; The wrapper's __Call intercepts obj.Method(fn) and routes it to
	; add_WebMessageReceived — the := assignment form does NOT work.
	; The returned subscription handle MUST be stored in a persistent global:
	; discarding it lets AHK garbage-collect it immediately, whose __Delete
	; unsubscribes via remove_WebMessageReceived — silently killing the
	; JS->AHK channel the instant it is created (see onboarding/ui/webview.ahk's
	; _OnbWeb_MsgSub for the sibling fix this mirrors).
	_OllamaWV_MsgSub := _OllamaWV_WebView.WebMessageReceived(OllamaWV_OnWebMessage)

	; Inject i18n base URL and locale code before page scripts run.
	; The JSON strings are pushed later via ExecuteScript in FlushQueue to avoid
	; the AddScriptToExecuteOnDocumentCreated size limit (~100 KB).
	locales_url := OllamaWV_LocalesUrl()
	locale_code := _I18nLocale
	seed_script := "window.__i18n_base='" locales_url "';window._i18n_locale='" locale_code "';" ReadingPrefs_SeedScript()
	ReadingPrefs_Track(_OllamaWV_WebView)
	try _OllamaWV_WebView.AddScriptToExecuteOnDocumentCreated(seed_script)
	LoggerInfo("LLM", "i18n seed injected: base=" locales_url " locale=" locale_code ".")

	; Navigate to shared HTML
	html_url := OllamaWV_HtmlUrl()
	LoggerInfo("LLM", "WebView navigating to: " html_url ".")
	try _OllamaWV_WebView.Navigate(html_url)

	; Fit the WebView to fill the Gui
	try _OllamaWV_Controller.Fill()
	WebView_TakeFocus(_OllamaWV_Controller)

	; The "ready" message from JS triggers OllamaWV_OnWebMessage which
	; flushes the queue. As a safety net, also flush after 2 s in case
	; the message bridge misfires.
	SetTimer(OllamaWV_FlushQueue.Bind(captured_epoch), -TimingsGet("ui", "webview_page_safety_flush_ms"))

	; Queue the initial setKind so it fires once the page is ready
	OllamaWV_EvalJS("setKind(" OllamaWV_JSStr(kind) "," OllamaWV_JSStr("") "," OllamaWV_JSStr(subtitle) ")")
}

/**
 * Where the window opens: its logical size, and the physical position that
 * keeps its scaled size inside the bottom-right corner of the work area.
 * @param {Integer} work_right - Right edge of the work area, in physical pixels.
 * @param {Integer} work_bottom - Bottom edge of the work area, in physical pixels.
 * @param {Integer} dpi - Dots per inch of the screen, 96 at 100 %.
 * @returns {string} The Gui.Show options.
 */
_OllamaWV_Place(work_right, work_bottom, dpi) {
	global _OllamaWV_W, _OllamaWV_H, _OllamaWV_Margin
	scale := dpi / 96
	pos_x := work_right - Round(_OllamaWV_W * scale) - _OllamaWV_Margin
	pos_y := work_bottom - Round(_OllamaWV_H * scale) - _OllamaWV_Margin
	return "w" _OllamaWV_W " h" _OllamaWV_H " x" pos_x " y" pos_y
}

/**
 * Returns the file:// URL for the shared download_window HTML.
 * @returns {string}
 */
OllamaWV_HtmlUrl() {
	global _SharedDir
	base := _SharedDir . "\ui\download_window\index.html"
	loop files, base
		base := A_LoopFileFullPath
	return "file:///" . StrReplace(base, "\", "/")
}

/**
 * Returns the file:// URL for the apps/ergoptia/src/_shared/core/i18n/data/locales/ directory (trailing slash).
 * Injected as window.__i18n_base so i18n.js fetches the correct locale file.
 * @returns {string}
 */
OllamaWV_LocalesUrl() {
	global _SharedDir
	base := _SharedDir . "\core\i18n\data\locales\"
	return "file:///" . StrReplace(base, "\", "/")
}

/**
 * Reads the locale JSON from disk and returns a JS ExecuteScript call that
 * populates window._i18n_strings and calls i18n_apply(). Delivered via
 * ExecuteScript (no size limit) rather than AddScriptToExecuteOnDocumentCreated.
 * @param {string} locale_code - BCP-47 locale code e.g. "fr".
 * @returns {string} JS expression to pass to ExecuteScript.
 */
OllamaWV_I18nApplyScript(locale_code) {
	global _SharedDir
	json_path := _SharedDir . "\core\i18n\data\locales\" . locale_code . ".json"
	json_str  := ""
	if FileExist(json_path)
		try json_str := FileRead(json_path, "UTF-8")
	if (json_str == "") {
		LoggerError("LLM", "i18n locale file not found: " json_path ".")
		json_str := "{}"
	}
	return "window._i18n_strings=" json_str
		. ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);"
}





; ============================
; ============================
; ======= 4/ JS Bridge =======
; ============================
; ============================

/**
 * Evaluates a JS expression in the WebView. Queues the call until the
 * page signals readiness to prevent lost updates during the bootstrap race.
 * @param {string} js - JavaScript expression to evaluate.
 */
OllamaWV_EvalJS(js) {
	global _OllamaWV_WebView, _OllamaWV_Ready, _OllamaWV_Queue, _OllamaWV_Delivery
	PreviousCritical := Critical("On")
	try {
		if !IsSet(_OllamaWV_WebView) || !_OllamaWV_Ready {
			_OllamaWV_Queue.Push(js)
			return
		}
		Owner := _OllamaWV_Delivery
		if !_OllamaWV_DeliveryCurrent(Owner)
			throw Error("A ready Ollama page requires its exact script delivery owner.")
		Owner["pending"].Push(js)
	} finally Critical(PreviousCritical)
	; All ready producers share the admitted FIFO. A pause retains unsent work;
	; no script runs on WebMessageReceived's COM stack.
	_OllamaWV_ScheduleDelivery(Owner)
}

/** Whether a pause holds the page of the open window: its scripts and its buttons. */
_OllamaWV_PauseFenced() {
	global _OllamaWV_ThroughPause
	return A_IsSuspended && !_OllamaWV_ThroughPause
}

_OllamaWV_DeliveryCurrent(Owner) {
	global _OllamaWV_Delivery, _OllamaWV_Epoch, _OllamaWV_WebView, _OllamaWV_Ready
	return Owner is Map && Owner == _OllamaWV_Delivery && !Owner["retired"]
		&& Owner["epoch"] == _OllamaWV_Epoch && _OllamaWV_Ready
		&& IsSet(_OllamaWV_WebView) && Owner["view"] == _OllamaWV_WebView
}

_OllamaWV_DeliveryHasWork(Owner) {
	return Owner["head"] == 0 || Owner["head"] <= Owner["pending"].Length
}

_OllamaWV_RetireDelivery(Owner) {
	if !(Owner is Map)
		return
	; A running drainer retains its own view/item. Never mutate its prefix or
	; pending array while it is returning from a native observer or logger.
	Owner["retired"] := true
	SetTimer(Owner["timer"], 0)
	Owner["scheduled"] := false
}

_OllamaWV_ScheduleDelivery(Owner) {
	PreviousCritical := Critical("On")
	try {
		if !_OllamaWV_DeliveryCurrent(Owner) || _OllamaWV_PauseFenced()
				|| Owner["scheduled"] || Owner["running"] || !_OllamaWV_DeliveryHasWork(Owner)
			return
		Owner["scheduled"] := true
		Timer := Owner["timer"]
	} finally Critical(PreviousCritical)
	try SetTimer(Timer, -1)
	catch as Failure {
		; The unsent slot stays in the FIFO; scheduling failure is never delivery.
		Owner["scheduled"] := false
		throw Failure
	}
	; Close may have run after the scheduling claim but before SetTimer.
	if !_OllamaWV_DeliveryCurrent(Owner) {
		SetTimer(Timer, 0)
		Owner["scheduled"] := false
	}
}

/**
 * Admits at most one unsent FIFO item on a fresh timer stack. Promise errors
 * and observer refusals after ExecuteScriptAsync never replay that item.
 * @param {Integer} captured_epoch Exact session which armed this timer.
 */
OllamaWV_RunScript(captured_epoch) {
	global _OllamaWV_Delivery, _OllamaWV_Epoch
	PreviousCritical := Critical("On")
	try {
		if captured_epoch != _OllamaWV_Epoch
			return
		Owner := _OllamaWV_Delivery
		if !_OllamaWV_DeliveryCurrent(Owner)
			return
		Owner["scheduled"] := false
		if Owner["running"] || _OllamaWV_PauseFenced() || !_OllamaWV_DeliveryHasWork(Owner)
			return
		Owner["running"] := true
		Head := Owner["head"]
		Js := Head == 0 ? Owner["prefix"] : Owner["pending"][Head]
		View := Owner["view"]
	} finally Critical(PreviousCritical)
	Admitted := false
	try {
		; Restore the scheduler before this final RAM-only fence. Admission is
		; irreversible: implicit interruption after it cannot retract a COM call.
		if !_OllamaWV_DeliveryCurrent(Owner) || _OllamaWV_PauseFenced()
			return
		Owner["head"] := Head + 1
		Admitted := true
		WebView_RunScriptAsync(View, Js, "LLM.ollama")
	} finally {
		PreviousCritical := Critical("On")
		try {
			if Admitted && _OllamaWV_DeliveryCurrent(Owner) {
				; Js retains the consumed string through Critical exit. An observer
				; may have appended, so release only this slot before testing empty.
				if Head == 0
					Owner["prefix"] := ""
				else Owner["pending"][Head] := ""
				if !_OllamaWV_DeliveryHasWork(Owner) {
					RetiredQueue := Owner["pending"]
					Owner["pending"] := []
					Owner["head"] := 1
				}
			}
			Owner["running"] := false
		} finally Critical(PreviousCritical)
		_OllamaWV_ScheduleDelivery(Owner)
	}
}

/**
 * Drains the queued JS calls in FIFO order.
 * Called when the page posts "ready" or after the 2-second safety timeout.
 * Also pushes the locale JSON at this point — after the DOM is ready —
 * so i18n_apply() can walk live DOM nodes instead of a not-yet-parsed tree.
 */
OllamaWV_FlushQueue(captured_epoch := unset) {
	global _OllamaWV_WebView, _OllamaWV_Queue, _OllamaWV_Epoch, _OllamaWV_PendingFlush
	PreviousCritical := Critical("On")
	try {
		if !IsSet(captured_epoch)
			captured_epoch := _OllamaWV_Epoch
		if captured_epoch != _OllamaWV_Epoch or !IsSet(_OllamaWV_WebView)
			return
		Owner := Map("epoch", captured_epoch, "view", _OllamaWV_WebView, "queue", _OllamaWV_Queue)
		Pending := _OllamaWV_PendingFlush
	} finally Critical(PreviousCritical)
	_OllamaWV_FlushOwned(Owner, Pending)
}

/**
 * Retries only a readiness milestone already admitted before or during pause.
 * An ordinary resume cannot certify a document which is still loading.
 */
OllamaWV_OnResume() {
	global _OllamaWV_PendingFlush, _OllamaWV_Delivery
	Pending := _OllamaWV_PendingFlush
	if Pending is Map
		_OllamaWV_FlushOwned(Pending, Pending)
	_OllamaWV_ScheduleDelivery(_OllamaWV_Delivery)
}

_OllamaWV_FlushSessionCurrent(Owner) {
	global _OllamaWV_Epoch, _OllamaWV_WebView
	return Owner["epoch"] == _OllamaWV_Epoch && IsSet(_OllamaWV_WebView)
		&& Owner["view"] == _OllamaWV_WebView
}

_OllamaWV_FlushOwned(Owner, ExpectedPending) {
	global _OllamaWV_Ready, _OllamaWV_Queue, _OllamaWV_PendingFlush, _OllamaWV_Delivery, _I18nLocale
	; Every caller holds ExpectedPending until this returns: a debt dropped below
	; is released on their side, never inside a Critical section.
	PreviousCritical := Critical("On")
	try {
		if !_OllamaWV_FlushSessionCurrent(Owner) or !(_OllamaWV_PendingFlush == ExpectedPending)
			return
		if _OllamaWV_Ready {
			; A newer same-session debt may survive an older successful flush.
			; Retire only the exact current receipt, without replaying its scripts.
			_OllamaWV_PendingFlush := 0
			return
		}
		if !(Owner["queue"] == _OllamaWV_Queue)
			return
		if _OllamaWV_PauseFenced() {
			_OllamaWV_PendingFlush := Owner
			return
		}
	} finally Critical(PreviousCritical)
	; Locale I/O and diagnostics may retire this page. Keep it unready so
	; same-session updates still append to the retained queue during that work.
	i18n_js := OllamaWV_I18nApplyScript(_I18nLocale)
	Delivery := Map("epoch", Owner["epoch"], "view", Owner["view"],
		"prefix", i18n_js, "pending", Owner["queue"], "head", 0,
		"timer", OllamaWV_RunScript.Bind(Owner["epoch"]),
		"scheduled", false, "running", false, "retired", false)
	PreviousCritical := Critical("On")
	try {
		if !_OllamaWV_FlushSessionCurrent(Owner) or _OllamaWV_Ready
			return
		if !(Owner["queue"] == _OllamaWV_Queue)
			return
		if _OllamaWV_PauseFenced() {
			; A reentrant delivery may already have installed a newer receipt.
			if _OllamaWV_PendingFlush == ExpectedPending
				_OllamaWV_PendingFlush := Owner
			return
		}
		; Keep the SAME queue: reentrant producers may append during locale I/O.
		; Ready, delivery publication and exact debt consumption share one commit.
		RetiredDelivery := _OllamaWV_Delivery
		_OllamaWV_Delivery := Delivery
		_OllamaWV_Queue := []
		_OllamaWV_Ready := true
		if _OllamaWV_PendingFlush == ExpectedPending
			_OllamaWV_PendingFlush := 0
	} finally Critical(PreviousCritical)
	_OllamaWV_RetireDelivery(RetiredDelivery)
	_OllamaWV_ScheduleDelivery(Delivery)
}

/**
 * Receives messages posted by the page via chrome.webview.postMessage.
 * Handles "ready", "cancel", "retry", "expand".
 */
OllamaWV_OnWebMessage(sender, args) {
	global _OllamaWV_OnCancel, _OllamaWV_OnRetry, _OllamaWV_WebView, _OllamaWV_Epoch
	if _OllamaWV_PauseFenced() or !IsSet(_OllamaWV_WebView)
		return
	captured_epoch := _OllamaWV_Epoch
	captured_view := _OllamaWV_WebView
	if !WebView_SameCore(sender, captured_view)
		return
	if _OllamaWV_PauseFenced() or captured_epoch != _OllamaWV_Epoch
			or !IsSet(_OllamaWV_WebView) or !(captured_view == _OllamaWV_WebView)
		return
	msg := ""
	try msg := args.TryGetWebMessageAsString()
	; COM payload reads and logger I/O can both resume after this page closes.
	; A retired callback cannot borrow the replacement window's globals.
	if _OllamaWV_PauseFenced() or captured_epoch != _OllamaWV_Epoch
			or !IsSet(_OllamaWV_WebView) or !(captured_view == _OllamaWV_WebView)
		return
	LoggerInfo("LLM", "WebView message: '" msg "'.")
	if _OllamaWV_PauseFenced() or captured_epoch != _OllamaWV_Epoch
			or !IsSet(_OllamaWV_WebView) or !(captured_view == _OllamaWV_WebView)
		return
	switch msg {
	case "ready":
			OllamaWV_FlushQueue(captured_epoch)
		case "cancel":
			OnCancel := IsSet(_OllamaWV_OnCancel) ? _OllamaWV_OnCancel : unset
			OllamaWV_Close()
			if IsSet(OnCancel)
				OnCancel()
		case "retry":
			OnRetry := IsSet(_OllamaWV_OnRetry) ? _OllamaWV_OnRetry : unset
			if IsSet(OnRetry)
				OnRetry()
		case "terminal":
			Run(ShellRunner_SystemProgramCommand("cmd.exe"))
	}
}





; ==========================
; ==========================
; ======= 5/ Helpers =======
; ==========================
; ==========================

/**
 * Escapes a string for safe embedding in a JS string literal.
 * @param {string} s - Raw string value.
 * @returns {string} Quoted JSON/JavaScript string literal.
 */
OllamaWV_JSStr(s) {
	return JsonStringLiteral(s)
}





; ============================================
; ============================================
; ======= 6/ Update Download Presenter =======
; ============================================
; ============================================

; The progress of an ErgoptiPlus update download in this shared window (kind
; app_update), the presenter root boot hands the updater (UPD-07). The window's
; close box only hides it and the update goes on (UPD-05); its Cancel cancels.
; A window another download already shows is left to it.
class UpdateDownloadProgressWindow {
	static Epoch := -1

	static Show(Tag, OnCancel) {
		global _OllamaWV_Epoch
		if OllamaWV_IsAlive()
			return false
		OllamaWV_Show("app_update", "", OnCancel)
		OllamaWV_SetModel("Ergoptia " . Tag)
		this.Epoch := _OllamaWV_Epoch
		return true
	}

	; Only the window this presenter opened, and still open, receives its updates.
	static Current() {
		global _OllamaWV_Epoch
		return this.Epoch == _OllamaWV_Epoch && OllamaWV_IsAlive()
	}

	static Update(Percent) {
		if this.Current()
			OllamaWV_Update(Percent)
	}

	static Done(Succeeded, Message) {
		if this.Current()
			OllamaWV_Done(Succeeded, Message)
		this.Epoch := -1
	}

	static Close() {
		if this.Current()
			OllamaWV_Close()
		this.Epoch := -1
	}
}
