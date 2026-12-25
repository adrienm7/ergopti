; tests/unit/updater/engine/test_release_offer.ahk

; ==============================================================================
; MODULE: Release Offer Tests
; DESCRIPTION:
; Which release of the list a check offers on this computer, what it says about
; the ones it leaves out, and what it keeps for the update window: the other
; channels with a newer release and the release this computer is too old for.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk





; ==============================
; ==============================
; ======= 1/ The fixture =======
; ==============================
; ==============================

; One release: its tag, what its notes say and whether it carries this program.
_UpdOffer_Release(Tag, Notes := "", Carries := true, At := "2026-01-02T00:00:00Z") {
	return '{"tag_name":"' . Tag . '","published_at":"' . At . '","body":"' . Notes . '","assets":[{"name":"'
		. (Carries ? _Updater_ReleaseAssetName() : "other.tar.gz") . '"}]}'
}

_UpdOffer_List(Releases*) {
	List := ""
	for Release in Releases
		List .= (List == "" ? "" : ",") . Release
	return "[" . List . "]"
}

; Runs Fn on a computer whose web runtime has this version ("" for none).
_UpdOffer_WithRuntime(Version, Fn) => UpdaterDouble_During([WebView_RuntimeVersion, () => Version], Fn)





; =============================
; =============================
; ======= 2/ The choice =======
; =============================
; =============================

_UpdOffer_Skips() {
	Selected := ""
	Log(List, Channel, FeedOnly := false) => UpdaterLog_Of(() => Selected := Updater_ParseTagName(
		_Updater_SelectChannelRelease(List, Channel, 0, FeedOnly)))
	List := _UpdOffer_List(_UpdOffer_Release("v3.0.0", , false), _UpdOffer_Release("v2.0.0"), _UpdOffer_Release("v1.0.0"))
	AssertEqual("[INFO] [Updater] Release v3.0.0 of channel 'main' carries no " . _Updater_ReleaseAssetName()
		. "; a newer release for another OS only is skipped.`n", Log(List, "main"))
	AssertEqual("v2.0.0", Selected)
	AssertEqual("", Log(List, "main", true), "a feed names no file, so nothing is skipped")
	AssertEqual("v3.0.0", Selected)
	Only := _UpdOffer_List(_UpdOffer_Release("v1.0.0-dev.1"), _UpdOffer_Release("v1.0.0-dev.2"))
	AssertEqual("[INFO] [Updater] No release of channel 'main' among the 2 listed.`n", Log(Only, "main"))
	AssertTrue(_Updater_JsonIsNoChannelRelease(_Updater_SelectChannelRelease(Only, "main")))
	AssertFalse(_Updater_JsonIsNoChannelRelease(0))
	AssertFalse(_Updater_JsonIsNoChannelRelease("{}"))
}
Test("Release offer: a release without this program is skipped and said so (release-offer)", _UpdOffer_Skips)

_UpdOffer_TooOld() {
	Body() {
		New := _UpdOffer_Release("v3.0.0", "Minimum system: WebView2 120.0")
		Old := _UpdOffer_Release("v2.0.0", "Minimum system: WebView2 100.0")
		List := _UpdOffer_List(New, _UpdOffer_Release("v2.5.0", , false), Old)
		Expected := "[INFO] [Updater] Release v3.0.0 needs WebView2 120.0 and this computer has 110.0: it is not offered.`n"
		for FeedOnly in [false, true]
			_UpdOffer_CheckTooOld(List, FeedOnly, Expected)
		Index := _Updater_ReleaseListIndex(List)
		AssertTrue(_Updater_SpanInstalls(List, Index[3], false))
		AssertFalse(_Updater_SpanInstalls(List, Index[1], false), "too new for this computer")
		AssertFalse(_Updater_SpanInstalls(List, Index[2], false), "without this program")
		AssertTrue(_Updater_SpanInstalls(List, Index[2], true), "a feed names no file")
	}
	_UpdOffer_WithRuntime("110.0", Body)
	_UpdOffer_WithRuntime("110.0", _UpdOffer_ForeignFirst)
	Free() {
		List := _UpdOffer_List(_UpdOffer_Release("v3.0.0", "Minimum system: WebView2 120.0"))
		AssertEqual("", _Updater_SpanSystemRefusal(List, _Updater_ReleaseListIndex(List)[1]),
			"a computer without the runtime is refused nothing")
	}
	_UpdOffer_WithRuntime("", Free)
}
Test("Release offer: a release this computer is too old for is not offered (release-offer)", _UpdOffer_TooOld)

