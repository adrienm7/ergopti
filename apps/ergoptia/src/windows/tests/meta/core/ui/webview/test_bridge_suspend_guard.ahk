; tests/meta/core/ui/webview/test_bridge_suspend_guard.ahk

; ==============================================================================
; MODULE: WebView2 Message Bridge Suspend Guard Meta Test
; DESCRIPTION:
; Regression guard for finding F29: _LLM_MBW_OnWebMessage (model browser) and
; _CLW_OnWebMessage (changelog) are WebMessageReceived COM callbacks, which
; bypass native Suspend() entirely -- same exposure class as the async updater
; callbacks guarded by test_updater_callback_suspend_guard.ahk. Without an
; explicit A_IsSuspended check, a paused driver would still let the
; model-browser bridge's select_model action write config and mutate the live
; LLM engine (LLM_Menu_SetModel), and let the changelog bridge's fetch action
; dispatch a network request and mutate module state -- violating the
; "pause = tout éteint" invariant.
;
; SCOPE: source introspection of ai/ui/model_browser/init.ahk and
; updater/ui/changelog/init.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0


; ======================================================================
; ======================================================================
; ======= 1/ Model browser bridge guards A_IsSuspended before mutating =
; ======================================================================
; ======================================================================

_WBSG_CheckModelBrowserGuard() {
	Body := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_OnWebMessage"))
	Assert(Body != "", "_LLM_MBW_OnWebMessage must exist in ai/ui/model_browser/init.ahk")

	; A pause stops typing, not configuration (EDD-1, maintainer 2026-11-12): the
	; model page chooses, downloads and removes a model while paused, as on
	; macOS, so neither the handler nor its deferred continuations read the
	; pause; the prediction runtime they feed waits for the resume itself.
	for _, Fn in ["_LLM_MBW_OnWebMessage", "_LLM_MBW_RunAction", "_LLM_MBW_ApplyModel"]
		AssertEqual(0, InStr(_StripFullLineComments(_DriverFuncBody(Fn)), "A_IsSuspended"),
			Fn . " is a configuration path: a paused driver still applies it (EDD-1)")

	; The model application moved OUT of this handler in F-27: doing it inline
	; released the WebMessageReceived subscription that was still dispatching and
	; then destroyed the host window, an uncatchable access-violation class.
	CallPos := InStr(Body, "_LLM_MBW_ApplyModel")
	Assert(CallPos > 0,
		"_LLM_MBW_OnWebMessage must still dispatch a select_model action, now via the deferred _LLM_MBW_ApplyModel hand-off")

	Apply := _DriverFuncBody("_LLM_MBW_ApplyModel")
	Assert(Apply != "", "_LLM_MBW_ApplyModel must exist — it is where the select_model action now lands")
	Assert(InStr(Apply, "LLM_Menu_SetModel(") > 0,
		"_LLM_MBW_ApplyModel must call LLM_Menu_SetModel(...) — moving the call out of the COM callback must not lose it")
	Assert(InStr(Apply, "_LLM_MBW_OnClose(") > 0,
		"_LLM_MBW_ApplyModel must close the browser before applying the model, preserving the original ordering")
}
Test("model browser: a paused driver still chooses a model through the deferred hand-off (webview-bridge-suspend-guard)",
	_WBSG_CheckModelBrowserGuard)





; ===============================================================================
; ===============================================================================
; ======= 2/ Changelog bridge guards captured pause state before mutating =======
; ===============================================================================
; ===============================================================================

