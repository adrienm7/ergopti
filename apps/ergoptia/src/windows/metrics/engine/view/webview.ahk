; metrics/engine/view/webview.ahk

; ==============================================================================
; MODULE: Keystats WebView2 Host (B niveau 2)
; DESCRIPTION:
; AHK Gui that embeds Microsoft Edge WebView2 to host the metrics
; dashboards. Replaces the standalone Edge --app= launcher of B niveau 1
; with an in-process WebView2 control so the AHK script can push live
; updates to the page (and conversely receive filter/query requests
; from JS) via the WebView2 message bridge.
;
; FEATURES & RATIONALE:
; 1. In-process bridge: ``WebView2.WebMessageReceived`` lets JS call
;    ``window.chrome.webview.postMessage(obj)`` and that lands directly
;    in our AHK callback — no file polling, no IPC.
; 2. Push side: ``CoreWebView2.PostWebMessageAsString(json)`` shoves a
;    payload into the page, which dispatches a ``message`` event the
;    bootstrap listens for. Used by the ingest tick to deliver fresh
;    prefetch blobs without reloading the page.
; 3. Per-dashboard window: each dashboard (typing / apps) gets its own
;    Gui so opening one doesn't yank focus from the other. State is
;    tracked per-key in the KLWV.windows Map.
; 4. Edge fallback retained: KLUI keeps the Edge --app= path as a
;    documented fallback when WebView2 Runtime is missing — the
;    initialiser sets KLWV.available to false in that case.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\reading_preferences.ahk
; KLWV's warm-up memory bound is read before the boot loads the timing registry.
#Include %A_LineFile%\..\..\..\..\_generated\registry_limits.ahk

#Requires Autohotkey v2.0+
#Include webview_range_script.ahk
#Include webview_range_mount.ahk
#Include hotstring_usage.ahk
#Include ../journal/maintenance.ahk
#Include ../apps/editor.ahk





; ===============================
; ===============================
; ======= 1/ Module state =======
; ===============================
; ===============================

class KLWV {
		; Whether WebView2 Runtime + the vendored wrapper are loadable.
		; Probed once on first call; KLUI checks this before deciding
		; between WebView2 and Edge --app=.
		static available := unset

		; windows[key] := { which, gui, controller, webview, hwnd_host }
		; key is "typing" or "apps".
		static windows := Map()
		; At most one inactive native host for each of the two dashboard keys.
		; No bridge subscriptions, workers or data snapshots belong to this cache.
		static warm_hosts := Map()
		static opening := Map()
		static close_during_open := Map()
		static retiring := Map()

		; Every open receives an ownership epoch. Timers and bridge callbacks bind
		; it so an old host cannot target a dashboard reopened under the same key.
		static epoch := 0

		; Last metrics_dir we built a prefetch for. Used by the ingest tick
		; refresh path so callers don't have to re-pass the dir.
		static metrics_dir := ""

		; A cold first paint gets two replacement workers before falling back to
		; any last-known sidecar and admitting live-tick recovery.
		static FIRST_PAINT_MAX_RETRIES := 2
		static FIRST_PAINT_RETRY_MS := 500
		; The historical projection has a separate recovery budget. Once that
		; budget is exhausted, the next ingest tick retries it instead of letting
		; live-only projections permanently replace the missing history.
		static FULL_BUILD_MAX_RETRIES := 2
		static FULL_BUILD_DELAY_MS := 2000
		static FULL_BUILD_RETRY_MS := 1000
		; Test seams; production uses KLWV_PushPrefetch and SetTimer directly.
		static first_paint_push_fn := 0
		static first_paint_timer_fn := 0
		static full_build_timer_fn := 0
		static ingest_drain_timer_fn := 0
		; Deterministic midnight seam; production always uses the local calendar.
		static history_day_fn := 0
		; A running projection's partial rebuild snapshots are polled at this
		; cadence: a timestamp probe per tick, a read only when one changed.
		static REBUILD_WATCH_MS := 1000
		; Test seam; production arms the watch with SetTimer.
		static rebuild_watch_timer_fn := 0
		; Background sidecar warm-up (section 9). The first delay keeps the worker
		; off the boot path; the idle delay is re-armed by every committed ingest,
		; so a refresh starts only once typing has settled.
		static WARM_START_DELAY_MS := 20000
		static WARM_IDLE_DELAY_MS := 60000
		static WARM_ORDER := ["typing", "apps"]
		; A warm-up is speculative: no window waits for it, and the typing
		; projection of a large store maps its whole reader image (1.1 GB of
		; working set on the maintainer's PC, field log of 2026-12-17, started at
		; 18:59:20 with 92-98 % of memory in use). At or above this system memory
		; load a chain does not start; it retries after WARM_IDLE_DELAY_MS.
		static WARM_MAX_MEMORY_LOAD_PCT := RegistryEarlyGet("keystats", "warm_max_memory_load_pct")
		; Test seam: () => system memory load in percent; 0 reads the system.
		static memory_load_fn := 0
		static warm_metrics_dir := ""
		static warm_timer := 0
		; Test seam; production arms the warm-up with SetTimer.
		static warm_timer_fn := 0
}





; =======================================
; =======================================
; ======= 2/ Probe / availability =======
; =======================================
; =======================================

KLWV_IsAvailable() {
		; Probe once: does the wrapper class load + does WebView2Loader.dll
		; sit in the expected vendor path? We don't try to instantiate the
		; control here (that would spawn a runtime probe and slow startup);
		; that happens lazily on first KLWV_Open.
		if KLWV.HasOwnProp("available") && KLWV.available != ""
				return KLWV.available
		; Without WebView2 the dashboard opens in Edge's app mode: the same shared
		; page in a browser, never a native AutoHotkey form.
		KLWV.available := WebView_UnavailableReason() == ""
		return KLWV.available
}





; ==============================
; ==============================
; ======= 3/ Asset paths =======
; ==============================
; ==============================

; Resolve the local index.html of a dashboard before constructing its URL.
; Callers need the path as a postcondition: a syntactically valid file:/// URL
; for a missing asset only produces a blank WebView and loses the dashboard click.
KLWV_AssetPath(which) {
		global _SharedDir
		base := _SharedDir . "\ui\metrics_" . which . "\index.html"
		loop files, base
				base := A_LoopFileFullPath
		return base
}

; Virtual host mapped onto _SharedDir. `file://` is an OPAQUE origin: Chromium
; treats every file:// document as a unique security origin, and the
; window.chrome.webview message channel does not reliably deliver from it —
; postMessage returns undefined (so the page looks healthy) while nothing ever
; arrives host-side. Every interactive control on the dashboard was therefore
; dead: changing the date range or app filter posted a message that never landed,
; and the loader spinner span forever. The ui/ hosts were all migrated to a
; virtual host; these two modules/ hosts were missed.
global KLWV_VHOST := "ergopti.metrics"        ; -> _SharedDir
global KLWV_HOST_ACCESS_ALLOW := 1

; Resolve the https:// URL of a dashboard's index.html, served from the virtual
; host. Cache-busted: WebView2 caches virtual-host sub-resources by URL, so an
; edited frontend would otherwise be served stale.
KLWV_AssetUrl(which) {
		global KLWV_VHOST
		return "https://" . KLWV_VHOST . "/ui/metrics_" . which . "/index.html?cb=" . A_TickCount
}

; Resolve the https:// URL of the shared locales directory, same virtual host.
KLWV_LocalesUrl() {
		global KLWV_VHOST
		return "https://" . KLWV_VHOST . "/core/i18n/data/locales/"
}





; ===========================================
; ===========================================
; ======= 4/ Lifecycle (open / close) =======
; ===========================================
; ===========================================

/** Records UI stage resources separately; process CPU includes nested callbacks. */
KLWV_OpenTimingMark(which, Phase, Timing) {
	Wall := BootClockWallMs()
	Cpu := BootClockCpuMs()
	MenuWait := BootProfile_MenuWaitMs()
	Elapsed := Wall - Timing.Wall
	CpuText := (Cpu < 0 || Timing.Cpu < 0) ? "unknown" : Format("{:.3f}", Cpu - Timing.Cpu)
	HotPath_RecordLatency("Dashboard." . which . "." . Phase, Elapsed, 5)
	try LoggerInfo("Keystats", Format(
		"Dashboard {1} stage '{2}': wall={3:.3f} ms, process_cpu={4} ms, native_menu_wait={5:.3f} ms.",
		which, Phase, Elapsed, CpuText, Max(0, MenuWait - Timing.MenuWait)))
	Timing.Wall := Wall
	Timing.Cpu := Cpu
	Timing.MenuWait := MenuWait
}

