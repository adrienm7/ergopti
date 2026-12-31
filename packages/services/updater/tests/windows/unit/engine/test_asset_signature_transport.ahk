; tests/unit/updater/engine/test_asset_signature_transport.ahk

; ==============================================================================
; MODULE: Update Asset Signature Transport Tests (Windows)
; DESCRIPTION:
; How the verifier reaches the network and what it leaves on the disk: the
; signature and the feed's asset are downloaded for one install only, within a
; bounded time, a bad answer is never taken for a signature, and the copy
; downloaded to be verified never stays behind. A scripted request answers in
; place of the network.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk





; ==========================================
; ==========================================
; ======= 1/ The published signature =======
; ==========================================
; ==========================================

; The signature the updater reads from a scripted answer.
_TAST_Fetch(Answer, &Request := 0, Owner := unset) {
	Request := ScriptedUpdaterRequest(Answer)
	Context := IsSet(Owner) ? Owner : _Updater_NewRequestContext("manual", false)
	return ScriptedUpdaterRequest_Serve(Request, () => _AssetSignature_Fetch("https://example.invalid/x.sig", Context))
}

; What a refused call says, for the log.
_TAST_Why(Fn) {
	try
		Fn()
	catch as Failure
		return Failure.Message
	return "nothing"
}

_TAST_SignatureAnswer() {
	global ASSET_SIGNATURE_BODY_LIMIT
	AssertEqual("c2ln", _TAST_Fetch({Status: 200, Text: "c2ln"}, &Request))
	AssertEqual("GET https://example.invalid/x.sig", Request.Method . " " . Request.Url)
	AssertTrue(Request.Async, "the keyboard is never held by the download")
	AssertEqual(Identifiers.App.NAME . "-Updater/" . Updater_CurrentVersion(), Request.Headers["User-Agent"], "the server refuses an unnamed client")
	AssertEqual(1, Request.Sends)
	Longest := Format("{:0" . ASSET_SIGNATURE_BODY_LIMIT . "}", 0)
	AssertEqual(4096, StrLen(Longest))
	AssertEqual(Longest, _TAST_Fetch({Status: 200, Text: Longest}), "the longest admitted answer")
	for Name, Answer in Map(
		"an error page", {Status: 404, Text: "c2ln"},
		"a redirect left open", {Status: 201, Text: "c2ln"},
		"an answer longer than a signature", {Status: 200, Text: Longest . "0"},
		"bytes that are not text", {Status: 200, Text: "c2ln", EncodingValid: false},
		"a request that never left", {Status: 200, Text: "c2ln", Sent: false},
		"a request without an answer", {Status: 200, Text: "c2ln", Arrives: false})
		AssertThrows(_TAST_Fetch.Bind(Answer), Name . " is no signature")
	Why(Answer) => _TAST_Why(() => _TAST_Fetch(Answer))
	AssertEqual("HTTP 503", Why({Status: 503}))
	AssertEqual("the request did not complete", Why({Status: 200, Arrives: false}))
	AssertEqual("the response is not a signature", Why({Status: 200, EncodingValid: false}))
}

Test("AssetSignature: only a complete, short text answer is a signature (asset-signature)", _TAST_SignatureAnswer)


_TAST_SignatureBudget() {
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS
	global UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS
	Before := A_TickCount
	_TAST_Fetch({Status: 200, Text: "c2ln"}, &Request)
	Steps := [UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS,
		UPDATER_HTTP_SEND_TIMEOUT_MS, UPDATER_HTTP_RECEIVE_TIMEOUT_MS]
	Total := 0
	for Index, Budget in Steps {
		AssertEqual(Budget, Request.Timeouts[Index], "each step has its budget")
		Total += Budget
	}
	AssertEqual(Total, Request.DeadlineMs, "the whole download lasts at most its steps together")
	Assert(Request.DeadlineStart >= Before && Request.DeadlineStart <= A_TickCount, "the budget starts with the request")
	AssertEqual(0, Request.SettingsReader, "the proxy settings are the driver's own")
}

Test("AssetSignature: a signature download has one bounded budget (asset-signature)", _TAST_SignatureBudget)


