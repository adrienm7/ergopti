; tests/unit/updater/engine/test_release_list_reading.ahk

; ==============================================================================
; MODULE: Release List Reading Tests
; DESCRIPTION:
; What the updater reads from the text the release server sent: the releases of a
; list in their order, the fields of one release, and nothing at all from a text
; that is not a whole document. A field is always the release's own, never the
; one of its author or of a file it carries.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ One release =======
; ==============================
; ==============================

_UpdRead_Release() {
	return '{"author":{"tag_name":"v9","body":"author","published_at":"never","prerelease":true},'
		. '"tag_name":"v1.2.3","html_url":"https://example.test/page","published_at":"2026-01-02T03:04:05Z",'
		. '"prerelease":false,"body":"First\r\n\"quoted\" \u00e9"}'
}

_UpdRead_Fields() {
	Release := _UpdRead_Release()
	AssertEqual("v1.2.3", Updater_ParseTagName(Release))
	AssertEqual('First`r`n"quoted" ' . Chr(0xE9), Updater_ParseBody(Release), "the notes are decoded once")
	AssertEqual("2026-01-02T03:04:05Z", _Updater_ParsePublishedAt(Release))
	AssertEqual("https://example.test/page", _Updater_ParseHtmlUrl(Release))
	AssertEqual("https://example.test/b", _Updater_ParseHtmlUrl('{"html_url" : "https://example.test/b"}'))
	AssertFalse(_Updater_ParsePrerelease(Release), "the author's flag is not the release's")
	AssertTrue(_Updater_ParsePrerelease('{"prerelease":true}'))
	AssertTrue(_Updater_ParsePrerelease('{ "prerelease" : true , "x":1}'))
}
Test("Release list: each field is the release's own (release-list-reading)", _UpdRead_Fields)

_UpdRead_Absent() {
	for Text in ["", "{}", "[]", "0", "null", "{", '{"tag_name":7,"body":null,"published_at":[],"prerelease":1,"html_url":1}',
		'{"tag_name":"v1","body":"x","prerelease":true', 0, false] {
		Label := "text <" . Text . ">"
		AssertEqual("", Updater_ParseTagName(Text), Label)
		AssertEqual("", Updater_ParseBody(Text), Label)
		AssertEqual("", _Updater_ParsePublishedAt(Text), Label)
		AssertEqual("", _Updater_ParseHtmlUrl(Text), Label)
		AssertFalse(_Updater_ParsePrerelease(Text), Label)
	}
	AssertTrue(_Updater_JsonPayloadIsFailure(""))
	AssertTrue(_Updater_JsonPayloadIsFailure(0))
	AssertTrue(_Updater_JsonPayloadIsFailure(Map()))
	AssertFalse(_Updater_JsonPayloadIsFailure("0"))
	AssertEqual("", _Updater_ReleaseString("v1", "tag_name"), "a text is no release")
	AssertEqual("", _Updater_ReleaseString(Map("tag_name", 7), "tag_name"))
	AssertEqual("", _Updater_ReleaseString(Map(), "tag_name"))
	AssertEqual("v1", _Updater_ReleaseString(Map("tag_name", "v1"), "tag_name"))
}
Test("Release list: a missing field or a cut text gives nothing (release-list-reading)", _UpdRead_Absent)





; ===========================
; ===========================
; ======= 2/ The list =======
; ===========================
; ===========================

