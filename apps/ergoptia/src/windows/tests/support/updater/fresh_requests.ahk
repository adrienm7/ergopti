; tests/support/updater/fresh_requests.ahk

; ==============================================================================
; MODULE: Fresh Updater Requests
; DESCRIPTION:
; Runs a test as if the updater had just started: no request, no lease, no pause,
; the stable channel, no known release. Everything is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Fn {Func}
; @returns {Any} What Fn returned.
UpdaterRequests_Fresh(Fn) {
	global UPDATER_LATEST_RELEASE, UPDATER_LAST_NOTIFIED_TAG, UPDATER_CHECK_INTERVAL, _UpdaterDownloadInProgress
	global _UpdaterBackgroundFn, _UpdaterBackgroundOwner, _UpdaterFetchCache, _UpdaterDownloadRequest
	Saved := _UpdaterTest_SaveRequestState()
	Latest := IsSet(UPDATER_LATEST_RELEASE) ? UPDATER_LATEST_RELEASE : unset
	Timer := IsSet(_UpdaterBackgroundFn) ? _UpdaterBackgroundFn : unset
	Install := IsSet(_UpdaterDownloadRequest) ? _UpdaterDownloadRequest : unset
	Notified := UPDATER_LAST_NOTIFIED_TAG, Interval := UPDATER_CHECK_INTERVAL, Download := _UpdaterDownloadInProgress
	Owner := _UpdaterBackgroundOwner, Cache := _UpdaterFetchCache
	try {
		_UpdaterTest_ResetRequestState()
		UPDATER_LATEST_RELEASE := unset, UPDATER_LAST_NOTIFIED_TAG := "", _UpdaterDownloadInProgress := false
		_UpdaterBackgroundFn := unset, _UpdaterBackgroundOwner := 0, _UpdaterFetchCache := Map()
		_UpdaterDownloadRequest := unset
		return Fn.Call()
	} finally {
		if A_IsSuspended
			Suspend(0)
		UPDATER_LATEST_RELEASE := IsSet(Latest) ? Latest : unset
		_UpdaterBackgroundFn := IsSet(Timer) ? Timer : unset
		_UpdaterDownloadRequest := IsSet(Install) ? Install : unset
		UPDATER_LAST_NOTIFIED_TAG := Notified, UPDATER_CHECK_INTERVAL := Interval, _UpdaterDownloadInProgress := Download
		_UpdaterBackgroundOwner := Owner, _UpdaterFetchCache := Cache
		_UpdaterTest_RestoreRequestState(Saved)
	}
}

; Records each notice as "level|title|message" and answers Answer.
class UpdaterNotices {
	__New(Answer := 1) {
		this.Answer := Answer
		this.Seen := []
	}

	Call(Message, Options, *) {
		this.Seen.Push(Options["level"] . "|" . Options["title"] . "|" . Message)
		if this.Answer is Error
			throw this.Answer
		return this.Answer
	}
}