; The request belongs to the install: a pause since the click leaves it alone, a
; change of channel revokes it.
_TAST_OwnerFollowsTheInstall(Download) {
	global _UpdaterPauseGeneration, _UpdaterChannelEpoch
	Saved := _UpdaterPauseGeneration, Channel := _UpdaterChannelEpoch
	try {
		Owner := _Updater_NewRequestContext("manual", false)
		Request := Download(Owner)
		AssertTrue(Request.OwnerCurrent.Call(), "the install that asked owns the download")
		_UpdaterPauseGeneration += 1
		AssertTrue(Request.OwnerCurrent.Call(), "a pause since the click does not end it")
		_UpdaterChannelEpoch += 1
		AssertFalse(Request.OwnerCurrent.Call(), "another channel does")
	} finally
		_UpdaterPauseGeneration := Saved, _UpdaterChannelEpoch := Channel
}

_TAST_SignatureOwner() {
	Download(Owner) {
		_TAST_Fetch({Status: 200, Text: "c2ln"}, &Request, Owner)
		return Request
	}
	_TAST_OwnerFollowsTheInstall(Download)
}

Test("AssetSignature: the signature download ends with its install, not with a pause (asset-signature)", _TAST_SignatureOwner)





; ===================================
; ===================================
; ======= 2/ The feed's asset =======
; ===================================
; ===================================

_TAST_DownloadTo(Answer, Path, &Request := 0, Owner := unset) {
	Request := ScriptedUpdaterRequest(Answer)
	Context := IsSet(Owner) ? Owner : _Updater_NewRequestContext("manual", false)
	ScriptedUpdaterRequest_Serve(Request, () => _AssetSignature_DownloadAsset("https://example.invalid/x.exe", Path, Context))
}

; A path of this test's own in the temporary folder, removed after Fn.
_TAST_WithPath(Fn) {
	Path := A_Temp . "\ergopti_signature_test_" . A_TickCount . ".bin"
	try
		Fn(Path)
	finally if FileExist(Path)
		FileDelete(Path)
}

_TAST_AssetDownload() {
	global UPDATER_HTTP_DOWNLOAD_DEADLINE_MS, UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS
	_TAST_WithPath(Check)
	Check(Path) {
		Before := A_TickCount
		_TAST_DownloadTo({Status: 200, Text: "bytes"}, Path, &Request)
		AssertEqual("bytes", FileRead(Path), "the bytes land in the named file")
		AssertEqual("GET https://example.invalid/x.exe", Request.Method . " " . Request.Url)
		AssertTrue(Request.Async, "the keyboard is never held by the download")
		AssertEqual(Identifiers.App.NAME . "-Updater/" . Updater_CurrentVersion(), Request.Headers["User-Agent"])
		AssertEqual(UPDATER_HTTP_DOWNLOAD_DEADLINE_MS, Request.DeadlineMs, "an archive has the archive's budget")
		Assert(Request.DeadlineStart >= Before && Request.DeadlineStart <= A_TickCount)
		Wanted := [UPDATER_HTTP_RESOLVE_TIMEOUT_MS, UPDATER_HTTP_CONNECT_TIMEOUT_MS, 0, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS]
		for Index, Budget in Wanted
			AssertEqual(Budget, Request.Timeouts[Index])
		AssertEqual(0, Request.SettingsReader, "the proxy settings are the driver's own")
		for Answer in [{Status: 404}, {Status: 206}, {Status: 200, Sent: false}, {Status: 200, Arrives: false}]
			AssertThrows(_TAST_DownloadTo.Bind(Answer, Path), "an incomplete download is refused")
		AssertEqual("HTTP 503", _TAST_Why(() => _TAST_DownloadTo({Status: 503}, Path)))
		AssertEqual("the request did not complete", _TAST_Why(() => _TAST_DownloadTo({Status: 200, Sent: false}, Path)))
	}
}

Test("AssetSignature: the feed's asset is downloaded whole or refused (feed-only-install)", _TAST_AssetDownload)


_TAST_AssetOwner() {
	_TAST_WithPath(Check)
	Check(Path) {
		Download(Owner) {
			_TAST_DownloadTo({Status: 200, Text: "bytes"}, Path, &Request, Owner)
			return Request
		}
		_TAST_OwnerFollowsTheInstall(Download)
	}
}