; The newest release was published for another system only.
_UpdOffer_ForeignFirst() {
	Foreign := _UpdOffer_Release("v4.0.0", , false), Current := _UpdOffer_Release("v2.0.0")
	New := _UpdOffer_Release("v3.0.0", "Minimum system: WebView2 120.0")
	Withheld(Releases*) {
		List := _UpdOffer_List(Releases*)
		return _Updater_WithheldRelease(List, _Updater_ReleaseListIndex(List), "main", false)
	}
	AssertEqual(0, Withheld(Foreign, Current), "it withholds nothing from this computer")
	AssertEqual("v3.0.0", Withheld(Foreign, New, Current)["tag"])
	; The usual reading of an answer asks for this program too.
	List := _UpdOffer_List(Foreign, Current)
	AssertEqual("v2.0.0", Updater_ParseTagName(_Updater_InterpretResponse(200, List, "", "main", "test://offer")))
}

_UpdOffer_CheckTooOld(List, FeedOnly, Expected) {
	Selected := ""
	Log := UpdaterLog_Of(() => Selected := Updater_ParseTagName(
		_Updater_SelectChannelRelease(List, "main", _Updater_ReleaseListIndex(List), FeedOnly)))
	AssertContains(Log, Expected)
	AssertEqual(FeedOnly ? "v2.5.0" : "v2.0.0", Selected)
	; This source run follows the development channel, where nothing is newer than itself.
	AssertEqual(0, _Updater_WithheldRelease(List, _Updater_ReleaseListIndex(List), "dev", FeedOnly))
	Withheld := _Updater_WithheldRelease(List, _Updater_ReleaseListIndex(List), "main", FeedOnly)
	AssertEqual("v3.0.0", Withheld["tag"], "the window names the release this computer cannot run")
	AssertEqual("WebView2", Withheld["name"])
	AssertEqual("120.0", Withheld["minimum"])
	AssertEqual("110.0", Withheld["current"])
}





; ===========================================
; ===========================================
; ======= 3/ What the window receives =======
; ===========================================
; ===========================================

_UpdOffer_WindowFacts() {
	global UPDATER_REQUEST_ORIGIN_MANUAL, UPDATER_REQUEST_ORIGIN_BACKGROUND
	Body() {
		List := _UpdOffer_List(_UpdOffer_Release("v3.0.0", "Minimum system: WebView2 120.0"),
			_UpdOffer_Release("v2.0.1-dev.2", , false), _UpdOffer_Release("v2.0.1-dev.1"), _UpdOffer_Release("v2.0.0"))
		Index := _Updater_ReleaseListIndex(List)
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
		AssertEqual(0, _Updater_RequestWithheld(Request), "nothing is withheld before an answer")
		AssertEqual(0, _Updater_RequestOtherChannels(Request).Length)
		_Updater_RecordOtherChannels(Request, List, "main", Index)
		Others := _Updater_RequestOtherChannels(Request)
		AssertEqual(1, Others.Length)
		AssertEqual("dev", Others[1]["channel"])
		AssertEqual("v2.0.1-dev.1", Others[1]["tag"], "the newest one that carries this program")
		AssertEqual("v3.0.0", _Updater_RequestWithheld(Request)["tag"])
		_Updater_RecordOtherChannels(Request, List, "main", Index, true)
		AssertEqual("v2.0.1-dev.2", _Updater_RequestOtherChannels(Request)[1]["tag"], "a feed names tags only")
		Silent := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, false)
		_Updater_RecordOtherChannels(Silent, List, "main", Index)
		AssertFalse(Silent.HasProp("OtherChannels"), "an automatic check opens no window")
		AssertFalse(Silent.HasProp("Withheld"))
	}
	_UpdOffer_WithRuntime("110.0", Body)
	AssertEqual(0, _Updater_RequestWithheld(0), "no request, nothing withheld")
	AssertEqual(0, _Updater_RequestOtherChannels(0).Length)
}
Test("Release offer: a manual check keeps what its window lists (release-offer)", _UpdOffer_WindowFacts)