KLWV_Open(which, metrics_dir) {
		global _SharedDir
		if !(which == "typing" || which == "apps")
				throw ValueError("Unknown metrics dashboard")
		if KLWV.retiring.Has(which) {
				KLWV.retiring[which]["metrics_dir"] := metrics_dir
				return true
		}
		if KLWV.opening.Has(which) {
				try LoggerDebug("Keystats", "Dashboard {1} opening already in progress.", which)
				return true
		}
		KLWV.opening[which] := true
		try {
			Started := BootClockWallMs()
			Timing := { Wall: Started, Cpu: BootClockCpuMs(), MenuWait: BootProfile_MenuWaitMs() }
			try LoggerDebug("Keystats", "KLWV_Open: dashboard={1} begin.", which)

			if !KLWV_IsAvailable() {
					try LoggerWarn("Keystats", "KLWV_Open: WebView2 is unavailable.")
					return false
			}
			if KLWV.windows.Has(which) && KLWV_IsAlive(KLWV.windows[which])
					return true   ; Already open; caller should foreground via KLWV_Focus.
			if KLWV.windows.Has(which)
					KLWV_Close(which)

			asset_path := KLWV_AssetPath(which)
			if !FileExist(asset_path) {
					try LoggerError("Keystats", "KLWV_Open: dashboard asset is missing: '{1}'.", asset_path)
					return false
			}

			KLWV.metrics_dir := metrics_dir
			ReuseKey := KLWV_ReuseKey(metrics_dir)
			Cached := KLWV_TakeWarmHost(which, ReuseKey)

			; Do NOT build here — on a cold DB the full build takes 30-75 s and
			; blocks the window from appearing at all. The window navigates first;
			; KLWV_DelayedFirstPush (on NavigationCompleted, with a 1.5 s timer as
			; backstop) paints the published sidecar straight from disk, which the
			; background warm-up (section 9) keeps current. Only when no sidecar
			; exists does it start a manifest-only build.

			title := (which = "typing") ? t("keystats_ui.typing_metrics") : t("metrics_apps.window_title")
			g := Cached ? Cached["gui"] : Gui_Create("+Resize +MinSize800x600", title)
			KLWV.opening[which] := g
			WebView_DressWindow(g)
			g.MarginX := 0
			g.MarginY := 0

			; Pick the monitor under the mouse cursor (where the user just
			; clicked the tray menu) — defaulting to the primary monitor stuck
			; the window on the wrong screen on multi-monitor setups. From
			; there, take 70 % of the work area (taskbar already excluded by
			; MonitorGetWorkArea) so the window comfortably fits with both
			; the title bar AND a bit of breathing room around it.
			MouseGetPos(&mx, &my)
			mon := KLWV_MonitorFromPoint(mx, my)
			if !mon
					mon := MonitorGetPrimary()
			MonitorGetWorkArea(mon, &work_left, &work_top, &work_right, &work_bottom)
			work_w := work_right - work_left
			work_h := work_bottom - work_top
			initial_w := Min(Round(work_w * 0.70), 1300)
			initial_h := Min(Round(work_h * 0.70), 800)

			if !Cached {
					g.OnEvent("Size", KLWV_OnGuiSize.Bind(which))
					g.OnEvent("Close", KLWV_OnGuiClose.Bind(which))
			}
			; Show first with the requested size, read the real outer-window
			; rectangle, then WinMove to the centred position. Doing it in
			; this order — instead of computing the centre from the client
			; size up-front — accounts for the title bar + borders properly,
			; and unlike Gui.GetPos on a hidden window it always returns the
			; actual on-screen dimensions. The brief unmoved frame between
			; the Show and the WinMove is imperceptible in practice.
			g.Show("w" . initial_w . " h" . initial_h)
			WinGetPos(, , &win_w, &win_h, "ahk_id " . g.Hwnd)
			pos_x := work_left + ((work_w - win_w) // 2)
			pos_y := work_top + ((work_h - win_h) // 2)
			WinMove(pos_x, pos_y, , , "ahk_id " . g.Hwnd)
			try LoggerDebug("Keystats",
					"KLWV_Open: centered dashboard work={1}x{2} window={3}x{4}.",
					work_w, work_h, win_w, win_h)

			try LoggerInfo("Keystats", "Dashboard {1} host shown in {2} ms (reused={3}).",
					which, Round(BootClockWallMs() - Started, 2), Cached ? 1 : 0)
			KLWV_OpenTimingMark(which, "host", Timing)
			; Reuse only the native host. A fresh navigation below resets page state.
			if Cached
					udir := Cached["udir"]
			else {
					udir := WebView_NewProfilePath("ergopti_webview2_")
					WebView_SweepStaleProfiles("ergopti_webview2_")
					if !_KLWV_CreateProfileDir(udir) {
							WebView_ConfirmProfileExit(udir)
							try g.Destroy()
							return false
					}
			}
			loader := _VendorDir . "\64bit\WebView2Loader.dll"
			KLWV_OpenTimingMark(which, "profile", Timing)

			; thqby's wrapper resolves WebView2 asynchronously through a
			; Promise; we await it inline so the rest of the wiring runs
			; synchronously against a ready controller.
			try LoggerDebug("Keystats", "KLWV_Open: creating WebView2 controller.")
			try {
					controller := Cached ? Cached["controller"] : WebView2.create(g.Hwnd, , 0, udir, "", 0, loader)
					controller.IsVisible := false
					if Cached
							WebView_ClearDocumentCache(controller.CoreWebView2)
					if !Cached
							WebView_WatchProfile(udir, controller.CoreWebView2)
			} catch as err {
					try LoggerError("Keystats",
							"KLWV_Open: WebView2 controller create failed ('{1}') at {2}:{3} — dashboard cannot open.",
							err.Message, err.File, err.Line)
					if IsSet(controller)
							try controller.Close()
					WebView_AbandonProfile(udir)
					try g.Destroy()
					return false
			}
			try LoggerDebug("Keystats", "KLWV_Open: WebView2 controller created.")
			KLWV_OpenTimingMark(which, "controller", Timing)
			webview := controller.CoreWebView2

			; Disable Edge UI surfaces we don't want bleeding through —
			; the dashboard is a chromeless single-page app.
			settings := webview.Settings
			; Keep DevTools accelerators (F12, Ctrl+Shift+I) AND right-click
			; "Inspect" available — they're the only way to triage live-update
			; problems in a chromeless --app= window. Other Edge UI surfaces
			; (status bar etc.) stay off; the dashboard is single-page and
			; doesn't benefit from them.
			try settings.AreDevToolsEnabled := true
			try settings.AreDefaultContextMenusEnabled := true
			try settings.IsStatusBarEnabled := false
			try settings.AreBrowserAcceleratorKeysEnabled := true

			; Bridge: JS → AHK. Page sends `chrome.webview.postMessage(obj)`;
			; we receive a string here. Must be a METHOD CALL, not a property
			; assignment -- vendor WebView2.ahk's base class has no __Set
			; meta-method, so `webview.WebMessageReceived := handler` is a silent
			; no-op and the bridge never actually subscribes. The subscription
			; handle is stored in KLWV.windows[which] (not discarded) so AHK's
			; refcounting does not __Delete it and unsubscribe near-immediately.
			Epoch := ++KLWV.epoch
			msg_sub := webview.WebMessageReceived(KLWV_OnWebMessage.Bind(which, Epoch))
			; The metrics pages post no "ready" message, so navigation completion is
			; the earliest moment a push can land. Painting there, rather than on the
			; fixed 1.5 s timer alone, is what makes a cached sidecar appear at once.
			nav_sub := 0
			try nav_sub := webview.NavigationCompleted(KLWV_OnNavigationCompleted.Bind(which, Epoch))
			catch as err
					try LoggerWarn("Keystats",
							"KLWV_Open: NavigationCompleted subscription failed ('{1}'); first paint waits for the backstop timer.",
							err.Message)

			; Inject i18n base URL and locale code before page scripts run so
			; i18n.js can resolve locale files without relying on currentScript
			; path heuristics (which are unreliable across WebView2 versions).
			ReadingPrefs_Track(webview)
			locales_url := KLWV_LocalesUrl()
			locale_code := I18nGetLocale()
			seed_script := "window.__i18n_base='" . locales_url . "';window._i18n_locale='" . locale_code . "';"
				. ReadingPrefs_SeedScript()
			try {
					if !Cached
							webview.AddScriptToExecuteOnDocumentCreated(seed_script)
			}
			catch as err {
					try LoggerError("Keystats",
							"KLWV_Open: WebView2 i18n bridge setup failed ('{1}') — dashboard cannot open.", err.Message)
					KLWV_AbortOpen(g, controller, udir)
					return false
			}
			try LoggerDebug("Keystats", "KLWV_Open: i18n seed prepared for locale={1}.", locale_code)
			KLWV_OpenTimingMark(which, "bindings", Timing)

			; Map the virtual host BEFORE navigating — the mapping must exist when the
			; document is created or the https:// URL cannot resolve.
			global KLWV_VHOST, KLWV_HOST_ACCESS_ALLOW, _SharedDir
			try webview.SetVirtualHostNameToFolderMapping(KLWV_VHOST, _SharedDir, KLWV_HOST_ACCESS_ALLOW)
			catch as err {
					try LoggerError("Keystats",
							"KLWV_Open: virtual-host mapping failed ('{1}') — the JS bridge would be dead, aborting.", err.Message)
					KLWV_AbortOpen(g, controller, udir)
					return false
			}

			asset := KLWV_AssetUrl(which) . "&epoch=" . Epoch
			KLWV_OpenTimingMark(which, "mount", Timing)
			try LoggerDebug("Keystats", "KLWV_Open: navigating dashboard={1}.", which)
			try {
					webview.Navigate(asset)
			} catch as err {
					try LoggerWarn("Keystats",
							"KLWV_Open: WebView2 navigate to '{1}' failed ('{2}').",
							asset, err.Message)
					KLWV_AbortOpen(g, controller, udir)
					return false
			}
			; Belt-and-suspenders alongside the "ready" handshake wired above:
			; push the freshest blob a beat after navigation too, in case the page's
			; own chrome.webview.postMessage('ready') races the subscription above
			; (e.g. fires before AddScriptToExecuteOnDocumentCreated has run). 1.5 s
			; is enough for a local file:// page + CDN-backed scripts to be ready.
			KLWV.windows[which] := Map(
					"which", which,
					"metrics_dir", metrics_dir,
					"epoch", Epoch,
					"gui", g,
					"controller", controller,
					"webview", webview,
					"udir", udir,
					"msg_sub", msg_sub,
					"nav_sub", nav_sub,
					"reuse_key", ReuseKey,
					"navigation_url", asset,
					"open_started", Started,
					"pending_ingest_mode", "",
					"ingest_drain_armed", false
			)
			if KLWV.close_during_open.Get(which, false)
					KLWV_Hide(which, g)
			TimerArmOneShotMs(KLWV_DelayedFirstPush.Bind(which, Epoch), TimingsGet("keystats", "first_push_delay_ms"))
			KLWV_ArmRebuildWatch(which, Epoch)
			KLWV_FitWebView(which)
			KLWV_OpenTimingMark(which, "navigate", Timing)
			try LoggerInfo("Keystats", "Dashboard {1} controller prepared in {2} ms (reused={3}).",
					which, Round(BootClockWallMs() - Started, 2), Cached ? 1 : 0)
			return true
		} finally {
				if IsSet(Started)
						HotPath_RecordLatency("Dashboard." . which . ".total", BootClockWallMs() - Started, 5)
				KLWV.opening.Delete(which)
				if KLWV.close_during_open.Has(which)
						KLWV.close_during_open.Delete(which)
		}
}

/**
 * The configuration a retained host was built with. The boot script that seeds
 * the locale and the reading font and spacing is added once per host, so each
 * of them belongs to the key: a reading choice changed since the host was
 * hidden retires it instead of reopening the old look (MET-03).
 * @param metrics_dir {String} The metrics store the host reads.
 * @returns {String}
 */
KLWV_ReuseKey(metrics_dir) {
	return _SharedDir . "`n" . I18nGetLocale() . "`n" . metrics_dir . "`n" . ReadingPrefs_SeedScript()
}

/** Detach a certified inactive host; configuration changes dispose its old owner. */
KLWV_TakeWarmHost(which, Key) {
	if !KLWV.warm_hosts.Has(which)
		return 0
	Entry := KLWV.warm_hosts[which]
	if !(Entry["reuse_key"] == Key) || !KLWV_IsAlive(Entry) {
		KLWV_Close(which)
		return 0
	}
	KLWV.warm_hosts.Delete(which)
	return Entry
}

/** Retire the session before retaining only its inactive native resources. */
KLWV_Hide(which, GuiObj) {
	if !KLWV.windows.Has(which)
		return 1
	Entry := KLWV.windows[which]
	if !(Entry["gui"] == GuiObj)
		return 1
	if KLWV.retiring.Has(which)
		return 1
	if KLWV.warm_hosts.Has(which)
		throw Error("Duplicate inactive metrics host")
	Pending := Map()
	KLWV.retiring[which] := Pending
	try {
		KLWV.windows.Delete(which)
		KLWV_RetireAppsEditor(Entry)
		KLWV_DisarmRebuildWatch(Entry)
		KLWV_RetireRangeStage(Entry)
		if Entry.Has("msg_sub")
			Entry.Delete("msg_sub")
		if Entry.Has("nav_sub")
			Entry.Delete("nav_sub")
		Entry["controller"].IsVisible := false
		GuiObj.Hide()
		KLWV.warm_hosts[which] := Map("gui", GuiObj, "controller", Entry["controller"],
			"webview", Entry["webview"], "udir", Entry["udir"], "reuse_key", Entry["reuse_key"])
		try LoggerDebug("Keystats", "Dashboard {1} session retired; native host retained.", which)
	} catch as Err {
		if KLWV.warm_hosts.Has(which)
			KLWV.warm_hosts.Delete(which)
		KLWV.windows[which] := Entry
		KLWV_Close(which)
		try LoggerError("Keystats", "Dashboard {1} host retention failed: {2}.", which, Err.Message)
		throw Err
	} finally {
		KLWV.retiring.Delete(which)
		if Pending.Has("metrics_dir")
			TimerArmOneShotMs(KLWV_Open.Bind(which, Pending["metrics_dir"]), 1)
	}
	return 1
}

; Unwind an unpublished WebView setup transaction. No KLWV.windows entry exists
; yet, so KLWV_Close cannot be used; releasing it here guarantees the caller can
; safely choose the Edge fallback without leaking an invisible controller/profile.
KLWV_AbortOpen(gui, controller, udir) {
		try controller.Close()
		try gui.Destroy()
		if (udir != "")
				WebView_RetireProfile(udir)
}

KLWV_IsCurrent(which, Epoch := 0) {
	; Nothing closes the window between two looks at the table
	PreviousCritical := Critical("On")
	try {
		if !KLWV.windows.Has(which)
			return false
		entry := KLWV.windows[which]
		return (Epoch = 0 || (entry.Has("epoch") && entry["epoch"] = Epoch))
	} finally Critical(PreviousCritical)
}

KLWV_IsAlive(entry) {
		if !(entry is Map) || !entry.Has("gui")
				return false
		try return WMHandleExists(entry["gui"].Hwnd) ? true : false
		return false
}

KLWV_Focus(which) {
		if !KLWV.windows.Has(which)
				return
		WMPresentWindow(KLWV.windows[which]["gui"])
}

KLWV_Close(which) {
		if !KLWV.windows.Has(which) && KLWV.warm_hosts.Has(which) {
				KLWV.windows[which] := KLWV.warm_hosts[which]
				KLWV.warm_hosts.Delete(which)
		}
		if !KLWV.windows.Has(which)
				return
		entry := KLWV.windows[which]
		; Remove the live lookup before releasing COM. Delayed timers and callbacks
		; resolve by ``which``; deleting this generation first makes every stale
		; callback inert instead of allowing it to target a just-reopened dashboard.
		KLWV.windows.Delete(which)
		KLWV_RetireAppsEditor(entry)
		KLWV_DisarmRebuildWatch(entry)
		KLWV_RetireRangeStage(entry)
		udir := entry.Has("udir") ? entry["udir"] : ""
		; A subscription removes itself through the still-live controller. Releasing
		; it after Close() raises against an invalid COM pointer and leaks the sink.
		if entry.Has("msg_sub")
				entry.Delete("msg_sub")
		if entry.Has("nav_sub")
				entry.Delete("nav_sub")
		try entry["controller"].Close()
		try entry["gui"].Destroy()
		; BrowserProcessExited, not a fixed delay, proves the profile is unused.
		if (udir != "")
				WebView_RetireProfile(udir)
}

KLWV_CloseAll() {
		for which, _ in KLWV.windows.Clone()
				KLWV_Close(which)
		for which, _ in KLWV.warm_hosts.Clone()
				KLWV_Close(which)
}





; =========================
; =========================
; ======= 5/ Sizing =======
; =========================
; =========================

KLWV_FitWebView(which) {
		if !KLWV.windows.Has(which)
				return
		; thqby's wrapper provides Fill() which reads the parent window's
		; GetClientRect and assigns the RECT to Bounds — exactly what we
		; want every time the host Gui is resized.
		try KLWV.windows[which]["controller"].Fill()
}

KLWV_OnGuiSize(which, gui, minMax, w, h) {
		if (minMax = -1)
				return
		KLWV_FitWebView(which)
}

KLWV_OnGuiClose(which, GuiObj, *) {
		if KLWV.opening.Get(which, 0) == GuiObj && !KLWV.windows.Has(which) {
				KLWV.close_during_open[which] := true
				GuiObj.Hide()
				return 1
		}
		return KLWV_Hide(which, GuiObj)
}





; ====================================
; ====================================
; ======= 6/ Bridge (JS → AHK) =======
; ====================================
; ====================================

; Receive a message posted by the page via chrome.webview.postMessage.
; The wrapper exposes the payload as a UTF-16 string; we treat it as a
; JSON command of the form {"action":"...", ...}.
_KLWV_LogBridgeReceipt(which, msg, LogFn := LoggerTrace) {
		safe_which := (which = "typing" or which = "apps") ? which : "unknown"
		return _KLWV_TryDiagnostic(
				"KLWV_OnWebMessage: dashboard={1}, payload_length={2}.",
				LogFn, safe_which, StrLen(msg))
}

KLWV_OnWebMessage(which, Epoch, sender, args) {
	if !KLWV_IsCurrent(which, Epoch)
		return
	entry := KLWV.windows[which]
	if !entry.Has("webview")
		return
	View := entry["webview"]
	HasNavigation := entry.Has("navigation_url")
	NavigationUrl := HasNavigation ? entry["navigation_url"] : ""
	if !WebView_SameCore(sender, View)
		return
	if !_KLWV_OwnsMessage(which, entry, Epoch, View, HasNavigation, NavigationUrl)
		return
	if HasNavigation {
		Source := args.Source
		if !_KLWV_OwnsMessage(which, entry, Epoch, View, HasNavigation, NavigationUrl)
			return
		if !(Source == NavigationUrl)
			return
	}
		msg := ""
		try msg := args.TryGetWebMessageAsString()
		if !_KLWV_OwnsMessage(which, entry, Epoch, View, HasNavigation, NavigationUrl)
			return
		_KLWV_LogBridgeReceipt(which, msg)
		if !_KLWV_OwnsMessage(which, entry, Epoch, View, HasNavigation, NavigationUrl)
			return
		if (msg = "")
				return
		; Route by the action verb; owners of typed commands validate the full
		; JSON payload before performing their own state or filesystem work.
		action := ""
		if RegExMatch(msg, '"action"\s*:\s*"([^"]+)"', &m)
				action := m[1]
		; WebMessageReceived bypasses native Suspend. Most dashboard actions become
		; inert while paused. A range request is the exception only long enough to
		; capture its request id and queue a canceled terminal for resume; it must
		; never start the detached projection while suspended.
		if A_IsSuspended && (action != "range") && (action != "range_consumed") && (action != "hotstring_usage") {
				NotifyPausedRefusal("A metrics page action")
				; The page holds its range for a Reset until it hears the outcome.
				if (action == "clear_cache") && RegExMatch(msg, '"reset_id"\s*:\s*(\d{1,15})\b', &paused)
						KLWV_SendCacheReset(which, Epoch, Integer(paused[1]), false)
				return
		}
		switch action {
		case "pick", "edit":
			if which == "apps"
				KLWV_QueueAppsEditor(entry, Epoch, msg)
		case "goal":
			; The configuration is written once this callback has returned.
			if which = "apps"
				TimerArmOneShotMs(KLWV_AnswerGoal.Bind(which, Epoch, msg), 1)
		case "range_consumed":
			KLWV_ConsumeRangeStage(which, Epoch, entry, msg)
		case "metrics_export", "metrics_purge":
			; The writer drains the journal first; run it after this callback
			; returns so no ingest work nests inside the WebView message loop.
			if !RegExMatch(msg, '"maintenance_id"\s*:\s*(\d{1,15})\b', &mid)
				return
			TimerArmOneShotMs(KLWV_RunMaintenance.Bind(which, Epoch, SubStr(action, StrLen("metrics_") + 1),
				Integer(mid[1]), entry["metrics_dir"]), 1)
				case "ready":
						; Page just finished loading and signals it's ready to
						; receive pushes. Inject i18n strings first (fetch() is
						; blocked by CORS on file:// origins in WebView2), then
						; send the latest prefetch so the dashboard renders.
						KLWV_InjectI18n(which, Epoch)
						if KLWV_PushPrefetch(which, LoggerDebug, Epoch)
								&& !entry.Get("first_paint_done", false)
								&& !KLPFWorker.jobs.Has(which) {
								; Disk-backed delivery is a completed first paint too. Do not
								; rebuild its manifest merely because resident RAM is empty.
								if KLWV_CommitPaint(which, Epoch)
										KLWV_ArmFullBuildTimer(KLWV_DelayedFullBuild.Bind(which, Epoch, 0),
												-KLWV.FULL_BUILD_DELAY_MS)
						}
		case "request_refresh":
			KLWV_ClaimFullBuild(entry)
			KLPF_RequestBuild(which, entry["metrics_dir"], "full", Epoch,
				KLWV_OnFullBuildTerminal.Bind(which, Epoch, 0))
		case "range":
			; A selected-range projection can be large enough to stall the hook.
			; Build it in a detached worker; the completion asks WebView to fetch
			; the staged JSON directly, so AHK never decodes the large payload.
			normalized := KLWV_NormalizeRangeRequest(msg)
			request_id := normalized["request_id"]
			query := normalized["query"]
			if !request_id
				return
			if A_IsSuspended {
				KLWV_QueueRangeTerminal(which, Epoch, request_id, "canceled")
				return
			}
			if !(query is Map) {
				KLWV_SendRangeTerminal(which, Epoch, request_id, "failed")
				return
			}
			KLPF_RequestRange(which, entry["metrics_dir"], query, Epoch,
				KLWV_OnRangeBuildTerminal.Bind(which, Epoch, request_id))
		case "hotstring_usage":
			; The page asks by itself: a paused driver answers without a notice.
			Normalized := KLWV_NormalizeRangeRequest(msg)
			if !Normalized["request_id"]
				return
			Terminal := KLWV_OnHotstringUsageTerminal.Bind(which, Epoch, Normalized["request_id"])
			if A_IsSuspended || !(Normalized["query"] is Map)
				Terminal.Call("failed")
			else
				KLPF_RequestHotstringUsage(entry["metrics_dir"], Normalized["query"], Terminal)
		case "clear_cache":
						; The page waits for this Reset's outcome before it asks for a range.
						if !RegExMatch(msg, '"reset_id"\s*:\s*(\d{1,15})\b', &rid) {
								LoggerError("Keystats", "KLWV_OnWebMessage: a dashboard reset without a valid reset id was refused.")
								return
						}
						ResetId := Integer(rid[1])
						; Purge every layer of cache so the next rebuild is a full cold read:
						; - KLPF_MANIFEST_CACHE: manifest projection (historical days)
						; - KLPF_LAST_JSON:      in-memory JSON blob for the push path
						; - KLRCache:            in-memory SQLite DB (force reload from data.sql)
						; The on-disk prefetch is also deleted so a stale file isn't served
						; if the page reloads before the new push arrives.
						global KLPF_MANIFEST_CACHE, KLPF_LAST_JSON
						KLPF_MANIFEST_CACHE := unset
						KLR_ResetCache()
						path := KLPF_PrefetchPath(which, entry["metrics_dir"])
						if IsSet(KLPF_LAST_JSON) && KLPF_LAST_JSON.Has(path)
								KLPF_LAST_JSON.Delete(path)
						try FileDelete(path)
						; The durable reader image would otherwise be restored by the
						; successor build, so an explicit reset must retire it too.
						if !KLR_CacheRetire(entry["metrics_dir"]) {
								LoggerError("Keystats", "KLWV_OnWebMessage: the reader image could not be retired; caches were not fully purged.")
								KLWV_SendCacheReset(which, Epoch, ResetId, false)
								return
						}
						; Ergopti Studio's saved « My typing » read is derived from the same image.
						if !KLR_StudioSnapshotRetire(entry["metrics_dir"]) {
								LoggerError("Keystats", "KLWV_OnWebMessage: the saved Ergopti Studio read could not be retired; caches were not fully purged.")
								KLWV_SendCacheReset(which, Epoch, ResetId, false)
								return
						}
						entry["full_build_done"] := false
						try LoggerDebug("Keystats", "KLWV_OnWebMessage: dashboard caches purged.")
						if !_KLWV_OwnsMessage(which, entry, Epoch, View, HasNavigation, NavigationUrl)
								return
						; Before the rebuild: its publication must find the Reset settled.
						KLWV_SendCacheReset(which, Epoch, ResetId, true)
						; Projection runs in a detached worker; a late pre-clear result is
						; fenced by the generation held by KLPF_RequestBuild. Its failure is
						; one of today's rows, not of the last whole read: it is tried again.
						KLWV_ClaimFullBuild(entry)
						KLPF_RequestBuild(which, entry["metrics_dir"], "full", Epoch,
								KLWV_OnFullBuildTerminal.Bind(which, Epoch, 0))
		}
}

; COM getters and diagnostic sinks can retire a page before dispatch resumes.
; Keep this check RAM-only so admission itself cannot replace the captured owner.
_KLWV_OwnsMessage(which, Entry, Epoch, View, HasNavigation, NavigationUrl) {
	return _KLWV_OwnsDelivery(which, Entry, Epoch)
		&& Entry.Get("webview", 0) == View
		&& Entry.Has("navigation_url") == HasNavigation
		&& (!HasNavigation || Entry["navigation_url"] == NavigationUrl)
}

; Parse and validate the selected-range request emitted by metrics_typing/data.js.
; Date strings are deliberately constrained before reaching KLR_DateFilter, and
; only non-empty string app names make it into the SQLite IN clause.
KLWV_NormalizeRangeRequest(msg) {
		result := Map("request_id", 0, "query", 0)
		payload := KL_JsonDecode(msg)
		if !(payload is Map)
				return result
		if !payload.Has("request_id") || (Type(payload["request_id"]) != "Integer")
						|| (payload["request_id"] <= 0) {
				try LoggerWarn("Keystats", "Range request rejected — missing or invalid request id.")
				return result
		}
		result["request_id"] := payload["request_id"]

		start_date := payload.Get("start_date", "")
		end_date := payload.Get("end_date", "")
		; JSON containers have no ToString method. Reject their shape while the
		; request id is still available for the normal failed-response path.
		if !(start_date is String) || !(end_date is String) {
				try LoggerWarn("Keystats", "Range request rejected — date bounds must be strings.")
				return result
		}
		; Reject loudly: a bare 0 makes "malformed request" indistinguishable from
		; "no request", which is why the broken date pattern above silently killed
		; every range query with nothing in the log to point at it.
		if !KLWV_IsIsoDate(start_date) || !KLWV_IsIsoDate(end_date) {
				try LoggerWarn("Keystats", "Range request rejected — non-ISO date(s) '{1}'…'{2}'.", start_date, end_date)
				return result
		}
		if (start_date != "" && end_date != "" && StrCompare(start_date, end_date) > 0) {
				try LoggerWarn("Keystats", "Range request rejected — start '{1}' is after end '{2}'.", start_date, end_date)
				return result
		}

		apps := []
		seen := Map()
		if payload.Has("apps") && payload["apps"] is Array {
				for _, app_name in payload["apps"] {
						if (Type(app_name) != "String" || app_name = "" || seen.Has(app_name))
								continue
						seen[app_name] := true
						apps.Push(app_name)
				}
		}
		result["query"] := Map("start_date", start_date, "end_date", end_date, "apps", apps)
		return result
}

; Range filters and journal markers use the same strict calendar-day contract.
; Range filters accept an empty bound to mean an open interval.
KLWV_IsIsoDate(value) {
		return _KL_JournalDateValid(value, true)
}

KLWV_OnRangeBuildTerminal(which, Epoch, request_id, status, stage := "") {
		if !KLWV_IsCurrent(which, Epoch) {
				KLPF_DeletePrivateStage(stage)
				return false
		}
		if A_IsSuspended {
				KLPF_DeletePrivateStage(stage)
				return KLWV_QueueRangeTerminal(which, Epoch, request_id, "canceled")
		}
		; An incomplete range stage carries its own flag for the page.
		if (status != "ok" && status != "incomplete") {
				KLPF_DeletePrivateStage(stage)
				return KLWV_SendRangeTerminal(which, Epoch, request_id, status)
		}
		if !FSExists(stage)
				return KLWV_SendRangeTerminal(which, Epoch, request_id, "failed")
		; Native execution is observed without waiting: WebView performs the file read,
		; JSON parse and range render in its own process, not on the keyboard thread.
		entry := KLWV.windows.Get(which, 0)
		Owner := Map("token", KLPF_NewOwnerId(), "stage", stage)
		if !_KLWV_OwnsDelivery(which, entry, Epoch) {
				KLWV_DeleteRangeStage(stage)
				return false
		}
		Previous := entry.Get("range_stage", 0)
		entry["range_stage"] := Owner
		if Previous is Map
				KLWV_RetireRangeStage(entry, Previous)
		if !_KLWV_OwnsDelivery(which, entry, Epoch) || entry.Get("range_stage", 0) !== Owner {
				KLWV_RetireRangeStage(entry, Owner)
				return false
		}
		if A_IsSuspended {
				KLWV_RetireRangeStage(entry, Owner)
				return KLWV_QueueRangeTerminal(which, Epoch, request_id, "canceled")
		}
		try url := KLWV_PrepareRangeMount(entry, Owner, KLWV_HOST_ACCESS_ALLOW)
		catch {
				try LoggerError("Keystats", "Range mount preparation failed.")
				KLWV_RangeScriptSettled(which, Epoch, entry, request_id, Owner, false)
				return false
		}
		if !_KLWV_OwnsDelivery(which, entry, Epoch) || entry.Get("range_stage", 0) !== Owner {
				KLWV_RetireRangeStage(entry, Owner)
				return false
		}
		if A_IsSuspended {
				KLWV_RetireRangeStage(entry, Owner)
				return KLWV_QueueRangeTerminal(which, Epoch, request_id, "canceled")
		}
		js := KLWV_BuildRangeScript(url, request_id, Owner["token"])
		js := KLWV_PageScript(entry, js)
		if !WebView_RunScriptAsync(entry["webview"], js, "Keystats.range." . which,
				KLWV_RangeScriptSettled.Bind(which, Epoch, entry, request_id, Owner))
				return false
		; Native completion is not fetch completion. Retain at most one active stage per
		; window until consumption, replacement or closure, including a lost ack.
		return true
}

KLWV_RangeScriptSettled(which, Epoch, Entry, request_id, Owner, Succeeded) {
		if Succeeded
				return
		OwnsStage := Entry.Get("range_stage", 0) == Owner
		KLWV_RetireRangeStage(Entry, Owner)
		if !OwnsStage || !_KLWV_OwnsDelivery(which, Entry, Epoch) || Entry.Has("range_stage")
				return
		KLWV_SendRangeTerminal(which, Epoch, request_id, "failed")
}

; Retire before filesystem work can yield. A late native callback may release
; its own file, but must never clear the newer generation stored in the entry.
KLWV_RetireRangeStage(Entry, Owner := 0) {
		if !(Entry is Map)
				return false
		if !IsObject(Owner)
				Owner := Entry.Get("range_stage", 0)
		if !(Owner is Map)
				return false
		if Entry.Get("range_stage", 0) == Owner
				Entry.Delete("range_stage")
		try KLWV_ReleaseRangeMount(Entry, Owner)
		catch
				try LoggerError("Keystats", "Range mount release failed.")
		return KLWV_DeleteRangeStage(Owner["stage"], Owner.Get("directory", ""))
}

; The page supplies only a generation token, never a path to delete. Tokens
; also fence request-id reuse after a navigation in the same native window.
KLWV_ConsumeRangeStage(which, Epoch, Entry, Message) {
		if !_KLWV_OwnsDelivery(which, Entry, Epoch)
				return false
		Payload := KL_JsonDecode(Message)
		if !(Payload is Map) || !(Payload.Get("token", 0) is String)
				return false
		Owner := Entry.Get("range_stage", 0)
		if !(Owner is Map) || !(Payload["token"] == Owner["token"])
				return false
		return KLWV_RetireRangeStage(Entry, Owner)
}

KLWV_QueueRangeTerminal(which, Epoch, request_id, status) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if entry.Has("pending_range_terminal")
				&& entry["pending_range_terminal"]["request_id"] > request_id
				return false
		entry["pending_range_terminal"] := Map(
				"epoch", Epoch, "request_id", request_id, "status", status)
		return true
}

; Runs one dashboard Export or Purge and answers the page that asked for it.
KLWV_RunMaintenance(which, Epoch, Kind, MaintenanceId, MetricsDir) {
		Result := KL_RunMetricsMaintenance(Kind, MetricsDir)
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		; Built by hand: the page requires a JSON boolean, which AHK has no type for.
		msg := '{"type":"metrics_maintenance","maintenance_id":' . MaintenanceId
				. ',"ok":' . (Result["ok"] ? "true" : "false")
				. ',"state":' . JsonStringLiteral(Result["state"])
				. ',"path":' . JsonStringLiteral(Result["path"]) . '}'
		try entry["webview"].PostWebMessageAsString(KLWV_PageMessage(entry, msg))
		catch as err {
				try LoggerError("Keystats", "KLWV_RunMaintenance: the outcome could not reach '{1}': {2}", which, err.Message)
				return false
		}
		return true
}

; Tells the open dashboards that their history was deleted by no request of theirs: a
; page keeps what it showed until then. Each is read again in full.
; @param MetricsDir {String} The store that was purged.
KLWV_HistoryDeleted(MetricsDir) {
		for which, entry in KLWV.windows.Clone() {
				if !(entry is Map) || !KLWV_WarmSameStore(entry.Get("metrics_dir", ""), MetricsDir)
						continue
				Epoch := entry.Get("epoch", 0)
				entry["full_build_done"] := false
				KLWV_MarkIngestDirty(which, Epoch)
				KLWV_ScheduleIngestDrain(which, Epoch)
				; The other page holds no history of its own: the next push replaces it whole
				if which != "typing"
						continue
				try entry["webview"].PostWebMessageAsString(KLWV_PageMessage(entry, '{"type":"history_deleted"}'))
				catch as err
						LoggerError("Keystats", "KLWV_HistoryDeleted: '{1}' could not be told: {2}", which, err.Message)
		}
}

; Hands the hotstrings used in a range to the page that asked. The stage is small,
; one row per distinct hotstring, so the driver reads it itself: the page could not
; open the triggers a vault seals.
KLWV_OnHotstringUsageTerminal(which, Epoch, RequestId, Status, Stage := "") {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		Usage := "null"
		if Status = "ok" {
				try Usage := KLR_OpenHotstringUsage(FSReadStrict(Stage))
				catch as err {
						; The message may quote the stage, which names hotstrings
						LoggerError("Keystats", "The hotstring usage could not be opened ({1} at line {2}).", Type(err), err.Line)
				}
		}
		msg := '{"type":"hotstring_usage","request_id":' . RequestId . ',"usage":' . Usage . '}'
		try entry["webview"].PostWebMessageAsString(KLWV_PageMessage(entry, msg))
		catch as err {
				LoggerError("Keystats", "The hotstring usage could not reach '{1}': {2}", which, err.Message)
				return false
		}
		return true
}

; Tells the page how its Reset ended. It holds its range until then, and a
; failure returned silently: the page then waited for its watchdog (MET-19).
KLWV_SendCacheReset(which, Epoch, ResetId, Ok) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		; Built by hand: the page requires a JSON boolean, which AHK has no type for.
		msg := '{"type":"cache_reset","reset_id":' . ResetId . ',"ok":' . (Ok ? "true" : "false") . '}'
		try entry["webview"].PostWebMessageAsString(KLWV_PageMessage(entry, msg))
		catch as err {
				try LoggerError("Keystats", "KLWV_SendCacheReset: the outcome could not reach '{1}': {2}", which, err.Message)
				return false
		}
		return true
}

KLWV_SendRangeTerminal(which, Epoch, request_id, status) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		if A_IsSuspended
				return KLWV_QueueRangeTerminal(which, Epoch, request_id, status)

		entry := KLWV.windows[which]
		; This is a WebView bridge envelope, not a keystats event. Assign its
		; discriminator explicitly so the event-ingest inventory does not mistake
		; the Map for a row destined for today.log/data.sql.
		envelope := Map()
		envelope["type"] := "range_terminal"
		envelope["request_id"] := request_id
		envelope["status"] := status
		msg := KL_JsonEncode(envelope)
		try entry["webview"].PostWebMessageAsString(KLWV_PageMessage(entry, msg))
		catch as err {
				try LoggerError("Keystats", "KLWV_SendRangeTerminal: terminal delivery failed for '{1}': {2}", which, err.Message)
				return KLWV_QueueRangeTerminal(which, Epoch, request_id, status)
		}
		if entry.Has("pending_range_terminal")
				&& entry["pending_range_terminal"]["request_id"] = request_id
				entry.Delete("pending_range_terminal")
		return true
}