Test("AssetSignature: the asset download ends with its install, not with a pause (feed-only-install)", _TAST_AssetOwner)


_TAST_FeedUrl() {
	Url(Name, Tag) => AssetSignature_FeedAssetUrl(Name, Tag)
	Long := StrReplace(Format("{:0128}", 0), "0", "n")
	AssertTrue(InStr(Url(Long, "v1.0.0+b"), "/releases/download/v1.0.0+b/" . Long) > 0)
	for Pair in [[Long . "n", "v1"], ["a/b", "v1"], ["", "v1"], [7, "v1"], ["x.exe", ""], ["x.exe", 7], ["x.exe", "a b"]]
		AssertEqual("", Url(Pair[1], Pair[2]), "no address is built from anything but plain names")
}

Test("AssetSignature: the feed address holds only plain names (feed-only-install)", _TAST_FeedUrl)





; ============================================
; ============================================
; ======= 3/ The feed's authentication =======
; ============================================
; ============================================

; What the authentication of the feed fixture logs with one part replaced.
_TAST_FeedLog(Change := unset) {
	V := _TAS_Vectors(), F := _TAS_FeedVectors(), W := F["windows"]
	Ports := {Policy: () => _TAS_Policy(V, "off", F["public_key_spki_base64"]), Tag: "v9.9.9",
		Fetch: (*) => W["signature_base64"], Download: (Url, Path, *) => FileAppend(W["content"], Path, "UTF-8-RAW")}
	if IsSet(Change)
		Change(Ports)
	Outcome := {Asset: 0}
	Run() {
		Outcome.Asset := AssetSignature_AuthenticateFeedAsset(W["name"], Ports.Tag, 0,
			Ports.Policy, Ports.Fetch, Ports.Download)
	}
	Outcome.Log := UpdaterLog_Of(Run)
	return Outcome
}

_TAST_FeedSaysWhy() {
	V := _TAS_Vectors(), W := _TAS_FeedVectors()["windows"]
	Verified := _TAST_FeedLog()
	Assert(IsObject(Verified.Asset))
	AssertContains(Verified.Log, "[START] [Updater] Authenticating " . W["name"] . " of v9.9.9 from the public feed")
	AssertContains(Verified.Log, "[SUCCESS] [Updater] Feed release v9.9.9 authenticated: 55 bytes, SHA-256 " . W["sha256"])
	Offline(*) {
		throw Error("HTTP 418")
	}
	Refusals := [
		[(C) => C.Tag := "v1/..", "the executable's name, size or digest cannot be signed."],
		[(C) => C.Policy := Offline, "the signing policy file is invalid."],
		[(C) => C.Policy := (*) => _TAS_Policy(V, "off", ""),
			"the signing policy holds no key, so a release read from the public feed cannot be verified."],
		[(C) => C.Fetch := Offline, "the signature could not be downloaded (HTTP 418)."],
		[(C) => C.Fetch := (*) => " `t`r`n", "the release publishes no signature for the executable."],
		[(C) => C.Download := Offline, "the executable could not be downloaded to compute its size and digest (HTTP 418)."],
		[(C) => C.Download := (Url, Path, *) => FileAppend("", Path), "the executable's name, size or digest cannot be signed."],
		[(C) => C.Download := (Url, Path, *) => FileAppend("other", Path, "UTF-8-RAW"),
			"the signature does not match the executable's size and digest."]]
	for Index, Pair in Refusals {
		Refused := _TAST_FeedLog(Pair[1])
		AssertEqual(0, Refused.Asset, "refusal " . Index)
		AssertContains(Refused.Log, "[ERROR] [Updater] Feed install refused: " . Pair[2] . "`n")
		AssertFalse(InStr(Refused.Log, "[SUCCESS]"), "a refusal is not reported as a success")
		AssertFalse(InStr(Refused.Log, "could not be removed"), "nothing is left to remove")
	}
	Asked := 0
	Unsigned(Ports) => (Ports.Fetch := (*) => "", Ports.Download := (*) => Asked += 1)
	_TAST_FeedLog(Unsigned)
	AssertEqual(0, Asked, "a release without a signature is not downloaded")
	Path := ""
	Cut(Url, Target, *) {
		FileAppend("half", Path := Target, "UTF-8-RAW")
		throw Error("HTTP 418")
	}
	_TAST_FeedLog((C) => C.Download := Cut)
	AssertEqual("", FileExist(Path), "half a download is removed")
	AssertContains(_TAST_FeedLog(Refusals[2][1]).Log, "The update signing policy could not be read: HTTP 418.")
	Unread := UpdaterLog_Of(() => AssertFalse(AssetSignature_FeedInstallAvailable(Offline)))
	AssertEqual("[ERROR] [Updater] The update signing policy could not be read: HTTP 418.`n", Unread)
}

