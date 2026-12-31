; updater/ui/download_window/init.ahk

; ==============================================================================
; MODULE: Managed Download Failure Window
; DESCRIPTION:
; The live updater failure surface uses the shared download window and the
; existing native WebViewHost. Exact document, controller, window session and
; failure epoch checks precede action dispatch. Native receipts remain private.
; A pause closes nothing here: an update the user asked for fails, and starts
; again, during one. A request that waits for its end refuses in its own
; admission (IsCurrentFn), which every step asks.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\availability.ahk

; Configured into the updater's staging producer by root boot, never the page.
; @param Failure {Map} Native valid/reason/receipt envelope from the staging parser.
; @param Owner {Map} Exact private terminal updater request.
; @returns {Boolean} True when a current failure window is created or refreshed.
_Updater_ShowManagedDownloadFailure(Failure, Owner) {
	if (Failure["reason"] != "download" && Failure["reason"] != "deadline")
		|| !_Updater_ManagedFailureOwnerIsCurrent(Owner)
		return false
	return ManagedDownloadFailureWindow.Show(Failure["valid"] ? Failure["receipt"] : Map(), Owner,
		_Updater_ManagedFailureOwnerIsCurrent.Bind(Owner), _Updater_RetryManagedFailure.Bind(Owner))
}

; A delayed retirement may close only the same exact private request it captured.
; @param Owner {Map} Retired updater request.
_Updater_RetireManagedDownloadFailure(Owner) {
	Host := ManagedDownloadFailureWindow.Current
	if IsObject(Host) && Host.Failure.Owner == Owner
		Host.Close()
}

class ManagedDownloadFailureWindow extends WebViewHost {
	static Current := 0
	Building := false
	DocumentUrl := ""
	RenderedEpoch := 0
	RenderWork := 0
	RenderBudget := 0
	TimerFn := SetTimer
	TerminalClosedFn := 0

	static Show(Receipt, Owner, IsCurrentFn, RetryFn := 0, OwnedFolderFn := 0, SafeReport := false, TitleKey := "download_window.window_title", ClosedFn := 0) {
		_ManagedNetworkWindows_RequireInitialized()
		Existing := ManagedDownloadFailureWindow.Current
		if IsObject(Existing) {
			PublishFn := SafeReport ? Existing.Failure.PublishReport.Bind(Existing.Failure) : Existing.Failure.Publish.Bind(Existing.Failure)
			if Existing.Building || !PublishFn.Call(Receipt, Owner, IsCurrentFn, RetryFn, OwnedFolderFn)
				return false
			OldClosed := Existing.TerminalClosedFn
			Existing.TerminalClosedFn := ClosedFn
			Existing.Opts["Title"] := t(TitleKey)
			if HasMethod(OldClosed, "Call")
				OldClosed.Call()
			return Existing.Publish()
		}
		if WebViewHost._Instances.Has("download_window")
			return false
		WebViewHost._LoadManifest()
		Host := ManagedDownloadFailureWindow()
		Host.AppId := "download_window"
		Host.Failure := ManagedDownloadFailureSession()
		Host.Opts := Map("Title", t(TitleKey), "NoActivate", true, "RunsWhilePaused", true)
		Host.TerminalClosedFn := ClosedFn
		PublishFn := SafeReport ? Host.Failure.PublishReport.Bind(Host.Failure) : Host.Failure.Publish.Bind(Host.Failure)
		if !PublishFn.Call(Receipt, Owner, IsCurrentFn, RetryFn, OwnedFolderFn)
			return false
		; No native window stands in for the page (maintainer decision
		; 2026-11-21): without WebView2 the failure stays visible as a notice.
		if (WebView_UnavailableReason() != "") {
			ManagedNetworkFailureWindows_ShowNotice(Host.Failure.Report["message_key"], Host.Failure.IsCurrentFn)
			return false
		}
		if !Host._ReserveCurrent(Existing)
			return false
		MessageKey := Host.Failure.Report["message_key"], ProducerCurrent := Host.Failure.IsCurrentFn
		try Built := Host._Build()
		catch Any as Err {
			LoggerWarn("ManagedDownload", "The failure window could not be built (error_type={1}).", Type(Err))
			Built := false
		}
		if !Built || !Host._FailureIsCurrent(Owner, Host.Failure.Epoch) {
			UserClosed := Host.CloseRequested
			Host.Close()
			; No native window stands in for the page (maintainer decision
			; 2026-11-21): a failure the page could not show stays a notice.
			if !Built && !UserClosed
				ManagedNetworkFailureWindows_ShowNotice(MessageKey, ProducerCurrent)
			return false
		}
		PreviousCritical := Critical("On")
		try {
			Admitted := !WebViewHost._Instances.Has("download_window")
			if Admitted
				WebViewHost._Instances["download_window"] := Host
		} finally {
			Critical(PreviousCritical)
		}
		if !Admitted {
			Host.Close()
			return false
		}
		Host.Gui.OnEvent("Escape", (*) => Host.Close())
		return Host.Publish()
	}