KLWV_FlushPendingRangeTerminals() {
		if A_IsSuspended
				return
		for which, entry in KLWV.windows.Clone() {
				if !entry.Has("pending_range_terminal")
						continue
				pending := entry["pending_range_terminal"]
				KLWV_SendRangeTerminal(which, pending["epoch"], pending["request_id"], pending["status"])
		}
}

KLWV_DeleteRangeStage(stage, Directory := "") {
		if Directory != ""
				return KLPF_DeletePrivateStage(stage, _KLPF_DeleteRangeMount.Bind(Directory))
		return KLPF_DeletePrivateStage(stage)
}





; ==================================
; ==================================
; ======= 7/ Push (AHK → JS) =======
; ==================================
; ==================================

; Push the contents of the freshly-built prefetch.json to the page as a
; structured WebView2 message. The page bootstrap dispatches it to
; process_manifest just like the initial fetch.
_KLWV_TryDiagnostic(Message, LogFn := LoggerDebug, Args*) {
		try {
				LogFn.Call("Keystats", Message, Args*)
				return true
		} catch as err {
				try LoggerError("Keystats", "WebView diagnostic emission failed: {1}", err.Message)
				return false
		}
}

_KLWV_CreateProfileDir(Path, CreateFn := DirCreate, ErrorFn := LoggerError) {
		try {
				CreateFn.Call(Path)
				return true
		} catch as err {
				try ErrorFn.Call("Keystats",
						"KLWV_Open: cannot create WebView profile directory '{1}': {2}",
						Path, err.Message)
				return false
		}
}