_WBSG_CheckChangelogGuard() {
	Body := _DriverFuncBody("_CLW_OnWebMessage")
	Assert(Body != "", "_CLW_OnWebMessage must exist in updater/ui/changelog/init.ahk")

	CapturePos := InStr(Body, "_Updater_ReadManualBridgeMessage(")
	ReadPos := CapturePos > 0 ? InStr(Body, "TryGetWebMessageAsString()", , CapturePos) : 0
	PolicyPos := ReadPos > 0
		? InStr(Body, "_Updater_RequestMayPublish(Request)", , ReadPos)
		: 0
	CallPos := InStr(Body, "_CLW_FetchAndInject(")
	Assert(CallPos > 0, "_CLW_OnWebMessage must still call _CLW_FetchAndInject(...) on a ready/fetch action")
	Assert(CapturePos > 0 and ReadPos > CapturePos
		and PolicyPos > ReadPos and CallPos > PolicyPos,
		"_CLW_OnWebMessage must capture its request before the yielding COM read, then revalidate it (channel and validity; a pause no longer refuses, UPD-2) before a fetch mutates channel/network state")
}
Test("changelog: _CLW_OnWebMessage guards captured pause provenance before fetch mutation (webview-bridge-suspend-guard)",
	_WBSG_CheckChangelogGuard)

_WBSG_CheckKeystatsGuard() {
	Body := _DriverFuncBody("KLWV_OnWebMessage")
	Assert(Body != "", "KLWV_OnWebMessage must exist in metrics/engine/view/webview.ahk")
	SuspendPos := InStr(Body, "A_IsSuspended")
	BuildPos := InStr(Body, "KLPF_RequestBuild(")
	Assert(SuspendPos > 0 && BuildPos > SuspendPos,
		"KLWV_OnWebMessage must reject suspended WebMessages before Refresh/Clear can launch keystats projection workers")
}
Test("keystats WebView: paused messages cannot rebuild metrics", _WBSG_CheckKeystatsGuard)

; The whole cluster has ONE mechanism behind it: core/ui/engine/webview/utils.ahk defines a
; WebViewHost factory that handles every documented gotcha correctly — and has
; zero consumers. All 14 windows are hand-rolled copies, so each cross-cutting
; guard was applied only to the sites its regression test happened to name.
;
; These tests are therefore written as CLASS LOOPS over every host, not as
; assertions about the sites that were broken. That shape is the actual fix:
; it makes the next hand-rolled window fail the suite instead of silently
; inheriting the omission.
;
; F-25  Only 2 of 9 WebMessageReceived handlers enforced suspend policy. COM
; callbacks bypass native Suspend, so a paused driver still let a page
; click write config, re-register hotstrings, or (onboarding) launch an
; elevated UAC driver install. Most handlers use a direct guard; the
; updater bridges (changelog, update prompt notes) capture immutable
; AHK-14 provenance before their yielding COM read and revalidate actions
; afterward. Both deliberately exempt `ready`: gating page-lifecycle
; Every WebMessageReceived handler in the driver, DERIVED from source.
;
; This was a hardcoded list of nine names guarded by "Checked >= 9" — an
; assertion that can only ever compare the list against itself, so it was
; tautological. It missed two of the eleven handlers actually registered, which
; is the exact failure this whole file was written to prevent: an invariant
; applied to the sites a list happens to name rather than to the class.
;
; Both registration spellings are matched: the direct
; `.WebMessageReceived(Handler)` form and the `.Bind(...)` form KLWV uses.
_A0720WV_MessageHandlers() {
	Src := _DriverSourceNoComments()
	Seen := Map()
	Out := []
	Pos := 1
	while (Pos := RegExMatch(Src, "WebMessageReceived\(\s*([A-Za-z0-9_]+)", &m, Pos)) {
		Name := m[1]
		; core/ui/engine/webview/utils.ahk's WebViewHost registers a BOUND METHOD
		; (this._OnWebMessage.Bind(this)), which resolves to the token "this" and
		; has no top-level function body to look up. That factory has zero
		; consumers — every window is a hand-rolled copy, which is the whole
		; reason this file exists — so skipping it loses no coverage.
		if (Name = "this")
			Name := ""
		if (Name != "" and !Seen.Has(Name)) {
			Seen[Name] := true
			Out.Push(Name)
		}
		Pos += StrLen(m[0])
	}
	; Hosts that register through their own subscription owner forward a
	; parameter named Handler: the real handler is the one each owner receives
	; for its "message" kind (or its only kind).
	if Seen.Has("Handler") {
		Seen.Delete("Handler")
		Kept := []
		for Name in Out
			if (Name != "Handler")
				Kept.Push(Name)
		Out := Kept
		Pos := 1
		while (Pos := RegExMatch(Src, '\b\w+_Subscribe\(\s*\w+\s*,\s*(?:"message"\s*,\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*(?:\.Bind\(|\))', &m, Pos)) {
			Name := m[1]
			; The owner's own declaration forwards the parameter itself.
			if (Name != "Handler" && !Seen.Has(Name)) {
				Seen[Name] := true
				Out.Push(Name)
			}
			Pos += StrLen(m[0])
		}
	}
	return Out
}