	; Native admission probes may reenter Show before the build starts.
	; Reserve only if the captured singleton and the factory registry are unchanged.
	_ReserveCurrent(ExpectedExisting) {
		PreviousCritical := Critical("On")
		try {
			if ManagedDownloadFailureWindow.Current != ExpectedExisting || WebViewHost._Instances.Has(this.AppId)
				return false
			ManagedDownloadFailureWindow.Current := this
			return true
		} finally {
			Critical(PreviousCritical)
		}
	}

	; A distinct native origin for every host also fences retained controller caches.
	_VhostName() {
		return super._VhostName() . ".session" . this.Failure.Id
	}

	_Build() {
		this.Building := true
		this.DocumentPrefix := "https://" . this._VhostName() . "/ui/download_window/index.html?cb="
		try {
			return super._Build()
		} finally {
			this.Building := false
		}
	}

	_HostIsCurrent(ExpectedWindowEpoch) {
		; A closed or replaced window is never the current one.
		return !this.Building && ExpectedWindowEpoch == this.Epoch
			&& ManagedDownloadFailureWindow.Current == this
	}

	_NativeIsCurrent(ExpectedWindowEpoch) {
		return this._HostIsCurrent(ExpectedWindowEpoch) && this.DocumentUrl != ""
	}

	; Navigate is asynchronous: capture its admitted actual URL only after navigation.
	; Every subsequent callback and script uses this exact immutable document URL.
	_CaptureDocument(Source, ExpectedWindowEpoch) {
		if !this._HostIsCurrent(ExpectedWindowEpoch)
			return false
		if this.DocumentUrl != ""
			return Source == this.DocumentUrl
		if !RegExMatch(Source, "^\Q" . this.DocumentPrefix . "\E[0-9]+$")
			return false
		this.DocumentUrl := Source
		return true
	}


	; COM reads can pump replacement, navigation, or producer retirement.
	_DocumentIsCurrent(ExpectedWindowEpoch, ExpectedController) {
		try Source := ExpectedController.Source
		catch
			return false
		return this._NativeIsCurrent(ExpectedWindowEpoch) && this.WebView == ExpectedController
			&& Source == this.DocumentUrl
	}

	_PresentationAdmission(ExpectedWindowEpoch, ExpectedController, Owner, FailureEpoch) {
		Work := this.RenderWork
		if IsObject(Work) && Work.failure_epoch == FailureEpoch && this._RenderDeadlineRemaining(Work) == 0 {
			this._SurfaceNotice(FailureEpoch)
			return false
		}
		; The producer is asked last: reading the document may have retired it.
		return this._DocumentIsCurrent(ExpectedWindowEpoch, ExpectedController)
			&& this.Failure.IsCurrent(Owner, FailureEpoch)
	}

	_FailureIsCurrent(Owner, FailureEpoch) {
		return this._HostIsCurrent(this.Epoch) && this.Failure.IsCurrent(Owner, FailureEpoch)
	}

	_OnWebMessage(Handler, Args) {
		ExpectedWindowEpoch := this.Epoch
		if !this._HostIsCurrent(ExpectedWindowEpoch)
			return
		; The vendored wrapper creates a fresh sender facade for COM callbacks.
		; Compare its actual native pointer, not AHK wrapper object identity.
		if Handler.Ptr != this.WebView.Ptr
			return
		ExpectedController := this.WebView
		try Source := Args.Source
		catch
			return
		if !this._CaptureDocument(Source, ExpectedWindowEpoch)
			return
		try Raw := Args.TryGetWebMessageAsString()
		catch
			return
		if StrLen(Raw) > 2048 || _ManagedNetworkWindows_HasStoredNul(Raw)
			return
		if _ManagedNetwork_Equal(Raw, "ready") {
			this._FlushQueue()
			return
		}
		try Payload := JsonParse(Raw)
		catch
			return
		if !(Payload is Map)
			return
		this.TimerFn.Call(this.Deliver.Bind(this, ExpectedWindowEpoch, Payload, ExpectedController), -1)
	}

