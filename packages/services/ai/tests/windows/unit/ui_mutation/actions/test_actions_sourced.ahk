; tests/unit/ai/ui_mutation/test_actions_sourced.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions sourced writers
; DESCRIPTION:
; The Info Bar, indentation and privacy rows write their own leaf only, and only
; while the source and owner captured at render time still hold.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; =================================
; =================================
; ======= 1/ Writer Harness =======
; =================================
; =================================

_AMA_Recorder(Calls, Path, Updates, Content, Presence) {
	Calls.Push({Path: Path, Updates: Updates, Content: Content, Presence: Presence})
	return "ama-ack"
}

; Updates whose walk edits the file, so only a check made afterwards can see it.
class _AMA_MovingUpdates {
	__New(Items, Path) {
		this.Items := Items
		this.Path := Path
	}
	__Enum(Count) {
		FileAppend("# moved`n", this.Path, "UTF-8-RAW")
		return this.Items.__Enum(Count)
	}
}

_AMA_WriterCases(Kind) {
	switch Kind {
		case "info": return {Section: "llm.display", Key: "show_info_bar", Value: false}
		case "indent": return {Section: "llm.display", Key: "pred_indent", Value: 1}
		case "privacy": return {Section: "llm.trigger", Key: "url_bar_filter_enabled", Value: true}
	}
}

_AMA_Snapshot(Kind) {
	return Kind == "info" ? _LLM_Menu_InfoBarSnapshot()
		: Kind == "indent" ? _LLM_Menu_IndentSnapshot() : _LLM_Menu_PrivacySnapshot("disable_url_bars")
}

_AMA_Write(Kind, Expected, Path, Updates, WriterFn) {
	return Kind == "info" ? _LLM_Menu_InfoBarWrite(Expected, Path, Updates, WriterFn)
		: Kind == "indent" ? _LLM_Menu_IndentWrite(Expected, Path, Updates, WriterFn)
		: _LLM_Menu_PrivacyWrite(Expected, "disable_url_bars", Path, Updates, WriterFn)
}

_AMA_Copy(Source, Field, Value) {
	Copy := Source.Clone()
	Copy[Field] := Value
	return Copy
}

_AMA_Writers(Kind) {
	H := _AMA_Open()
	try {
		_AMA_Admit(H)
		Expected := _AMA_Snapshot(Kind)
		AssertFalse(Expected["blocked"], "precondition: the row is admitted")
		Own := _AMA_WriterCases(Kind)
		Foreign := [{Section: "llm.other", Key: Own.Key, Value: 9},
			{Section: Own.Section, Key: "ama_other", Value: 9}]
		Calls := []
		Writer := _AMA_Recorder.Bind(Calls)
		AssertEqual("ama-ack", _AMA_Write(Kind, Expected, H.Path, [Foreign[1], Own, Foreign[2]], Writer))
		AssertEqual(1, Calls.Length)
		AssertEqual(H.Path, Calls[1].Path)
		AssertEqual(1, Calls[1].Updates.Length, "only the owned leaf travels")
		AssertTrue(Calls[1].Updates[1] == Own)
		AssertEqual(FSReadUtf8Exact(H.Path), Calls[1].Content, "the write is bound to the admitted image")
		AssertEqual(1, Calls[1].Presence)

		Calls.Length := 0
		AssertEqual(false, _AMA_Write(Kind, Expected, H.Path, Foreign, Writer), "no owned leaf")
		AssertEqual(false, _AMA_Write(Kind, Expected, H.Path, [Own, Own], Writer), "two owned leaves")
		AssertEqual(false, _AMA_Write(Kind, _AMA_Copy(Expected, "owner", Map()), H.Path, [Own], Writer),
			"a replaced owner with an unchanged file")
		Stale := _AMA_Copy(Expected, "source", Map("path", H.Path, "bytes", Buffer(1, 0)))
		AssertEqual(false, _AMA_Write(Kind, Stale, H.Path, [Own], Writer), "a stale source with a current owner")
		AssertEqual(false, _AMA_Write(Kind, Expected, H.Root . "\absent.toml", [Own], Writer), "an unreadable target")
		AssertEqual(false, _AMA_Write(Kind, Expected, H.Path, _AMA_MovingUpdates([Own], H.Path), Writer),
			"a source edited after admission")
		AssertEqual(0, Calls.Length, "no refusal reaches the writer")
	} finally _AMA_Close(H)
}
Test("ai-actions: the Info Bar writer owns one admitted leaf", _AMA_Writers.Bind("info"))
Test("ai-actions: the indentation writer owns one admitted leaf", _AMA_Writers.Bind("indent"))
Test("ai-actions: the privacy writer owns one admitted leaf", _AMA_Writers.Bind("privacy"))





; ===================================
; ===================================
; ======= 2/ Privacy Decision =======
; ===================================
; ===================================

_AMA_Leaf(Native, Value) {
	return {Section: "llm.trigger", Key: Native, Value: Value}
}

_AMA_PrivacyRun(Expected, Key, Path, Writer, Update) {
	return _LLM_Menu_PrivacyWrite(Expected, Key, Path, [Update], Writer)
}