; Delivery retains the exact recipient across file I/O, COM and diagnostics.
; An epoch alone is not sufficient for untagged direct callers; compare the
; captured entry too, without indexing a potentially removed window.
_KLWV_OwnsDelivery(which, entry, Epoch, DeliveryOwner := 0) {
		return (entry is Map) && KLWV.windows.Get(which, 0) == entry
				&& (Epoch == 0 || entry.Get("epoch", 0) == Epoch)
				&& (!IsObject(DeliveryOwner) || entry.Get("delivery_owner", 0) == DeliveryOwner)
}

KLWV_PushPrefetch(which, DiagnosticFn := LoggerDebug, ExpectedEpoch := 0,
		ReadFn := FileRead, SnapshotPath := "") {
		if !KLWV.windows.Has(which) {
				_KLWV_TryDiagnostic("KLWV_PushPrefetch: no live dashboard.", DiagnosticFn)
				return false
		}
		entry := KLWV.windows.Get(which, 0)
		if !_KLWV_OwnsDelivery(which, entry, ExpectedEpoch)
				return false
		DeliveryOwner := Map()
		entry["delivery_owner"] := DeliveryOwner
		; Prefer the in-memory JSON cache populated by KLPF_BuildAndWrite —
		; saves a 300 KB FileRead per push. Fall back to disk if the cache is
		; empty (e.g. dashboard opened from a stale prefetch.json).
		global KLPF_LAST_JSON
		body := ""
		path := SnapshotPath != "" ? SnapshotPath : KLPF_PrefetchPath(which, entry["metrics_dir"])
		; Private delta stages belong to the terminal callback, never to the
		; reusable full-snapshot RAM cache. Read them before that owner retires.
		if SnapshotPath = "" && IsSet(KLPF_LAST_JSON) && KLPF_LAST_JSON.Has(path)
				body := KLPF_LAST_JSON[path]
		if (body = "") {
				if !FileExist(path) {
						_KLWV_TryDiagnostic(
								"KLWV_PushPrefetch: prefetch is unavailable for dashboard={1}.",
								DiagnosticFn, which)
						return false
				}
				try body := ReadFn.Call(path, "UTF-8")
				catch as err {
						try LoggerError("Keystats", "KLWV_PushPrefetch: cannot read '{1}': {2}", path, err.Message)
						return false
				}
		}
		if (body = "")
				return false
		msg := '{"type":"prefetch","blob":' . body . '}'
		if !_KLWV_OwnsDelivery(which, entry, ExpectedEpoch, DeliveryOwner)
				return false
		try {
				Seed := which = "typing"
						? KLPF_ParseHistorySeedPrefix(SubStr(body, 1, KLPFWorker.MAX_SEED_HEADER_CHARS + 1)) : 0
				if which = "typing" && SnapshotPath != "" && entry.Get("full_build_done", false)
						&& (!_KLWV_HistorySeedCurrent(entry, Seed)
								|| !_KLWV_HistorySeedCurrent(entry, entry.Get("history_seed", 0))) {
						if !_KLWV_OwnsDelivery(which, entry, ExpectedEpoch, DeliveryOwner)
								return false
						entry["full_build_done"] := false
						KLWV_MarkIngestDirty(which, entry["epoch"], "full")
						return false
				}
				; Parsing and provenance validation are interruptible AHK work.
				if !_KLWV_OwnsDelivery(which, entry, ExpectedEpoch, DeliveryOwner)
						return false
				entry["webview"].PostWebMessageAsString(KLWV_PageMessage(entry, msg))
		} catch as err {
				try LoggerError("Keystats", "KLWV_PushPrefetch: dashboard delivery failed for '{1}': {2}", which, err.Message)
				return false
		}
		_KLWV_TryDiagnostic(
				"KLWV_PushPrefetch: delivered dashboard={1}, payload_length={2}.",
				DiagnosticFn, which, StrLen(msg))
		PreviousCritical := Critical("On")
		try {
				if !_KLWV_OwnsDelivery(which, entry, ExpectedEpoch, DeliveryOwner)
						return false
				; Posting and diagnostics can yield across midnight. Revalidate before
				; certifying the delivered delta as the next historical checkpoint.
				if which = "typing" && SnapshotPath != "" && entry.Get("full_build_done", false)
						&& (!_KLWV_HistorySeedCurrent(entry, Seed)
								|| !_KLWV_HistorySeedCurrent(entry, entry.Get("history_seed", 0))) {
						entry["full_build_done"] := false
						KLWV_MarkIngestDirty(which, entry["epoch"], "full")
						return false
				}
				entry["last_delivery_seed"] := Seed
				if which = "typing" && SnapshotPath != "" && entry.Get("full_build_done", false)
						entry["history_seed"] := Seed
				return true
		} finally Critical(PreviousCritical)
}