	_OnNavigationCompleted(Handler, Args) {
		try Source := this.WebView.Source
		catch
			return
		if this._CaptureDocument(Source, this.Epoch)
			this._FlushQueue()
	}

	Deliver(ExpectedWindowEpoch, Payload, ExpectedController := 0) {
		if !this._NativeIsCurrent(ExpectedWindowEpoch)
			return false
		if !IsObject(ExpectedController)
			ExpectedController := this.WebView
		if !this._DocumentIsCurrent(ExpectedWindowEpoch, ExpectedController)
			return false
		FailureEpoch := this.Failure.Epoch
		Owner := this.Failure.Owner
		CurrentFn := this._PresentationAdmission.Bind(this, ExpectedWindowEpoch, ExpectedController, Owner, FailureEpoch)
		if _ManagedNetwork_Equal(_ManagedNetwork_Get(Payload, "action"), "failure_rendered") {
			Session := _ManagedNetwork_Get(Payload, "session")
			Epoch := _ManagedNetwork_Get(Payload, "epoch")
			if !(Session is Integer) || Session != this.Failure.Id || !(Epoch is Integer) || Epoch != FailureEpoch
				|| !CurrentFn.Call()
				return false
			Work := this.RenderWork
			if !IsObject(Work) || Work.failure_epoch != FailureEpoch
				return false
			if !_ManagedNetworkWindows_True(_ManagedNetwork_Get(Payload, "ok")) {
				this._SurfaceNotice(FailureEpoch)
				return false
			}
			this.RenderedEpoch := FailureEpoch
			this._CancelRenderAcknowledgement()
			return true
		}
		try Accepted := this.Failure.Handle(Payload, CurrentFn)
		catch Any as Err {
			LoggerWarn("ManagedDownload", "The failure action was refused (error_type={1}).", Type(Err))
			Accepted := false
		}
		; A retry consumed the failure without publishing another: nothing is left to show.
		if this.Failure.Owner == 0
			this.Close()
		return Accepted
	}

	; Read actual translated bytes before the shared renderer runs; no language fallback.
	_LocaleScript() {
		return _ManagedNetworkWindows_LocaleScript()
	}

	Publish() {
		Owner := this.Failure.Owner
		FailureEpoch := this.Failure.Epoch
		if !this._FailureIsCurrent(Owner, FailureEpoch)
			return false
		Report := this.Failure.Report
		Js := "(function(){let ok=false;try{" . this._LocaleScript()
			. "window.clearNetworkFailure();setKind('app_update'," . JsonStringLiteral(this.Opts["Title"]) . ",null," . this.Failure.Id . ");"
			. "done(false,window._i18n_strings[" . JsonStringLiteral(Report["message_key"]) . "]);"
			. "ok=window.showNetworkFailure(" . ManagedNetworkFailureWindows_ReportJson(Report) . "," . this.Failure.Id . "," . FailureEpoch . ")===true;"
			. "}catch(error){ok=false;}makeHostBridge('dl_bridge')({action:'failure_rendered',session:"
			. this.Failure.Id . ",epoch:" . FailureEpoch . ",ok});})();"
		Work := {window_epoch: this.Epoch, failure_epoch: FailureEpoch, owner: Owner, js: Js}
		if this.Ready
			this.TimerFn.Call(this._RunFailureScript.Bind(this, Work), -1)
		else
			this.Queue.Push(Work)
		return true
	}

	_RunFailureScript(Work) {
		if !this._NativeIsCurrent(Work.window_epoch) || !this._DocumentIsCurrent(Work.window_epoch, this.WebView)
			|| !this.Failure.IsCurrent(Work.owner, Work.failure_epoch) || !this._ArmRenderAcknowledgement(Work)
			return false
		return WebView_RunScriptAsync(this.WebView, Work.js, "ManagedDownload.Failure",
			this._ScriptSettled.Bind(this, Work.failure_epoch))
	}