_UpdRead_List() {
	First := '{"tag_name":"v1.1.0-dev.2","published_at":"2026-01-03T00:00:00Z","html_url":"https://example.test/2","body":"two"}'
	Second := '{"tag_name":"v1.0.0","published_at":"2026-01-01T00:00:00Z","body":"one"}'
	Foreign := '{"tag_name":"nightly","body":"foreign"}'
	List := " [`n" . First . ",`n" . Second . ',{"body":"no name"},{"tag_name":7},' . Foreign . "]`n"
	Pieces := _Updater_SplitReleasesArray(List)
	AssertEqual(5, Pieces.Length)
	AssertEqual(First, Pieces[1], "a release is its exact text")
	AssertEqual(Second, Pieces[2])
	All := Updater_ParseReleasesList(List)
	AssertEqual(3, All.Length, "a release without a name is not listed")
	AssertEqual("v1.1.0-dev.2", All[1].Tag, "the order of the list is kept")
	AssertEqual("2026-01-03T00:00:00Z", All[1].PublishedAt)
	AssertEqual("https://example.test/2", All[1].HtmlUrl)
	AssertEqual(First, All[1].RawJson)
	AssertEqual("two", All[1].Body)
	All[1].RawJson := Second
	AssertEqual("two", All[1].Body, "the notes are read from the list once")
	AssertEqual("", All[2].HtmlUrl)
	AssertEqual("nightly", All[3].Tag)
	Main := Updater_ParseReleasesList(List, "main")
	AssertEqual(1, Main.Length, "the stable view lists stable releases only")
	AssertEqual("v1.0.0", Main[1].Tag)
	AssertEqual(2, Updater_ParseReleasesList(List, "dev").Length, "the development view lists both")
	Index := _Updater_ReleaseListIndex(List)
	AssertEqual("v1.0.0", Index[2]["members"]["tag_name"])
	AssertEqual("2026-01-01T00:00:00Z", Index[2]["members"]["published_at"])
	AssertEqual("v1.1.0-dev.2", Updater_ParseTagName(List), "the first release names a list")
	for Nameless in ["[]", "[{", "[7]"]
		AssertEqual("", Updater_ParseTagName(Nameless), "a list without a first release: " . Nameless)
	AssertEqual("", Updater_ParseTagName('[{"body":"x"},{"tag_name":"v1.0.0"}]'), "only the first one")
}
Test("Release list: the releases are read in their order (release-list-reading)", _UpdRead_List)

_UpdRead_NoList() {
	for Text in ["", 0, "[", "{}", "[1]", '["v1"]', '[{"tag_name":"v1"}', '[{"tag_name":"v1"},7]', "[[{}]]"] {
		Label := "text <" . Text . ">"
		AssertEqual(0, _Updater_SplitReleasesArray(Text).Length, Label)
		AssertEqual(0, Updater_ParseReleasesList(Text).Length, Label)
		AssertEqual(0, _Updater_ReleaseListIndex(Text).Length, Label)
	}
	for Text in ["[", "[]", " `t`r`n[1", "[{}]"]
		AssertTrue(_Updater_JsonIsList(Text), "<" . Text . "> opens a list")
	for Text in ["", "{}", "x[", 0, Map()]
		AssertFalse(_Updater_JsonIsList(Text), "no list")
	AssertEqual(0, _Updater_DecodeRelease("{"), "a cut text decodes to nothing")
	AssertEqual(0, _Updater_DecodeRelease(""))
	AssertEqual("a", _Updater_DecodeRelease('{"x":"a"}')["x"])
}
Test("Release list: a text that is not a whole list offers no release (release-list-reading)", _UpdRead_NoList)

; A release published for one system only has its file names read once.
_UpdRead_Assets() {
	Release(Assets) => '{"assets":' . Assets . ',"body":"notes"}'
	AssertTrue(_Updater_ReleaseNamesAsset(Release('[{"name":"a.zip"},{"name":"b.exe"}]'), "b.exe", &Notes))
	AssertEqual("notes", Notes, "the notes are read in the same pass")
	for Assets in ['[]', '{"name":"b.exe"}', 'null', '[{"name":"B.exe"}]', '["b.exe"]', '[{"name":7}]', '[{}]',
		'[{"label":"b.exe"}]'] {
		AssertFalse(_Updater_ReleaseNamesAsset(Release(Assets), "b.exe", &Notes), Assets)
		AssertEqual("notes", Notes)
	}
	AssertFalse(_Updater_ReleaseNamesAsset('{"body":"notes"}', "b.exe", &Notes), "a release without a file")
	AssertFalse(_Updater_ReleaseNamesAsset("{", "b.exe", &Notes), "a cut release")
	AssertEqual("", Notes, "and without notes")
	List := '[' . Release('[{"name":"b.exe"}]') . ']'
	Span := _Updater_ReleaseListIndex(List)[1]
	AssertTrue(_Updater_SpanCarriesAsset(List, Span, "b.exe"))
	AssertFalse(_Updater_SpanCarriesAsset(List, Span, "B.exe"), "another name is another question")
	AssertTrue(_Updater_SpanCarriesAsset(List, Span, "b.exe"))
	Before := JsonDecodeTally()["containers"]
	AssertTrue(_Updater_SpanCarriesAsset(List, Span, "b.exe"))
	AssertEqual(Before, JsonDecodeTally()["containers"], "the answer is remembered")
}
Test("Release list: a release names the files it carries (release-list-reading)", _UpdRead_Assets)