Test("AssetSignature: the log says why a feed release was refused (feed-only-install)", _TAST_FeedSaysWhy)


; Without a double, the shipped policy is the one read.
_TAST_ShippedPolicyIsRead() {
	AssertTrue(AssetSignature_FeedInstallAvailable(), "the shipped policy holds a key")
	V := _TAS_Vectors()
	Good := {Size: V["valid"]["size"], Digest: V["valid"]["sha256"]}
	AssertTrue(AssetSignature_AllowsInstall(V["valid"]["name"], Good, _TAS_Release(V, false), 0),
		"the shipped policy does not enforce yet")
	Request := ScriptedUpdaterRequest({Status: 200, Text: V["valid"]["signature_base64"]})
	Owner := _Updater_NewRequestContext("manual", false)
	Log := UpdaterLog_Of(() => ScriptedUpdaterRequest_Serve(Request, () => AssetSignature_AllowsInstall(
		V["valid"]["name"], Good, _TAS_Release(V), Owner, () => _TAS_Policy(V))))
	AssertEqual("[INFO] [Updater] Update signature verified.`n", Log, "the published signature is downloaded")
	Ended := ScriptedUpdaterRequest({Status: 200, Text: " `t" . V["valid"]["signature_base64"] . "`r`n"})
	AssertTrue(ScriptedUpdaterRequest_Serve(Ended, () => AssetSignature_AllowsInstall(
		V["valid"]["name"], Good, _TAS_Release(V), Owner, () => _TAS_Policy(V))), "a file ends with a line feed")
	F := _TAS_FeedVectors()
	Url := AssetSignature_FeedAssetUrl(F["windows"]["name"], "v9.9.9")
	Request := ScriptedUpdaterRequest({Status: 200, Text: F["windows"]["content"]})
	Asset := ScriptedUpdaterRequest_Serve(Request, () => AssetSignature_AuthenticateFeedAsset(F["windows"]["name"], "v9.9.9",
		Owner, () => _TAS_Policy(V, "off", F["public_key_spki_base64"]), (*) => F["windows"]["signature_base64"]))
	Assert(IsObject(Asset), "the feed's asset is downloaded")
	AssertEqual(Url, Request.Url)
}

Test("AssetSignature: the shipped policy and the real downloads are used (asset-signature)", _TAST_ShippedPolicyIsRead)


; The verification copy: its own name in the temporary folder, and a warning
; when another program keeps it open.
_TAST_VerificationCopy() {
	Held := {Path: "", File: 0}
	Lock(Url, Path, *) {
		FileAppend("other", Path, "UTF-8-RAW")
		Held.Path := Path
		Held.File := FileOpen(Path, "r -d")
	}
	try {
		Log := _TAST_FeedLog((C) => C.Download := Lock).Log
		AssertContains(Log, "[WARNING] [Updater] The feed verification copy " . Held.Path . " could not be removed: ")
		SplitPath(Held.Path, &Name, &Folder)
		AssertEqual(A_Temp, Folder)
		AssertTrue(RegExMatch(Name, "^\w+_" . DllCall("GetCurrentProcessId", "UInt") . "_\d+\.bin$"),
			"the copy names the process that owns it")
	} finally {
		if IsObject(Held.File)
			Held.File.Close()
		if Held.Path != "" && FileExist(Held.Path)
			FileDelete(Held.Path)
	}
}

Test("AssetSignature: a verification copy that stays behind is reported (feed-only-install)", _TAST_VerificationCopy)