	; Retain the exact timer callback so teardown cancels its physical registration.
	_ArmRenderAcknowledgement(Work) {
		this._CancelRenderAcknowledgement()
		; The same failure shown again keeps the deadline of its first script.
		if !IsObject(this.RenderBudget) || this.RenderBudget.failure_epoch != Work.failure_epoch
			this.RenderBudget := {failure_epoch: Work.failure_epoch, start_tick: ManagedNetworkFailureWindows_Now(),
				duration_ms: ManagedNetworkFailureWindows_RenderAckTimeout()}
		Work.start_tick := this.RenderBudget.start_tick
		Work.duration_ms := this.RenderBudget.duration_ms
		Work.ack_timer := this._RenderAcknowledgementExpired.Bind(this, Work)
		this.RenderWork := Work
		Remaining := this._RenderDeadlineRemaining(Work)
		if Remaining == 0 {
			this._SurfaceNotice(Work.failure_epoch)
			return false
		}
		try this.TimerFn.Call(Work.ack_timer, -Remaining)
		catch Any as Err {
			LoggerWarn("ManagedDownload", "The rendering deadline could not be registered (error_type={1}).", Type(Err))
			this._SurfaceNotice(Work.failure_epoch)
			return false
		}
		return true
	}

	_RenderDeadlineRemaining(Work) {
		return TickRemaining64(Work.start_tick, Work.duration_ms, ManagedNetworkFailureWindows_Now())
	}

	_CancelRenderAcknowledgement() {
		Work := this.RenderWork
		this.RenderWork := 0
		return this._ReleaseRenderAcknowledgement(Work)
	}

	; Detach the self-capturing callback before physical cancellation can reenter.
	_ReleaseRenderAcknowledgement(Work) {
		if !IsObject(Work) || !Work.HasOwnProp("ack_timer")
			return true
		Timer := Work.ack_timer
		Work.DeleteProp("ack_timer")
		try this.TimerFn.Call(Timer, 0)
		catch Any as Err {
			LoggerWarn("ManagedDownload", "The rendering deadline could not be cancelled physically (error_type={1}).", Type(Err))
			return false
		}
		return true
	}

	_RenderAcknowledgementExpired(Work) {
		if this.RenderWork != Work
			return false
		Remaining := this._RenderDeadlineRemaining(Work)
		if Remaining > 0 {
			try this.TimerFn.Call(Work.ack_timer, -Remaining)
			catch
				return this._SurfaceNotice(Work.failure_epoch)
			return false
		}
		; A request that waits for the end of a pause gets no notice, and its expired
		; action consent retires all the same.
		return this._SurfaceNotice(Work.failure_epoch)
	}

	_ScriptSettled(FailureEpoch, NativeSucceeded) {
		if !NativeSucceeded
			this._SurfaceNotice(FailureEpoch)
	}

	; A page that cannot render its failure closes, and the failure stays a notice.
	_SurfaceNotice(FailureEpoch) {
		Detached := this._DetachForClose(FailureEpoch)
		if !IsObject(Detached)
			return false
		this._FinishClose(Detached)
		; The captured producer admission is separate from the retired presentation.
		return ManagedNetworkFailureWindows_ShowNotice(Detached.report["message_key"], Detached.producer_current)
	}

	_FlushQueue() {
		; A request that waits for the end of a pause keeps its failure queued.
		if this.DocumentUrl == "" || !this._FailureIsCurrent(this.Failure.Owner, this.Failure.Epoch)
			return
		this.Ready := true
		Queue := this.Queue
		this.Queue := []
		for Work in Queue
			this.TimerFn.Call(this._RunFailureScript.Bind(this, Work), -1)
	}

	_SafetyFlush() {
		if this.Ready || !this._HostIsCurrent(this.Epoch)
			return
		try Source := this.WebView.Source
		if IsSet(Source) && this._CaptureDocument(Source, this.Epoch)
			this._FlushQueue()
		else
			this._SurfaceNotice(this.Failure.Epoch)
	}

	; All private consent and work is detached before any cancellation or native call.
	; @param FailureEpoch {Integer} Only while the window still shows this failure; omitted, always.
	_DetachForClose(FailureEpoch := unset) {
		PreviousCritical := Critical("On")
		try {
			if IsSet(FailureEpoch) && (ManagedDownloadFailureWindow.Current != this
				|| this.Failure.Epoch != FailureEpoch || !(this.Failure.Report is Map))
				return 0
			Detached := {work: this.RenderWork, gui: this.Gui, building: this.Building,
				report: this.Failure.Report, producer_current: this.Failure.IsCurrentFn, closed_fn: this.TerminalClosedFn}
			this.RenderWork := 0
			this.TerminalClosedFn := 0
			this.Failure.Close()
			if ManagedDownloadFailureWindow.Current == this
				ManagedDownloadFailureWindow.Current := 0
			if WebViewHost._Instances.Get(this.AppId, 0) == this
				WebViewHost._Instances.Delete(this.AppId)
			return Detached
		} finally {
			Critical(PreviousCritical)
		}
	}

