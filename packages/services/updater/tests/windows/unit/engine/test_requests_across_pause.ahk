; tests/unit/updater/engine/test_requests_across_pause.ahk

; ==============================================================================
; MODULE: Requests Across A Pause Tests
; DESCRIPTION:
; What the user asks the updater for reaches the network during a pause: each such
; request says so before it is sent. An automatic check never does.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk
#Include %A_ScriptDir%/support/updater/fresh_requests.ahk

; Whether the one request Fn builds may run during a pause.
_TRAP_Allowed(Fn) {
	Request := ScriptedUpdaterRequest({Status: 200, Text: "[]"})
	ScriptedUpdaterRequest_Serve(Request, Fn)
	return Request.AllowWhileSuspended
}

_TRAP_Asked() {
	Manual := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, true)
	Path := A_Temp . "\ergopti_pause_asset_" . A_TickCount . ".bin"
	try {
		for Name, Fn in Map("the latest release", () => Updater_FetchLatestJson("main"),
			"the list", () => Updater_FetchReleasesListJson(),
			"a signature", () => _AssetSignature_Fetch("https://example.invalid/x.sig", Manual),
			"an asset", () => _AssetSignature_DownloadAsset("https://example.invalid/x.exe", Path, Manual))
			AssertEqual(true, _TRAP_Allowed(Fn), Name)
	} finally if FileExist(Path)
		FileDelete(Path)
}
Test("requests across a pause: what the user waits for is sent (update-asked-while-paused)", () => UpdaterRequests_Fresh(_TRAP_Asked))

_TRAP_Origin() {
	for Origin, Allowed in Map(UPDATER_REQUEST_ORIGIN_MANUAL, true, UPDATER_REQUEST_ORIGIN_BACKGROUND, false)
		for Prepare in [_Updater_PrepareLatestAsyncTransport, _Updater_PrepareReleasesListAsyncTransport, _Updater_PrepareFeedAsyncTransport] {
			Owner := _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "test://pause",
				_Updater_NewRequestContext(Origin, false))
			AssertEqual(Allowed, _TRAP_Allowed(Prepare.Bind(Owner)), Origin . " " . Prepare.Name)
		}
}
Test("requests across a pause: an automatic check waits for the resume (update-asked-while-paused)",
	() => UpdaterRequests_Fresh(_TRAP_Origin))

; A real child answers: neither the request nor the process runner waits for the resume.
_TRAP_RealAnswer() {
	Answer(Allowed) {
		Spawn(Program, Arguments, OnDone, *) => ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut", A_ScriptDir . "\support\updater\answering_child.ahk", Req.BodyPath, Req.HeaderPath], OnDone)
		Req := CurlAsyncRequest(Map("spawn", Spawn))
		Req.SetManagedRouting(0, () => true)
		Req.SetDeadline(A_TickCount, TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Req.SetAllowWhileSuspended(Allowed)
		Req.Open("GET", "https://example.invalid/", true)
		return Req.Send() && _HTTP_ManagedWait(Req) ? Req.Status . " " . Req.ResponseText : "stopped"
	}
	Suspend(1)
	try {
		AssertEqual("stopped", Answer(false), "every other request waits for the resume")
		AssertEqual("200 the answer", Answer(true), "the one the user asked for is answered during the pause")
		AssertTrue(A_IsSuspended, "and the driver is still paused")
	} finally Suspend(0)
}
Test("requests across a pause: a real child answers while the driver is paused (update-asked-while-paused)", _TRAP_RealAnswer)