_KLWV_HistorySeedCurrent(Entry, Seed) {
		return _KLPF_HistorySeedValid(Seed)
				&& Seed["store"] == ConfigTransitionNormalizeConfigDir(Entry.Get("metrics_dir", ""))
				&& Seed["day"] == _KLWV_HistoryDay()
}

_KLWV_HistoryDay() {
		return IsObject(KLWV.history_day_fn) ? KLWV.history_day_fn.Call() : FormatTime(A_Now, "yyyy-MM-dd")
}

; Inject the active locale strings directly into the WebView via ExecuteScriptAsync.
; fetch() is blocked by CORS on file:// origins in WebView2, so i18n.js cannot
; load locale JSON on its own. We read the file on the AHK side and push the
; pre-parsed strings into window._i18n_strings, then call i18n_apply() to
; populate all data-i18n attributes immediately.
KLWV_InjectI18n(which, ExpectedEpoch := 0) {
		global _SharedDir
		try LoggerDebug("Keystats", "KLWV_InjectI18n: dashboard={1}, has_window={2}.",
				which, KLWV.windows.Has(which) ? 1 : 0)
		if !KLWV.windows.Has(which)
				return
		if !ExpectedEpoch {
				entry := KLWV.windows[which]
				if !entry.Has("epoch")
						return false
				ExpectedEpoch := entry["epoch"]
		}
		if !KLWV_IsCurrent(which, ExpectedEpoch)
				return false
		locale_code := I18nGetLocale()
		json_path := _SharedDir . "\core\i18n\data\locales\" . locale_code . ".json"
		json_str := "{}"
		try json_str := FileRead(json_path, "UTF-8")
		; Strip UTF-8 BOM if present — FileRead may leave it in.
		if (SubStr(json_str, 1, 1) = Chr(0xFEFF))
				json_str := SubStr(json_str, 2)
		js := "window._i18n_strings=" . json_str . ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);"
		; Run OUTSIDE the current call stack via a one-shot timer. ExecuteScript is
		; ExecuteScriptAsync().await(), which spins a NESTED message loop; calling it
		; synchronously from inside the WebMessageReceived STA callback (as the
		; "ready" handler does) re-enters the STA apartment and wedges further
		; WebView2 message delivery -- see project_webview2_bridge_gotchas. Deferring
		; via SetTimer(-1) lets the callback return first, keeping event delivery
		; alive; KLWV_RunScript observes native completion without waiting.
		SetTimer(KLWV_RunScript.Bind(which, js, locale_code, ExpectedEpoch), -1)
}

; Executes a queued script on a fresh call stack (scheduled by KLWV_InjectI18n via
; a -1 timer). Observe native completion without waiting -- we do not need
; the return value, and awaiting a large locale-string payload can otherwise fail
; to complete and wedge the AHK thread under live WebView2 traffic (see
; project_webview2_bridge_gotchas).
KLWV_RunScript(which, js, locale_code, ExpectedEpoch := 0) {
		if !KLWV_IsCurrent(which, ExpectedEpoch)
				return false
		Entry := KLWV.windows[which]
		return WebView_RunScriptAsync(Entry["webview"], KLWV_PageScript(Entry, js),
				Format("Keystats.locale.{1}.{2}.epoch={3}", which, locale_code, ExpectedEpoch))
}

/** Native script queues may outlive a navigation of their retained controller. */
KLWV_PageScript(Entry, Script) {
	if !Entry.Has("navigation_url")
		return Script
	return "if(location.href===" . JsonStringLiteral(Entry["navigation_url"]) . "){" . Script . "}"
}

/**
 * Stores the daily goal a page asks for, if it asks for one, then tells it the goal in use.
 * @param {String} Msg {"action":"goal"}, with "minutes" to change it.
 */
KLWV_AnswerGoal(which, Epoch, Msg, StoreFn := KL_Presence_Store) {
	if !KLWV_IsCurrent(which, Epoch)
		return
	Asked := 0
	try Asked := JsonParse(Msg)
	catch as Failure
		try LoggerWarn("Keystats", "A daily goal without valid JSON was refused: {1}.", Failure.Message)
	if Asked is Map && Asked.Has("minutes")
		StoreFn.Call(ConfigKey.METRICS_GOAL_MINUTES, Asked["minutes"])
	Entry := KLWV.windows[which]
	try Entry["webview"].PostWebMessageAsString(KLWV_PageMessage(Entry, '{"type":"goal","minutes":' . KLPresence.goal_minutes . "}"))
	catch as Failure
		try LoggerError("Keystats", "The daily goal was not sent to the page: {1}.", Failure.Message)
}

/** Tag every pushed envelope so a replacement document refuses a queued predecessor. */
KLWV_PageMessage(Entry, Json) {
	if !Entry.Has("navigation_url")
		return Json
	return '{"host_epoch":' . Entry["epoch"] . ',' . SubStr(Json, 2)
}

; Resolve which AHK monitor index contains the (x, y) point. Walks the
; monitor list and returns the first match. AHK v2 has no built-in
; helper for this; a Win32 MonitorFromPoint call would return an HMONITOR
; we'd then have to map back to an index — easier to iterate ourselves.
KLWV_MonitorFromPoint(x, y) {
		loop MonitorGetCount() {
				try {
						MonitorGet(A_Index, &L, &MonTop, &R, &B)
						if (x >= L && x < R && y >= MonTop && y < B)
								return A_Index
				}
		}
		return 0
}

; NavigationCompleted arrives on the WebView2 STA callback. Leave that stack
; before any bridge work (see KLWV_InjectI18n) and let the first-paint owner
; decide; a repeat of this or of the backstop timer is inert once painted.
KLWV_OnNavigationCompleted(which, Epoch, *) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		Entry := KLWV.windows[which]
		HasNavigation := Entry.Has("navigation_url")
		View := HasNavigation ? Entry["webview"] : 0
		Controller := HasNavigation ? Entry["controller"] : 0
		NavigationUrl := HasNavigation ? Entry["navigation_url"] : ""
		if HasNavigation {
				Source := View.Source
				if !_KLWV_OwnsNavigation(which, Entry, Epoch, View, HasNavigation, NavigationUrl, Controller)
						return false
				if !(Source == NavigationUrl)
						return false
				Controller.IsVisible := true
				WebView_TakeFocus(Controller)
				try LoggerInfo("Keystats", "Dashboard {1} page ready in {2} ms.",
						which, Round(BootClockWallMs() - Entry["open_started"], 2))
		}
		if !_KLWV_OwnsNavigation(which, Entry, Epoch, View, HasNavigation, NavigationUrl, Controller)
				return false
		return KLWV_ArmFirstPaintTimer(KLWV_DelayedFirstPush.Bind(which, Epoch), -1)
}

; A retained controller can serve another session after a Source getter yields.
; Legacy entries without a navigation URL do not require native view objects.
_KLWV_OwnsNavigation(which, Entry, Epoch, View, HasNavigation, NavigationUrl, Controller) {
	if !_KLWV_OwnsDelivery(which, Entry, Epoch)
		return false
	if Entry.Has("navigation_url") != HasNavigation
		return false
	if !HasNavigation
		return true
	return Entry.Get("webview", 0) == View && Entry.Get("controller", 0) == Controller
		&& Entry["navigation_url"] == NavigationUrl
}

KLWV_DelayedFirstPush(which, Epoch, attempt := 0) {
		try LoggerDebug("Keystats", "KLWV_DelayedFirstPush: dashboard={1}, has_window={2}.",
				which, KLWV.windows.Has(which) ? 1 : 0)
		if !KLWV_IsCurrent(which, Epoch)
				return
		entry := KLWV.windows[which]
		HasNavigation := entry.Has("navigation_url")
		View := HasNavigation ? entry["webview"] : 0
		Controller := HasNavigation ? entry["controller"] : 0
		NavigationUrl := HasNavigation ? entry["navigation_url"] : ""
		if HasNavigation {
				Source := View.Source
				if !_KLWV_OwnsNavigation(which, entry, Epoch, View, HasNavigation, NavigationUrl, Controller)
						return false
				if Source == NavigationUrl {
						Controller.IsVisible := true
						WebView_TakeFocus(Controller)
				}
		}
		if !_KLWV_OwnsNavigation(which, entry, Epoch, View, HasNavigation, NavigationUrl, Controller)
				return false
		; A canceled predecessor may already have armed this callback before its
		; replacement completed. First-paint ownership is terminal: once the
		; replacement painted, that older retry must not push or schedule phase 2.
		if entry.Has("first_paint_done") && entry["first_paint_done"]
				return false
		if A_IsSuspended {
				KLWV_QueueFirstPaintRetry(which, Epoch, attempt, false)
				return
		}
		global KLPF_LAST_JSON
		; Inject i18n first — must happen before any DB build which can block
		; for tens of seconds on a cold cache.
		KLWV_InjectI18n(which, Epoch)
		if !KLWV_IsCurrent(which, Epoch)
				return false
		path := KLPF_PrefetchPath(which, entry["metrics_dir"])
		; The resident driver never fills KLPF_LAST_JSON (its builds run in the
		; worker process), so the published sidecar on disk is the snapshot to
		; paint. Checking RAM alone started a manifest build — which carries no
		; tables — on every open and left « Calcul en cours » on screen.
		snapshot_ready := (IsSet(KLPF_LAST_JSON) && KLPF_LAST_JSON.Has(path))
				|| FileExist(path) != ""
		; A superseding refresh (or the background warm-up) owns first-paint
		; recovery through its terminal. Never cancel that live replacement merely
		; because this timer fired, but show the sidecar already on disk meanwhile.
		if KLPFWorker.jobs.Has(which) {
				if snapshot_ready
						KLWV_FirstPaintPush(which, Epoch)
				return
		}
		; Only build if no snapshot exists at all. Even a cold cache is safe:
		; KLPF_RequestBuild starts a detached /force worker, never SQLite work on
		; this timer or the keyboard thread.
		if !snapshot_ready {
				KLPF_RequestBuild(which, entry["metrics_dir"], "manifest", Epoch,
						KLWV_OnFirstBuildTerminal.Bind(which, Epoch, attempt))
				return
		}
		if !KLWV_FirstPaintPush(which, Epoch) {
				KLWV_ScheduleFirstPaintRetry(which, Epoch, attempt, "push failed")
				return
		}
		; Mark first paint done so live ticks can fan out from now on.
		if !KLWV_CommitPaint(which, Epoch)
				return false
		; Phase 2 — full historical build in a deferred timer (2 s later).
		; Provides the historical n-gram tables without blocking the first paint.
		KLWV_ArmFullBuildTimer(KLWV_DelayedFullBuild.Bind(which, Epoch, 0),
				-KLWV.FULL_BUILD_DELAY_MS)
}

KLWV_FullRetryBlocksIngest(entry) {
		return (entry.Has("full_build_retry_owner") || entry.Get("full_build_retry_exhausted", false))
				&& entry.Get("full_build_retry_revision", 0) = entry.Get("ingest_revision", 0)
}

KLWV_ClaimFullBuild(entry) {
		entry["full_build_requested_revision"] := entry.Get("ingest_revision", 0)
		for Key in ["full_build_retry_owner", "full_build_retry_exhausted"]
				if entry.Has(Key)
						entry.Delete(Key)
}

KLWV_DelayedFullBuild(which, Epoch, attempt := 0, RetryOwner := 0) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if RetryOwner {
				if entry.Get("full_build_retry_owner", 0) != RetryOwner
						|| RetryOwner["revision"] != entry.Get("ingest_revision", 0)
						return false
		} else if KLWV_FullRetryBlocksIngest(entry)
				return false
		if entry.Has("full_build_done") && entry["full_build_done"]
				return false
		if A_IsSuspended
				return KLWV_QueueFullBuildRetry(which, Epoch, attempt, RetryOwner)
		; A newer projection owns recovery through its terminal. In particular,
		; never let an older retry evict the replacement that canceled it.
		if KLPFWorker.jobs.Has(which)
				return false
		KLWV_ClaimFullBuild(entry)
		if !entry["metrics_dir"]
				return KLWV_ScheduleFullBuildRetry(which, Epoch, attempt, "missing metrics dir")
		return KLPF_RequestBuild(which, entry["metrics_dir"], "full", Epoch,
				KLWV_OnFullBuildTerminal.Bind(which, Epoch, attempt))
}

KLWV_OnFirstBuildTerminal(which, Epoch, attempt, status, SnapshotPath := "", *) {
		KLWV_SettleRebuildProgress(which, Epoch, status)
		try {
				if !KLWV_IsCurrent(which, Epoch)
						return false
				if A_IsSuspended
						return KLWV_ScheduleFirstPaintRetry(which, Epoch, attempt, status)
				; An incomplete manifest read is painted from its private stage; the
				; full build armed below reads the history again.
				if (status != "ok" && status != "incomplete")
						return KLWV_ScheduleFirstPaintRetry(which, Epoch, attempt, status)
				if !KLWV_FirstPaintPush(which, Epoch, SnapshotPath)
						return KLWV_ScheduleFirstPaintRetry(which, Epoch, attempt, "push failed")
				if !KLWV_CommitPaint(which, Epoch)
						return false
				KLWV_ArmFullBuildTimer(KLWV_DelayedFullBuild.Bind(which, Epoch, 0),
						-KLWV.FULL_BUILD_DELAY_MS)
				return true
		} finally {
				KLWV_ScheduleIngestDrain(which, Epoch)
		}
}

