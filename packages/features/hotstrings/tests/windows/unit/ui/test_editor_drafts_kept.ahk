; tests/unit/hotstrings/ui/test_editor_drafts_kept.ahk

; ==============================================================================
; MODULE: Drafts Kept in the Text of the Page
; DESCRIPTION:
; While a save is not written, the drafts file keeps what the page drops. The
; rest of the page's text stays as the page wrote it, and two drafts are one only
; when they were made at the same time in the same section. The editor is the one
; of test_editor_drafts.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The drafts file after a refused save, when it held Current and the page then sends Proposed.
_EDK_After(Current, Proposed) {
	Text := ""
	Body(World) {
		World.Answer := PERSONAL_TOML_COMMIT_FAILED
		World.Save()
		AssertTrue(World.Write(Proposed) == true)
		Text := World.Text
	}
	_HED_With(Current, Body)
	return Text
}

_EDK_TextOfThePage() {
	Both := _HED_Store(_HED_Draft("2026-01-01", "first"), _HED_Draft("2026-01-02", "second"))
	AssertExact(Both, _EDK_After(Both, Both), "nothing is dropped: the text of the page, to the space")
	AssertExact(Both, _EDK_After(_HED_Store(_HED_Draft("2026-01-02", "older")), Both), "a draft written again is not dropped")
	Kept := _HED_Draft("2026-01-01", "kept")
	; The page writes no space around what it lists.
	AssertExact('{"drafts":[' . Kept . '],"version":1}', _EDK_After(_HED_Store(Kept), '{"drafts":[],"version":1}'))
}
Test("editor drafts kept: only a dropped draft changes the text of the page (editor-drafts-kept)", _EDK_TextOfThePage)

_EDK_SameDraft() {
	; Read end to end, « 1 » then « 2a » and « 12 » then « a » are the same letters.
	Early := '{"at":"1","section":"2a"}', Late := '{"at":"12","section":"a"}'
	AssertExact('{"drafts":[' . Late . ',' . Early . ']}', _EDK_After('{"drafts":[' . Early . ']}', '{"drafts":[' . Late . ']}'),
		"another time in another section is another draft")
	; A draft without its time or its section is known by its whole text.
	for Row in [['{"section":"a","entry":1}', '{"section":"a","entry":2}'], ['{"at":"1","entry":1}', '{"at":"1","entry":2}'], ["5", '"x"']] {
		AssertExact('{"drafts":[' . Row[2] . ',' . Row[1] . ']}', _EDK_After('{"drafts":[' . Row[1] . ']}', '{"drafts":[' . Row[2] . ']}'), "kept " . A_Index)
		AssertExact('{"drafts":[' . Row[1] . ' ]}', _EDK_After('{"drafts":[' . Row[1] . ']}', '{"drafts":[' . Row[1] . ' ]}'), "the same one " . A_Index)
	}
}
Test("editor drafts kept: two drafts are one only with the same time and section (editor-drafts-kept)", _EDK_SameDraft)