_AMA_PrivacyValues() {
	global _LLM_Menu
	for Key, Native in Map("disable_url_bars", "url_bar_filter_enabled",
			"disable_password_fields", "secure_filter_enabled") {
		H := _AMA_Open()
		try {
			Default := ManifestDefaultFor("llm.trigger." . Native)
			Default := Default is TOML_Bool ? Default.Value : Default
			for Current in [!Default, Default] {
				_LLM_Menu[Key] := Current ? true : false
				_AMA_Admit(H)
				_AMA_WriteConfig(H, '[llm]`nenabled = true`n[llm.models]`nselected = "ollama"`n[llm.trigger]`n'
					. Native . " = " . (Current ? "true" : "false") . "`n")
				Expected := _LLM_Menu_PrivacySnapshot(Key)
				AssertFalse(Expected["blocked"], Key)
				Calls := []
				Writer := _AMA_Recorder.Bind(Calls)
				Run := _AMA_PrivacyRun.Bind(Expected, Key, H.Path, Writer)
				AssertEqual("ama-ack", Run(_AMA_Leaf(Native, !Current ? true : false)), Key . " the flipped value")
				AssertEqual("ama-ack", Run(_AMA_Leaf(Native, TOML_Bool(!Current))), Key . " a typed Boolean")
				AssertEqual(false, Run(_AMA_Leaf(Native, Current ? true : false)), Key . " the unflipped value")
				; An omitted leaf means the default.
				Omitted := {Section: "llm.trigger", Key: Native, Value: !Current ? true : false, Delete: 1}
				AssertEqual(!Current == Default ? "ama-ack" : false, Run(Omitted), Key . " an omitted leaf")
				Kept := {Section: "llm.trigger", Key: Native, Value: !Current ? true : false, Delete: 0}
				AssertEqual("ama-ack", Run(Kept), Key . " a kept leaf")
			}
		} finally _AMA_Close(H)
	}
}
Test("ai-actions: the privacy write carries exactly the flipped value", _AMA_PrivacyValues)

_AMA_SourcedSettersCommit() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		_AMA_Admit(H)
		AssertEqual(true, LLM_Menu_SetInfoBar(false, _LLM_Menu_InfoBarSnapshot()))
		AssertFalse(_LLM_Menu["show_info_bar"])
		AssertFalse(_AMA_Persisted(H, "llm.display.show_info_bar"))
		AssertEqual(42, _AMA_Disk(H)["private"]["future"], "foreign settings stay")
		AssertEqual("standard_committed", H.Builds[H.Builds.Length])

		_AMA_Admit(H)
		AssertEqual(true, LLM_Menu_SetPrivacy("disable_url_bars", true, _LLM_Menu_PrivacySnapshot("disable_url_bars")))
		AssertTrue(_LLM_Menu["disable_url_bars"])
		AssertTrue(_AMA_Persisted(H, "llm.trigger.url_bar_filter_enabled"))
		AssertEqual(42, _AMA_Disk(H)["private"]["future"])

		_AMA_Admit(H)
		Expected := _LLM_Menu_IndentSnapshot()
		AssertFalse(Expected["blocked"])
		Held := Expected["indentation"]
		AssertEqual(true, LLM_Menu_SetIndent(Held, Expected))
		AssertEqual(42, _AMA_Disk(H)["private"]["future"])
	} finally _AMA_Close(H)
}
Test("ai-actions: the sourced setters write through the admitted lease", _AMA_SourcedSettersCommit)

; A file another program holds takes no write: the row must not read as saved.
_AMA_SourcedSettersReportAHeldFile() {
	global _LLM_Menu
	H := _AMA_Open()
	Held := 0
	try {
		_AMA_Admit(H)
		Before := FSReadUtf8Exact(H.Path)
		Held := FileOpen(H.Path, "r-wd")
		AssertTrue(IsObject(Held), "precondition: the file is held against writes")
		AssertEqual(false, LLM_Menu_SetInfoBar(false, _LLM_Menu_InfoBarSnapshot()), "the Info Bar")
		AssertTrue(_LLM_Menu["show_info_bar"], "the Info Bar keeps its state")
		AssertEqual(false, LLM_Menu_SetPrivacy("disable_url_bars", true, _LLM_Menu_PrivacySnapshot("disable_url_bars")),
			"the address bar filter")
		AssertFalse(_LLM_Menu["disable_url_bars"], "the address bar filter keeps its state")
		AssertEqual(false, LLM_Menu_SetIndent(3, _LLM_Menu_IndentSnapshot()), "the indentation")
		AssertEqual(1, _LLM_Menu["pred_indent"], "the indentation keeps its state")
		AssertEqual(3, H.Notices.Length, "each refusal is told to the user")
		AssertEqual(Before, FSReadUtf8Exact(H.Path))
	} finally {
		if IsObject(Held)
			Held.Close()
		_AMA_Close(H)
	}
}
Test("ai-actions: a sourced setter reports a file it could not write", _AMA_SourcedSettersReportAHeldFile)

_AMA_IndentNeedsSourceOnlyWhenHeld() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		_AMA_Admit(H)
		Stale := _LLM_Menu_IndentSnapshot()
		Stale["source"] := Map("path", H.Path, "bytes", Buffer(1, 0))
		Before := FSReadUtf8Exact(H.Path)
		AssertEqual(false, LLM_Menu_SetIndent(3, Stale), "a held choice honors its source")
		AssertEqual(Before, FSReadUtf8Exact(H.Path))
		AssertEqual(1, _LLM_Menu["pred_indent"])
		AssertEqual(true, LLM_Menu_SetIndent(3), "an unheld choice goes through the ordinary writer")
		AssertEqual(3, _AMA_Persisted(H, "llm.display.pred_indent"))
	} finally _AMA_Close(H)
}
Test("ai-actions: only a held indentation choice is bound to its source", _AMA_IndentNeedsSourceOnlyWhenHeld)
