; metrics/ui/menu/actions.ahk

; ==============================================================================
; MODULE: Tray Menu / Metrics Actions
; DESCRIPTION:
; Click-handler actions for the Metrics submenu: privacy-filter toggles, WPM widget toggles, the app-exclusion picker and the master metrics enable/disable toggle.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================




; Metrics preferences publish from the configuration gateway only after the
; candidate is durable. A refused commit never reaches the follow-up effect: a
; terminal transition that refuses it must not receive a nested request from
; the losing menu callback.
; @param Committed {Integer} The gateway's result.
; @param EffectFn {Func} The follow-up effect; its result must be exactly 1.
; @param What {String} The effect, for the log.
; @returns {Boolean} True once the follow-up effect ran.
_MetricsEffectAfterCommit(Committed, EffectFn, What) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _MetricsEffectAfterCommit(Committed, EffectFn, What)
		finally Critical(InheritedCritical)
	}
	if !(Committed is Integer) || Committed != 1
		return false
	try Done := EffectFn.Call()
	catch as Err {
		try LoggerError("MetricsMenu",
			"Could not {1} after the durable metrics preference commit: {2}.",
			What, Err.Message)
		return false
	}
	return (Done is Integer) && Done == 1
}

; The reload is the fallback of the metrics master switch (_MetricsSetEnabledLive).
_MetricsReloadAfterCommit(Committed, ReloadFn := 0) {
	return _MetricsEffectAfterCommit(Committed,
		HasMethod(ReloadFn, "Call") ? ReloadFn : () => ReloadPreservingSuspend(), "reload")
}

; Every other metrics preference is read where it is used, so its commit is
; live: the privacy filters and the excluded applications at each keystroke
; (MF_ShouldFilterFor, the keystats context stamp), the cipher by the
; finalized KL_Enc_SetEnabled. Only the tray follows (menu-live-apply-2026-12-09).
_MetricsFollowAfterCommit(Committed, RebuildFn := 0) {
	return _MetricsEffectAfterCommit(Committed,
		() => (MenuFollowLiveChange("MetricsMenu", RebuildFn) ? 1 : 0), "rebuild the tray")
}

_MetricsToggleFilterLive(Prop, WriterFn := 0, NotifyFn := 0,
		RebuildFn := 0) {
	Committed := MF_CommitFilterToggle(Prop, WriterFn, NotifyFn)
	if (Committed is Integer) && Committed == 1
		LoggerInfo("MetricsMenu", "Metrics filter '{1}' switched {2} live, without a reload.",
			Prop, MetricsFilters.%Prop% ? "on" : "off")
	return _MetricsFollowAfterCommit(Committed, RebuildFn)
}

ToggleFilterPrivate(*) {
	return _MetricsToggleFilterLive("private_browsing")
}

ToggleFilterSecureField(*) {
	return _MetricsToggleFilterLive("secure_field")
}

ToggleFilterSystemAuth(*) {
	return _MetricsToggleFilterLive("system_auth")
}

; At-rest encryption of the typed-text columns. Refuses to enable when no key can
; be derived on this machine — a box that reports encryption while nothing
; encrypts is exactly the macOS defect this feature set out to fix.
;
; The commit's finalizer already switches the cipher; the rows ALREADY in
; data.sql are converted by the posture sync the boot also requests, armed here
; on a timer so the pass never runs on this menu stack. Before, the handler
; reloaded and the successor's boot requested that sync.
ToggleAtRestEncryption(*) {
	return _MetricsToggleEncryptionLive()
}

; @param SyncFn {Func} Replaces the posture sync request in tests.
_MetricsToggleEncryptionLive(WriterFn := 0, NotifyFn := 0,
		RebuildFn := 0, ApplyFn := 0, AvailableFn := 0, SyncFn := 0) {
	Was := !!MetricsFilters.encrypt
	Committed := MF_CommitEncryptionToggle(WriterFn, NotifyFn, ApplyFn,
		AvailableFn)
	if !(Committed is Integer) || Committed != 1
		return false
	if (!!MetricsFilters.encrypt != Was) {
		LoggerInfo("MetricsMenu", "At-rest encryption switched {1} live; the stored rows follow in the background.",
			MetricsFilters.encrypt ? "on" : "off")
		if HasMethod(SyncFn, "Call")
			SyncFn.Call()
		else if Keystats.initialized
			KL_Mig_RequestPostureSync(1)
	}
	return _MetricsFollowAfterCommit(Committed, RebuildFn)
}

