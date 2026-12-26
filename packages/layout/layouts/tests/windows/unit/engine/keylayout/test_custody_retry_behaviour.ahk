; tests/unit/layouts/engine/keylayout/test_custody_retry_behaviour.ahk

; ==============================================================================
; MODULE: Download Retirement Retry Behavior
; DESCRIPTION:
; Which owners a later admission retries: active writers keep their stage,
; an abandoned request is retried once at a time, a delivered response is retried.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include custody_behaviour_support.ahk





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

_RGC_Admission(Owner, Dir) {
	Owner.Retired := false
	AssertTrue(LayoutRegistry_RetireDownloads(), "an active writer owes nothing")
	AssertTrue(FileExist(Dir . "x.download") != "")
	Calls := 0, Nested := []
	Retry() {
		Calls += 1
		if Calls == 1
			Nested.Push(_LayoutRegistryRetryDownloadRequest(Owner))
	}
	Owner.RequestRetirement := Retry
	AssertFalse(LayoutRegistry_RetireDownloads(), "a request that did not retire blocks admission")
	AssertEqual(1, Calls, "a running retry is not entered again")
	AssertFalse(Nested[1])
	Owner.RequestRetirement := 0
	Owner.Retired := true
}
Test("layout registry retry: admission retries only an abandoned request", () => _RGC_WithOwner(_RGC_Admission))

; Delivers a response to a subscriber that does nothing; returns the log lines.
_RGC_Deliver(Owner) {
	Job := {Settled: false, Request: 0, OutputOwner: Owner, OnSettled: (*) => 0}
	return _CRB_Logged(() => _LayoutRegistrySettle(Job, 200, "", ""))
}

_RGC_Delivered(Dir) {
	Owner := _LayoutRegistryDownload(Dir . "x.download")
	AssertFalse(_CRB_HasLine(_RGC_Deliver(Owner), "still owns native cleanup"), "a removed response says nothing")
	AssertTrue(Owner.Removed)
	Owner := _LayoutRegistryDownload(Dir . "x.download")
	Lines := []
	_RGC_Hooked(_LayoutRegistryDownloadDiscardNative, (Real, Target) => false,
		() => Lines.Push(_RGC_Deliver(Owner)*))
	AssertTrue(_CRB_HasLine(Lines, "still owns native cleanup", "x.download"))
	AssertTrue(LayoutRegistry_RetireDownloads())
	AssertTrue(Owner.Removed, "the delivered response is retried once its callback returned")
	AssertFalse(FileExist(Dir . "x.download"))
}
Test("layout registry retry: a response its callback left behind is retried", () => _CRB_WithDir(_RGC_Delivered))
