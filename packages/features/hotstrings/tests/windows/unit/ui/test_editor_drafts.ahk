; tests/unit/hotstrings/ui/test_editor_drafts.ahk

; ==============================================================================
; MODULE: Drafts of the Hotstring Editor
; DESCRIPTION:
; The page forgets a draft as soon as it has sent its save, without waiting for
; the answer. A refused save must therefore leave the draft in its file, and a
; drafts file that cannot be written must be said to the user.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================
; ======================
; ======= 1/ Bed =======
; ======================
; ======================

_HED_Draft(At, Output) => '{"at": "' . At . '", "section": "a", "entry": {"trigger": "", "output": "' . Output . '", "is_word": true}}'

_HED_Store(Drafts*) => '{"version": 1, "drafts": [' . _HUI_Join(Drafts, ", ") . '], "versions": {"t": [1.50]}}'

; The texts of the drafts of a file, in their order.
_HED_Outputs(Text) {
	Found := []
	for Draft in JsonParse(Text)["drafts"]
		Found.Push(Draft["entry"]["output"])
	return _HUI_Join(Found, " ")
}

; Runs Body(World) on an editor whose drafts file, saves and page are World's:
; Refuse is the answer of the next saves, Held whether the file cannot be written.
_HED_With(Text, Body) {
	World := { Text: Text, Answer: 1, Held: false, Told: [] }
	Write(Path, New, Before) {
		if !World.Held
			World.Text := New
		return Map("committed", !World.Held)
	}
	Save(Args*) => World.Answer
	Extra := [[FSReadWithStatus, (Path) => Map("status", World.Text == "" ? FS_STATUS_ABSENT : FS_STATUS_OK, "content", World.Text)], [FSWriteIfUnchanged, Write],
		[PersonalTomlPath, () => "D:\mine.toml"], [PersonalTomlCommitAndReload, Save], [ReadPersonalToml, (*) => Map("sections_order", [])], [NotifierSend, (*) => 0],
		[_PersonalTomlOpeningSessionCurrent, (*) => true], [HS_PersonalSectionsAdded, (*) => []], [_HsEdWeb_InitDataJs, () => "init"], [LoggerStart, (*) => 0], [LoggerInfo, (*) => 0]]
	World.DefineProp("Save", { Call: (This) => _HsEdWeb_Save(Map("sections_order", [], "sections", Map())) })
	World.DefineProp("Write", { Call: (This, New) => _HsEdWeb_StoreWrite(Map("content", New)) })
	_PEP_WithEditor(World.Told, () => Body(World), Extra)
}





; =========================
; =========================
; ======= 2/ A save =======
; =========================
; =========================

_HED_Refused() {
	Body(World) {
		World.Answer := PERSONAL_TOML_COMMIT_FAILED
		World.Save()
		World.Write(_HED_Store())
		AssertExact("kept", _HED_Outputs(World.Text), "the only copy of the hotstring stays")
		World.Write(_HED_Store(_HED_Draft("2026-01-02", "newer")))
		AssertExact("newer kept", _HED_Outputs(World.Text))
		AssertContains(World.Text, '"is_word": true', "a kept draft is written as it was")
		AssertContains(World.Text, "[1.50]", "and so is the rest of the file")
		World.Write(_HED_Store(_HED_Draft("2026-01-01", "changed")))
		AssertExact("changed newer", _HED_Outputs(World.Text), "the same draft is not listed twice")
	}
	_HED_With(_HED_Store(_HED_Draft("2026-01-01", "kept")), Body)
}
Test("editor drafts: a refused save keeps the draft it came from (editor-drafts)", _HED_Refused)

_HED_Gone() {
	Forgets(World) {
		World.Answer := PERSONAL_TOML_COMMIT_FAILED, World.Save()
		World.Answer := 1, World.Save()
		World.Write(_HED_Store())
		AssertExact("", _HED_Outputs(World.Text), "once saved, the draft goes")
	}
	_HED_With(_HED_Store(_HED_Draft("2026-01-01", "done")), Forgets)
	Reopens(World) {
		World.Answer := PERSONAL_TOML_COMMIT_FAILED, World.Save()
		_HsEdWeb_PushInitData()
		World.Write(_HED_Store())
		AssertExact("", _HED_Outputs(World.Text), "a page opened anew lists every draft: what it drops is dropped")
	}
	_HED_With(_HED_Store(_HED_Draft("2026-01-01", "done")), Reopens)
	Waits(World) {
		World.Answer := PERSONAL_TOML_COMMIT_DEFERRED, World.Save()
		World.Write(_HED_Store())
		AssertExact("late", _HED_Outputs(World.Text), "a save that is not written yet may still fail")
		_HsEdWeb_DeferredSaveCompleted(0, [], 1)
		World.Write(_HED_Store())
		AssertExact("", _HED_Outputs(World.Text))
	}
	_HED_With(_HED_Store(_HED_Draft("2026-01-01", "late")), Waits)
}
Test("editor drafts: a draft goes once its hotstring is saved (editor-drafts)", _HED_Gone)

_HED_Unchanged() {
	Body(World) {
		World.Answer := PERSONAL_TOML_COMMIT_FAILED, World.Save()
		First := _HED_Store(_HED_Draft("2026-01-01", "first"))
		World.Write(First)
		AssertExact(First, World.Text, "no file yet")
		World.Write(First)
		AssertExact(First, World.Text, "the same drafts")
		for Broken in ["not json", "[]", '{"version": 1}', '{"drafts": 5}'] {
			World.Text := Broken, World.Write(First)
			AssertExact(First, World.Text, "« " . Broken . " » holds no draft")
			World.Text := First, World.Write(Broken)
			AssertExact(Broken, World.Text, "the page's text is written as it is")
		}
	}
	_HED_With("", Body)
}
Test("editor drafts: the page's text is written as it is when no draft is at stake (editor-drafts)", _HED_Unchanged)

_HED_Told() {
	Body(World) {
		World.Write(_HED_Store())
		AssertExact("", _HUI_Join(World.Told), "a written file says nothing")
		World.Held := true
		AssertTrue(World.Write(_HED_Store(_HED_Draft("2026-01-01", "lost"))) == false)
		AssertExact('error|showAlert("[editor.hotstrings.save_error]")', _HUI_Join(World.Told), "the page already lists the draft: the user is told it is not kept")
	}
	_HED_With("", Body)
}
Test("editor drafts: a drafts file that cannot be written is said to the user (editor-drafts)", _HED_Told)