KLWV_OnFullBuildTerminal(which, Epoch, attempt, status, SnapshotPath := "", *) {
		KLWV_SettleRebuildProgress(which, Epoch, status)
		try {
				if !KLWV_IsCurrent(which, Epoch)
						return false
				if !A_IsSuspended && (status = "incomplete")
						return KLWV_DeliverIncompleteFull(which, Epoch, attempt, SnapshotPath)
				if A_IsSuspended || (status != "ok")
						return KLWV_ScheduleFullBuildRetry(which, Epoch, attempt, status)
				if !KLWV_FirstPaintPush(which, Epoch)
						return KLWV_ScheduleFullBuildRetry(which, Epoch, attempt, "push failed")
				return KLWV_CommitPaint(which, Epoch, true)
		} finally {
				KLWV_ScheduleIngestDrain(which, Epoch)
		}
}

; Show a full read that SQLite could not wholly answer, then read again. The
; window keeps no complete history from it: full_build_done stays false, so the
; bounded full retry and every later ingest ask for the whole history again.
; @param SnapshotPath {String} Private stage of the partial read.
; @returns {Boolean} True when a retry was armed.
KLWV_DeliverIncompleteFull(which, Epoch, attempt, SnapshotPath) {
		entry := KLWV.windows[which]
		entry["full_build_done"] := false
		if !KLWV_FirstPaintPush(which, Epoch, SnapshotPath)
				return KLWV_ScheduleFullBuildRetry(which, Epoch, attempt, "push failed")
		if !KLWV_CommitPaint(which, Epoch)
				return false
		return KLWV_ScheduleFullBuildRetry(which, Epoch, attempt, "incomplete")
}

KLWV_OnBuildTerminal(which, Epoch, status, SnapshotPath := "", *) {
		KLWV_SettleRebuildProgress(which, Epoch, status)
		try {
				if !KLWV_IsCurrent(which, Epoch)
						return false
				entry := KLWV.windows[which]
				if status = "full_required" {
						entry["full_build_done"] := false
						KLWV_MarkIngestDirty(which, Epoch, "full")
						return false
				}
				first_paint_pending := !entry.Has("first_paint_done") || !entry["first_paint_done"]
				if A_IsSuspended {
						if first_paint_pending
								KLWV_QueueFirstPaintRetry(which, Epoch, 0, false)
						return false
				}
				; A partial live or manifest read is shown with its incomplete flag;
				; it was never published, so the next read starts from the history.
				if (status != "ok" && status != "incomplete") {
						if first_paint_pending
								return KLWV_ScheduleFirstPaintRetry(which, Epoch, 0, status)
						return false
				}
				if !KLWV_FirstPaintPush(which, Epoch, SnapshotPath) {
						if first_paint_pending
								return KLWV_ScheduleFirstPaintRetry(which, Epoch, 0, "push failed")
						return false
				}
				if first_paint_pending && !KLWV_CommitPaint(which, Epoch)
						return false
				if first_paint_pending
						KLWV_ArmFullBuildTimer(KLWV_DelayedFullBuild.Bind(which, Epoch, 0),
								-KLWV.FULL_BUILD_DELAY_MS)
				return true
		} finally {
				KLWV_ScheduleIngestDrain(which, Epoch)
		}
}

KLWV_QueueFirstPaintRetry(which, Epoch, attempt, fallback) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if entry.Has("pending_first_paint_retry") {
				pending := entry["pending_first_paint_retry"]
				if pending["fallback"] || (!fallback && pending["attempt"] > attempt)
						return false
		}
		entry["pending_first_paint_retry"] := Map(
				"epoch", Epoch, "attempt", attempt, "fallback", fallback)
		return true
}

; Only in-memory ownership validation and completion publication are atomic.
; File reads, native delivery, diagnostics and timer registration stay outside.
KLWV_CommitPaint(which, Epoch, Full := false) {
		PreviousCritical := Critical("On")
		try {
				if !KLWV_IsCurrent(which, Epoch)
						return false
				entry := KLWV.windows[which]
				entry["first_paint_done"] := true
				if Full {
						if which = "typing" {
								Seed := entry.Get("last_delivery_seed", 0)
								if !_KLWV_HistorySeedCurrent(entry, Seed) {
										entry["full_build_done"] := false
										KLWV_MarkIngestDirty(which, Epoch, "full")
										return false
								}
								entry["history_seed"] := Seed
						}
						entry["full_build_done"] := true
						if entry.Has("pending_full_build_retry")
								entry.Delete("pending_full_build_retry")
						if entry.Has("full_build_retry_exhausted")
								entry.Delete("full_build_retry_exhausted")
						if entry.Has("full_build_retry_owner")
								entry.Delete("full_build_retry_owner")
				}
				return true
		} finally Critical(PreviousCritical)
}

KLWV_FirstPaintPush(which, ExpectedEpoch := 0, SnapshotPath := "") {
		entry := KLWV.windows.Get(which, 0)
		if !_KLWV_OwnsDelivery(which, entry, ExpectedEpoch)
				return false
		Pushed := IsObject(KLWV.first_paint_push_fn)
				? KLWV.first_paint_push_fn.Call(which)
				: KLWV_PushPrefetch(which, LoggerDebug, ExpectedEpoch, FileRead, SnapshotPath)
		return Pushed && _KLWV_OwnsDelivery(which, entry, ExpectedEpoch)
}

KLWV_ArmFirstPaintTimer(callback, period) {
		if IsObject(KLWV.first_paint_timer_fn)
				return KLWV.first_paint_timer_fn.Call(callback, period)
		; Recovery timers are one-shot by contract, regardless of caller sign.
		SetTimer(callback, -Abs(period))
		return true
}

KLWV_ArmFullBuildTimer(callback, period) {
		if IsObject(KLWV.full_build_timer_fn)
				return KLWV.full_build_timer_fn.Call(callback, period)
		; Recovery timers are one-shot by contract, regardless of caller sign.
		SetTimer(callback, -Abs(period))
		return true
}

KLWV_IngestModePriority(mode) {
		switch mode {
				case "manifest":
						return 1
				case "live":
						return 2
				case "full":
						return 3
		}
		return 0
}

; Collapse an arbitrary ingest cadence into one pending projection per window.
; A richer pending mode wins over a cheaper one, so a later manifest tick cannot
; downgrade live/full work already promised by an earlier ingest.
KLWV_MarkIngestDirty(which, Epoch, mode := "live") {
		if !KLWV_IsCurrent(which, Epoch) || !KLWV_IngestModePriority(mode)
				return false
		entry := KLWV.windows[which]
		pending_mode := entry.Get("pending_ingest_mode", "")
		if KLWV_IngestModePriority(mode) >= KLWV_IngestModePriority(pending_mode)
				entry["pending_ingest_mode"] := mode
		return true
}

KLWV_ArmIngestDrainTimer(callback, period) {
		if IsObject(KLWV.ingest_drain_timer_fn)
				return KLWV.ingest_drain_timer_fn.Call(callback, period)
		SetTimer(callback, -Abs(period))
		return true
}

; Completion callbacks run while KLPF still retains their terminal owner. Defer
; the drain one turn so job retirement happens first, then start at most one
; coalesced successor. The armed flag makes duplicate terminals/ticks harmless.
KLWV_ScheduleIngestDrain(which, Epoch) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if entry.Get("pending_ingest_mode", "") = ""
				return false
		if entry.Get("ingest_drain_armed", false)
				return true
		entry["ingest_drain_armed"] := true
		try return KLWV_ArmIngestDrainTimer(
				KLWV_DrainPendingIngest.Bind(which, Epoch), -1)
		catch as err {
				entry["ingest_drain_armed"] := false
				try LoggerError("Keystats", "Could not arm coalesced metrics drain for '{1}': {2}", which, err.Message)
				return false
		}
}

KLWV_DrainPendingIngest(which, Epoch) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		entry["ingest_drain_armed"] := false
		if A_IsSuspended
				return false
		pending_mode := entry.Get("pending_ingest_mode", "")
		if pending_mode = ""
				return false
		if !entry.Get("first_paint_done", false) || KLPFWorker.jobs.Has(which)
				return false

		; Until the historical seed lands, every dirty signal is satisfied by one
		; full build. Only after that owner commits may manifest/live work run.
		if which = "typing" && !_KLWV_HistorySeedCurrent(entry, entry.Get("history_seed", 0))
				entry["full_build_done"] := false
		mode := entry.Get("full_build_done", false) ? pending_mode : "full"
		if mode = "full" {
				if KLWV_FullRetryBlocksIngest(entry)
						return false
				KLWV_ClaimFullBuild(entry)
		}
		entry["pending_ingest_mode"] := ""
		terminal := (mode = "full")
				? KLWV_OnFullBuildTerminal.Bind(which, Epoch, 0)
				: KLWV_OnBuildTerminal.Bind(which, Epoch)
		if which = "typing" && mode != "full"
				started := KLPF_RequestBuild(which, entry["metrics_dir"], mode, Epoch,
						terminal, false, entry["history_seed"])
		else
				started := KLPF_RequestBuild(which, entry["metrics_dir"], mode, Epoch,
						terminal, false)
		if !started
				KLWV_MarkIngestDirty(which, Epoch, pending_mode)
		return started
}

; Cancellation and a successful result deferred by pause are not failures.
; Classify the outcome, not the current suspension flag: resume may race it.
KLWV_NextRetryAttempt(attempt, reason) {
		return attempt + ((reason == "canceled" || reason == "ok") ? 0 : 1)
}

KLWV_ScheduleFirstPaintRetry(which, Epoch, attempt, reason) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if entry.Has("first_paint_done") && entry["first_paint_done"]
				return false
		next_attempt := KLWV_NextRetryAttempt(attempt, reason)
		if (next_attempt > KLWV.FIRST_PAINT_MAX_RETRIES) {
				if A_IsSuspended
						return KLWV_QueueFirstPaintRetry(which, Epoch, attempt, true)
				fallback_ok := KLWV_FirstPaintPush(which, Epoch)
				; Even without an old sidecar, admitting live ticks is the bounded
				; recovery path: their next terminal can populate the blank window.
				if !KLWV_CommitPaint(which, Epoch)
						return false
				if fallback_ok
						KLWV_ArmFullBuildTimer(KLWV_DelayedFullBuild.Bind(which, Epoch, 0),
								-KLWV.FULL_BUILD_DELAY_MS)
				else
						try LoggerError("Keystats", "First metrics paint exhausted retries for '{1}' ({2}); waiting for live recovery.", which, reason)
				return fallback_ok
		}
		if next_attempt == attempt
				try LoggerDebug("Keystats", "First metrics paint retains retry budget for '{1}': epoch={2}, attempt={3}, outcome={4}, suspended={5}.", which, Epoch, attempt, reason, A_IsSuspended)
		if A_IsSuspended
				return KLWV_QueueFirstPaintRetry(which, Epoch, next_attempt, false)
		if next_attempt > attempt
				try LoggerWarn("Keystats", "First metrics paint retry {1}/{2} for '{3}' after {4}.",
						next_attempt, KLWV.FIRST_PAINT_MAX_RETRIES, which, reason)
		KLWV_ArmFirstPaintTimer(KLWV_DelayedFirstPush.Bind(which, Epoch, next_attempt),
				-KLWV.FIRST_PAINT_RETRY_MS)
		return true
}

KLWV_QueueFullBuildRetry(which, Epoch, attempt, RetryOwner := 0) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if entry.Has("full_build_done") && entry["full_build_done"]
				return false
		if !RetryOwner
				RetryOwner := Map("revision", entry.Get("ingest_revision", 0), "attempt", attempt)
		if entry.Has("pending_full_build_retry") {
				pending := entry["pending_full_build_retry"]
				if pending["owner"] == RetryOwner && pending["attempt"] >= attempt
						&& entry.Get("full_build_retry_revision", 0) = RetryOwner["revision"]
						return false
		}
		entry["full_build_retry_owner"] := RetryOwner
		entry["full_build_retry_revision"] := RetryOwner["revision"]
		entry["pending_full_build_retry"] := Map("epoch", Epoch, "attempt", attempt, "owner", RetryOwner)
		return true
}

KLWV_ArmOwnedFullBuildRetry(which, Epoch, Owner, Period) {
		try {
				if Owner.Has("warm_store") {
						Entry := KLWV.windows.Get(which, 0)
						if !KLWV_WarmOwnsWindow(which, Entry, Epoch, Owner["warm_store"], Owner)
								return false
						Callback := KLWV_ResumeWarmWindow.Bind(which, Entry, Epoch, Owner)
				} else
						Callback := KLWV_DelayedFullBuild.Bind(which, Epoch, Owner["attempt"], Owner)
				Armed := Owner.Has("warm_store") ? KLWV_ArmWarmTimer(Callback, Period)
						: KLWV_ArmFullBuildTimer(Callback, Period)
				if !Armed
						throw Error("Full metrics retry scheduler refused the timer.")
				return true
		} catch as Err {
				if KLWV_IsCurrent(which, Epoch) {
						entry := KLWV.windows[which]
						if entry.Get("full_build_retry_owner", 0) = Owner {
								entry.Delete("full_build_retry_owner")
								entry["full_build_retry_exhausted"] := true
						}
				}
				try LoggerError("Keystats", "Could not arm full metrics retry for '{1}': {2}", which, Err.Message)
				return false
		}
}

