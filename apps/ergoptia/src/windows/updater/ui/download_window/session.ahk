; updater/ui/download_window/session.ahk

; ==============================================================================
; MODULE: Owned Managed Download Failure Session
; DESCRIPTION:
; Keeps the actual native request and receipt private. A page carries only an
; operation session, failure epoch and action id; each click rechecks both the
; captured window intent and the current native producer before dispatch.
; ==============================================================================

#Requires AutoHotkey v2.0

class ManagedDownloadFailureSession {
	static Counter := 0
	; The page compares these numbers as JavaScript numbers: above this one two
	; different sessions or failures could read as equal.
	static LARGEST_PAGE_INTEGER := 9007199254740991
	; Moves at every publication and retirement: it alone names the failure held.
	Epoch := 0
	Owner := 0
	Report := 0
	IsCurrentFn := 0
	RetryFn := 0
	OwnedFolderFn := 0
	Closed := false

	__New() {
		this.Id := ++ManagedDownloadFailureSession.Counter
		if this.Id > ManagedDownloadFailureSession.LARGEST_PAGE_INTEGER
			throw Error("Managed download failure session exceeds the page integer range")
	}

	; Publishes one exact native failure; a replacement advances the same-session epoch.
	; @param Receipt {Map} Typed native receipt, or empty map for unknown.
	; @param Owner {Object} Exact private producer request, never a page object.
	; @param IsCurrentFn {Func} Native owner/generation admission closure.
	; @param RetryFn {Func|Integer} Actual native retry or zero.
	; @param OwnedFolderFn {Func|Integer} Actual owned folder or zero.
	; @returns {Boolean} True only while the captured failure is still current.
	Publish(Receipt, Owner, IsCurrentFn, RetryFn := 0, OwnedFolderFn := 0) {
		EntryEpoch := this.Epoch
		if !(Receipt is Map) || !IsObject(Owner) || !_ManagedNetworkWindows_Current(IsCurrentFn)
			return false
		PreviousCritical := Critical("On")
		try {
			; The admission above may pump messages and publish a newer failure.
			if this.Closed || this.Epoch != EntryEpoch
				return false
			ExpectedEpoch := ++this.Epoch
			if ExpectedEpoch > ManagedDownloadFailureSession.LARGEST_PAGE_INTEGER
				throw Error("Managed download failure epoch exceeds the page integer range")
			this.Owner := Owner
			this.Report := 0
			this.IsCurrentFn := IsCurrentFn
			this.RetryFn := RetryFn
			this.OwnedFolderFn := OwnedFolderFn
		} finally {
			Critical(PreviousCritical)
		}
		CurrentFn := this.IsCurrent.Bind(this, Owner, ExpectedEpoch)
		Report := ManagedNetworkFailureWindows_Classify(Receipt, CurrentFn, RetryFn, OwnedFolderFn)
		if !this.IsCurrent(Owner, ExpectedEpoch)
			return false
		PreviousCritical := Critical("On")
		try {
			if this.Epoch != ExpectedEpoch
				return false
			this.Report := Report
			return true
		} finally {
			Critical(PreviousCritical)
		}
	}