; The updater bridges (the Versions window and the update prompt's notes pane)
; share one suspend policy instead of a bare A_IsSuspended read: provenance is
; captured before the yielding COM read, and every action is revalidated after it.
_A0720WV_ManualBridgeHasSuspendPolicy(Fn, Body) {
	ReadPos := InStr(Body, "_Updater_ReadManualBridgeMessage(")
	PolicyPos := InStr(Body, "_Updater_RequestMayPublish(Request)")
	UrlPos := InStr(Body, "_Updater_OpenManualUrl(")
	Assert(ReadPos > 0 and PolicyPos > ReadPos,
		Fn . " must preserve entry-time suspend provenance across its yielding COM read and revalidate it before actions")
	Assert(UrlPos > PolicyPos,
		Fn . " must apply the shared suspend policy before opening a URL")
	if (Fn == "_CLW_OnWebMessage")
		Assert(InStr(Body, "_CLW_FetchAndInject(") > PolicyPos,
			"_CLW_OnWebMessage must apply the shared suspend policy before every mutating bridge action")

	Reader := _DriverFuncBody("_Updater_ReadManualBridgeMessage")
	Assert(Reader != "",
		"_Updater_ReadManualBridgeMessage must exist — it is the updater bridges' suspend-policy owner")
	CapturePos := InStr(Reader, "_Updater_NewRequestContext(")
	YieldPos := InStr(Reader, "ReadFn.Call()")
	Assert(CapturePos > 0 and YieldPos > CapturePos,
		"the updater bridges must capture AHK-14 provenance before the COM message read can yield")
}

; A pause stops typing, not configuration (EDD-1, maintainer decision
; 2026-11-12): these configuration pages save while suspended, so their
; handlers must NOT gate on A_IsSuspended (edd1-paused-writes). Every other
; handler keeps its guard until its own page joins this list. The update window
; joined it with the install itself: what the user asks for during a pause is
; done (update-asked-while-paused, maintainer decision 2026-12-29).
_A0720WV_ConfigurationHandlers() {
	return Map("_HsEdWeb_OnWebMessage", true, "_PiEdWeb_OnWebMessage", true,
		"_PromptEdWeb_OnWebMessage", true, "_PathsEdWeb_OnWebMessage", true,
		"_HCWWeb_OnWebMessage", true, "_ActPickWeb_OnWebMessage", true,
		"_LayMgrWeb_OnWebMessage", true, "_LLM_MBW_OnWebMessage", true,
		"_UpdateCheck_OnWebMessage", true)
}

; Whether a handler reads the pause, itself or through the fence of its window: a
; window that also shows an update of the app lets that one go on.
_A0720WV_ReadsThePause(Body) {
	if InStr(Body, "A_IsSuspended")
		return true
	return RegExMatch(Body, "\b(\w+_PauseFenced)\(\)", &Fence)
		&& InStr(_StripFullLineComments(_DriverFuncBody(Fence[1])), "A_IsSuspended") > 0
}

_A0720WV_EveryHandlerIsSuspendGuarded() {
	Checked := 0
	Configuration := _A0720WV_ConfigurationHandlers()
	for _, Fn in _A0720WV_MessageHandlers() {
		Body := _DriverFuncBody(Fn)
		Assert(Body != "", Fn . " must exist — if a host was renamed, update this list rather than dropping the handler from the invariant")
		if Configuration.Has(Fn)
			Assert(InStr(Body, "A_IsSuspended") == 0,
				Fn . " acts during a pause: a suspended driver still does what its page asks (EDD-1, update-asked-while-paused)")
		else if InStr(Body, "_Updater_ReadManualBridgeMessage(")
			_A0720WV_ManualBridgeHasSuspendPolicy(Fn, Body)
		else
			Assert(_A0720WV_ReadsThePause(Body),
				Fn . " must gate on A_IsSuspended: WebMessageReceived is a COM callback and bypasses native Suspend, which only disarms hotkeys, so a paused driver would still let a page click write config, re-register hotstrings or launch an elevated install")
		Checked += 1
	}
	; A floor, not a tautology: the previous ">= 9" compared a hardcoded list
	; against its own length and could never fail. Twelve handlers are registered
	; today, so a drop below that means a host lost its registration.
	Assert(Checked >= 12,
		"every WebView2 message handler must be covered by this invariant (found " . Checked . ") — the cluster this guards exists precisely because each guard was applied only to the sites its test named")
}
Test("webview: every message handler honours the suspend invariant (F-25)",
	_A0720WV_EveryHandlerIsSuspendGuarded)


; The guard must not swallow page-lifecycle signals. Dropping `ready` is how the
; model browser ended up with a permanently empty table (F-32's class).
_A0720WV_ReadyIsNotGatedAway() {
	; The configuration pages no longer gate at all (EDD-1); the onboarding,
	; which can launch an elevated install, keeps its guard.
	for _, Fn in ["_OnbWeb_OnWebMessage"] {
		Body := _DriverFuncBody(Fn)
		if (Body == "" or InStr(Body, "ready") = 0)
			continue
		Assert(RegExMatch(Body, 'A_IsSuspended\s*&&\s*Action\s*!=\s*"ready"') > 0,
			Fn . " must exempt the `ready` page-lifecycle signal from its suspend guard — gating it strands the SafetyFlush and leaves the page permanently un-initialised, which is a different bug than the one the guard fixes")
	}
}
Test("webview: the suspend guard exempts page-lifecycle signals (F-25)",
	_A0720WV_ReadyIsNotGatedAway)

; Every tray row stays live under a pause (EDD-1), so a click reaches these
; entry points while paused. Each one that still refuses then tells the user
; that the action waits for the resume: a refusal that reached only the log made
; the click look dead (paused-refusal-notice).
_WBSG_PausedRefusalsAreTold() {
	; The configuration editors left this list when they stopped refusing
	; (EDD-1): what remains waits for the resume because it acts on input or
	; sends a prediction request.
	for _, Fn in ["_OnbWeb_OnWebMessage", "KLWV_OnWebMessage",
			"_HS_ToggleProgrammableHotstrings", "GestureAutoConfigureAction",
			"_LLM_Menu_TestActiveApiEntry"] {
		Body := _StripFullLineComments(_DriverFuncBody(Fn))
		GuardPos := InStr(Body, "A_IsSuspended")
		Assert(GuardPos > 0, Fn . " must keep its pause guard")
		Assert(RegExMatch(Body, "s)A_IsSuspended[^\n]*\{\s*NotifyPausedRefusal\(", , GuardPos) > 0,
			Fn . " must tell the user that the action waits for the resume, not refuse silently")
	}
}
Test("webview and menu: a click refused while paused is told (paused-refusal-notice)",
	_WBSG_PausedRefusalsAreTold)

; The tray's « Test a prediction » refuses while paused through the manual
; prediction refusal, whose tooltip paints nothing under a pause: the paused
; notice tells it instead (paused-refusal-notice).
_WBSG_PausedManualPredictionIsTold() {
	Body := _StripFullLineComments(_DriverFuncBody("_LLM_Menu_ShowManualPredictionRefusal"))
	Assert(RegExMatch(Body, 's)Reason\s*==\s*"paused"[^\n]*\{\s*NotifyPausedRefusal\(') > 0,
		"a manual prediction refused while paused must be told by the paused notice")
}
Test("menu: a test prediction refused while paused is told (paused-refusal-notice)",
	_WBSG_PausedManualPredictionIsTold)