	_FinishClose(Detached) {
		if HasMethod(Detached.closed_fn, "Call")
			Detached.closed_fn.Call()
		this._ReleaseRenderAcknowledgement(Detached.work)
		if Detached.building {
			try Detached.gui.Hide()
			return
		}
		this._Reset(true)
		try Detached.gui.Destroy()
		this.Gui := 0
	}

	Close() {
		; Closed while it opens: the opening stops at its next step, without a notice.
		if this.BuildActive
			this.CloseRequested := true
		this._FinishClose(this._DetachForClose())
	}
}

; Safe causes transfer from a completed request into an exact native host intent.
class ManagedNetworkTerminalFailure {
	static Owners := Map()
	static Intents := Map()

	static Current(Scope, Owner) {
		if this.Owners.Get(Scope, 0) != Owner
			return false
		try Admitted := _ManagedNetworkWindows_True(Owner.CurrentFn.Call())
		catch
			Admitted := false
		return Admitted && this.Owners.Get(Scope, 0) == Owner
	}

	static Invalidate(Scope, Expected) {
		PreviousCritical := Critical("On")
		try {
			if this.Owners.Get(Scope, 0) == Expected
				this.Owners.Delete(Scope)
		} finally Critical(PreviousCritical)
	}

	static Retire(Scope, Expected := 0) {
		if !IsObject(Expected)
			this.Intents[Scope] := this.Intents.Get(Scope, 0) + 1
		return this._RetireOwner(Scope, Expected)
	}

	static _RetireOwner(Scope, Expected := 0) {
		Owner := this.Owners.Get(Scope, 0)
		if !IsObject(Owner) || (IsObject(Expected) && Expected != Owner)
			return false
		this.Invalidate(Scope, Owner)
		Host := ManagedDownloadFailureWindow.Current
		if IsObject(Host) && Host.Failure.Owner == Owner
			Host.Close()
		return true
	}

	static Publish(Scope, Report, SourceCurrent, TitleKey, RetryFn := 0, PresentFn := 0) {
		if !_ManagedNetworkWindows_Current(SourceCurrent) || !ManagedNetworkFailureWindows_CanonicalReport(Report)
			return false
		PreviousCritical := Critical("On")
		try {
			Intent := this.Intents.Get(Scope, 0) + 1
			this.Intents[Scope] := Intent
		} finally Critical(PreviousCritical)
		this._RetireOwner(Scope)
		if !_ManagedNetworkWindows_Current(SourceCurrent)
			return false
		Owner := {CurrentFn: SourceCurrent}, SafeReport := JsonParse(ManagedNetworkFailureWindows_ReportJson(Report))
		PreviousCritical := Critical("On")
		try {
			if this.Intents[Scope] != Intent
				return false
			this.Owners[Scope] := Owner
		} finally Critical(PreviousCritical)
		CurrentFn := () => ManagedNetworkTerminalFailure.Current(Scope, Owner)
		ClosedFn := () => ManagedNetworkTerminalFailure.Invalidate(Scope, Owner)
		Retry := HasMethod(RetryFn, "Call") ? () => ManagedNetworkTerminalFailure.Retry(Scope, Owner, RetryFn) : 0
		try {
			Accepted := HasMethod(PresentFn, "Call")
				? PresentFn.Call(SafeReport, Owner, CurrentFn, Retry, ClosedFn)
				: ManagedDownloadFailureWindow.Show(SafeReport, Owner, CurrentFn, Retry, 0, true, TitleKey, ClosedFn)
		} catch {
			Accepted := false
		}
		if !_ManagedNetworkWindows_True(Accepted) || !this.Current(Scope, Owner) {
			this.Retire(Scope, Owner)
			return false
		}
		return true
	}

	static Retry(Scope, Owner, RetryFn) {
		if !this.Current(Scope, Owner)
			return false
		this.Retire(Scope, Owner)
		return _ManagedNetworkWindows_True(RetryFn.Call())
	}
}