	; Rebuild actions from native capabilities instead of trusting report rows.
	PublishReport(Report, Owner, IsCurrentFn, RetryFn := 0, OwnedFolderFn := 0) {
		EntryEpoch := this.Epoch
		if !IsObject(Owner) || !ManagedNetworkFailureWindows_CanonicalReport(Report)
			|| !_ManagedNetworkWindows_Current(IsCurrentFn)
			return false
		Report := Map("cause", Report["cause"], "message_key", Report["message_key"], "evidence", Report["evidence"])
		PreviousCritical := Critical("On")
		try {
			; The admission above may pump messages and publish a newer failure.
			if this.Closed || this.Epoch != EntryEpoch
				return false
			ExpectedEpoch := ++this.Epoch
			if ExpectedEpoch > ManagedDownloadFailureSession.LARGEST_PAGE_INTEGER
				throw Error("Managed download failure epoch exceeds the page integer range")
			this.Owner := Owner
			this.Report := 0
			this.IsCurrentFn := IsCurrentFn
			this.RetryFn := RetryFn
			this.OwnedFolderFn := OwnedFolderFn
		} finally {
			Critical(PreviousCritical)
		}
		CurrentFn := this.IsCurrent.Bind(this, Owner, ExpectedEpoch)
		Report["actions"] := ManagedNetworkFailureWindows_CurrentActions(Report["cause"], CurrentFn, RetryFn, OwnedFolderFn)
		if !this.IsCurrent(Owner, ExpectedEpoch)
			return false
		PreviousCritical := Critical("On")
		try {
			if this.Epoch != ExpectedEpoch
				return false
			this.Report := Report
			return true
		} finally {
			Critical(PreviousCritical)
		}
	}

	; The native admission callback may pump messages; recheck this private intent afterward.
	IsCurrent(ExpectedOwner, ExpectedEpoch) {
		if this.Owner != ExpectedOwner || this.Epoch != ExpectedEpoch || !HasMethod(this.IsCurrentFn, "Call")
			return false
		return _ManagedNetworkWindows_True(this.IsCurrentFn.Call()) && this.Epoch == ExpectedEpoch
	}

	; Every action passes through fresh shared policy and native capability admission.
	; @param Payload {Map} action/id/session/epoch only; private targets are ignored.
	; @returns {Boolean} True only when the admitted native action starts.
	Handle(Payload, PresentationCurrentFn := 0) {
		if !(this.Report is Map) || !(Payload is Map)
			return false
		Session := _ManagedNetwork_Get(Payload, "session")
		Epoch := _ManagedNetwork_Get(Payload, "epoch")
		if !(Session is Integer) || Session != this.Id || !(Epoch is Integer) || Epoch != this.Epoch
			|| !_ManagedNetwork_Equal(_ManagedNetwork_Get(Payload, "action"), "failure_action")
			return false
		return ManagedNetworkFailureWindows_PerformAction(this.Report["cause"], _ManagedNetwork_Get(Payload, "id"),
			this._Admission.Bind(this, this.Owner, Epoch, PresentationCurrentFn),
			HasMethod(this.RetryFn, "Call") ? this._Retry.Bind(this, Epoch, this.RetryFn) : 0, this.OwnedFolderFn)
	}

	; Native host callbacks admit the actual controller/document on every capability probe.
	_Admission(ExpectedOwner, ExpectedEpoch, PresentationCurrentFn) {
		if HasMethod(PresentationCurrentFn, "Call") && !_ManagedNetworkWindows_True(PresentationCurrentFn.Call())
			return false
		return this.IsCurrent(ExpectedOwner, ExpectedEpoch)
	}

	_Retry(ExpectedEpoch, RetryFn) {
		; Consume the exact page intent atomically before native retry can fail synchronously.
		PreviousCritical := Critical("On")
		try {
			if this.Epoch != ExpectedEpoch
				return false
			this.Retire()
		} finally Critical(PreviousCritical)
		return _ManagedNetworkWindows_True(RetryFn.Call())
	}

	; Forgets the failure held: no page message can act on it any more.
	Retire() {
		PreviousCritical := Critical("On")
		try {
			this.Epoch += 1
			this.Owner := 0
			this.Report := 0
			this.IsCurrentFn := 0
			this.RetryFn := 0
			this.OwnedFolderFn := 0
		} finally Critical(PreviousCritical)
	}

	Close() {
		this.Closed := true
		this.Retire()
	}

	; Encodes only the current canonical report, with no raw receipt or private owner.
	Json() {
		if !(this.Report is Map)
			throw Error("Managed download failure session has no current safe report")
		return ManagedNetworkFailureWindows_ReportJson(this.Report)
	}
}
