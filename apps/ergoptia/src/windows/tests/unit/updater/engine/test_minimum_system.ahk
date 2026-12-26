; apps/ergoptia/src/windows/tests/unit/updater/engine/test_minimum_system.ahk

; ==============================================================================
; MODULE: Minimum System Of A Release Tests
; DESCRIPTION:
; Replays the shared _shared/updater/data/minimum_system_vectors.json through the
; AHK port (updater/engine/minimum_system.ahk), then the release selection. The
; Lua and page ports replay the same file. Without the check an installed version
; offered and installed any newer release, whatever system it needs (2026-12-22).
; ==============================================================================

_MinSysTest_Vectors() {
	Path := A_ScriptDir . "\..\..\_shared\updater\data\minimum_system_vectors.json"
	AssertTrue(FileExist(Path) != "", "minimum system vectors must exist at: " . Path)
	return JsonParse(FileRead(Path, "UTF-8"))
}

_MinSysTest_Parse() {
	Vectors := _MinSysTest_Vectors()["parse"]
	AssertTrue(Vectors.Length >= 10, "parse vectors: >=10 expected, got " . Vectors.Length)
	for _, V in Vectors {
		Floors := MinimumSystem_Parse(V["text"])
		AssertEqual(V["floors"].Count, Floors.Count, "parse vector " . V["id"])
		for Name, Version in V["floors"]
			AssertEqual(Version, Floors.Get(Name, ""), "parse vector " . V["id"] . ": " . Name)
	}
}
Test("Minimum system: a release's notes state it (shared vectors)", _MinSysTest_Parse)

_MinSysTest_Refuse() {
	Vectors := _MinSysTest_Vectors()["refuse"]
	AssertTrue(Vectors.Length >= 10, "refuse vectors: >=10 expected, got " . Vectors.Length)
	for _, V in Vectors {
		Refusal := MinimumSystem_Refusal(Map(V["name"], V["minimum"]), V["name"], V["current"])
		AssertEqual(V["refused"] ? true : false, IsObject(Refusal),
			V["name"] . " " . V["current"] . " against " . V["minimum"])
	}
	Refusal := MinimumSystem_Refusal(Map("WebView2", "2..1"), "WebView2", "2")
	AssertEqual(3, Refusal.Count)
	AssertEqual("WebView2 2..1 2", Refusal["name"] . " " . Refusal["minimum"] . " " . Refusal["current"], "the window names all three")
}
Test("Minimum system: an older system is refused (shared vectors)", _MinSysTest_Refuse)

; No runtime reaches the first release's floor, and every one reaches the
; second's; a machine without WebView2 is refused nothing.
_MinSysTest_Selection() {
	_MinSysTest_Selected()
	for Version in ["", "120.0.2210.91"] {
		Installed(Answer) => (*) => Answer
		UpdaterDoubles_With([[WebView_RuntimeVersion, Installed(Version)]], _MinSysTest_Selected)
	}
}

_MinSysTest_Selected() {
	Assets := '"assets":[{"name":"' . _Updater_ReleaseAssetName() . '"}]'
	List := '[{"tag_name":"v9.4.0","body":"Minimum system: WebView2 99999.0",' . Assets . '},'
		. '{"tag_name":"v9.3.1","body":"Minimum system: WebView2 1.0",' . Assets . '}]'
	Installed := WebView_RuntimeVersion() != ""
	for _, FeedOnly in [false, true] {
		Selected := _Updater_SelectChannelRelease(List, "main", 0, FeedOnly)
		AssertEqual(Installed ? "v9.3.1" : "v9.4.0", Updater_ParseTagName(Selected),
			"the newest release this PC can run is offered")
		Withheld := _Updater_WithheldRelease(List, _Updater_ReleaseListIndex(List), "main", FeedOnly)
		AssertEqual(Installed ? "v9.4.0" : "", IsObject(Withheld) ? Withheld["tag"] : "",
			"the withheld release is named")
	}
}
Test("Minimum system: a release this PC cannot run is withheld", _MinSysTest_Selection)

_MinSysTest_Feed() {
	Feed := '<feed><entry><updated>2026-12-22T10:00:00Z</updated><link rel="alternate" href="'
		. UPDATER_GITHUB_WEB_ROOT . 'o/r/releases/tag/v9.4.0"/><content type="html">'
		. '&lt;p&gt;Minimum system: macOS 12.3, WebView2 99.0&lt;/p&gt;</content></entry></feed>'
	Floors := MinimumSystem_Parse(Updater_ParseBody(_Updater_SplitReleasesArray(_Updater_ParseReleaseFeed(Feed, "o", "r"))[1]))
	AssertEqual("99.0", Floors.Get("WebView2", ""), "the public feed states it too")
}
Test("Minimum system: the public feed states it", _MinSysTest_Feed)