KLWV_ScheduleFullBuildRetry(which, Epoch, attempt, reason) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		entry := KLWV.windows[which]
		if entry.Has("full_build_done") && entry["full_build_done"]
				return false
		Revision := entry.Get("full_build_requested_revision", entry.Get("ingest_revision", 0))
		; A successful append during the worker is new work, not another attempt
		; at its failed input. Its already-dirty drain owns immediate recovery.
		if Revision != entry.Get("ingest_revision", 0)
				return false
		entry["full_build_retry_revision"] := Revision
		next_attempt := KLWV_NextRetryAttempt(attempt, reason)
		if (next_attempt > KLWV.FULL_BUILD_MAX_RETRIES) {
				; Keep the rendered payload intact. Only another committed revision
				; admits a fresh full build; manifest notifications retain this budget.
				entry["full_build_retry_exhausted"] := true
				if entry.Has("full_build_retry_owner")
						entry.Delete("full_build_retry_owner")
				try LoggerError("Keystats", "Full metrics build exhausted retries for '{1}' ({2}); waiting for new committed input.", which, reason)
				return false
		}
		if next_attempt == attempt
				try LoggerDebug("Keystats", "Full metrics build retains retry budget for '{1}': epoch={2}, attempt={3}, outcome={4}, suspended={5}.", which, Epoch, attempt, reason, A_IsSuspended)
		Owner := Map("revision", Revision, "attempt", next_attempt)
		if A_IsSuspended
				return KLWV_QueueFullBuildRetry(which, Epoch, next_attempt, Owner)
		entry["full_build_retry_owner"] := Owner
		if next_attempt > attempt
				try LoggerWarn("Keystats", "Full metrics build retry {1}/{2} for '{3}' after {4}.",
						next_attempt, KLWV.FULL_BUILD_MAX_RETRIES, which, reason)
		return KLWV_ArmOwnedFullBuildRetry(which, Epoch, Owner, -KLWV.FULL_BUILD_RETRY_MS)
}

KLWV_FlushPendingFirstPaintRetries() {
		if A_IsSuspended
				return
		for which, entry in KLWV.windows.Clone() {
				if !entry.Has("pending_first_paint_retry")
						continue
				pending := entry["pending_first_paint_retry"]
				entry.Delete("pending_first_paint_retry")
				if pending["fallback"]
						KLWV_ScheduleFirstPaintRetry(which, pending["epoch"], pending["attempt"], "suspend")
				else
						KLWV_ArmFirstPaintTimer(
								KLWV_DelayedFirstPush.Bind(which, pending["epoch"], pending["attempt"]), -1)
		}
}

KLWV_FlushPendingFullBuildRetries() {
		if A_IsSuspended
				return
		for which, entry in KLWV.windows.Clone() {
				if !entry.Has("pending_full_build_retry")
						continue
				pending := entry["pending_full_build_retry"]
				entry.Delete("pending_full_build_retry")
				Owner := pending["owner"]
				if entry.Get("full_build_retry_owner", 0) != Owner
						continue
				KLWV_ArmOwnedFullBuildRetry(which, pending["epoch"], Owner, -1)
		}
}

KLWV_OnSuspendResume() {
		KLWV_FlushPendingRangeTerminals()
		KLWV_FlushPendingFirstPaintRetries()
		KLWV_FlushPendingFullBuildRetries()
		for which, entry in KLWV.windows.Clone() {
				if (entry.Get("pending_ingest_mode", "") = "")
						continue
				KLWV_ScheduleIngestDrain(which, entry.Get("epoch", 0))
		}
}

; Record durable input without starting a worker while the keyboard is busy.
; This revision is a notification identity, never an event ID or byte offset.
KLWV_RecordCommittedIngest() {
		ColdRetries := []
		PreviousCritical := Critical("On")
		try {
				for which, entry in KLWV.windows {
						if !(entry is Map)
								continue
						entry["ingest_revision"] := entry.Get("ingest_revision", 0) + 1
						KLWV_MarkIngestDirty(which, entry.Get("epoch", 0), "live")
						; Busy and idle commits share this admission point. A cold window
						; cannot use the painted-window drain after its old budget expired.
						if !entry.Get("first_paint_done", false) && !entry.Get("full_build_done", false)
								&& entry.Get("full_build_retry_exhausted", false)
								&& !entry.Has("full_build_retry_owner")
								&& entry.Get("full_build_retry_revision", 0) != entry["ingest_revision"]
								ColdRetries.Push({Which: which, Entry: entry, Epoch: entry.Get("epoch", 0),
										MetricsDir: entry.Get("metrics_dir", ""), Revision: entry["ingest_revision"]})
				}
		} finally Critical(PreviousCritical)
		; Only publish a debt and arm its existing timer here, never launch a
		; worker on the busy keyboard path. The queue revalidates each exact tuple.
		for Pending in ColdRetries
				KLWV_QueueWarmWindow(Pending.Which, Pending.Entry, Pending.Epoch,
						Pending.MetricsDir, "committed", 0, Pending.Revision)
}

; Manifest signals refresh KPIs without certifying a durable append. Live/full
; callers certify committed rows and request today's or historical projection.
; Active workers retain ownership while these notifications coalesce.
KLWV_NotifyIngest(mode := "live") {
		if !KLWV.metrics_dir || !KLWV_IngestModePriority(mode) {
				return
		}
		if mode != "manifest"
				KLWV_RecordCommittedIngest()
		n := 0
		for which, entry in KLWV.windows {
				; Skip live ticks until the first visible paint has landed.
				if !(entry is Map && entry.Has("first_paint_done") && entry["first_paint_done"])
						continue
				Epoch := entry.Get("epoch", 0)
				if !KLWV_MarkIngestDirty(which, Epoch, mode)
						continue
				n += 1
				; The active job is never replaced by ingest. Its terminal schedules one
				; deferred drain; an idle window can consume the dirty bit immediately.
				if !KLPFWorker.jobs.Has(which)
						KLWV_DrainPendingIngest(which, Epoch)
		}
		if n
				try LoggerDebug("Keystats",
						"KLWV_NotifyIngest: mode={1}, coalesced_windows={2}.", mode, n)
}





; ===========================================
; ===========================================
; ======= 8/ Rebuild watch (AHK → JS) =======
; ===========================================
; ===========================================

KLWV_ArmRebuildWatch(which, Epoch) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		Tick := KLWV_RebuildWatchTick.Bind(which, Epoch)
		KLWV.windows[which]["rebuild_watch"] := Tick
		if IsObject(KLWV.rebuild_watch_timer_fn)
				return KLWV.rebuild_watch_timer_fn.Call(Tick, KLWV.REBUILD_WATCH_MS)
		SetTimer(Tick, KLWV.REBUILD_WATCH_MS)
		return true
}

KLWV_DisarmRebuildWatch(Entry) {
		if !(Entry is Map) || !Entry.Has("rebuild_watch")
				return false
		Tick := Entry["rebuild_watch"]
		Entry.Delete("rebuild_watch")
		if IsObject(KLWV.rebuild_watch_timer_fn)
				return KLWV.rebuild_watch_timer_fn.Call(Tick, 0)
		SetTimer(Tick, 0)
		return true
}

; While this dashboard's projection worker runs, deliver the store's rebuild
; progress and every new partial snapshot. Files older than the job belong to a
; dead worker.
; @returns {Boolean} Whether anything was delivered.
KLWV_RebuildWatchTick(which, Epoch) {
		if !KLWV_IsCurrent(which, Epoch) || A_IsSuspended
				return false
		Entry := KLWV.windows[which]
		Job := KLPFWorker.jobs.Get(which, 0)
		if !(Job is Map) || !Job.Has("started_at")
				return false
		Progressed := KLWV_DeliverRebuildFile(which, Entry, Epoch, Job,
				KLPF_RebuildProgressPath(Entry["metrics_dir"]), "progress_stamp",
				'{"type":"rebuild_progress","progress":', "}")
		if Progressed
				Entry["rebuild_shown"] := true
		return KLWV_DeliverRebuildFile(which, Entry, Epoch, Job,
				KLPF_PartialSnapshotPath(which, Entry["metrics_dir"]), "partial_stamp",
				'{"type":"prefetch","blob":', "}") || Progressed
}

; End the progress display with the projection that drove it. A worker that
; exits with a failure is shown as failed at once instead of leaving a bar that
; never moves again; the retry that follows resumes from its checkpoint.
; @param status {String} Terminal status of the projection job.
; @returns {Boolean} Whether a final state was delivered.
KLWV_SettleRebuildProgress(which, Epoch, status) {
		if !KLWV_IsCurrent(which, Epoch)
				return false
		Entry := KLWV.windows[which]
		if !Entry.Get("rebuild_shown", false) || status = "canceled" || status = "full_required"
				return false
		Entry["rebuild_shown"] := false
		for Slot in ["progress_stamp", "partial_stamp"]
				if Entry.Has(Slot)
						Entry.Delete(Slot)
		; The rebuild finished even when the read after it was incomplete; the
		; page's incomplete-history notice reports that read.
		State := (status = "ok" || status = "incomplete") ? "done" : "failed"
		if State = "failed"
				try LoggerWarn("Keystats", "Metrics rebuild worker for '{1}' ended with '{2}'; the dashboard shows the failure.",
						which, status)
		try Entry["webview"].PostWebMessageAsString(KLWV_PageMessage(Entry,
				'{"type":"rebuild_progress","progress":{"state":"' . State . '"}}'))
		catch as Err {
				try LoggerError("Keystats", "Rebuild state delivery failed for '{1}': {2}", which, Err.Message)
				return false
		}
		return true
}

KLWV_DeliverRebuildFile(which, Entry, Epoch, Job, Path, Slot, Prefix, Suffix) {
		if !FileExist(Path)
				return false
		try {
				Modified := FileGetTime(Path, "M")
				Stamp := Modified . ":" . FileGetSize(Path)
				if StrCompare(Modified, Job["started_at"]) < 0 || Entry.Get(Slot, "") == Stamp
						return false
		} catch {
				; The worker replaces the file atomically; the next tick sees it whole.
				return false
		}
		Body := FSRead(Path)
		if !(Body is String) || (Body = "") || !_KLWV_OwnsDelivery(which, Entry, Epoch)
				return false
		Entry[Slot] := Stamp
		try Entry["webview"].PostWebMessageAsString(KLWV_PageMessage(Entry, Prefix . Body . Suffix))
		catch as Err {
				try LoggerError("Keystats", "Rebuild snapshot delivery failed for '{1}': {2}", which, Err.Message)
				return false
		}
		return true
}





; =============================================
; =============================================
; ======= 9/ Background sidecar warm-up =======
; =============================================
; =============================================

; Only a finished FULL build publishes the sidecar a dashboard paints from, and
; that build used to start 2 s after the window opened, so every first open (and
; every open after a quit cancelled it) sat on « Calcul en cours » for the whole
; cold projection. The warm-up publishes it in the background instead: once
; after the keystats starts, then whenever committed ingest has been idle for
; WARM_IDLE_DELAY_MS. It never replaces a running build and leaves a key whose
; dashboard is open to that window's own projections.

; (Re)arms the one-shot warm-up. Re-arming resets the countdown, which is what
; turns a stream of ingest commits into a single run once typing has settled.
; @param MetricsDir {String} The metrics store to project.
; @param DelayMs {Integer} Positive delay before the run.
; @returns {Boolean} True when the timer is armed.
KLWV_WarmSchedule(MetricsDir, DelayMs) {
	if !(MetricsDir is String) || (MetricsDir = "")
		throw ValueError("Metrics warm-up requires a metrics directory.")
	if !(DelayMs is Integer) || DelayMs <= 0
		throw ValueError("Metrics warm-up delay must be a positive integer.")
	KLWV.warm_metrics_dir := MetricsDir
	if !IsObject(KLWV.warm_timer)
		KLWV.warm_timer := KLWV_WarmRun.Bind(1)
	KLWV_ArmWarmTimer(KLWV.warm_timer, DelayMs)
	try LoggerDebug("Keystats", "Metrics sidecar warm-up armed in {1} ms.", DelayMs)
	return true
}

; Committed ingest re-arms the idle warm-up, but only once the boot warm-up has
; named the store: before that there is nothing to refresh.
KLWV_WarmOnIngestCommitted() {
	if (KLWV.warm_metrics_dir = "")
		return false
	return KLWV_WarmSchedule(KLWV.warm_metrics_dir, KLWV.WARM_IDLE_DELAY_MS)
}

KLWV_ArmWarmTimer(Callback, DelayMs) {
	if IsObject(KLWV.warm_timer_fn)
		return KLWV.warm_timer_fn.Call(Callback, -Abs(DelayMs))
	SetTimer(Callback, -Abs(DelayMs))
	return true
}