; WPM commands persist first, then let the shared renderer rebuild the tray.
; Keep durable I/O and native effects outside inherited Critical sections.
_MET_RebuildWidgetMenu(RebuildFn := 0) {
	try {
		Rebuilt := HasMethod(RebuildFn, "Call") ? RebuildFn.Call() : RebuildTrayMenu()
		return (Rebuilt is Integer) && Rebuilt == 1
	} catch as Err {
		try LoggerError("MetricsMenu", "WPM menu rebuild failed: {1}.", Err.Message)
		return false
	}
}

_ToggleWpmWidget(ToggleFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ToggleWpmWidget(ToggleFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	Toggled := HasMethod(ToggleFn, "Call") ? ToggleFn.Call() : WPMWidget_Toggle()
	if !(Toggled is Integer) || Toggled != 1
		return false
	return _MET_RebuildWidgetMenu(RebuildFn)
}

; Starts or ends placing the widget by hand, then retick the menu row. The
; widget's own done button ends the edit through _WPMWidget_EditDone.
_ToggleWpmWidgetEdit(EditFn := 0, RebuildFn := 0) {
	Wanted := !WPMWidget.editing
	Applied := HasMethod(EditFn, "Call") ? EditFn.Call(Wanted) : WPMWidget_SetEditing(Wanted)
	if Applied != true
		return false
	return _MET_RebuildWidgetMenu(RebuildFn)
}

_ToggleWpmWidgetColors(WriterFn := 0, NotifyFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ToggleWpmWidgetColors(WriterFn, NotifyFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	if !WPMWidget_ToggleColorsConfig(WriterFn, NotifyFn)
		return false
	return _MET_RebuildWidgetMenu(RebuildFn)
}

; The notification-area readout rows: persist, apply, then repaint the ticks.
_ToggleWpmTrayReadout(ToggleFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ToggleWpmTrayReadout(ToggleFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	Toggled := HasMethod(ToggleFn, "Call") ? ToggleFn.Call() : WPMTrayReadout_Toggle()
	if !(Toggled is Integer) || Toggled != 1
		return false
	return _MET_RebuildWidgetMenu(RebuildFn)
}

_ToggleWpmTrayReadoutColors(ToggleFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ToggleWpmTrayReadoutColors(ToggleFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	Toggled := HasMethod(ToggleFn, "Call") ? ToggleFn.Call() : WPMTrayReadout_ToggleColors()
	if !(Toggled is Integer) || Toggled != 1
		return false
	return _MET_RebuildWidgetMenu(RebuildFn)
}

; Detached native surfaces remain owned until actual destruction is observed.
class _METWpmRetiredSurfaces {
	static pending := []
}

_MET_WpmRetirePending() {
	PreviousCritical := Critical("On")
	try Pending := _METWpmRetiredSurfaces.pending.Clone()
	finally Critical(PreviousCritical)
	for Record in Pending {
		PreviousCritical := Critical("On")
		try {
			if Record.closing
				continue
			Record.closing := true
		} finally Critical(PreviousCritical)
		Done := false
		try {
			Window := Record.window, Hwnd := Record.hwnd
			if Hwnd && !WMHandleExists(Hwnd)
				Done := true
			else if Hwnd && (Other := GuiFromHwnd(Hwnd)) is Gui && Other != Window
				Done := true
			else {
				Destroyed := false
				try {
					Window.Destroy()
					Destroyed := true
				}
				if (!Hwnd && Destroyed) || (Hwnd && !WMHandleExists(Hwnd))
					Done := true
				else if Hwnd && (Other := GuiFromHwnd(Hwnd)) is Gui && Other != Window
					Done := true
			}
		} finally {
			PreviousCritical := Critical("On")
			try {
				Record.closing := false
				if Done {
					Count := _METWpmRetiredSurfaces.pending.Length
					Loop Count {
						Index := Count - A_Index + 1
						if _METWpmRetiredSurfaces.pending[Index] == Record
							_METWpmRetiredSurfaces.pending.RemoveAt(Index)
					}
				}
			} finally Critical(PreviousCritical)
		}
	}
}

_ToggleWpmWidgetGraph(WriterFn := 0, NotifyFn := 0, HideFn := 0,
		ShowFn := 0, RebuildFn := 0, StoreFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ToggleWpmWidgetGraph(WriterFn, NotifyFn, HideFn, ShowFn,
			RebuildFn, StoreFn)
		finally Critical(InheritedCritical)
	}
	; Commit graph and anchor together before destroying the live surface.
	if !WPMWidget_ToggleGraphConfig(WriterFn, NotifyFn, StoreFn)
		return false
	PreviousCritical := Critical("On")
	try {
		WasVisible := WPMWidget.visible
		ExpectedRevision := WPMWidget._visibility_revision
		OldCompact := WPMWidget._gui, OldGraph := WPMWidget._graph_gui
	} finally Critical(PreviousCritical)
	if WasVisible {
		if HasMethod(HideFn, "Call")
			HideFn.Call()
		else
			ExpectedRevision := WPMWidget_Hide()
	}
	PreviousCritical := Critical("On")
	try {
		; A public Show already superseded this old action during Hide.
		Superseded := !HasMethod(HideFn, "Call") && WPMWidget._visibility_revision != ExpectedRevision
		if !Superseded {
			for Window in [OldCompact, OldGraph] {
				if !IsObject(Window)
					continue
				Hwnd := 0
				if Window is Gui
					try Hwnd := Window.Hwnd
				_METWpmRetiredSurfaces.pending.Push({window: Window, hwnd: Hwnd, closing: false})
			}
			if WPMWidget._gui == OldCompact {
				WPMWidget._gui := false
				WPMWidget._lbl_wpm := false, WPMWidget._lbl_unit := false
				WPMWidget._lbl_strip := false
			}
			if WPMWidget._graph_gui == OldGraph
				WPMWidget._graph_gui := false
		}
	} finally Critical(PreviousCritical)
	if !Superseded
		_MET_WpmRetirePending()
	if WasVisible && (HasMethod(HideFn, "Call") || WPMWidget._visibility_revision == ExpectedRevision) {
		if HasMethod(ShowFn, "Call")
			ShowFn.Call()
		else
			WPMWidget_Show(ExpectedRevision)
	}
	return _MET_RebuildWidgetMenu(RebuildFn)
}

OpenMetricsAppPicker(*) {
	AppPicker_Show(Map(
		"owner",    "metrics:disabled_apps",
		"durable",  true,
		"title",    t("dialog.metrics.exclude_title"),
		"prompt",   t("dialog.metrics.exclude_prompt"),
		"ok_label", t("dialog.metrics.exclude_ok"),
		"initial",  MF_DisabledList(),
		"on_save",  OnMetricsAppPickerSave
	))
}

OnMetricsAppPickerSave(Selected, Receipt) {
	return _MetricsSaveAppPickerLive(Selected, 0, 0, 0, Receipt)
}

_MetricsSaveAppPickerLive(Selected, WriterFn := 0, NotifyFn := 0,
		RebuildFn := 0, Receipt := 0) {
	; The picker result is normalized into a detached Map by the owned builder;
	; the live exclusion lookup remains unchanged while config.toml is written.
	Committed := MF_CommitDisabledApps(Selected, WriterFn, NotifyFn, Receipt)
	Applied := _MetricsFollowAfterCommit(Committed, RebuildFn)
	Outcome := Receipt is Map && Receipt.Get("durable_mode", false) ? AppPicker_DurableResult(Receipt) : 0
	if Outcome is Map
		Outcome["applied"] := Applied
	return Applied
}

; The master switch follows in place once committed (MetricsMasterFollow). A
; follow that refuses falls back to the reload, whose boot reads the committed
; preference: the files are the truth.
; @param Target {Boolean} The switch's new state.
; @param FollowFn {Func} Receives the new state and returns true once the driver
;     follows it; 0 means MetricsMasterFollow.
; @returns {Boolean} True once the switch is applied, live or by the reload.
_MetricsSetEnabledLive(Target, WriterFn := 0, NotifyFn := 0, FollowFn := 0,
		ReloadFn := 0, RebuildFn := 0) {
	Committed := MS_CommitPreference("enabled", Target, WriterFn, NotifyFn)
	if !HasMethod(FollowFn, "Call")
		FollowFn := MetricsMasterFollow
	if _MetricsEffectAfterCommit(Committed,
			() => (FollowFn.Call(MetricsShortcuts.enabled) ? 1 : 0), "follow the metrics master switch") {
		LoggerInfo("MetricsMenu", "Metrics switched {1} live, without a reload.",
			MetricsShortcuts.enabled ? "on" : "off")
		return _MetricsFollowAfterCommit(Committed, RebuildFn)
	}
	if !(Committed is Integer) || Committed != 1
		return false
	LoggerError("MetricsMenu", "Metrics could not switch {1} in place; reloading.",
		MetricsShortcuts.enabled ? "on" : "off")
	return _MetricsReloadAfterCommit(Committed, ReloadFn)
}

; Starts or stops every metrics producer in place, the work the boot does for
; metrics and the shutdown drain undoes: the focus snapshot, keystats and its
; capture modules (KL_Init, KL_CaptureStart, KL_LiveStop), the WPM widget and
; the dashboards' sidecar warm-up. Nothing is added on the per-key path: the
; capture subscribes to the shared hook exactly as at boot, and while metrics
; are off nothing of it is subscribed, as after a boot with metrics off.
; @param Enabled {Boolean} The committed switch.
; @returns {Boolean} True once the driver follows the switch.
MetricsMasterFollow(Enabled) {
	global _ConfigDir
	if !Enabled {
		if !KL_LiveStop()
			return false
		MF_StopFocusRefresh()
		WPMWidget_StandDown()
		return true
	}
	; Paused, the focus refresh is armed by the resume, which reads the switch.
	MF_StartFocusRefresh()
	MetricsDir := KL_MetricsDirFor(_ConfigDir)
	if !KL_Init(MetricsDir)
		return false
	Refused := KL_CaptureStart()
	if Refused.Length {
		for Label in Refused
			LoggerError("Keystats", "The {1} capture refused to start.", Label)
		return false
	}
	if WPMWidget.visible
		WPMWidget_BootShow()
	KLWV_WarmSchedule(MetricsDir, KLWV.WARM_START_DELAY_MS)
	return true
}

; Flip the global keystats feature with a warning dialog before enabling.
ToggleMetricsEnabled() {
	if MetricsShortcuts.enabled {
		; Disabling — no warning needed, just confirm.
		res := Ui_MsgBox(
			t("dialog.metrics.disable_confirm"),
			t("dialog.metrics.title"),
			"OKCancel Icon?"
		)
		if (res != "OK")
			return
		return _MetricsSetEnabledLive(false)
	}

	; Enabling — explicit warning, OK is the dangerous action. The metrics
	; folder lives under the user-resolved _ConfigDir (paths.toml override
	; honoured) so the displayed path matches reality, even when the user
	; has relocated their config.
	global _ConfigDir
	metrics_path := KL_MetricsDirFor(_ConfigDir)
	warn := Format(t("dialog.metrics.enable_warning"), metrics_path)
	; Icon! = exclamation triangle (warning). Iconx is the red error stop
	; sign and was the wrong choice for a "you are about to enable a
	; logging feature" notice.
	res := Ui_MsgBox(warn, t("dialog.metrics.security_warning_title"), "OKCancel Icon!")
	if (res != "OK")
		return
	return _MetricsSetEnabledLive(true)
}
