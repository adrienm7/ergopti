; tests/unit/updater/engine/test_version_order.ahk

; ==============================================================================
; MODULE: Release Version Order Tests
; DESCRIPTION:
; Which of two releases is the newer one, and which names are no version at all.
; This order decides whether an update is offered: a wrong answer either hides a
; release or offers an older one.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Reading a name =======
; =================================
; =================================

; A version as "major|minor|patch|prerelease parts", or "none".
_UpdOrd_Read(Tag) {
	Version := _Updater_ParseVersion(Tag)
	if !IsObject(Version)
		return "none"
	Text := Version.Maj . "|" . Version.Min . "|" . Version.Pat . "|"
	if !IsObject(Version.PreParts)
		return Text . "stable"
	for Part in Version.PreParts
		Text .= "<" . Part . ">"
	return Text
}

_UpdOrd_Names() {
	for Tag, Expected in Map(
		"1.20.300", "1|20|300|stable",
		"v1.2.3", "1|2|3|stable",
		"V1.2.3", "1|2|3|stable",
		" v1.2.3`r`n", "1|2|3|stable",
		"`t1.2.3", "1|2|3|stable",
		"1.2.3-dev.4", "1|2|3|<dev><4>",
		"1.2.3-rc", "1|2|3|<rc>",
		"1.2.3-a.b.c", "1|2|3|<a><b><c>")
		AssertEqual(Expected, _UpdOrd_Read(Tag), "the version of <" . Tag . ">")
	for Tag in ["", "v", "1.2", "1.2.3.4", "x1.2.3", "vv1.2.3", "1.2.x", "1.2.3-", "1.2.3-.dev", "1.2.3-dev.",
		"1.2.3-dev..1", "1.2.3+4", "nightly"]
		AssertEqual("none", _UpdOrd_Read(Tag), "<" . Tag . "> is no version")
	AssertEqual("2.1.2", _Updater_NormalizeTag("v2.1.2"))
	AssertEqual("nightly", _Updater_NormalizeTag("nightly"), "only a leading v is dropped")
	AssertEqual("1.v", _Updater_NormalizeTag("1.v"))
}
Test("Version order: a release name is read as its numbers and its prerelease (version-order)", _UpdOrd_Names)





; =====================================
; =====================================
; ======= 2/ Which one is newer =======
; =====================================
; =====================================

; Every release is older than all the ones after it.
_UpdOrd_Ladder() {
	Ladder := ["0.9.9", "1.0.0-1", "1.0.0-2", "1.0.0-10", "1.0.0-Beta", "1.0.0-alpha", "1.0.0-alpha.1",
		"1.0.0-alpha.1.1", "1.0.0-alpha.2", "1.0.0-alpha.10", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0", "1.0.1-dev.1",
		"1.0.1", "1.0.2", "1.0.10", "1.1.0", "1.2.0", "1.10.0", "2.0.0", "10.0.0", "18014398509481985.0.0",
		"18014398509481986.0.0"]
	for Low, Older in Ladder {
		for High, Newer in Ladder {
			Expected := Low == High ? 0 : Low < High ? -1 : 1
			AssertEqual(Expected, _Updater_CompareVersions(Older, Newer), Older . " against " . Newer)
			AssertEqual(Expected == 1, _Updater_IsNewerVersion(Older, Newer), Older . " newer than " . Newer)
		}
	}
}
Test("Version order: every release ranks after the older ones (version-order)", _UpdOrd_Ladder)

_UpdOrd_Equal() {
	for Pair in [["1.2.3", "v1.2.3"], ["V1.2.3", "1.2.3"], ["1.02.3", "1.2.3"], ["0.0.0", "00.0.0"],
		["1.0.0-dev.04", "1.0.0-dev.4"]]
		AssertEqual(0, _Updater_CompareVersions(Pair[1], Pair[2]), Pair[1] . " is " . Pair[2])
	; A name that is no version never triggers nor hides an update.
	for Pair in [["10", "9"], ["1.0.0", "nightly"], ["nightly", "1.0.0"], ["", "1.0.0"], ["2.0.0", ""]] {
		AssertEqual(0, _Updater_CompareVersions(Pair[1], Pair[2]), Pair[1] . " against " . Pair[2])
		AssertFalse(_Updater_IsNewerVersion(Pair[1], Pair[2]))
	}
}
Test("Version order: two names of one version are equal and other names have no order (version-order)", _UpdOrd_Equal)