; Starts the warm-up build for the first eligible key from Index on. The keys
; run one after another (the terminal chains the next) so two projections never
; compete for the same SQLite ledger.
; @returns {Boolean} True when a background build was started.
KLWV_WarmRun(Index := 1, ExpectedStore := "", *) {
	if A_IsSuspended {
		try LoggerDebug("Keystats", "Metrics sidecar warm-up skipped while suspended.")
		return false
	}
	; KLPF_RequestBuild refuses during a reload; standing down here keeps that
	; expected refusal out of the warnings.
	if KLPF_ReloadKeepsWorkersOut() {
		try LoggerDebug("Keystats", "Metrics sidecar warm-up skipped while a reload is under way.")
		return false
	}
	MetricsDir := KLWV.warm_metrics_dir
	if (MetricsDir = "") || (ExpectedStore != "" && !KLWV_WarmSameStore(MetricsDir, ExpectedStore))
		return false
	; Only a new chain is gated: a chain already running finishes its keys.
	if (Index = 1) {
		LoadFn := KLWV.memory_load_fn
		LoadPct := IsObject(LoadFn) ? LoadFn.Call() : SystemMemoryStatus().load_pct
		if (LoadPct >= KLWV.WARM_MAX_MEMORY_LOAD_PCT) {
			try LoggerInfo("Keystats", "Metrics sidecar warm-up deferred: system memory is {1}% in use (limit {2}%); it retries in {3} ms.",
				LoadPct, KLWV.WARM_MAX_MEMORY_LOAD_PCT, KLWV.WARM_IDLE_DELAY_MS)
			KLWV_WarmSchedule(MetricsDir, KLWV.WARM_IDLE_DELAY_MS)
			return false
		}
	}
	while (Index <= KLWV.WARM_ORDER.Length) {
		if !KLWV_WarmLaunchCurrent(MetricsDir)
			return false
		which := KLWV.WARM_ORDER[Index]
		if KLWV.windows.Has(which) || KLPFWorker.jobs.Has(which) {
			try LoggerDebug("Keystats", "Metrics sidecar warm-up leaves '{1}' to its current owner.", which)
			Index += 1
			continue
		}
		try LoggerInfo("Keystats", "Metrics sidecar warm-up started for '{1}'.", which)
		; Diagnostics can open a dashboard, rearm another store, or pause.
		if !KLWV_WarmLaunchCurrent(MetricsDir)
			return false
		if KLWV.windows.Has(which) || KLPFWorker.jobs.Has(which) {
			Index += 1
			continue
		}
		return KLPF_RequestBuild(which, MetricsDir, "full", 0,
			KLWV_OnWarmTerminal.Bind(which, Index, MetricsDir), false)
	}
	return false
}

; A dashboard opened while this build ran defers to it (its first-paint and
; full-build steps stand down while a job exists), so the result is delivered as
; that window's full build. The next key starts one turn later, after this job
; has retired from the registry.
KLWV_OnWarmTerminal(which, Index, MetricsDir, status, SnapshotPath := "", *) {
	if (status = "ok") {
		try LoggerInfo("Keystats", "Metrics sidecar warm-up published '{1}'.", which)
	} else if (status = "canceled") {
		; A warm-up has no window waiting: a build whose open interval moved
		; stands down and the next idle warm-up redoes it. That is no fault.
		try LoggerInfo("Keystats", "Metrics sidecar warm-up for '{1}' stood down: {2}; the next idle warm-up retries it.",
			which, KLPF_LastCancelReason())
	} else {
		try LoggerWarn("Keystats", "Metrics sidecar warm-up for '{1}' ended: {2}.", which, status)
	}
	Entry := KLWV.windows.Get(which, 0)
	if Entry is Map {
		Epoch := Entry.Get("epoch", 0)
		if KLWV_WarmSameStore(Entry.Get("metrics_dir", ""), MetricsDir)
			; This background job had no window budget at launch. Start that
			; window's budget explicitly at its current revision and attempt zero.
			KLWV_DeliverWarmWindow(which, Entry, Epoch, MetricsDir, status,
				0, Entry.Get("ingest_revision", 0), SnapshotPath)
		else
			; Its first-paint timer may already have stood down for this job.
			; An old store can retire, but cannot certify this window's history.
			KLWV_QueueWarmWindow(which, Entry, Epoch, Entry.Get("metrics_dir", ""),
				"canceled", 0, Entry.Get("ingest_revision", 0))
	}
	if (Index < KLWV.WARM_ORDER.Length) && KLWV_WarmLaunchCurrent(MetricsDir)
		KLWV_ArmWarmTimer(KLWV_WarmRun.Bind(Index + 1, MetricsDir), 1)
	return true
}

; Store comparison follows the same path grammar as sidecar identity. Preserve
; case: Windows can host case-sensitive directories beneath an ordinary drive.
KLWV_WarmSameStore(Left, Right) {
	Normalized := ConfigTransitionNormalizeConfigDir(Left)
	return (Normalized is String) && Normalized == ConfigTransitionNormalizeConfigDir(Right)
}

KLWV_WarmLaunchCurrent(MetricsDir) {
	return !A_IsSuspended && !KLPF_ReloadKeepsWorkersOut()
		&& KLWV_WarmSameStore(MetricsDir, KLWV.warm_metrics_dir)
}

KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir, Owner := 0) {
	return _KLWV_OwnsDelivery(which, Entry, Epoch)
		&& Entry.Get("epoch", 0) == Epoch
		&& KLWV_WarmSameStore(MetricsDir, Entry.Get("metrics_dir", ""))
		&& (!Owner || Entry.Get("full_build_retry_owner", 0) == Owner)
}

; Retry state contains data only. The timer captures the exact Entry, while a
; paused retry remains attached to that Entry through the existing pending map.
KLWV_QueueWarmWindow(which, Entry, Epoch, MetricsDir, Reason, Attempt, BudgetRevision) {
	PreviousCritical := Critical("On")
	try {
		if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir)
			|| Entry.Get("full_build_done", false) || Entry.Has("full_build_retry_owner")
			|| KLWV_FullRetryBlocksIngest(Entry)
			return false
		Revision := Entry.Get("ingest_revision", 0)
		if Reason == "committed" {
			; A fresh committed notification may reopen only an older exhausted
			; cold budget. Staged tuples never revoke newer work or a painted window.
			if BudgetRevision != Revision || Entry.Get("first_paint_done", false)
				|| !Entry.Get("full_build_retry_exhausted", false)
				|| Entry.Get("full_build_retry_revision", 0) == Revision
				return false
			NextAttempt := 0
		} else
			; Keep the actual terminal outcome. Failure of older input cannot
			; consume the first attempt belonging to a newer committed revision.
			NextAttempt := BudgetRevision != Revision ? 0 : KLWV_NextRetryAttempt(Attempt, Reason)
		if KLPFWorker.jobs.Has(which) && !KLPFWorker.jobs[which].Get("terminal_claimed", false)
			return false
		if NextAttempt > KLWV.FULL_BUILD_MAX_RETRIES {
			Entry["full_build_retry_revision"] := Revision
			Entry["full_build_retry_exhausted"] := true
			return false
		}
		Owner := Map("revision", Revision,
			"attempt", NextAttempt, "warm_store", MetricsDir)
		Entry["full_build_retry_owner"] := Owner
		Entry["full_build_retry_revision"] := Owner["revision"]
		if Entry.Has("full_build_retry_exhausted")
			Entry.Delete("full_build_retry_exhausted")
		if A_IsSuspended
			return KLWV_QueueFullBuildRetry(which, Epoch, Owner["attempt"], Owner)
	} finally Critical(PreviousCritical)
	return KLWV_ArmOwnedFullBuildRetry(which, Epoch, Owner, -KLWV.FULL_BUILD_RETRY_MS)
}

KLWV_RetireWarmWindow(Entry, Owner) {
	PreviousCritical := Critical("On")
	try {
		if Entry.Get("full_build_retry_owner", 0) != Owner
			return false
		Entry.Delete("full_build_retry_owner")
		if Entry.Has("pending_full_build_retry") && Entry["pending_full_build_retry"]["owner"] == Owner
			Entry.Delete("pending_full_build_retry")
		return true
	} finally Critical(PreviousCritical)
}

KLWV_ResumeWarmWindow(which, Entry, Epoch, Owner) {
	MetricsDir := Owner["warm_store"]
	if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir, Owner)
		return KLWV_RetireWarmWindow(Entry, Owner)
	Destination := KLPF_PrefetchPath(which, MetricsDir)
	Rearm := false
	PreviousCritical := Critical("On")
	try {
		if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir, Owner)
			|| Entry.Get("full_build_done", false)
			return KLWV_RetireWarmWindow(Entry, Owner)
		; New input does not revoke a terminal already admitted by this owner.
		; Its requested revision stays fixed; pending ingest drains after paint.
		if Owner.Get("launching", false)
			return true
		if KLPFWorker.jobs.Has(which) {
			Job := KLPFWorker.jobs[which]
			if Job["destination"] == Destination && Job["epoch"] == Epoch {
				if Owner.Get("generation", 0) == Job["generation"]
					return true
			}
			if Job.Get("terminal_claimed", false)
				Rearm := true ; Fresh debt waits for this terminal's reserved slot.
			else if Job["destination"] == Destination && Job["epoch"] == Epoch
				return KLWV_RetireWarmWindow(Entry, Owner)
			else
				Rearm := true ; The other store's active work retains its slot.
		}
		Revision := Entry.Get("ingest_revision", 0)
		if Owner["revision"] != Revision {
			; Only waiting work adopts the new committed input and its fresh budget.
			Owner["revision"] := Revision, Owner["attempt"] := 0
			Entry["full_build_retry_revision"] := Revision
			if Entry.Has("full_build_retry_exhausted")
				Entry.Delete("full_build_retry_exhausted")
			Pending := Entry.Get("pending_full_build_retry", 0)
			if (Pending is Map) && Pending["owner"] == Owner
				Pending["attempt"] := 0
		}
		if A_IsSuspended
			return KLWV_QueueFullBuildRetry(which, Epoch, Owner["attempt"], Owner)
		; This query reads only the reload registry. Temporary exclusion must
		; retain a retry: a refused successor leaves this exact window alive.
		Rearm := Rearm || KLPF_ReloadKeepsWorkersOut()
		if !Rearm {
			Entry["full_build_requested_revision"] := Owner["revision"]
			Owner["launching"] := true
		}
	} finally Critical(PreviousCritical)
	if Rearm
		return KLWV_ArmOwnedFullBuildRetry(which, Epoch, Owner, -KLWV.FULL_BUILD_RETRY_MS)
	Terminal := KLWV_OnWarmWindowTerminal.Bind(which, Entry, Epoch, MetricsDir, Owner)
	Started := false
	try Started := KLPF_RequestBuild(which, MetricsDir, "full", Epoch, Terminal, false)
	finally {
		PreviousCritical := Critical("On")
		try {
			if KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir, Owner)
				&& Started && KLPFWorker.jobs.Has(which) {
				Job := KLPFWorker.jobs[which]
				; RequestBuild can yield or finish synchronously. Never adopt a
				; replacement merely because it occupies the same dashboard slot.
				if Job["on_terminal"] == Terminal && Job["destination"] == Destination
					&& Job["epoch"] == Epoch
					Owner["generation"] := Job["generation"]
				else
					KLWV_RetireWarmWindow(Entry, Owner)
			}
			Owner.Delete("launching")
		} finally Critical(PreviousCritical)
	}
	if KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir, Owner) && !Started
		return KLWV_ArmOwnedFullBuildRetry(which, Epoch, Owner, -KLWV.FULL_BUILD_RETRY_MS)
	return Started
}

KLWV_OnWarmWindowTerminal(which, Entry, Epoch, MetricsDir, Owner, Status, SnapshotPath := "", *) {
	if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir, Owner)
		return KLWV_RetireWarmWindow(Entry, Owner)
	KLWV_RetireWarmWindow(Entry, Owner)
	return KLWV_DeliverWarmWindow(which, Entry, Epoch, MetricsDir, Status,
		Owner["attempt"], Owner["revision"], SnapshotPath)
}

KLWV_DeliverWarmWindow(which, Entry, Epoch, MetricsDir, Status, Attempt, BudgetRevision, SnapshotPath := "") {
	if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir)
		return false
	KLWV_SettleRebuildProgress(which, Epoch, Status)
	try {
		if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir)
			return false
		if !A_IsSuspended && Status = "incomplete" {
			; Show the partial read from its private stage, keep no complete
			; history from it, and let the bounded warm retry read again.
			Entry["full_build_done"] := false
			if KLWV_FirstPaintPush(which, Epoch, SnapshotPath)
				KLWV_CommitPaint(which, Epoch)
			return KLWV_QueueWarmWindow(which, Entry, Epoch, MetricsDir, Status, Attempt, BudgetRevision)
		}
		if A_IsSuspended || Status != "ok"
			return KLWV_QueueWarmWindow(which, Entry, Epoch, MetricsDir, Status, Attempt, BudgetRevision)
		Pushed := KLWV_FirstPaintPush(which, Epoch)
		if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir)
			return false
		if !Pushed
			return KLWV_QueueWarmWindow(which, Entry, Epoch, MetricsDir, "push failed", Attempt, BudgetRevision)
		PreviousCritical := Critical("On")
		try {
			if !KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir)
				return false
			if A_IsSuspended
				return KLWV_QueueWarmWindow(which, Entry, Epoch, MetricsDir, "ok", Attempt, BudgetRevision)
			return KLWV_CommitPaint(which, Epoch, true)
		} finally Critical(PreviousCritical)
	} finally {
		if KLWV_WarmOwnsWindow(which, Entry, Epoch, MetricsDir)
			KLWV_ScheduleIngestDrain(which, Epoch)
	}
}
